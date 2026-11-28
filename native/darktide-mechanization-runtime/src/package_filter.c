#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "dtintutils.h"
#include "mechanization_runtime.h"

#define MECH_MAX_ACTIVE_FILTERS 32u
#define MECH_MAX_ALLOWLIST_ENTRIES 4096u
#define MECH_MAX_PACKAGE_BATCHES 128u
#define MECH_MAX_BATCH_CAPACITY 100000u
#define MECH_ERROR_CAPACITY 512u

typedef void (*MechStartResourcesFn)(void *package, uint8_t resident);

typedef struct MechFilterEntry {
    int in_use;
    uint64_t ticket;
    void *package_ptr;
    DWORD owner_thread;
    uint32_t state;
    uint32_t batches;
    uint32_t original_count;
    uint32_t kept_count;
    MechRuntime_ResourceKey *allowlist;
    uint32_t allowlist_count;
    char error[MECH_ERROR_CAPACITY];
} MechFilterEntry;

static SRWLOCK g_lock = SRWLOCK_INIT;
static int g_initialized = 0;
static int g_init_failed = 0;
static char g_init_error[MECH_ERROR_CAPACITY];
static DtIntUtilsModule g_module;
static DtIntUtilsHook g_start_resources_hook;
static uint64_t g_next_ticket = 1u;
static uint32_t g_armed_count = 0u;
static MechFilterEntry g_entries[MECH_MAX_ACTIVE_FILTERS];

static void set_error(char *buffer, size_t capacity, const char *format, ...) {
    va_list args;
    if (buffer == NULL || capacity == 0) {
        return;
    }
    va_start(args, format);
    vsnprintf(buffer, capacity, format, args);
    va_end(args);
    buffer[capacity - 1] = '\0';
}

/* Stingray 64-bit MurmurHash2 (seed = 0, little-endian 64-bit blocks). */
static uint64_t stingray_hash64(const char *data, size_t length) {
    const uint64_t m = UINT64_C(0xc6a4a7935bd1e995);
    const int r = 47;
    uint64_t h = (uint64_t)length * m;
    const uint8_t *bytes = (const uint8_t *)data;
    size_t blocks = length / 8u;

    for (size_t i = 0; i < blocks; ++i) {
        uint64_t k = 0;
        memcpy(&k, bytes + i * 8u, sizeof(k));
        k *= m;
        k ^= k >> r;
        k *= m;
        h ^= k;
        h *= m;
    }

    const uint8_t *tail = bytes + blocks * 8u;
    switch (length & 7u) {
        case 7: h ^= (uint64_t)tail[6] << 48; /* fallthrough */
        case 6: h ^= (uint64_t)tail[5] << 40; /* fallthrough */
        case 5: h ^= (uint64_t)tail[4] << 32; /* fallthrough */
        case 4: h ^= (uint64_t)tail[3] << 24; /* fallthrough */
        case 3: h ^= (uint64_t)tail[2] << 16; /* fallthrough */
        case 2: h ^= (uint64_t)tail[1] << 8;  /* fallthrough */
        case 1: h ^= (uint64_t)tail[0];
                h *= m;
                break;
        default:
                break;
    }

    h ^= h >> r;
    h *= m;
    h ^= h >> r;
    return h;
}

static int compare_resource_keys(const void *lhs, const void *rhs) {
    const MechRuntime_ResourceKey *a = (const MechRuntime_ResourceKey *)lhs;
    const MechRuntime_ResourceKey *b = (const MechRuntime_ResourceKey *)rhs;
    if (a->type_hash < b->type_hash) return -1;
    if (a->type_hash > b->type_hash) return 1;
    if (a->name_hash < b->name_hash) return -1;
    if (a->name_hash > b->name_hash) return 1;
    return 0;
}

static int find_allowlist_index(
    const MechRuntime_ResourceKey *sorted_keys,
    uint32_t count,
    uint64_t type_hash,
    uint64_t name_hash
) {
    uint32_t lo = 0;
    uint32_t hi = count;
    while (lo < hi) {
        uint32_t mid = lo + (hi - lo) / 2u;
        const MechRuntime_ResourceKey *entry = &sorted_keys[mid];
        if (entry->type_hash < type_hash ||
            (entry->type_hash == type_hash && entry->name_hash < name_hash)) {
            lo = mid + 1u;
        } else if (entry->type_hash > type_hash || entry->name_hash > name_hash) {
            hi = mid;
        } else {
            return (int)mid;
        }
    }
    return -1;
}

static void pin_self_module(void) {
    HMODULE self = NULL;
    GetModuleHandleExA(
        GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
        (LPCSTR)&pin_self_module,
        &self
    );
}

static void clear_entry_locked(MechFilterEntry *entry) {
    if (entry->in_use && entry->state == MECH_FILTER_STATE_ARMED) {
        __atomic_fetch_sub(&g_armed_count, 1u, __ATOMIC_RELEASE);
    }
    free(entry->allowlist);
    memset(entry, 0, sizeof(*entry));
}

typedef struct MechValidatedBatch {
    uint8_t *batch;
    uint32_t length;
    uint64_t *refs;
} MechValidatedBatch;

static int filter_package_batches(
    uint8_t *package,
    const MechRuntime_ResourceKey *allowlist,
    uint32_t allowlist_count,
    DWORD owner_thread,
    uint32_t *out_batches,
    uint32_t *out_original,
    uint32_t *out_kept,
    char *error,
    size_t error_capacity
) {
    void **batches = NULL;
    uint32_t count = 0;
    uint32_t original_entries = 0;
    uint32_t retained_entries = 0;
    MechValidatedBatch validated[MECH_MAX_PACKAGE_BATCHES];

    if (GetCurrentThreadId() != owner_thread) {
        set_error(error, error_capacity, "Filtered package entered start_loading_resources on an unexpected thread");
        return 0;
    }
    if (!dtintutils_is_readable_range(package, 0x88)) {
        set_error(error, error_capacity, "Filtered package pointer is not readable");
        return 0;
    }

    memcpy(&count, package + 0x70, sizeof(count));
    memcpy(&batches, package + 0x78, sizeof(batches));
    if (count == 0 || count > MECH_MAX_PACKAGE_BATCHES ||
        !dtintutils_is_readable_range(batches, (size_t)count * sizeof(void *))) {
        set_error(error, error_capacity, "Package batch array does not match the verified layout");
        return 0;
    }

    uint8_t *seen = (uint8_t *)calloc(allowlist_count, 1u);
    if (seen == NULL) {
        set_error(error, error_capacity, "Out of memory while validating package allowlist");
        return 0;
    }

    /* Pass 1: validate every batch, owner back-pointer, writable length/refs, and allowlist presence. */
    for (uint32_t batch_index = 0; batch_index < count; ++batch_index) {
        uint8_t *batch = (uint8_t *)batches[batch_index];
        void *batch_owner = NULL;
        uint32_t length = 0;
        uint32_t capacity = 0;
        uint32_t queued_count = 0;
        uint64_t *refs = NULL;

        if (!dtintutils_is_readable_range(batch, 0x98) ||
            !dtintutils_is_writable_range(batch + 0x18, sizeof(uint32_t))) {
            set_error(error, error_capacity, "Package batch record is not readable/writable at verified offsets");
            free(seen);
            return 0;
        }

        memcpy(&batch_owner, batch + 0x00, sizeof(batch_owner));
        memcpy(&length, batch + 0x18, sizeof(length));
        memcpy(&capacity, batch + 0x1c, sizeof(capacity));
        memcpy(&refs, batch + 0x20, sizeof(refs));
        memcpy(&queued_count, batch + 0x30, sizeof(queued_count));

        if (batch_owner != (void *)package || queued_count != 0 ||
            length > capacity || capacity > MECH_MAX_BATCH_CAPACITY) {
            set_error(error, error_capacity, "Package batch header failed ownership or state validation");
            free(seen);
            return 0;
        }
        if (length > 0 && !dtintutils_is_writable_range(refs, (size_t)length * 16u)) {
            set_error(error, error_capacity, "Package batch reference array is not writable");
            free(seen);
            return 0;
        }

        validated[batch_index].batch = batch;
        validated[batch_index].length = length;
        validated[batch_index].refs = refs;

        original_entries += length;
        for (uint32_t i = 0; i < length; ++i) {
            int found = find_allowlist_index(allowlist, allowlist_count, refs[i * 2u], refs[i * 2u + 1u]);
            if (found >= 0) {
                seen[found] = 1u;
            }
        }
    }

    for (uint32_t i = 0; i < allowlist_count; ++i) {
        if (!seen[i]) {
            set_error(
                error,
                error_capacity,
                "Required dependency is absent from package: %016llx/%016llx",
                (unsigned long long)allowlist[i].type_hash,
                (unsigned long long)allowlist[i].name_hash
            );
            free(seen);
            return 0;
        }
    }
    free(seen);

    /* Pass 2: compact every validated batch stably in place (all checks succeeded). */
    for (uint32_t batch_index = 0; batch_index < count; ++batch_index) {
        uint8_t *batch = validated[batch_index].batch;
        uint32_t length = validated[batch_index].length;
        uint64_t *refs = validated[batch_index].refs;
        uint32_t kept = 0;

        for (uint32_t i = 0; i < length; ++i) {
            if (find_allowlist_index(allowlist, allowlist_count, refs[i * 2u], refs[i * 2u + 1u]) >= 0) {
                if (kept != i) {
                    memmove(refs + (size_t)kept * 2u, refs + (size_t)i * 2u, 16u);
                }
                ++kept;
            }
        }

        memcpy(batch + 0x18, &kept, sizeof(kept));
        retained_entries += kept;
    }

    *out_batches = count;
    *out_original = original_entries;
    *out_kept = retained_entries;
    return 1;
}

static void start_loading_resources_detour(void *package, uint8_t resident) {
    if (__atomic_load_n(&g_armed_count, __ATOMIC_ACQUIRE) == 0u) {
        ((MechStartResourcesFn)g_start_resources_hook.trampoline)(package, resident);
        return;
    }

    MechRuntime_ResourceKey *allowlist = NULL;
    uint32_t allowlist_count = 0;
    DWORD owner_thread = 0;
    uint64_t ticket = 0;
    int matched = 0;

    AcquireSRWLockExclusive(&g_lock);
    for (uint32_t i = 0; i < MECH_MAX_ACTIVE_FILTERS; ++i) {
        MechFilterEntry *entry = &g_entries[i];
        if (entry->in_use && entry->package_ptr == package && entry->state == MECH_FILTER_STATE_ARMED) {
            entry->state = MECH_FILTER_STATE_CLAIMED;
            __atomic_fetch_sub(&g_armed_count, 1u, __ATOMIC_RELEASE);
            ticket = entry->ticket;
            owner_thread = entry->owner_thread;
            allowlist = entry->allowlist;
            allowlist_count = entry->allowlist_count;
            entry->allowlist = NULL;
            entry->allowlist_count = 0;
            matched = 1;
            break;
        }
    }
    ReleaseSRWLockExclusive(&g_lock);

    if (!matched) {
        ((MechStartResourcesFn)g_start_resources_hook.trampoline)(package, resident);
        return;
    }

    uint32_t batches = 0;
    uint32_t original_count = 0;
    uint32_t kept_count = 0;
    char local_error[MECH_ERROR_CAPACITY];
    local_error[0] = '\0';

    int filtered = filter_package_batches(
        (uint8_t *)package,
        allowlist,
        allowlist_count,
        owner_thread,
        &batches,
        &original_count,
        &kept_count,
        local_error,
        sizeof(local_error)
    );
    free(allowlist);

    /*
     * Always let the engine's original void stage run on this private handle so its
     * barrier and phase transition complete cleanly (never hanging has_loaded/unload).
     * When filtering failed, Lua sees MECH_FILTER_STATE_FAILED and drains the handle
     * without ever advertising the vehicle as ready.
     */
    ((MechStartResourcesFn)g_start_resources_hook.trampoline)(package, resident);

    AcquireSRWLockExclusive(&g_lock);
    for (uint32_t i = 0; i < MECH_MAX_ACTIVE_FILTERS; ++i) {
        MechFilterEntry *entry = &g_entries[i];
        if (entry->in_use && entry->ticket == ticket) {
            entry->package_ptr = NULL;
            entry->batches = batches;
            entry->original_count = original_count;
            entry->kept_count = kept_count;
            if (filtered) {
                entry->state = MECH_FILTER_STATE_APPLIED;
            } else {
                entry->state = MECH_FILTER_STATE_FAILED;
                set_error(entry->error, sizeof(entry->error), "%s", local_error);
            }
            break;
        }
    }
    ReleaseSRWLockExclusive(&g_lock);
}

static int ensure_initialized_locked(char *error, size_t error_capacity) {
    if (g_initialized) {
        return 1;
    }
    if (g_init_failed) {
        set_error(error, error_capacity, "%s", g_init_error);
        return 0;
    }

    if (!dtintutils_module_init_current(&g_module, g_init_error, sizeof(g_init_error))) {
        g_init_failed = 1;
        set_error(error, error_capacity, "%s", g_init_error);
        return 0;
    }

    DtIntUtilsFunction primary;
    DtIntUtilsFunction secondary;
    if (!dtintutils_find_unique_function_by_exact_string(
            &g_module,
            "PatchedResourcePackage::start_loading_resources",
            &primary,
            g_init_error,
            sizeof(g_init_error)) ||
        !dtintutils_find_unique_function_by_exact_string(
            &g_module,
            "%s.package: Failed loading `%s` named `%s`",
            &secondary,
            g_init_error,
            sizeof(g_init_error))) {
        g_init_failed = 1;
        set_error(error, error_capacity, "%s", g_init_error);
        return 0;
    }

    if (primary.start != secondary.start || primary.size < 512u || primary.size > 8192u) {
        set_error(
            g_init_error,
            sizeof(g_init_error),
            "PatchedResourcePackage::start_loading_resources failed independent semantic checks"
        );
        g_init_failed = 1;
        set_error(error, error_capacity, "%s", g_init_error);
        return 0;
    }

    pin_self_module();

    const DtIntUtilsHookRequest request = {
        &g_start_resources_hook,
        primary.start,
        (void *)start_loading_resources_detour,
        NULL,
        0
    };
    if (!dtintutils_hooks_install(&request, 1u, g_init_error, sizeof(g_init_error))) {
        g_init_failed = 1;
        set_error(error, error_capacity, "%s", g_init_error);
        return 0;
    }

    g_initialized = 1;
    return 1;
}

uint32_t MechRuntime_AbiVersion(void) {
    return MECH_RUNTIME_ABI_VERSION;
}

int32_t MechRuntime_Initialize(char *error, size_t error_capacity) {
    int ok = 0;
    AcquireSRWLockExclusive(&g_lock);
    ok = ensure_initialized_locked(error, error_capacity);
    ReleaseSRWLockExclusive(&g_lock);
    return ok ? 0 : -1;
}

int32_t MechRuntime_FilterAttach(
    const void *package_userdata,
    const char *package_name,
    const MechRuntime_ResourceKey *allowlist,
    uint32_t allowlist_count,
    uint64_t *out_ticket,
    char *error,
    size_t error_capacity
) {
    if (out_ticket == NULL) {
        set_error(error, error_capacity, "out_ticket must not be NULL");
        return -1;
    }
    *out_ticket = 0;

    if (package_userdata == NULL || package_name == NULL || package_name[0] == '\0' ||
        allowlist == NULL || allowlist_count == 0 || allowlist_count > MECH_MAX_ALLOWLIST_ENTRIES) {
        set_error(error, error_capacity, "Invalid arguments to MechRuntime_FilterAttach");
        return -1;
    }

    if (!dtintutils_is_readable_range(package_userdata, sizeof(void *))) {
        set_error(error, error_capacity, "Resource-package userdata is not readable");
        return -1;
    }

    void *package_ptr = NULL;
    memcpy(&package_ptr, package_userdata, sizeof(package_ptr));
    if (package_ptr == NULL || !dtintutils_is_readable_range(package_ptr, 0x88)) {
        set_error(error, error_capacity, "Resource-package userdata does not contain a readable native package");
        return -1;
    }

    uint8_t *package = (uint8_t *)package_ptr;
    uint32_t package_id = 0;
    uint32_t package_state = 0;
    memcpy(&package_id, package + 0x50, sizeof(package_id));
    memcpy(&package_state, package + 0x58, sizeof(package_state));

    uint32_t expected_id = (uint32_t)(stingray_hash64(package_name, strlen(package_name)) >> 32);
    if (package_id != expected_id || package[0x54] != 1u || package_state != 0u) {
        set_error(
            error,
            error_capacity,
            "Package handle is not an unloaded bundled instance of '%s' (id=%08x expected=%08x bundled=%u state=%u)",
            package_name,
            package_id,
            expected_id,
            (unsigned)package[0x54],
            package_state
        );
        return -1;
    }

    MechRuntime_ResourceKey *copy = (MechRuntime_ResourceKey *)malloc(
        (size_t)allowlist_count * sizeof(MechRuntime_ResourceKey)
    );
    if (copy == NULL) {
        set_error(error, error_capacity, "Out of memory copying package allowlist");
        return -1;
    }
    memcpy(copy, allowlist, (size_t)allowlist_count * sizeof(MechRuntime_ResourceKey));
    qsort(copy, allowlist_count, sizeof(MechRuntime_ResourceKey), compare_resource_keys);

    /* Deduplicate sorted allowlist in place. */
    uint32_t unique_count = 0;
    for (uint32_t i = 0; i < allowlist_count; ++i) {
        if (unique_count == 0 ||
            copy[i].type_hash != copy[unique_count - 1u].type_hash ||
            copy[i].name_hash != copy[unique_count - 1u].name_hash) {
            copy[unique_count++] = copy[i];
        }
    }

    AcquireSRWLockExclusive(&g_lock);
    if (!ensure_initialized_locked(error, error_capacity)) {
        ReleaseSRWLockExclusive(&g_lock);
        free(copy);
        return -1;
    }

    int free_slot = -1;
    for (uint32_t i = 0; i < MECH_MAX_ACTIVE_FILTERS; ++i) {
        if (g_entries[i].in_use) {
            if (g_entries[i].package_ptr == package_ptr) {
                ReleaseSRWLockExclusive(&g_lock);
                free(copy);
                set_error(error, error_capacity, "A filter is already attached to this package handle");
                return -1;
            }
        } else if (free_slot < 0) {
            free_slot = (int)i;
        }
    }

    if (free_slot < 0) {
        ReleaseSRWLockExclusive(&g_lock);
        free(copy);
        set_error(error, error_capacity, "Active package filter table is full");
        return -1;
    }

    uint64_t ticket = g_next_ticket++;
    if (ticket == 0) {
        ticket = g_next_ticket++;
    }

    MechFilterEntry *slot = &g_entries[free_slot];
    memset(slot, 0, sizeof(*slot));
    slot->in_use = 1;
    slot->ticket = ticket;
    slot->package_ptr = package_ptr;
    slot->owner_thread = GetCurrentThreadId();
    slot->state = MECH_FILTER_STATE_ARMED;
    slot->allowlist = copy;
    slot->allowlist_count = unique_count;
    __atomic_fetch_add(&g_armed_count, 1u, __ATOMIC_RELEASE);

    ReleaseSRWLockExclusive(&g_lock);
    *out_ticket = ticket;
    return 0;
}

int32_t MechRuntime_FilterPoll(
    uint64_t ticket,
    MechRuntime_FilterInfo *out_info,
    char *error,
    size_t error_capacity
) {
    if (ticket == 0 || out_info == NULL) {
        set_error(error, error_capacity, "Invalid arguments to MechRuntime_FilterPoll");
        return -1;
    }

    memset(out_info, 0, sizeof(*out_info));
    if (error != NULL && error_capacity > 0) {
        error[0] = '\0';
    }

    AcquireSRWLockShared(&g_lock);
    int found = 0;
    for (uint32_t i = 0; i < MECH_MAX_ACTIVE_FILTERS; ++i) {
        const MechFilterEntry *entry = &g_entries[i];
        if (entry->in_use && entry->ticket == ticket) {
            out_info->state = entry->state;
            out_info->batches = entry->batches;
            out_info->original_count = entry->original_count;
            out_info->kept_count = entry->kept_count;
            if (entry->error[0] != '\0') {
                set_error(error, error_capacity, "%s", entry->error);
            }
            found = 1;
            break;
        }
    }
    ReleaseSRWLockShared(&g_lock);

    if (!found) {
        out_info->state = MECH_FILTER_STATE_UNKNOWN;
        set_error(error, error_capacity, "Unknown filter ticket");
        return -1;
    }

    return 0;
}

int32_t MechRuntime_FilterDetach(
    uint64_t ticket,
    char *error,
    size_t error_capacity
) {
    if (ticket == 0) {
        return 0;
    }

    AcquireSRWLockExclusive(&g_lock);
    for (uint32_t i = 0; i < MECH_MAX_ACTIVE_FILTERS; ++i) {
        MechFilterEntry *entry = &g_entries[i];
        if (entry->in_use && entry->ticket == ticket) {
            if (entry->state == MECH_FILTER_STATE_CLAIMED) {
                ReleaseSRWLockExclusive(&g_lock);
                set_error(error, error_capacity, "Cannot detach package filter while start_loading_resources is in flight");
                return -2;
            }
            clear_entry_locked(entry);
            ReleaseSRWLockExclusive(&g_lock);
            return 0;
        }
    }
    ReleaseSRWLockExclusive(&g_lock);
    return 0;
}
