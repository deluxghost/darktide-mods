#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#include "dtintutils_resource.h"
#include "unit_material_pack.h"

#define MECH_ABSENT UINT32_MAX

enum { MATERIAL_VERSION = 68, SHADER_VERSION = 45, MATERIAL_HEADER = 28, SHADER_HEADER = 48,
    MAX_RAW_SHADER = 0x40000, KRAKEN = 8, COMPRESS_NORMAL = 4 };

typedef struct MechShaderBitEdit {
    uint32_t offset, width, expected, replacement;
} MechShaderBitEdit;

typedef struct MechShaderPatch {
    uint32_t offset, raw_size, hash_offset;
    uint64_t source_cache, source_raw_hash, signed_raw_hash;
    MechShaderBitEdit edits[2];
    uint64_t hash[2], signature[2];
} MechShaderPatch;

typedef struct MechMaterialRule {
    uint64_t source, private_name;
    const wchar_t *file;
    uint32_t source_size, private_size;
    uint64_t source_hash, private_hash;
    uint32_t first_patch, patch_count;
    int parents[2];
} MechMaterialRule;

#include "recipes/dozer_material_recipe.h"

#define COUNT_OF(a) (sizeof(a) / sizeof(*(a)))
_Static_assert(COUNT_OF(mech_dozer_material_rules) == 7 && COUNT_OF(mech_dozer_shader_patches) == 40,
    "Unexpected dozer material recipe size");

static uint32_t u32(const uint8_t *p) {
    uint32_t value;
    memcpy(&value, p, sizeof(value));
    return value;
}

static uint64_t u64(const uint8_t *p) {
    uint64_t value;
    memcpy(&value, p, sizeof(value));
    return value;
}

static void put32(uint8_t *p, uint32_t n) { memcpy(p, &n, sizeof(n)); }
static void put64(uint8_t *p, uint64_t n) { memcpy(p, &n, sizeof(n)); }

static FARPROC codec_export(HMODULE module, const char *name, uintptr_t rva) {
    FARPROC proc = GetProcAddress(module, name);
    MEMORY_BASIC_INFORMATION page;
    if (!proc || (uintptr_t)proc != (uintptr_t)module + rva ||
        VirtualQuery((const void *)proc, &page, sizeof(page)) != sizeof(page) ||
        page.AllocationBase != module || page.State != MEM_COMMIT || page.Type != MEM_IMAGE ||
        (page.Protect & PAGE_GUARD) || (page.Protect & 0xff) != PAGE_EXECUTE_READ) return NULL;
    return proc;
}

/* Pin only the already loaded game codec; never search for or load a substitute. */
static int open_codec(const wchar_t *path, MechUnitMaterialSource *source) {
    HMODULE module = GetModuleHandleW(L"oo2core_9_win64.dll"), pinned;
    wchar_t actual[4096];
    if (!module) return 0;
    DWORD length = GetModuleFileNameW(module, actual, COUNT_OF(actual));
    if (length == 0 || length >= COUNT_OF(actual) || _wcsicmp(path, actual)) return 0;
    MEMORY_BASIC_INFORMATION page;
    if (VirtualQuery(module, &page, sizeof(page)) != sizeof(page) || page.State != MEM_COMMIT || page.Type != MEM_IMAGE ||
        page.BaseAddress != module || page.RegionSize < 4096 || (page.Protect & PAGE_GUARD) ||
        (page.Protect & 0xff) != PAGE_READONLY) return 0;
    const IMAGE_DOS_HEADER *dos = (const void *)module;
    if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew < (LONG)sizeof(*dos) ||
        dos->e_lfanew > (LONG)(4096 - sizeof(IMAGE_NT_HEADERS64))) return 0;
    const IMAGE_NT_HEADERS64 *nt = (const void *)((const uint8_t *)module + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64 ||
        nt->FileHeader.TimeDateStamp != 0x681d21f8 || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC ||
        nt->OptionalHeader.SizeOfImage != 0xa1000) return 0;
    FARPROC decode = codec_export(module, "OodleLZ_Decompress", 0x743e0);
    FARPROC encode = codec_export(module, "OodleLZ_Compress", 0x73920);
    FARPROC size = codec_export(module, "OodleLZ_GetCompressedBufferSizeNeeded", 0x752e0);
    static const uint8_t prologue[] = {0x40,0x55,0x53,0x56,0x57,0x41,0x54,0x41,0x55,0x41,0x56};
    if (!decode || !encode || !size || memcmp((const void *)decode, prologue, sizeof(prologue)) ||
        memcmp((const void *)encode, prologue, sizeof(prologue)) ||
        !GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
            (const wchar_t *)(uintptr_t)encode, &pinned) || pinned != module) return 0;
    source->decode = (MechOodleDecode)(uintptr_t)decode;
    source->encode = (MechOodleEncode)(uintptr_t)encode;
    source->buffer_size = (MechOodleBufferSize)(uintptr_t)size;
    return 1;
}

int mech_unit_material_source_init(MechUnitMaterialSource *source, char *error, size_t cap) {
    wchar_t path[4096];
    static const wchar_t codec[] = L"oo2core_9_win64.dll", suffix[] = L"bundle\\data\\";
    DWORD length = GetModuleFileNameW(NULL, path, COUNT_OF(path));
    if (length == 0 || length >= COUNT_OF(path)) goto invalid;
    wchar_t *slash = wcsrchr(path, L'\\');
    if (!slash || COUNT_OF(path) - (size_t)(slash + 1 - path) < COUNT_OF(codec)) goto invalid;
    memcpy(slash + 1, codec, sizeof(codec));
    *slash = L'\0';
    wchar_t *root = wcsrchr(path, L'\\');
    if (!root || _wcsicmp(root + 1, L"binaries")) goto invalid;
    size_t prefix = (size_t)(root + 1 - path);
    if (prefix + COUNT_OF(suffix) + 20 > COUNT_OF(source->data_root)) goto invalid;
    memcpy(source->data_root, path, prefix * sizeof(*path));
    memcpy(source->data_root + prefix, suffix, sizeof(suffix));
    *slash = L'\\';
    if (open_codec(path, source)) return 1;
    if (error && cap) snprintf(error, cap, "Game-installed Oodle module or verified codec exports are unavailable");
    return 0;
invalid:
    if (error && cap) snprintf(error, cap, "Cannot resolve stock dozer material paths from the Darktide installation");
    return 0;
}

static uint8_t *read_original(const MechUnitMaterialSource *source, const MechMaterialRule *rule) {
    wchar_t path[4096];
    int length = swprintf(path, COUNT_OF(path), L"%ls%.2ls\\%ls", source->data_root, rule->file, rule->file);
    if (length < 0 || length >= (int)COUNT_OF(path)) return NULL;
    HANDLE handle = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, NULL);
    if (handle == INVALID_HANDLE_VALUE) return NULL;
    LARGE_INTEGER size;
    DWORD read = 0;
    uint8_t *data = NULL;
    if (GetFileSizeEx(handle, &size) && size.QuadPart == rule->source_size &&
        (data = malloc(rule->source_size)) && ReadFile(handle, data, rule->source_size, &read, NULL) && read == rule->source_size &&
        dtintutils_stingray_hash64(data, read) == rule->source_hash) {
        CloseHandle(handle);
        return data;
    }
    CloseHandle(handle);
    free(data);
    return NULL;
}

typedef struct MechMaterialBuffer {
    uint8_t *data;
    size_t size, cap;
} MechMaterialBuffer;

static int append(MechMaterialBuffer *out, const uint8_t *src, size_t n) {
    if (n > out->cap - out->size) return 0;
    memcpy(out->data + out->size, src, n);
    out->size += n;
    return 1;
}

static int update_bits(uint8_t *raw, size_t size, const MechShaderBitEdit *edit) {
    const unsigned width = edit->width;
    if (width == 0 || width > 32 || (uint64_t)edit->offset + width > size * 8) return 0;
    uint32_t old = 0;
    for (unsigned i = 0; i < width; ++i) {
        size_t bit = (size_t)edit->offset + i;
        old |= (uint32_t)((raw[bit / 8] >> (bit % 8)) & 1) << i;
    }
    if (old != edit->expected) return 0;
    for (unsigned i = 0; i < width; ++i) {
        size_t bit = (size_t)edit->offset + i;
        uint8_t mask = (uint8_t)(1u << (bit % 8));
        raw[bit / 8] = (uint8_t)((raw[bit / 8] & ~mask) | ((edit->replacement >> i & 1u) ? mask : 0));
    }
    return 1;
}

static int kraken_header(const uint8_t *p, size_t n) {
    return n >= 40 && !memcmp(p, "\x8c\x06\x00", 3) && ((size_t)p[3] << 8) + p[4] + 6 == n && !memcmp(p + 8, "DXBC", 4);
}

/* Bit edits preserve the uncompressed DXBC size; recompression may change the record size. */
static int rebuild_record(const MechUnitMaterialSource *source, const MechShaderPatch *patch,
    const uint8_t *packed, size_t packed_size, MechMaterialBuffer *out) {
    size_t raw_size = patch->raw_size;
    if (raw_size < 32 || raw_size > MAX_RAW_SHADER || patch->hash_offset < 20 || patch->hash_offset > raw_size - 16 ||
        !kraken_header(packed, packed_size) || dtintutils_stingray_hash64(packed, packed_size) != patch->source_cache) return 0;
    intptr_t bound = source->buffer_size(KRAKEN, (intptr_t)raw_size);
    if (bound <= 0 || bound > MAX_RAW_SHADER * 2) return 0;
    uint8_t *raw = malloc(raw_size), *replacement = malloc((size_t)bound);
    int ok = 0;
    if (!raw || !replacement || source->decode(packed, (intptr_t)packed_size, raw, (intptr_t)raw_size,
            1, 0, 0, NULL, 0, NULL, NULL, NULL, 0, 3) != (intptr_t)raw_size ||
        memcmp(raw, "DXBC", 4) || u32(raw + 24) != raw_size || dtintutils_stingray_hash64(raw, raw_size) != patch->source_raw_hash ||
        !update_bits(raw, raw_size, &patch->edits[0]) || !update_bits(raw, raw_size, &patch->edits[1])) goto done;
    memcpy(raw + 4, patch->signature, sizeof(patch->signature));
    memcpy(raw + patch->hash_offset, patch->hash, sizeof(patch->hash));
    if (dtintutils_stingray_hash64(raw, raw_size) != patch->signed_raw_hash) goto done;
    intptr_t n = source->encode(KRAKEN, raw, (intptr_t)raw_size, replacement, COMPRESS_NORMAL, NULL, NULL, NULL, NULL, 0);
    if (n <= 0 || n > bound || !kraken_header(replacement, (size_t)n) ||
        source->decode(replacement, n, raw, (intptr_t)raw_size, 1, 0, 0, NULL, 0, NULL, NULL, NULL, 0, 3) != (intptr_t)raw_size ||
        dtintutils_stingray_hash64(raw, raw_size) != patch->signed_raw_hash) goto done;
    uint8_t length[4], trailer[16];
    put32(length, (uint32_t)n);
    put32(trailer, 5);
    put32(trailer + 4, (uint32_t)raw_size);
    put64(trailer + 8, dtintutils_stingray_hash64(replacement, (size_t)n));
    ok = append(out, length, sizeof(length)) && append(out, replacement, (size_t)n) && append(out, trailer, sizeof(trailer));
done:
    free(raw);
    free(replacement);
    return ok;
}

static int rebuild_material(const MechUnitMaterialSource *source, uint32_t index, const uint8_t *data, MechMaterialBuffer *out) {
    const MechMaterialRule *rule = &mech_dozer_material_rules[index];
    const size_t size = rule->source_size;
    if (size < 48 || u32(data) != MATERIAL_VERSION || u32(data + 4) != MATERIAL_HEADER || u32(data + 8) < 20 ||
        u32(data + 8) > size - MATERIAL_HEADER || u32(data + MATERIAL_HEADER) != 0) return 0;
    const size_t params_end = MATERIAL_HEADER + u32(data + 8);
    const size_t shader = u32(data + 12), shader_size = u32(data + 16), aux = u32(data + 20), aux_size = u32(data + 24);
    if (shader_size == 0) {
        if (shader != MECH_ABSENT || aux != MECH_ABSENT || aux_size || params_end != size || rule->patch_count ||
            !append(out, data, size)) return 0;
    } else {
        if (shader != params_end || shader % 4 || shader_size < SHADER_HEADER || shader_size > size - shader ||
            !rule->patch_count || rule->first_patch > COUNT_OF(mech_dozer_shader_patches) ||
            rule->patch_count > COUNT_OF(mech_dozer_shader_patches) - rule->first_patch) return 0;
        const size_t shader_end = shader + shader_size;
        if (aux_size ? (aux != shader_end || aux_size != size - aux) : (aux != MECH_ABSENT || size != shader_end)) return 0;
        size_t dev = u32(data + shader + 40), span = u32(data + shader + 44), footer = u32(data + shader + 20);
        if (u32(data + shader) != SHADER_VERSION || u32(data + shader + 4) != (uint32_t)(rule->source >> 32) || dev < SHADER_HEADER ||
            dev > shader_size || span > shader_size - dev || footer != ((dev + span + 3) & ~(size_t)3) || footer >= shader_size ||
            !append(out, data, shader + dev)) return 0;
        size_t cursor = shader + dev, end = cursor + span;
        for (uint32_t j = 0; j < rule->patch_count; ++j) {
            const MechShaderPatch *patch = &mech_dozer_shader_patches[rule->first_patch + j];
            size_t at = patch->offset;
            if (at < cursor + 4 || at < shader + dev + 8 || at > end || end - at < 16 || u32(data + at - 8) != 1) return 0;
            size_t n = u32(data + at - 4);
            if (n > end - at - 16 || u32(data + at + n) != 5 || u32(data + at + n + 4) != patch->raw_size ||
                u64(data + at + n + 8) != patch->source_cache || !append(out, data + cursor, at - 4 - cursor) ||
                !rebuild_record(source, patch, data + at, n, out)) return 0;
            cursor = at + n + 16;
        }
        if (!append(out, data + cursor, end - cursor)) return 0;
        const size_t new_span = out->size - shader - dev;
        const uint8_t zero[3] = {0};
        if (!append(out, zero, (-out->size) & 3)) return 0;
        const size_t new_footer = out->size - shader;
        if (!append(out, data + shader + footer, size - shader - footer)) return 0;
        const size_t new_shader_size = new_footer + shader_size - footer;
        put32(out->data + shader + 4, (uint32_t)(rule->private_name >> 32));
        put32(out->data + shader + 20, (uint32_t)new_footer);
        put32(out->data + shader + 44, (uint32_t)new_span);
        put32(out->data + 16, (uint32_t)new_shader_size);
        if (aux_size) put32(out->data + 20, (uint32_t)(shader + new_shader_size));
    }
    for (size_t j = 0; j < 2; ++j) {
        const int parent = rule->parents[j];
        if (parent < -1 || parent >= (int)index) return 0;
        const size_t at = 32 + j * sizeof(uint64_t);
        if (u64(data + at) != (parent < 0 ? 0 : mech_dozer_material_rules[parent].source)) return 0;
        put64(out->data + at, parent < 0 ? 0 : mech_dozer_material_rules[parent].private_name);
    }
    return out->size == rule->private_size && dtintutils_stingray_hash64(out->data, out->size) == rule->private_hash;
}

int mech_unit_material_pack_generate(const MechUnitMaterialSource *source, MechUnitMaterialPack *pack, char *error, size_t cap) {
    for (uint32_t i = 0; i < COUNT_OF(mech_dozer_material_rules); ++i) {
        const MechMaterialRule *rule = &mech_dozer_material_rules[i];
        uint8_t *original = read_original(source, rule);
        if (!original) {
            if (error && cap) snprintf(error, cap, "Original dozer material %016llx is missing or differs from the supported stock payload",
                (unsigned long long)rule->source);
            goto failed;
        }
        MechMaterialBuffer out = {malloc(rule->private_size), 0, rule->private_size};
        int ok = out.data && rebuild_material(source, i, original, &out);
        free(original);
        if (!ok) {
            free(out.data);
            if (error && cap) snprintf(error, cap, "Cannot derive private dozer material %016llx with the pinned shader rule and codec",
                (unsigned long long)rule->source);
            goto failed;
        }
        pack->entries[pack->count++] = (MechUnitMaterialEntry){rule->private_name, out.data, out.size};
    }
    return 1;
failed:
    mech_unit_material_pack_free(pack);
    return 0;
}

void mech_unit_material_pack_free(MechUnitMaterialPack *pack) {
    for (uint32_t i = 0; i < pack->count; ++i) free(pack->entries[i].data);
    memset(pack, 0, sizeof(*pack));
}
