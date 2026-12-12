#include <windows.h>
#include <tlhelp32.h>

#include <limits.h>
#include <stdlib.h>
#include <string.h>

#include "dtintutils_internal.h"
#include <MinHook.h>
#include <Zydis/Zydis.h>

#define DTINTUTILS_REL_JMP_SIZE 5u
#define DTINTUTILS_ABS_JMP_SIZE 14u
#define DTINTUTILS_ABS_SLOT_SIZE 64u
#define DTINTUTILS_ABS_PAGE_SIZE 4096u
#define DTINTUTILS_NEAR_RELAY_SLOT_SIZE 16u
#define DTINTUTILS_ABS_MAX_IPS 16u

typedef struct DtIntUtilsCustomHookEntry {
    void *target;
    void *detour;
    uint8_t *trampoline;
    uint8_t *relay;
    uint8_t patch_size;
    uint8_t backup[DTINTUTILS_ABS_JMP_SIZE];
    uint8_t old_ips[DTINTUTILS_ABS_MAX_IPS];
    uint8_t new_ips[DTINTUTILS_ABS_MAX_IPS];
    size_t ip_count;
} DtIntUtilsCustomHookEntry;

typedef struct DtIntUtilsExecPage {
    struct DtIntUtilsExecPage *next;
    uint8_t *base;
    size_t page_size;
    size_t used_slots;
} DtIntUtilsExecPage;

typedef struct DtIntUtilsFrozenThread {
    HANDLE handle;
    DWORD id;
} DtIntUtilsFrozenThread;

typedef struct DtIntUtilsFrozenThreads {
    DtIntUtilsFrozenThread *items;
    size_t count;
    size_t capacity;
} DtIntUtilsFrozenThreads;

static SRWLOCK g_custom_hooks_lock = SRWLOCK_INIT;
static DtIntUtilsCustomHookEntry *g_custom_hooks = NULL;
static size_t g_custom_hook_count = 0;
static size_t g_custom_hook_capacity = 0;
static DtIntUtilsExecPage *g_trampoline_pages = NULL;
static DtIntUtilsExecPage *g_near_relay_pages = NULL;

static int dtintutils_minhook_ok(MH_STATUS status, MH_STATUS allowed) {
    return status == MH_OK || status == allowed;
}

static int dtintutils_is_executable_memory(const void *address) {
    MEMORY_BASIC_INFORMATION mbi;
    DWORD protect;

    if (address == NULL || VirtualQuery(address, &mbi, sizeof(mbi)) != sizeof(mbi)) {
        return 0;
    }
    if (mbi.State != MEM_COMMIT || (mbi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) != 0) {
        return 0;
    }
    protect = mbi.Protect & 0xffu;
    return protect == PAGE_EXECUTE || protect == PAGE_EXECUTE_READ ||
        protect == PAGE_EXECUTE_READWRITE || protect == PAGE_EXECUTE_WRITECOPY;
}

static void *dtintutils_allocate_near(const uint8_t *target, size_t *allocated_size) {
    SYSTEM_INFO information;
    uintptr_t granularity;
    uintptr_t target_value = (uintptr_t)target;
    uintptr_t lower;
    uintptr_t upper;
    uintptr_t distance;

    GetSystemInfo(&information);
    granularity = information.dwAllocationGranularity;
    lower = target_value > UINT64_C(0x7fff0000) ? target_value - UINT64_C(0x7fff0000) : 0;
    upper = target_value <= UINTPTR_MAX - UINT64_C(0x7fff0000)
        ? target_value + UINT64_C(0x7fff0000)
        : UINTPTR_MAX;
    lower = (lower + granularity - 1) & ~(granularity - 1);
    upper &= ~(granularity - 1);

    for (distance = 0; distance <= UINT64_C(0x7fff0000); distance += granularity) {
        uintptr_t candidates[2];
        size_t candidate_count = 0;
        size_t index;

        if (target_value <= UINTPTR_MAX - distance) {
            candidates[candidate_count++] = target_value + distance;
        }
        if (distance != 0 && target_value >= distance) {
            candidates[candidate_count++] = target_value - distance;
        }
        for (index = 0; index < candidate_count; ++index) {
            uintptr_t address = candidates[index] & ~(granularity - 1);
            void *allocation;
            if (address < lower || address > upper) {
                continue;
            }
            allocation = VirtualAlloc((void *)address, granularity, MEM_RESERVE | MEM_COMMIT,
                                      PAGE_EXECUTE_READWRITE);
            if (allocation != NULL) {
                if (allocated_size != NULL) {
                    *allocated_size = (size_t)granularity;
                }
                return allocation;
            }
        }
    }
    return NULL;
}

static void dtintutils_write_abs_jump(uint8_t *destination, const void *target) {
    uint64_t address = (uint64_t)(uintptr_t)target;

    destination[0] = 0xff;
    destination[1] = 0x25;
    destination[2] = 0x00;
    destination[3] = 0x00;
    destination[4] = 0x00;
    destination[5] = 0x00;
    memcpy(destination + 6, &address, sizeof(address));
}

static int dtintutils_encode_rel32_jump(
    const uint8_t *source,
    const void *target,
    uint8_t out[DTINTUTILS_REL_JMP_SIZE]
) {
    intptr_t delta = (intptr_t)((uintptr_t)target - (uintptr_t)(source + DTINTUTILS_REL_JMP_SIZE));
    int32_t displacement;

    if (delta < INT32_MIN || delta > INT32_MAX) {
        return 0;
    }
    displacement = (int32_t)delta;
    out[0] = 0xe9;
    memcpy(out + 1, &displacement, sizeof(displacement));
    return 1;
}

static int dtintutils_detect_entry_detour(
    const void *target,
    size_t available,
    DtIntUtilsDetourKind *kind_out,
    size_t *detour_size_out,
    const void **detour_target_out
) {
    const uint8_t *bytes = (const uint8_t *)target;
    uint8_t head[DTINTUTILS_ABS_JMP_SIZE];
    size_t readable = 0;

    if (target == NULL || available < DTINTUTILS_REL_JMP_SIZE ||
        !dtintutils_is_readable_range(target, DTINTUTILS_REL_JMP_SIZE)) {
        return 0;
    }
    readable = available < sizeof(head) ? available : sizeof(head);
    while (readable > DTINTUTILS_REL_JMP_SIZE && !dtintutils_is_readable_range(target, readable)) {
        --readable;
    }
    memcpy(head, bytes, readable);

    /* 5-byte E9 rel32 */
    if (head[0] == 0xe9) {
        int32_t disp = 0;
        const void *dest;

        memcpy(&disp, head + 1, sizeof(disp));
        dest = (const void *)(bytes + DTINTUTILS_REL_JMP_SIZE + (intptr_t)disp);
        if (dtintutils_is_executable_memory(dest)) {
            if (kind_out != NULL) *kind_out = DTINTUTILS_DETOUR_REL32_JMP;
            if (detour_size_out != NULL) *detour_size_out = DTINTUTILS_REL_JMP_SIZE;
            if (detour_target_out != NULL) *detour_target_out = dest;
            return 1;
        }
    }

    /* 14-byte FF 25 00 00 00 00 <uint64_t> */
    if (readable >= DTINTUTILS_ABS_JMP_SIZE &&
        head[0] == 0xff && head[1] == 0x25 &&
        head[2] == 0x00 && head[3] == 0x00 && head[4] == 0x00 && head[5] == 0x00) {
        uint64_t addr = 0;
        const void *dest;

        memcpy(&addr, head + 6, sizeof(addr));
        dest = (const void *)(uintptr_t)addr;
        if (dtintutils_is_executable_memory(dest)) {
            if (kind_out != NULL) *kind_out = DTINTUTILS_DETOUR_ABS_IND_JMP;
            if (detour_size_out != NULL) *detour_size_out = DTINTUTILS_ABS_JMP_SIZE;
            if (detour_target_out != NULL) *detour_target_out = dest;
            return 1;
        }
    }

    /* 6-byte FF 25 <int32_t disp != 0> */
    if (readable >= 6u && head[0] == 0xff && head[1] == 0x25) {
        int32_t disp = 0;

        memcpy(&disp, head + 2, sizeof(disp));
        if (disp != 0) {
            const uint8_t *slot = bytes + 6u + (intptr_t)disp;
            const void *dest = NULL;

            if (dtintutils_is_readable_range(slot, sizeof(dest))) {
                memcpy(&dest, slot, sizeof(dest));
                if (dtintutils_is_executable_memory(dest)) {
                    if (kind_out != NULL) *kind_out = DTINTUTILS_DETOUR_RIP_IND_JMP;
                    if (detour_size_out != NULL) *detour_size_out = 6u;
                    if (detour_target_out != NULL) *detour_target_out = dest;
                    return 1;
                }
            }
        }
    }

    /* 12-byte mov r64, imm64; jmp r64 (48 B8..BF <imm64> FF E0..E7) */
    if (readable >= 12u && head[0] == 0x48 && head[1] >= 0xb8 && head[1] <= 0xbf &&
        head[10] == 0xff && head[11] == (uint8_t)(0xe0u + (head[1] - 0xb8u))) {
        uint64_t addr = 0;
        const void *dest;

        memcpy(&addr, head + 2, sizeof(addr));
        dest = (const void *)(uintptr_t)addr;
        if (dtintutils_is_executable_memory(dest)) {
            if (kind_out != NULL) *kind_out = DTINTUTILS_DETOUR_MOV_REG_JMP;
            if (detour_size_out != NULL) *detour_size_out = 12u;
            if (detour_target_out != NULL) *detour_target_out = dest;
            return 1;
        }
    }

    /* 13-byte mov r8..r15, imm64; jmp r8..r15 (49 B8..BF <imm64> 41 FF E0..E7) */
    if (readable >= 13u && head[0] == 0x49 && head[1] >= 0xb8 && head[1] <= 0xbf &&
        head[10] == 0x41 && head[11] == 0xff && head[12] == (uint8_t)(0xe0u + (head[1] - 0xb8u))) {
        uint64_t addr = 0;
        const void *dest;

        memcpy(&addr, head + 2, sizeof(addr));
        dest = (const void *)(uintptr_t)addr;
        if (dtintutils_is_executable_memory(dest)) {
            if (kind_out != NULL) *kind_out = DTINTUTILS_DETOUR_MOV_REG_JMP;
            if (detour_size_out != NULL) *detour_size_out = 13u;
            if (detour_target_out != NULL) *detour_target_out = dest;
            return 1;
        }
    }

    return 0;
}

static size_t dtintutils_compute_entry_skip(
    const DtIntUtilsPatternByte *original_entry,
    size_t original_entry_size,
    size_t detour_size
) {
    uint8_t concrete[DTINTUTILS_MAX_ENTRY_SNAPSHOT_BYTES];
    size_t concrete_size = 0;
    ZydisDecoder decoder;
    size_t offset = 0;

    if (detour_size == 0) {
        return 0;
    }
    if (original_entry == NULL || original_entry_size <= detour_size) {
        return detour_size;
    }
    while (concrete_size < original_entry_size && !original_entry[concrete_size].wildcard) {
        concrete[concrete_size] = original_entry[concrete_size].value;
        ++concrete_size;
    }
    if (concrete_size >= detour_size &&
        ZYAN_SUCCESS(ZydisDecoderInit(&decoder, ZYDIS_MACHINE_MODE_LONG_64, ZYDIS_STACK_WIDTH_64))) {
        while (offset < detour_size && offset < concrete_size) {
            ZydisDecodedInstruction decoded;
            ZydisDecodedOperand operands[ZYDIS_MAX_OPERAND_COUNT];

            if (ZYAN_FAILED(ZydisDecoderDecodeFull(
                    &decoder, concrete + offset, concrete_size - offset, &decoded, operands)) ||
                decoded.length == 0) {
                offset = 0;
                break;
            }
            offset += decoded.length;
        }
        if (offset >= detour_size && offset <= original_entry_size) {
            return offset;
        }
    }
    return original_entry_size;
}

int dtintutils_hook_snapshot_entry(
    const void *target,
    size_t target_size,
    const DtIntUtilsPatternByte *original_entry,
    size_t original_entry_size,
    DtIntUtilsEntrySnapshot *snapshot
) {
    uint8_t bytes[DTINTUTILS_MAX_ENTRY_SNAPSHOT_BYTES];
    DtIntUtilsDetourKind detour_kind = DTINTUTILS_DETOUR_NONE;
    size_t detour_size = 0;
    const void *detour_target = NULL;
    size_t copy_size;
    size_t index;

    if (target == NULL || snapshot == NULL || original_entry_size > DTINTUTILS_MAX_ENTRY_SNAPSHOT_BYTES ||
        (original_entry_size != 0 && original_entry == NULL)) {
        return 0;
    }
    memset(snapshot, 0, sizeof(*snapshot));

    if (original_entry_size != 0 && target_size >= original_entry_size &&
        dtintutils_is_readable_range(target, original_entry_size)) {
        memcpy(bytes, target, original_entry_size);
        if (dtintutils_match_pattern(bytes, original_entry, original_entry_size)) {
            snapshot->detour_kind = DTINTUTILS_DETOUR_NONE;
            snapshot->detour_size = 0;
            snapshot->detour_target = NULL;
            snapshot->skip_size = 0;
            for (index = 0; index < original_entry_size; ++index) {
                snapshot->expected[index].value = bytes[index];
                snapshot->expected[index].wildcard = 0;
            }
            snapshot->expected_size = original_entry_size;
            return 1;
        }
    }

    if (!dtintutils_detect_entry_detour(target, target_size, &detour_kind, &detour_size, &detour_target)) {
        return 0;
    }
    copy_size = original_entry_size > detour_size ? original_entry_size : detour_size;
    if (copy_size > DTINTUTILS_MAX_ENTRY_SNAPSHOT_BYTES || target_size < copy_size ||
        !dtintutils_is_readable_range(target, copy_size)) {
        return 0;
    }
    memcpy(bytes, target, copy_size);

    if (original_entry_size > detour_size &&
        !dtintutils_match_pattern(
            bytes + detour_size, original_entry + detour_size, original_entry_size - detour_size)) {
        return 0;
    }

    snapshot->detour_kind = detour_kind;
    snapshot->detour_size = detour_size;
    snapshot->detour_target = detour_target;
    snapshot->skip_size = dtintutils_compute_entry_skip(original_entry, original_entry_size, detour_size);
    for (index = 0; index < copy_size; ++index) {
        snapshot->expected[index].value = bytes[index];
        snapshot->expected[index].wildcard = 0;
    }
    snapshot->expected_size = copy_size;
    return 1;
}

int dtintutils_function_body_after_snapshot(
    const DtIntUtilsFunction *function,
    const DtIntUtilsEntrySnapshot *snapshot,
    DtIntUtilsFunction *body
) {
    if (function == NULL || snapshot == NULL || body == NULL ||
        function->start == NULL || snapshot->skip_size >= function->size) {
        return 0;
    }
    *body = *function;
    body->start += snapshot->skip_size;
    body->size -= snapshot->skip_size;
    body->begin_rva += (uint32_t)snapshot->skip_size;
    return 1;
}

static uint8_t *dtintutils_trampoline_alloc_slot_locked(void) {
    const size_t slots_per_page = DTINTUTILS_ABS_PAGE_SIZE / DTINTUTILS_ABS_SLOT_SIZE;
    DtIntUtilsExecPage *page;

    for (page = g_trampoline_pages; page != NULL; page = page->next) {
        if (page->used_slots < slots_per_page) {
            uint8_t *slot = page->base + page->used_slots * DTINTUTILS_ABS_SLOT_SIZE;
            ++page->used_slots;
            return slot;
        }
    }

    page = (DtIntUtilsExecPage *)malloc(sizeof(*page));
    if (page == NULL) {
        return NULL;
    }
    page->base = (uint8_t *)VirtualAlloc(
        NULL, DTINTUTILS_ABS_PAGE_SIZE, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
    if (page->base == NULL) {
        free(page);
        return NULL;
    }
    page->page_size = DTINTUTILS_ABS_PAGE_SIZE;
    page->used_slots = 1;
    page->next = g_trampoline_pages;
    g_trampoline_pages = page;
    return page->base;
}

static uint8_t *dtintutils_near_relay_alloc_locked(const uint8_t *target, const void *detour) {
    DtIntUtilsExecPage *page;
    uint8_t *base;
    size_t page_size = 0;

    for (page = g_near_relay_pages; page != NULL; page = page->next) {
        size_t max_slots = page->page_size / DTINTUTILS_NEAR_RELAY_SLOT_SIZE;
        if (page->used_slots < max_slots) {
            uint8_t *slot = page->base + page->used_slots * DTINTUTILS_NEAR_RELAY_SLOT_SIZE;
            uint8_t probe[DTINTUTILS_REL_JMP_SIZE];
            if (dtintutils_encode_rel32_jump(target, slot, probe)) {
                ++page->used_slots;
                dtintutils_write_abs_jump(slot, detour);
                FlushInstructionCache(GetCurrentProcess(), slot, DTINTUTILS_ABS_JMP_SIZE);
                return slot;
            }
        }
    }

    base = (uint8_t *)dtintutils_allocate_near(target, &page_size);
    if (base == NULL || page_size < DTINTUTILS_NEAR_RELAY_SLOT_SIZE) {
        return NULL;
    }
    {
        uint8_t probe[DTINTUTILS_REL_JMP_SIZE];
        if (!dtintutils_encode_rel32_jump(target, base, probe)) {
            VirtualFree(base, 0, MEM_RELEASE);
            return NULL;
        }
    }

    page = (DtIntUtilsExecPage *)malloc(sizeof(*page));
    if (page == NULL) {
        VirtualFree(base, 0, MEM_RELEASE);
        return NULL;
    }
    page->base = base;
    page->page_size = page_size;
    page->used_slots = 1;
    page->next = g_near_relay_pages;
    g_near_relay_pages = page;

    dtintutils_write_abs_jump(base, detour);
    FlushInstructionCache(GetCurrentProcess(), base, DTINTUTILS_ABS_JMP_SIZE);
    return base;
}

static int dtintutils_custom_build_trampoline(
    const uint8_t *target,
    size_t patch_size,
    uint8_t *trampoline,
    DtIntUtilsCustomHookEntry *entry,
    char *error,
    size_t error_size
) {
    ZydisDecoder decoder;
    DtIntUtilsDetourKind existing_kind = DTINTUTILS_DETOUR_NONE;
    size_t existing_size = 0;
    const void *existing_target = NULL;
    size_t old_pos = 0;
    size_t new_pos = 0;

    if ((patch_size != DTINTUTILS_REL_JMP_SIZE && patch_size != DTINTUTILS_ABS_JMP_SIZE) ||
        !dtintutils_is_readable_range(target, patch_size)) {
        dtintutils_set_error(error, error_size, "custom hook target entry is not readable");
        return 0;
    }

    memset(entry->backup, 0, sizeof(entry->backup));
    memcpy(entry->backup, target, patch_size);
    entry->patch_size = (uint8_t)patch_size;
    entry->ip_count = 0;

    if (dtintutils_detect_entry_detour(
            target, DTINTUTILS_ABS_JMP_SIZE, &existing_kind, &existing_size, &existing_target)) {
        if (patch_size > existing_size) {
            dtintutils_set_error(
                error, error_size,
                "cannot overwrite an existing %zu-byte entry detour with a %zu-byte hook patch",
                existing_size, patch_size);
            return 0;
        }
        if (existing_kind == DTINTUTILS_DETOUR_ABS_IND_JMP) {
            memcpy(trampoline, target, DTINTUTILS_ABS_JMP_SIZE);
            FlushInstructionCache(GetCurrentProcess(), trampoline, DTINTUTILS_ABS_JMP_SIZE);
        } else if (existing_kind == DTINTUTILS_DETOUR_MOV_REG_JMP) {
            memcpy(trampoline, target, existing_size);
            FlushInstructionCache(GetCurrentProcess(), trampoline, existing_size);
        } else {
            dtintutils_write_abs_jump(trampoline, existing_target);
            FlushInstructionCache(GetCurrentProcess(), trampoline, DTINTUTILS_ABS_JMP_SIZE);
        }
        entry->old_ips[0] = 0;
        entry->new_ips[0] = 0;
        entry->ip_count = 1;
        return 1;
    }

    if (ZYAN_FAILED(ZydisDecoderInit(&decoder, ZYDIS_MACHINE_MODE_LONG_64, ZYDIS_STACK_WIDTH_64))) {
        dtintutils_set_error(error, error_size, "Zydis decoder initialization failed for custom hook");
        return 0;
    }

    while (old_pos < patch_size) {
        ZydisDecodedInstruction decoded;
        ZydisDecodedOperand operands[ZYDIS_MAX_OPERAND_COUNT];

        if (!dtintutils_is_readable_range(target + old_pos, 1) ||
            ZYAN_FAILED(ZydisDecoderDecodeFull(&decoder, target + old_pos, 15, &decoded, operands)) ||
            decoded.length == 0) {
            dtintutils_set_error(error, error_size,
                                 "failed to decode prologue instruction at offset %zu for custom hook", old_pos);
            return 0;
        }
        if ((decoded.attributes & ZYDIS_ATTRIB_IS_RELATIVE) != 0 ||
            decoded.meta.branch_type != ZYDIS_BRANCH_TYPE_NONE ||
            decoded.mnemonic == ZYDIS_MNEMONIC_RET ||
            decoded.mnemonic == ZYDIS_MNEMONIC_IRET ||
            decoded.mnemonic == ZYDIS_MNEMONIC_IRETD ||
            decoded.mnemonic == ZYDIS_MNEMONIC_IRETQ ||
            decoded.mnemonic == ZYDIS_MNEMONIC_INT3 ||
            decoded.mnemonic == ZYDIS_MNEMONIC_UD2) {
            dtintutils_set_error(error, error_size,
                                 "prologue instruction at offset %zu is relative or control-flow and unsupported for custom hook",
                                 old_pos);
            return 0;
        }
        if (entry->ip_count >= DTINTUTILS_ABS_MAX_IPS ||
            new_pos + decoded.length + DTINTUTILS_ABS_JMP_SIZE > DTINTUTILS_ABS_SLOT_SIZE) {
            dtintutils_set_error(error, error_size, "custom hook trampoline slot overflow");
            return 0;
        }

        entry->old_ips[entry->ip_count] = (uint8_t)old_pos;
        entry->new_ips[entry->ip_count] = (uint8_t)new_pos;
        ++entry->ip_count;
        memcpy(trampoline + new_pos, target + old_pos, decoded.length);
        old_pos += decoded.length;
        new_pos += decoded.length;
    }

    dtintutils_write_abs_jump(trampoline + new_pos, target + old_pos);
    FlushInstructionCache(GetCurrentProcess(), trampoline, new_pos + DTINTUTILS_ABS_JMP_SIZE);
    return 1;
}

static void dtintutils_unfreeze_threads(DtIntUtilsFrozenThreads *frozen) {
    size_t index;

    if (frozen == NULL) {
        return;
    }
    for (index = 0; index < frozen->count; ++index) {
        if (frozen->items[index].handle != NULL) {
            ResumeThread(frozen->items[index].handle);
            CloseHandle(frozen->items[index].handle);
        }
    }
    free(frozen->items);
    frozen->items = NULL;
    frozen->count = 0;
    frozen->capacity = 0;
}

static int dtintutils_freeze_threads(
    DtIntUtilsFrozenThreads *frozen,
    char *error,
    size_t error_size
) {
    HANDLE snapshot;
    THREADENTRY32 te;
    DWORD current_pid = GetCurrentProcessId();
    DWORD current_tid = GetCurrentThreadId();

    memset(frozen, 0, sizeof(*frozen));
    snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
    if (snapshot == INVALID_HANDLE_VALUE) {
        dtintutils_set_error(error, error_size,
                             "CreateToolhelp32Snapshot failed with Win32 error %lu", GetLastError());
        return 0;
    }

    te.dwSize = sizeof(te);
    if (Thread32First(snapshot, &te)) {
        do {
            if (te.dwSize >= (FIELD_OFFSET(THREADENTRY32, th32OwnerProcessID) + sizeof(DWORD)) &&
                te.th32OwnerProcessID == current_pid &&
                te.th32ThreadID != current_tid) {
                HANDLE thread = OpenThread(
                    THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_QUERY_INFORMATION | THREAD_SET_CONTEXT,
                    FALSE, te.th32ThreadID);
                if (thread != NULL) {
                    if (SuspendThread(thread) != (DWORD)-1) {
                        if (frozen->count == frozen->capacity) {
                            size_t next_cap = frozen->capacity == 0 ? 32 : frozen->capacity * 2;
                            DtIntUtilsFrozenThread *grown = (DtIntUtilsFrozenThread *)realloc(
                                frozen->items, next_cap * sizeof(*grown));
                            if (grown == NULL) {
                                ResumeThread(thread);
                                CloseHandle(thread);
                                CloseHandle(snapshot);
                                dtintutils_unfreeze_threads(frozen);
                                dtintutils_set_error(error, error_size, "out of memory while freezing threads");
                                return 0;
                            }
                            frozen->items = grown;
                            frozen->capacity = next_cap;
                        }
                        frozen->items[frozen->count].handle = thread;
                        frozen->items[frozen->count].id = te.th32ThreadID;
                        ++frozen->count;
                    } else {
                        CloseHandle(thread);
                    }
                }
            }
            te.dwSize = sizeof(te);
        } while (Thread32Next(snapshot, &te));
    }

    CloseHandle(snapshot);
    return 1;
}

static void dtintutils_relocate_threads(
    const DtIntUtilsFrozenThreads *frozen,
    const DtIntUtilsCustomHookEntry *entries,
    size_t entry_count,
    int enable
) {
    size_t thread_index;

    for (thread_index = 0; thread_index < frozen->count; ++thread_index) {
        CONTEXT context;
        size_t entry_index;

        memset(&context, 0, sizeof(context));
        context.ContextFlags = CONTEXT_CONTROL;
        if (!GetThreadContext(frozen->items[thread_index].handle, &context)) {
            continue;
        }
        for (entry_index = 0; entry_index < entry_count; ++entry_index) {
            const DtIntUtilsCustomHookEntry *entry = &entries[entry_index];
            size_t ip_index;
            int updated = 0;

            for (ip_index = 0; ip_index < entry->ip_count; ++ip_index) {
                uintptr_t old_ip = (uintptr_t)entry->target + entry->old_ips[ip_index];
                uintptr_t new_ip = (uintptr_t)entry->trampoline + entry->new_ips[ip_index];

                if (enable && context.Rip == old_ip) {
                    context.Rip = new_ip;
                    updated = 1;
                    break;
                }
                if (!enable && context.Rip == new_ip) {
                    context.Rip = old_ip;
                    updated = 1;
                    break;
                }
            }
            if (updated) {
                SetThreadContext(frozen->items[thread_index].handle, &context);
                break;
            }
        }
    }
}

static int dtintutils_patch_bytes(
    void *target,
    const uint8_t *bytes,
    size_t size,
    char *error,
    size_t error_size
) {
    DWORD old_protect;
    DWORD ignored;

    if (!VirtualProtect(target, size, PAGE_EXECUTE_READWRITE, &old_protect)) {
        dtintutils_set_error(error, error_size,
                             "VirtualProtect(inline hook) failed with Win32 error %lu", GetLastError());
        return 0;
    }
    memcpy(target, bytes, size);
    VirtualProtect(target, size, old_protect, &ignored);
    FlushInstructionCache(GetCurrentProcess(), target, size);
    return 1;
}

static int dtintutils_custom_find_entry_locked(const void *target) {
    size_t index;

    for (index = 0; index < g_custom_hook_count; ++index) {
        if (g_custom_hooks[index].target == target) {
            return (int)index;
        }
    }
    return -1;
}

static int dtintutils_custom_install_batch(
    const DtIntUtilsHookRequest *requests,
    size_t request_count,
    size_t patch_size,
    char *error,
    size_t error_size
) {
    DtIntUtilsCustomHookEntry *staged = NULL;
    DtIntUtilsFrozenThreads frozen;
    size_t index;
    size_t compare_index;
    size_t patched_count = 0;
    int result = 0;

    if (requests == NULL || request_count == 0) {
        dtintutils_set_error(error, error_size, "inline hook batch is empty");
        return 0;
    }
    for (index = 0; index < request_count; ++index) {
        const DtIntUtilsHookRequest *request = &requests[index];

        if (request->hook == NULL || request->target == NULL || request->detour == NULL ||
            request->hook->target != NULL || request->hook->trampoline != NULL || request->hook->active) {
            dtintutils_set_error(error, error_size,
                                 "inline hook request %zu is invalid or already initialized", index);
            return 0;
        }
        if (!dtintutils_is_executable_memory(request->target) ||
            !dtintutils_is_executable_memory(request->detour)) {
            dtintutils_set_error(error, error_size,
                                 "inline hook request %zu target or detour is not executable", index);
            return 0;
        }
        if (request->expected_size != 0 &&
            (request->expected == NULL ||
             !dtintutils_is_readable_range(request->target, request->expected_size) ||
             !dtintutils_match_pattern((const uint8_t *)request->target,
                                       request->expected, request->expected_size))) {
            dtintutils_set_error(error, error_size,
                                 "inline hook request %zu does not match its required entry pattern", index);
            return 0;
        }
        for (compare_index = 0; compare_index < index; ++compare_index) {
            if (requests[compare_index].hook == request->hook ||
                requests[compare_index].target == request->target) {
                dtintutils_set_error(error, error_size,
                                     "inline hook request %zu duplicates an earlier hook or target", index);
                return 0;
            }
        }
    }

    staged = (DtIntUtilsCustomHookEntry *)calloc(request_count, sizeof(*staged));
    if (staged == NULL) {
        dtintutils_set_error(error, error_size, "out of memory while staging custom hooks");
        return 0;
    }

    AcquireSRWLockExclusive(&g_custom_hooks_lock);
    for (index = 0; index < request_count; ++index) {
        if (dtintutils_custom_find_entry_locked(requests[index].target) >= 0) {
            dtintutils_set_error(error, error_size,
                                 "custom hook request %zu target is already hooked in this module", index);
            goto cleanup_lock;
        }
    }
    if (g_custom_hook_count + request_count > g_custom_hook_capacity) {
        size_t next_cap = g_custom_hook_capacity == 0 ? 16 : g_custom_hook_capacity * 2;
        DtIntUtilsCustomHookEntry *grown;

        while (next_cap < g_custom_hook_count + request_count) {
            next_cap *= 2;
        }
        grown = (DtIntUtilsCustomHookEntry *)realloc(g_custom_hooks, next_cap * sizeof(*grown));
        if (grown == NULL) {
            dtintutils_set_error(error, error_size, "out of memory while expanding custom hook table");
            goto cleanup_lock;
        }
        g_custom_hooks = grown;
        g_custom_hook_capacity = next_cap;
    }

    for (index = 0; index < request_count; ++index) {
        uint8_t *slot = dtintutils_trampoline_alloc_slot_locked();

        if (slot == NULL) {
            dtintutils_set_error(error, error_size, "failed to allocate custom hook trampoline memory");
            goto cleanup_lock;
        }
        staged[index].target = requests[index].target;
        staged[index].detour = requests[index].detour;
        staged[index].trampoline = slot;
        staged[index].relay = NULL;
        if (patch_size == DTINTUTILS_REL_JMP_SIZE) {
            staged[index].relay = dtintutils_near_relay_alloc_locked(
                (const uint8_t *)requests[index].target, requests[index].detour);
            if (staged[index].relay == NULL) {
                dtintutils_set_error(error, error_size,
                                     "could not allocate a near relay within rel32 range for hook request %zu",
                                     index);
                goto cleanup_lock;
            }
        }
        if (!dtintutils_custom_build_trampoline(
                (const uint8_t *)requests[index].target, patch_size, slot, &staged[index],
                error, error_size)) {
            goto cleanup_lock;
        }
    }

    if (!dtintutils_freeze_threads(&frozen, error, error_size)) {
        goto cleanup_lock;
    }

    for (index = 0; index < request_count; ++index) {
        const DtIntUtilsHookRequest *request = &requests[index];
        if ((request->expected_size != 0 &&
             !dtintutils_match_pattern((const uint8_t *)request->target,
                                       request->expected, request->expected_size)) ||
            memcmp(request->target, staged[index].backup, patch_size) != 0) {
            dtintutils_set_error(error, error_size,
                                 "inline hook request %zu entry changed before installation", index);
            dtintutils_unfreeze_threads(&frozen);
            goto cleanup_lock;
        }
    }

    for (index = 0; index < request_count; ++index) {
        requests[index].hook->target = staged[index].target;
        requests[index].hook->trampoline = staged[index].trampoline;
    }
    MemoryBarrier();

    for (index = 0; index < request_count; ++index) {
        uint8_t jump[DTINTUTILS_ABS_JMP_SIZE];

        if (patch_size == DTINTUTILS_REL_JMP_SIZE) {
            if (!dtintutils_encode_rel32_jump(
                    (const uint8_t *)staged[index].target, staged[index].relay, jump)) {
                size_t rollback_index;
                dtintutils_set_error(error, error_size, "allocated near relay is outside rel32 range");
                while (patched_count > 0) {
                    char ignored_error[128];
                    --patched_count;
                    (void)dtintutils_patch_bytes(
                        staged[patched_count].target, staged[patched_count].backup,
                        staged[patched_count].patch_size, ignored_error, sizeof(ignored_error));
                }
                MemoryBarrier();
                for (rollback_index = 0; rollback_index < request_count; ++rollback_index) {
                    memset(requests[rollback_index].hook, 0, sizeof(*requests[rollback_index].hook));
                }
                dtintutils_unfreeze_threads(&frozen);
                goto cleanup_lock;
            }
        } else {
            dtintutils_write_abs_jump(jump, staged[index].detour);
        }

        if (!dtintutils_patch_bytes(staged[index].target, jump, patch_size, error, error_size)) {
            size_t rollback_index;
            while (patched_count > 0) {
                char ignored_error[128];
                --patched_count;
                (void)dtintutils_patch_bytes(
                    staged[patched_count].target, staged[patched_count].backup,
                    staged[patched_count].patch_size, ignored_error, sizeof(ignored_error));
            }
            MemoryBarrier();
            for (rollback_index = 0; rollback_index < request_count; ++rollback_index) {
                memset(requests[rollback_index].hook, 0, sizeof(*requests[rollback_index].hook));
            }
            dtintutils_unfreeze_threads(&frozen);
            goto cleanup_lock;
        }
        ++patched_count;
    }

    for (index = 0; index < request_count; ++index) {
        g_custom_hooks[g_custom_hook_count++] = staged[index];
        requests[index].hook->active = 1;
    }
    MemoryBarrier();

    dtintutils_relocate_threads(&frozen, staged, request_count, 1);
    dtintutils_unfreeze_threads(&frozen);
    if (error != NULL && error_size != 0) {
        error[0] = '\0';
    }
    result = 1;

cleanup_lock:
    ReleaseSRWLockExclusive(&g_custom_hooks_lock);
    free(staged);
    return result;
}

int dtintutils_hook_install(
    DtIntUtilsHook *hook,
    void *target,
    void *detour,
    const DtIntUtilsPatternByte *expected,
    size_t expected_size,
    char *error,
    size_t error_size
) {
    DtIntUtilsHookRequest request;

    request.hook = hook;
    request.target = target;
    request.detour = detour;
    request.expected = expected;
    request.expected_size = expected_size;
    return dtintutils_hooks_install(&request, 1, error, error_size);
}

int dtintutils_hook_install_absolute(
    DtIntUtilsHook *hook,
    void *target,
    void *detour,
    const DtIntUtilsPatternByte *expected,
    size_t expected_size,
    char *error,
    size_t error_size
) {
    DtIntUtilsHookRequest request;

    request.hook = hook;
    request.target = target;
    request.detour = detour;
    request.expected = expected;
    request.expected_size = expected_size;
    return dtintutils_hooks_install_absolute(&request, 1, error, error_size);
}

int dtintutils_hook_install_chainable(
    DtIntUtilsHook *hook,
    void *target,
    void *detour,
    const DtIntUtilsPatternByte *expected,
    size_t expected_size,
    char *error,
    size_t error_size
) {
    DtIntUtilsHookRequest request;

    request.hook = hook;
    request.target = target;
    request.detour = detour;
    request.expected = expected;
    request.expected_size = expected_size;
    return dtintutils_hooks_install_chainable(&request, 1, error, error_size);
}

static MH_STATUS dtintutils_hooks_cleanup(
    const DtIntUtilsHookRequest *requests,
    size_t created_count,
    int may_be_enabled
) {
    size_t index;
    MH_STATUS first_error = MH_OK;

    if (created_count == 0) {
        return MH_OK;
    }
    if (may_be_enabled) {
        for (index = 0; index < created_count; ++index) {
            MH_STATUS status = MH_QueueDisableHook(requests[index].target);

            if (status != MH_OK && first_error == MH_OK) {
                first_error = status;
            }
        }
        {
            MH_STATUS status = MH_ApplyQueued();

            if (status != MH_OK && first_error == MH_OK) {
                first_error = status;
            }
        }
    }
    for (index = 0; index < created_count; ++index) {
        MH_STATUS status = MH_RemoveHook(requests[index].target);

        if (status == MH_OK) {
            memset(requests[index].hook, 0, sizeof(*requests[index].hook));
        } else {
            requests[index].hook->active = 1;
            if (first_error == MH_OK) {
                first_error = status;
            }
        }
    }
    return first_error;
}

static int dtintutils_hooks_install_minhook_status(
    const DtIntUtilsHookRequest *requests,
    size_t request_count,
    MH_STATUS *last_status,
    char *error,
    size_t error_size
) {
    MH_STATUS status;
    size_t index;
    size_t compare_index;
    size_t created_count = 0;

    if (last_status != NULL) {
        *last_status = MH_OK;
    }
    if (requests == NULL || request_count == 0) {
        dtintutils_set_error(error, error_size, "inline hook batch is empty");
        return 0;
    }
    for (index = 0; index < request_count; ++index) {
        const DtIntUtilsHookRequest *request = &requests[index];

        if (request->hook == NULL || request->target == NULL || request->detour == NULL ||
            request->hook->target != NULL || request->hook->trampoline != NULL || request->hook->active) {
            dtintutils_set_error(error, error_size,
                                 "inline hook request %zu is invalid or already initialized", index);
            return 0;
        }
        if (request->expected_size != 0 &&
            (request->expected == NULL ||
             !dtintutils_is_readable_range(request->target, request->expected_size) ||
             !dtintutils_match_pattern((const uint8_t *)request->target,
                                       request->expected, request->expected_size))) {
            dtintutils_set_error(error, error_size,
                                 "inline hook request %zu does not match its required entry pattern", index);
            return 0;
        }
        for (compare_index = 0; compare_index < index; ++compare_index) {
            if (requests[compare_index].hook == request->hook ||
                requests[compare_index].target == request->target) {
                dtintutils_set_error(error, error_size,
                                     "inline hook request %zu duplicates an earlier hook or target", index);
                return 0;
            }
        }
    }

    status = MH_Initialize();
    if (!dtintutils_minhook_ok(status, MH_ERROR_ALREADY_INITIALIZED)) {
        if (last_status != NULL) *last_status = status;
        dtintutils_set_error(error, error_size, "MinHook initialization failed: %s", MH_StatusToString(status));
        return 0;
    }
    for (index = 0; index < request_count; ++index) {
        void *trampoline = NULL;

        status = MH_CreateHook(requests[index].target, requests[index].detour, &trampoline);
        if (status != MH_OK) {
            MH_STATUS cleanup_status = dtintutils_hooks_cleanup(requests, created_count, 0);

            if (last_status != NULL) *last_status = status;
            if (cleanup_status == MH_OK) {
                dtintutils_set_error(error, error_size,
                                     "MinHook could not create hook request %zu: %s",
                                     index, MH_StatusToString(status));
            } else {
                dtintutils_set_error(error, error_size,
                                     "MinHook could not create hook request %zu: %s; cleanup failed: %s",
                                     index, MH_StatusToString(status), MH_StatusToString(cleanup_status));
            }
            return 0;
        }
        requests[index].hook->target = requests[index].target;
        requests[index].hook->trampoline = trampoline;
        ++created_count;
    }

    for (index = 0; index < request_count; ++index) {
        status = MH_QueueEnableHook(requests[index].target);
        if (status != MH_OK) {
            MH_STATUS cleanup_status = dtintutils_hooks_cleanup(requests, created_count, 0);

            if (last_status != NULL) *last_status = status;
            if (cleanup_status == MH_OK) {
                dtintutils_set_error(error, error_size,
                                     "MinHook could not queue hook request %zu: %s",
                                     index, MH_StatusToString(status));
            } else {
                dtintutils_set_error(error, error_size,
                                     "MinHook could not queue hook request %zu: %s; cleanup failed: %s",
                                     index, MH_StatusToString(status), MH_StatusToString(cleanup_status));
            }
            return 0;
        }
    }
    MemoryBarrier();
    status = MH_ApplyQueued();
    if (status != MH_OK) {
        MH_STATUS cleanup_status = dtintutils_hooks_cleanup(requests, created_count, 1);

        if (last_status != NULL) *last_status = status;
        if (cleanup_status == MH_OK) {
            dtintutils_set_error(error, error_size,
                                 "MinHook could not apply the hook batch: %s", MH_StatusToString(status));
        } else {
            dtintutils_set_error(error, error_size,
                                 "MinHook could not apply the hook batch: %s; cleanup failed: %s",
                                 MH_StatusToString(status), MH_StatusToString(cleanup_status));
        }
        return 0;
    }

    for (index = 0; index < request_count; ++index) {
        requests[index].hook->active = 1;
    }
    if (error != NULL && error_size != 0) {
        error[0] = '\0';
    }
    return 1;
}

int dtintutils_hooks_install(
    const DtIntUtilsHookRequest *requests,
    size_t request_count,
    char *error,
    size_t error_size
) {
    return dtintutils_hooks_install_minhook_status(requests, request_count, NULL, error, error_size);
}

int dtintutils_hooks_install_absolute(
    const DtIntUtilsHookRequest *requests,
    size_t request_count,
    char *error,
    size_t error_size
) {
    return dtintutils_custom_install_batch(
        requests, request_count, DTINTUTILS_ABS_JMP_SIZE, error, error_size);
}

int dtintutils_hooks_install_chainable(
    const DtIntUtilsHookRequest *requests,
    size_t request_count,
    char *error,
    size_t error_size
) {
    size_t index;
    size_t compare_index;
    size_t installed_count = 0;

    if (requests == NULL || request_count == 0) {
        dtintutils_set_error(error, error_size, "inline hook batch is empty");
        return 0;
    }
    for (index = 0; index < request_count; ++index) {
        const DtIntUtilsHookRequest *request = &requests[index];

        if (request->hook == NULL || request->target == NULL || request->detour == NULL ||
            request->hook->target != NULL || request->hook->trampoline != NULL || request->hook->active) {
            dtintutils_set_error(error, error_size,
                                 "inline hook request %zu is invalid or already initialized", index);
            return 0;
        }
        if (!dtintutils_is_executable_memory(request->target) ||
            !dtintutils_is_executable_memory(request->detour)) {
            dtintutils_set_error(error, error_size,
                                 "inline hook request %zu target or detour is not executable", index);
            return 0;
        }
        if (request->expected_size != 0 &&
            (request->expected == NULL ||
             !dtintutils_is_readable_range(request->target, request->expected_size) ||
             !dtintutils_match_pattern((const uint8_t *)request->target,
                                       request->expected, request->expected_size))) {
            dtintutils_set_error(error, error_size,
                                 "inline hook request %zu does not match its required entry pattern", index);
            return 0;
        }
        for (compare_index = 0; compare_index < index; ++compare_index) {
            if (requests[compare_index].hook == request->hook ||
                requests[compare_index].target == request->target) {
                dtintutils_set_error(error, error_size,
                                     "inline hook request %zu duplicates an earlier hook or target", index);
                return 0;
            }
        }
    }

    for (index = 0; index < request_count; ++index) {
        const DtIntUtilsHookRequest *request = &requests[index];
        DtIntUtilsDetourKind existing_kind = DTINTUTILS_DETOUR_NONE;
        size_t existing_size = 0;
        const void *existing_target = NULL;
        int ok = 0;

        if (dtintutils_detect_entry_detour(
                request->target, DTINTUTILS_ABS_JMP_SIZE,
                &existing_kind, &existing_size, &existing_target)) {
            HMODULE owner = NULL;

            (void)GetModuleHandleExW(
                GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                (LPCWSTR)existing_target, &owner);
            if (existing_kind == DTINTUTILS_DETOUR_ABS_IND_JMP) {
                ok = dtintutils_custom_install_batch(
                    request, 1, DTINTUTILS_ABS_JMP_SIZE, error, error_size);
            } else {
                ok = dtintutils_custom_install_batch(
                    request, 1, DTINTUTILS_REL_JMP_SIZE, error, error_size);
            }
        } else {
            MH_STATUS mh_status = MH_OK;

            ok = dtintutils_hooks_install_minhook_status(
                request, 1, &mh_status, error, error_size);
            if (!ok && mh_status == MH_ERROR_MEMORY_ALLOC) {
                ok = dtintutils_custom_install_batch(
                    request, 1, DTINTUTILS_REL_JMP_SIZE, error, error_size);
                if (!ok) {
                    ok = dtintutils_custom_install_batch(
                        request, 1, DTINTUTILS_ABS_JMP_SIZE, error, error_size);
                }
            }
        }

        if (!ok) {
            while (installed_count > 0) {
                char rollback_error[128];
                --installed_count;
                (void)dtintutils_hook_remove(
                    requests[installed_count].hook, rollback_error, sizeof(rollback_error));
            }
            return 0;
        }
        ++installed_count;
    }

    if (error != NULL && error_size != 0) {
        error[0] = '\0';
    }
    return 1;
}

int dtintutils_hook_install_exact(
    DtIntUtilsHook *hook,
    void *target,
    void *detour,
    const uint8_t *expected,
    size_t expected_size,
    char *error,
    size_t error_size
) {
    if (expected == NULL || expected_size == 0 ||
        !dtintutils_is_readable_range(target, expected_size) ||
        memcmp(target, expected, expected_size) != 0) {
        dtintutils_set_error(error, error_size, "inline hook target does not match its required entry bytes");
        return 0;
    }
    return dtintutils_hook_install(hook, target, detour, NULL, 0, error, error_size);
}

int dtintutils_hook_remove(
    DtIntUtilsHook *hook,
    char *error,
    size_t error_size
) {
    MH_STATUS status;
    int custom_index;

    if (hook == NULL) {
        dtintutils_set_error(error, error_size, "inline hook state is null");
        return 0;
    }
    if (!hook->active) {
        return 1;
    }

    AcquireSRWLockExclusive(&g_custom_hooks_lock);
    custom_index = dtintutils_custom_find_entry_locked(hook->target);
    if (custom_index >= 0) {
        DtIntUtilsCustomHookEntry entry = g_custom_hooks[custom_index];
        DtIntUtilsFrozenThreads frozen;

        if (!dtintutils_freeze_threads(&frozen, error, error_size)) {
            ReleaseSRWLockExclusive(&g_custom_hooks_lock);
            return 0;
        }
        if (!dtintutils_patch_bytes(entry.target, entry.backup, entry.patch_size, error, error_size)) {
            dtintutils_unfreeze_threads(&frozen);
            ReleaseSRWLockExclusive(&g_custom_hooks_lock);
            return 0;
        }
        dtintutils_relocate_threads(&frozen, &entry, 1, 0);
        dtintutils_unfreeze_threads(&frozen);

        if ((size_t)custom_index + 1 < g_custom_hook_count) {
            g_custom_hooks[custom_index] = g_custom_hooks[g_custom_hook_count - 1];
        }
        --g_custom_hook_count;
        ReleaseSRWLockExclusive(&g_custom_hooks_lock);

        memset(hook, 0, sizeof(*hook));
        if (error != NULL && error_size != 0) {
            error[0] = '\0';
        }
        return 1;
    }
    ReleaseSRWLockExclusive(&g_custom_hooks_lock);

    status = MH_DisableHook(hook->target);
    if (!dtintutils_minhook_ok(status, MH_ERROR_DISABLED)) {
        dtintutils_set_error(error, error_size, "MinHook could not disable the hook: %s", MH_StatusToString(status));
        return 0;
    }
    status = MH_RemoveHook(hook->target);
    if (status != MH_OK) {
        dtintutils_set_error(error, error_size, "MinHook could not remove the hook: %s", MH_StatusToString(status));
        return 0;
    }

    memset(hook, 0, sizeof(*hook));
    if (error != NULL && error_size != 0) {
        error[0] = '\0';
    }
    return 1;
}

static int dtintutils_atomic_replace_word(
    uintptr_t word_address,
    int64_t expected,
    int64_t replacement,
    char *error,
    size_t error_size
) {
    DWORD old_protection;
    LONG64 observed;
    LONG64 rollback_observed;
    DWORD ignored;
    DWORD failure;

    if (!VirtualProtect((void *)word_address, sizeof(LONG64), PAGE_EXECUTE_READWRITE, &old_protection)) {
        dtintutils_set_error(error, error_size, "VirtualProtect(call patch) failed with Win32 error %lu",
                            GetLastError());
        return 0;
    }
    observed = InterlockedCompareExchange64((volatile LONG64 *)word_address, replacement, expected);
    if (observed != expected) {
        failure = GetLastError();
        if (!VirtualProtect((void *)word_address, sizeof(LONG64), old_protection, &ignored)) {
            dtintutils_set_error(error, error_size,
                                "the aligned call-site word changed and restoring its protection failed with Win32 error %lu",
                                GetLastError());
            return 0;
        }
        SetLastError(failure);
        dtintutils_set_error(error, error_size, "the aligned call-site word changed before the atomic patch");
        return 0;
    }

    if (FlushInstructionCache(GetCurrentProcess(), (const void *)word_address, sizeof(LONG64)) &&
        VirtualProtect((void *)word_address, sizeof(LONG64), old_protection, &ignored)) {
        return 1;
    }

    failure = GetLastError();
    rollback_observed = InterlockedCompareExchange64((volatile LONG64 *)word_address, expected, replacement);
    if (rollback_observed != replacement ||
        !FlushInstructionCache(GetCurrentProcess(), (const void *)word_address, sizeof(LONG64))) {
        RaiseFailFastException(NULL, NULL, 0);
    }
    if (!VirtualProtect((void *)word_address, sizeof(LONG64), old_protection, &ignored)) {
        dtintutils_set_error(error, error_size,
                            "the call patch was rolled back, but restoring its protection failed with Win32 error %lu",
                            GetLastError());
        return 0;
    }

    dtintutils_set_error(error, error_size,
                        "the call patch was rolled back after a cache flush or protection restore failure with Win32 error %lu",
                        failure);
    return 0;
}

int dtintutils_call_patch_install(
    DtIntUtilsCallPatch *patch,
    uint8_t *call_site,
    void *detour,
    void *expected_original_target,
    char *error,
    size_t error_size
) {
    DtIntUtilsInstruction instruction;
    void *original_target;
    HMODULE pinned_module;
    uint8_t *relay;
    DWORD relay_old_protection;
    uintptr_t word_address;
    size_t call_offset;
    uint8_t original_bytes[sizeof(LONG64)];
    uint8_t patched_bytes[sizeof(LONG64)];
    int64_t original_word;
    int64_t patched_word;
    intptr_t relay_displacement;
    int32_t displacement;

    if (patch == NULL || call_site == NULL || detour == NULL || patch->active) {
        dtintutils_set_error(error, error_size, "relative call patch arguments or state are invalid");
        return 0;
    }
    if (!dtintutils_decode(call_site, 5, &instruction) || instruction.length != 5 ||
        instruction.mnemonic != DTINTUTILS_MNEMONIC_CALL || instruction.operand_count < 1 ||
        instruction.operands[0].type != DTINTUTILS_OPERAND_IMMEDIATE ||
        !instruction.operands[0].has_absolute) {
        dtintutils_set_error(error, error_size, "call patch target is not a direct five-byte CALL instruction");
        return 0;
    }
    original_target = (void *)(uintptr_t)instruction.operands[0].absolute;
    if (expected_original_target != NULL && original_target != expected_original_target) {
        dtintutils_set_error(error, error_size, "call patch original target does not match the validated target");
        return 0;
    }
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                            (LPCWSTR)(uintptr_t)detour, &pinned_module)) {
        dtintutils_set_error(error, error_size, "failed to pin the detour module with Win32 error %lu", GetLastError());
        return 0;
    }

    relay = (uint8_t *)dtintutils_allocate_near(call_site, NULL);
    if (relay == NULL) {
        dtintutils_set_error(error, error_size, "could not allocate a relay within rel32 range");
        return 0;
    }
    relay[0] = 0x48;
    relay[1] = 0xb8;
    memcpy(relay + 2, &detour, sizeof(detour));
    relay[10] = 0xff;
    relay[11] = 0xe0;
    if (!FlushInstructionCache(GetCurrentProcess(), relay, 12) ||
        !VirtualProtect(relay, 12, PAGE_EXECUTE_READ, &relay_old_protection)) {
        DWORD native_error = GetLastError();
        VirtualFree(relay, 0, MEM_RELEASE);
        dtintutils_set_error(error, error_size, "could not finalize the call relay: Win32 error %lu", native_error);
        return 0;
    }

    relay_displacement = (intptr_t)((uintptr_t)relay - (uintptr_t)(call_site + 5));
    if (relay_displacement < INT32_MIN || relay_displacement > INT32_MAX) {
        VirtualFree(relay, 0, MEM_RELEASE);
        dtintutils_set_error(error, error_size, "allocated call relay is outside rel32 range");
        return 0;
    }
    displacement = (int32_t)relay_displacement;

    word_address = (uintptr_t)call_site & ~(uintptr_t)7;
    call_offset = (size_t)((uintptr_t)call_site - word_address);
    if (call_offset + 5 > sizeof(LONG64)) {
        VirtualFree(relay, 0, MEM_RELEASE);
        dtintutils_set_error(error, error_size, "direct CALL is not contained in one aligned eight-byte word");
        return 0;
    }
    memcpy(original_bytes, (const void *)word_address, sizeof(original_bytes));
    memcpy(patched_bytes, original_bytes, sizeof(patched_bytes));
    if (original_bytes[call_offset] != 0xe8) {
        VirtualFree(relay, 0, MEM_RELEASE);
        dtintutils_set_error(error, error_size, "direct CALL opcode changed before installation");
        return 0;
    }
    memcpy(patched_bytes + call_offset + 1, &displacement, sizeof(displacement));
    memcpy(&original_word, original_bytes, sizeof(original_word));
    memcpy(&patched_word, patched_bytes, sizeof(patched_word));

    if (!dtintutils_atomic_replace_word(word_address, original_word, patched_word, error, error_size)) {
        VirtualFree(relay, 0, MEM_RELEASE);
        return 0;
    }

    patch->call_site = call_site;
    patch->original_target = original_target;
    patch->relay = relay;
    patch->word_address = word_address;
    patch->original_word = original_word;
    patch->patched_word = patched_word;
    patch->active = 1;
    if (error != NULL && error_size != 0) {
        error[0] = '\0';
    }
    return 1;
}

int dtintutils_call_patch_remove(
    DtIntUtilsCallPatch *patch,
    char *error,
    size_t error_size
) {
    if (patch == NULL) {
        dtintutils_set_error(error, error_size, "relative call patch state is null");
        return 0;
    }
    if (!patch->active) {
        return 1;
    }
    if (!dtintutils_atomic_replace_word(
            patch->word_address,
            patch->patched_word,
            patch->original_word,
            error,
            error_size)) {
        return 0;
    }

    /* A thread can still be executing the relay after the call site is restored. */
    memset(patch, 0, sizeof(*patch));
    if (error != NULL && error_size != 0) {
        error[0] = '\0';
    }
    return 1;
}
