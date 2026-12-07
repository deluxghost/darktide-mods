#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#include "dtintutils_resource.h"
#include "mechanization_runtime.h"
#include "unit_resources.h"
#include "recipes/dozer_lit_recipe.h"
#include "recipes/dozer_arm_recipe.h"
#include "recipes/demolisher_recipe.h"
#include "recipes/chimera_recipe.h"

#define MECH_ARM_BUNDLE "4b52c8429d3d7b2e"
#define MECH_ARM_STREAM_PATH "data/b5/b5e05f7eb20040f3.stream"

enum {
    MECH_RIG_MAX_UNITS = 2,
    UNIT_UNSUBMITTED = 0,
    UNIT_SUBMITTED = 1,
    UNIT_FINALIZED = 2
};

typedef struct MechRigSpec {
    const char *name;
    MechSourceSlot source_slot;
    const MechRigidUnitRecipe *source_recipe;
    const MechRigidUnitRecipe *root_recipe;
    MechDerivedUnit units[MECH_RIG_MAX_UNITS];
    uint8_t unit_count;
    uint8_t has_arm;
    uint8_t has_materials;
} MechRigSpec;

static const MechRigSpec rig_specs[] = {
    {
        .name = "dozer",
        .source_slot = MECH_SOURCE_DOZER,
        .source_recipe = &mech_dozer_recipe,
        .root_recipe = &mech_dozer_lit_recipe,
        .units = { MECH_UNIT_DOZER_ARM, MECH_UNIT_DOZER_ROOT },
        .unit_count = 2,
        .has_arm = 1,
        .has_materials = 1,
    },
    {
        .name = "demolisher",
        .source_slot = MECH_SOURCE_DEMOLISHER,
        .source_recipe = &mech_demolisher_recipe,
        .root_recipe = &mech_demolisher_recipe,
        .units = { MECH_UNIT_DEMOLISHER_ROOT },
        .unit_count = 1,
        .has_arm = 0,
        .has_materials = 0,
    },
    {
        .name = "chimera",
        .source_slot = MECH_SOURCE_CHIMERA,
        .source_recipe = &mech_chimera_recipe,
        .root_recipe = &mech_chimera_recipe,
        .units = { MECH_UNIT_CHIMERA_ROOT },
        .unit_count = 1,
        .has_arm = 0,
        .has_materials = 0,
    },
};

typedef struct MechUnitPreparation {
    const MechRigSpec *spec;
    MechUnitSource source;
    MechRigidUnitResult result[MECH_RIG_MAX_UNITS];
    MechUnitMaterialPack materials;
    MechUnitMaterialSource material_source;
    wchar_t stream_file[4096];
    wchar_t arm_file[4096], arm_stream_file[4096];
    char error[512];
} MechUnitPreparation;

typedef struct MechRigRuntime {
    uint32_t state;
    HANDLE worker;
    MechUnitPreparation preparation;
    uint8_t progress[MECH_RIG_MAX_UNITS];
    char failure[512];
} MechRigRuntime;

static DWORD owner_thread;
static MechRigRuntime rigs[ARRAYSIZE(rig_specs)];

static void message(char *error, size_t cap, const char *text) {
    if (error && cap) snprintf(error, cap, "%s", text);
}

static int require_owner(char *error, size_t cap) {
    if (owner_thread != 0 && owner_thread == GetCurrentThreadId()) return 1;
    message(error, cap, "Derived unit resources must run on the initializing Lua thread");
    return 0;
}

static int find_rig(const char *recipe, const MechRigSpec **out_spec, MechRigRuntime **out_rig, char *error, size_t cap) {
    if (recipe && recipe[0]) {
        for (size_t i = 0; i < ARRAYSIZE(rig_specs); ++i) {
            if (strcmp(rig_specs[i].name, recipe) == 0) {
                *out_spec = &rig_specs[i];
                *out_rig = &rigs[i];
                return 1;
            }
        }
    }
    if (error && cap) {
        snprintf(error, cap, "Unknown derived unit recipe: %s", recipe && recipe[0] ? recipe : "<empty>");
    }
    return 0;
}

static int is_hex(char c) {
    return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f');
}

static int bundle_path(const char *relative, wchar_t *absolute, size_t cap) {
    DWORD length = GetModuleFileNameW(NULL, absolute, (DWORD)cap);
    if (length == 0 || length >= cap) return 0;
    wchar_t *end = wcsrchr(absolute, L'\\');
    if (!end) return 0;
    *end = L'\0';
    end = wcsrchr(absolute, L'\\');
    if (!end || _wcsicmp(end + 1, L"binaries") != 0 || (size_t)(end - absolute) + 40 > cap) return 0;
    memcpy(end, L"\\bundle\\", 8 * sizeof(*end));
    for (size_t i = 0; i <= strlen(relative); ++i) end[8 + i] = relative[i] == '/' ? L'\\' : (wchar_t)relative[i];
    return 1;
}

static int stream_path(const char *relative, wchar_t *absolute, size_t cap) {
    /* Only the canonical hashed stock stream form; no ad hoc file paths. */
    if (strlen(relative) != 31 || memcmp(relative, "data/", 5) || relative[7] != '/' ||
        strcmp(relative + 24, ".stream") || relative[5] != relative[8] || relative[6] != relative[9] ||
        !is_hex(relative[5]) || !is_hex(relative[6])) return 0;
    for (size_t i = 8; i < 24; ++i) if (!is_hex(relative[i])) return 0;
    return bundle_path(relative, absolute, cap);
}

static uint8_t *read_arm_payload(const MechUnitPreparation *work) {
    enum { CHUNK_SIZE = 0x80000, FIRST_BYTE = 0x7fa06, ARM_SIZE = 216751, BUNDLE_SIZE = 159867370 };
    /* Beta F8 v3 stock bundle: verified Oodle ranges for chunks 490 and 491.
     * FIRST_BYTE is relative to the first decoded chunk. */
    static const struct { uint32_t offset, size; uint64_t hash; } chunks[] = {
        {0x06cab270, 191078, UINT64_C(0xdb9dc4fb08f87216)},
        {0x06cd9ce0, 266185, UINT64_C(0x65c1e93e970d6e36)},
    };
    const size_t packed_capacity = chunks[0].size > chunks[1].size ? chunks[0].size : chunks[1].size;
    HANDLE file = CreateFileW(work->arm_file, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_FLAG_RANDOM_ACCESS, NULL);
    if (file == INVALID_HANDLE_VALUE) return NULL;
    LARGE_INTEGER extent;
    uint8_t *packed = NULL, *decoded = NULL, *payload = NULL;
    int ok = 0;
    if (mech_dozer_arm_recipe.payload_size != ARM_SIZE || !GetFileSizeEx(file, &extent) || extent.QuadPart != BUNDLE_SIZE ||
        !(packed = malloc(packed_capacity)) || !(decoded = malloc(CHUNK_SIZE)) || !(payload = malloc(ARM_SIZE))) goto done;
    size_t written = 0;
    for (size_t i = 0; i < sizeof(chunks) / sizeof(*chunks); ++i) {
        LARGE_INTEGER start;
        start.QuadPart = chunks[i].offset;
        DWORD read = 0;
        if (!SetFilePointerEx(file, start, NULL, FILE_BEGIN) ||
            !ReadFile(file, packed, chunks[i].size, &read, NULL) || read != chunks[i].size ||
            dtintutils_stingray_hash64(packed, read) != chunks[i].hash ||
            work->material_source.decode(packed, read, decoded, CHUNK_SIZE, 1, 0, 0,
                NULL, 0, NULL, NULL, NULL, 0, 3) != CHUNK_SIZE) goto done;
        const size_t skip = i == 0 ? FIRST_BYTE : 0;
        size_t take = CHUNK_SIZE - skip;
        if (take > ARM_SIZE - written) take = ARM_SIZE - written;
        memcpy(payload + written, decoded + skip, take);
        written += take;
    }
    ok = written == ARM_SIZE && dtintutils_stingray_hash64(payload, ARM_SIZE) == mech_dozer_arm_recipe.payload_hash;
 done:
    CloseHandle(file);
    free(packed);
    free(decoded);
    if (ok) return payload;
    free(payload);
    return NULL;
}

static uint8_t *read_arm_file(const wchar_t *path, size_t size) {
    if (!size || size > UINT32_MAX) return NULL;
    HANDLE file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, NULL);
    if (file == INVALID_HANDLE_VALUE) return NULL;
    LARGE_INTEGER extent;
    DWORD read = 0;
    uint8_t *bytes = NULL;
    int ok = GetFileSizeEx(file, &extent) && extent.QuadPart == (int64_t)size && (bytes = malloc(size)) &&
        ReadFile(file, bytes, (DWORD)size, &read, NULL) && read == size;
    CloseHandle(file);
    if (ok) return bytes;
    free(bytes);
    return NULL;
}

static int prepare_arm(MechUnitPreparation *work, MechRigidUnitResult *out) {
    uint8_t *payload = read_arm_payload(work);
    uint8_t *stream = read_arm_file(work->arm_stream_file, mech_dozer_arm_recipe.stream_size);
    int ok = 0;
    if (payload && stream) {
        ok = MechRigidUnit_Prepare(payload, mech_dozer_arm_recipe.payload_size, stream, mech_dozer_arm_recipe.stream_size,
            &mech_dozer_arm_recipe, out, work->error, sizeof(work->error));
    } else {
        message(work->error, sizeof(work->error), "Stock dozer arm payload or stream is missing or has a different size");
    }
    free(stream);
    free(payload);
    return ok;
}

static DWORD WINAPI prepare_worker(void *arg) {
    MechUnitPreparation *work = arg;
    const MechRigSpec *spec = work->spec;
    if (spec->has_arm && !prepare_arm(work, &work->result[0])) return 0;
    if (spec->has_materials &&
        !mech_unit_material_pack_generate(&work->material_source, &work->materials, work->error, sizeof(work->error))) {
        return 0;
    }
    HANDLE file = CreateFileW(work->stream_file, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
        NULL, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, NULL);
    if (file == INVALID_HANDLE_VALUE) {
        snprintf(work->error, sizeof(work->error), "Cannot open original %s stream (Win32 %lu)",
            spec->name, (unsigned long)GetLastError());
        return 0;
    }
    LARGE_INTEGER length, start = {0};
    start.QuadPart = (uint32_t)work->source.stream_range;
    uint64_t range = (uint32_t)(work->source.stream_range >> 32);
    if (!GetFileSizeEx(file, &length) || length.QuadPart < start.QuadPart) goto invalid;
    const uint64_t available = (uint64_t)(length.QuadPart - start.QuadPart);
    if (range == UINT32_MAX) range = available;
    if (range != spec->source_recipe->stream_size || range > available || range > UINT32_MAX ||
        !SetFilePointerEx(file, start, NULL, FILE_BEGIN)) goto invalid;
    uint8_t *bytes = malloc((size_t)range);
    if (!bytes) goto invalid;
    DWORD read = 0;
    if (!ReadFile(file, bytes, (DWORD)range, &read, NULL) || read != range) {
        free(bytes);
        goto invalid;
    }
    CloseHandle(file);
    MechRigidUnit_Prepare(work->source.payload, work->source.payload_size, bytes, (size_t)range,
        spec->root_recipe, &work->result[spec->unit_count - 1], work->error, sizeof(work->error));
    free(bytes);
    return 0;
invalid:
    CloseHandle(file);
    snprintf(work->error, sizeof(work->error), "Original %s stream range could not be read or has changed", spec->name);
    return 0;
}

/* The no-wait join establishes publication of the worker's result. */
static int join_rig(const MechRigSpec *spec, MechRigRuntime *rig, char *error, size_t cap) {
    if (!rig->worker) return 0;
    DWORD status = WaitForSingleObject(rig->worker, 0);
    if (status == WAIT_TIMEOUT) return 1;
    if (status != WAIT_OBJECT_0) {
        if (error && cap) snprintf(error, cap, "Unable to poll the %s preparation worker", spec->name);
        return -1;
    }
    CloseHandle(rig->worker);
    rig->worker = NULL;
    return 0;
}

uint32_t MechRuntime_UnitMaterialAbiVersion(void) {
    return 2;
}

uint32_t MechRuntime_UnitRigAbiVersion(void) {
    return 2;
}

int32_t MechRuntime_UnitInitialize(char *error, size_t cap) {
    if (owner_thread != 0 && !require_owner(error, cap)) return -1;
    if (!mech_unit_engine_initialize(error, cap)) return -1;
    owner_thread = GetCurrentThreadId();
    return 0;
}

int32_t MechRuntime_UnitBegin(const char *recipe, char *error, size_t cap) {
    if (!require_owner(error, cap)) return -1;
    const MechRigSpec *spec;
    MechRigRuntime *rig;
    if (!find_rig(recipe, &spec, &rig, error, cap)) return -1;
    if (rig->state == MECH_UNIT_PREPARING || rig->state == MECH_UNIT_LOADING || rig->state == MECH_UNIT_READY) return 0;
    if (rig->state != MECH_UNIT_IDLE) {
        if (error && cap) snprintf(error, cap, "Release the previous %s resource lease before retrying", spec->name);
        return -1;
    }
    MechUnitPreparation *prep = &rig->preparation;
    prep->spec = spec;
    if (!mech_unit_engine_source(spec->source_slot, &prep->source)) {
        if (error && cap) {
            snprintf(error, cap, "Original %s payload not captured; the source may already have been loaded before initialization", spec->name);
        }
        return -1;
    }
    if (!stream_path(prep->source.stream_path, prep->stream_file, ARRAYSIZE(prep->stream_file))) {
        if (error && cap) snprintf(error, cap, "Invalid %s stream descriptor or installation location", spec->name);
        return -1;
    }
    if (spec->has_arm &&
        (!bundle_path(MECH_ARM_BUNDLE, prep->arm_file, ARRAYSIZE(prep->arm_file)) ||
         !stream_path(MECH_ARM_STREAM_PATH, prep->arm_stream_file, ARRAYSIZE(prep->arm_stream_file)))) {
        message(error, cap, "Cannot resolve the supported stock dozer arm bundle and stream paths");
        return -1;
    }
    if (spec->has_materials && !mech_unit_material_source_init(&prep->material_source, error, cap)) return -1;
    rig->worker = CreateThread(NULL, 0, prepare_worker, prep, 0, NULL);
    if (!rig->worker) {
        if (error && cap) snprintf(error, cap, "Cannot start the %s preparation worker", spec->name);
        return -1;
    }
    rig->state = MECH_UNIT_PREPARING;
    return 0;
}

int32_t MechRuntime_UnitPoll(const char *recipe, char *error, size_t cap) {
    if (!require_owner(error, cap)) return -1;
    const MechRigSpec *spec;
    MechRigRuntime *rig;
    if (!find_rig(recipe, &spec, &rig, error, cap)) return -1;
    if (rig->state == MECH_UNIT_READY) return 1;
    if (rig->state == MECH_UNIT_FAILED) {
        message(error, cap, rig->failure);
        return -1;
    }
    if (rig->state == MECH_UNIT_PREPARING) {
        int status = join_rig(spec, rig, error, cap);
        if (status != 0) return status == 1 ? 0 : -1;
        for (uint8_t i = 0; i < spec->unit_count; ++i) {
            if (!rig->preparation.result[i].data) {
                if (rig->preparation.error[0]) {
                    message(rig->failure, sizeof(rig->failure), rig->preparation.error);
                } else {
                    snprintf(rig->failure, sizeof(rig->failure), "%s preparation produced no unit", spec->name);
                }
                goto failed;
            }
        }
        rig->state = MECH_UNIT_LOADING;
    }
    if (rig->state == MECH_UNIT_LOADING) {
        if (spec->has_materials && rig->progress[0] == UNIT_UNSUBMITTED) {
            int materials = mech_unit_engine_material_poll(&rig->preparation.materials, rig->failure, sizeof(rig->failure));
            if (materials < 0) goto failed;
            if (materials == 0) return 0;
        }
        for (uint8_t i = 0; i < spec->unit_count; ++i) {
            const MechDerivedUnit unit = spec->units[i];
            if (rig->progress[i] == UNIT_UNSUBMITTED) {
                const MechRigidUnitResult *result = &rig->preparation.result[i];
                if (!mech_unit_engine_submit(unit, result->data, result->size, spec->has_materials, rig->failure, sizeof(rig->failure))) {
                    goto failed;
                }
                rig->progress[i] = UNIT_SUBMITTED;
            }
            if (rig->progress[i] == UNIT_SUBMITTED) {
                int status = mech_unit_engine_ready(unit, rig->failure, sizeof(rig->failure));
                if (status < 0) goto failed;
                if (status == 0) return 0;
                rig->progress[i] = UNIT_FINALIZED;
            }
        }
        rig->state = MECH_UNIT_READY;
        return 1;
    }
    if (error && cap) snprintf(error, cap, "No active %s preparation request", spec->name);
    return -1;
failed:
    rig->state = MECH_UNIT_FAILED;
    message(error, cap, rig->failure);
    return -1;
}

/* Retire in reverse dependency order, one resource per update. */
static int release_step(const MechRigSpec *spec, MechRigRuntime *rig, char *error, size_t cap) {
    for (int i = (int)spec->unit_count - 1; i >= 0; --i) {
        if (rig->progress[i] == UNIT_UNSUBMITTED) continue;
        int status = mech_unit_engine_drop(spec->units[i], error, cap);
        if (status < 0) return -1;
        if (status == 1) rig->progress[i] = UNIT_UNSUBMITTED;
        return 1;
    }
    if (spec->has_materials) {
        int materials = mech_unit_engine_material_drop(&rig->preparation.materials, error, cap);
        if (materials <= 0) return materials < 0 ? -1 : 1;
        mech_unit_material_pack_free(&rig->preparation.materials);
    }
    for (uint8_t i = 0; i < spec->unit_count; ++i) {
        MechRigidUnit_Free(&rig->preparation.result[i]);
    }
    memset(&rig->preparation, 0, sizeof(rig->preparation));
    rig->failure[0] = '\0';
    rig->state = MECH_UNIT_IDLE;
    return 0;
}

int32_t MechRuntime_UnitRelease(const char *recipe, char *error, size_t cap) {
    if (!require_owner(error, cap)) return -1;
    const MechRigSpec *spec;
    MechRigRuntime *rig;
    if (!find_rig(recipe, &spec, &rig, error, cap)) return -1;
    if (rig->state == MECH_UNIT_IDLE) return 0;
    rig->state = MECH_UNIT_RELEASING;
    int status = join_rig(spec, rig, error, cap);
    return status == 0 ? release_step(spec, rig, error, cap) : status;
}

int32_t MechRuntime_UnitReleaseSync(const char *recipe, char *error, size_t cap) {
    if (!require_owner(error, cap)) return -1;
    const MechRigSpec *spec;
    MechRigRuntime *rig;
    if (!find_rig(recipe, &spec, &rig, error, cap)) return -1;
    if (rig->state == MECH_UNIT_IDLE) return 0;
    rig->state = MECH_UNIT_RELEASING;
    if (rig->worker) {
        const DWORD wait = WaitForSingleObject(rig->worker, 5000);
        if (wait != WAIT_OBJECT_0) {
            if (error && cap) {
                snprintf(error, cap, wait == WAIT_TIMEOUT ? "Timed out waiting for the %s preparation worker at exit"
                                                          : "Unable to wait for the %s preparation worker at exit", spec->name);
            }
            return -1;
        }
    }
    if (join_rig(spec, rig, error, cap) != 0) return -1;
    int status;
    do {
        status = release_step(spec, rig, error, cap);
    } while (status == 1);
    return status;
}
