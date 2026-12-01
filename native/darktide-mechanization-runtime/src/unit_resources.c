#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#include "mechanization_runtime.h"
#include "unit_resources.h"
#include "recipes/dozer_lit_recipe.h"
#include "recipes/dozer_arm_recipe.h"

#define MECH_ARM_BUNDLE "4b52c8429d3d7b2e"
#define MECH_ARM_STREAM_PATH "data/b5/b5e05f7eb20040f3.stream"

uint64_t sa_resource_hash(const void *data, size_t size);

typedef struct MechUnitPreparation {
    MechUnitSource source;
    MechRigidUnitResult result[MECH_DOZER_UNIT_COUNT];
    MechUnitMaterialPack materials;
    MechUnitMaterialSource material_source;
    wchar_t stream_file[4096];
    wchar_t arm_file[4096], arm_stream_file[4096];
    char error[512];
} MechUnitPreparation;

static DWORD owner_thread;
static uint32_t state;
static HANDLE worker;
static MechUnitPreparation preparation;
enum { UNIT_UNSUBMITTED, UNIT_SUBMITTED, UNIT_FINALIZED };
static uint8_t progress[MECH_DOZER_UNIT_COUNT];
static char failure[512];

static void message(char *error, size_t cap, const char *text) {
    if (error && cap) snprintf(error, cap, "%s", text);
}

static int require_owner(char *error, size_t cap) {
    if (owner_thread != 0 && owner_thread == GetCurrentThreadId()) return 1;
    message(error, cap, "Dozer resources must run on the initializing Lua thread");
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
    enum { CHUNK_SIZE = 0x80000, FIRST_BYTE = 0x55dc8, ARM_SIZE = 216743, BUNDLE_SIZE = 160097021 };
    /* F8 v3 stock bundle: raw Oodle ranges for chunks 491 and 492.
     * FIRST_BYTE is relative to the first decoded chunk. */
    static const struct { uint32_t offset, size; uint64_t hash; } chunks[] = {
        {0x06cfdc60, 236792, UINT64_C(0xf942b63f8ff54f50)},
        {0x06d37960, 221144, UINT64_C(0x7a7740db7f6cc871)},
    };
    HANDLE file = CreateFileW(work->arm_file, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_FLAG_RANDOM_ACCESS, NULL);
    if (file == INVALID_HANDLE_VALUE) return NULL;
    LARGE_INTEGER extent;
    uint8_t *packed = NULL, *decoded = NULL, *payload = NULL;
    int ok = 0;
    if (mech_dozer_arm_recipe.payload_size != ARM_SIZE || !GetFileSizeEx(file, &extent) || extent.QuadPart != BUNDLE_SIZE ||
        !(packed = malloc(chunks[0].size)) || !(decoded = malloc(CHUNK_SIZE)) || !(payload = malloc(ARM_SIZE))) goto done;
    size_t written = 0;
    for (size_t i = 0; i < sizeof(chunks) / sizeof(*chunks); ++i) {
        LARGE_INTEGER start;
        start.QuadPart = chunks[i].offset;
        DWORD read = 0;
        if (chunks[i].size > chunks[0].size || !SetFilePointerEx(file, start, NULL, FILE_BEGIN) ||
            !ReadFile(file, packed, chunks[i].size, &read, NULL) || read != chunks[i].size ||
            sa_resource_hash(packed, read) != chunks[i].hash ||
            work->material_source.decode(packed, read, decoded, CHUNK_SIZE, 1, 0, 0,
                NULL, 0, NULL, NULL, NULL, 0, 3) != CHUNK_SIZE) goto done;
        const size_t skip = i == 0 ? FIRST_BYTE : 0;
        size_t take = CHUNK_SIZE - skip;
        if (take > ARM_SIZE - written) take = ARM_SIZE - written;
        memcpy(payload + written, decoded + skip, take);
        written += take;
    }
    ok = written == ARM_SIZE && sa_resource_hash(payload, ARM_SIZE) == mech_dozer_arm_recipe.payload_hash;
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

static int prepare_arm(MechUnitPreparation *work) {
    uint8_t *payload = read_arm_payload(work);
    uint8_t *stream = read_arm_file(work->arm_stream_file, mech_dozer_arm_recipe.stream_size);
    int ok = 0;
    if (payload && stream) {
        ok = MechRigidUnit_Prepare(payload, mech_dozer_arm_recipe.payload_size, stream, mech_dozer_arm_recipe.stream_size,
            &mech_dozer_arm_recipe, &work->result[MECH_DOZER_ARM], work->error, sizeof(work->error));
    } else {
        message(work->error, sizeof(work->error), "Stock dozer arm payload or stream is missing or has a different size");
    }
    free(stream);
    free(payload);
    return ok;
}

static DWORD WINAPI prepare_worker(void *arg) {
    MechUnitPreparation *work = arg;
    if (!prepare_arm(work) ||
        !mech_unit_material_pack_generate(&work->material_source, &work->materials, work->error, sizeof(work->error))) return 0;
    HANDLE file = CreateFileW(work->stream_file, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
        NULL, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, NULL);
    if (file == INVALID_HANDLE_VALUE) {
        snprintf(work->error, sizeof(work->error), "Cannot open original dozer stream (Win32 %lu)", (unsigned long)GetLastError());
        return 0;
    }
    LARGE_INTEGER length, start = {0};
    start.QuadPart = (uint32_t)work->source.stream_range;
    uint64_t range = (uint32_t)(work->source.stream_range >> 32);
    if (!GetFileSizeEx(file, &length) || length.QuadPart < start.QuadPart) goto invalid;
    const uint64_t available = (uint64_t)(length.QuadPart - start.QuadPart);
    if (range == UINT32_MAX) range = available;
    if (range != mech_dozer_recipe.stream_size || range > available || range > UINT32_MAX ||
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
        &mech_dozer_lit_recipe, &work->result[MECH_DOZER_ROOT], work->error, sizeof(work->error));
    free(bytes);
    return 0;
invalid:
    CloseHandle(file);
    message(work->error, sizeof(work->error), "Original dozer stream range could not be read or has changed");
    return 0;
}

/* The no-wait join establishes publication of the worker's result. */
static int join(char *error, size_t cap) {
    if (!worker) return 0;
    DWORD status = WaitForSingleObject(worker, 0);
    if (status == WAIT_TIMEOUT) return 1;
    if (status != WAIT_OBJECT_0) {
        message(error, cap, "Unable to poll the dozer preparation worker");
        return -1;
    }
    CloseHandle(worker);
    worker = NULL;
    return 0;
}

uint32_t MechRuntime_UnitMaterialAbiVersion(void) {
    return 2;
}

uint32_t MechRuntime_UnitRigAbiVersion(void) {
    return 1;
}

int32_t MechRuntime_UnitInitialize(char *error, size_t cap) {
    if (owner_thread != 0 && !require_owner(error, cap)) return -1;
    if (!mech_unit_engine_initialize(error, cap)) return -1;
    owner_thread = GetCurrentThreadId();
    return 0;
}

int32_t MechRuntime_UnitBegin(char *error, size_t cap) {
    if (!require_owner(error, cap)) return -1;
    if (state == MECH_UNIT_PREPARING || state == MECH_UNIT_LOADING || state == MECH_UNIT_READY) return 0;
    if (state != MECH_UNIT_IDLE) {
        message(error, cap, "Release the previous dozer resource lease before retrying");
        return -1;
    }
    if (!mech_unit_engine_source(&preparation.source)) {
        message(error, cap, "Original dozer payload not captured; the source may already have been loaded before initialization");
        return -1;
    }
    if (!stream_path(preparation.source.stream_path, preparation.stream_file, sizeof(preparation.stream_file) / sizeof(*preparation.stream_file))) {
        message(error, cap, "Invalid dozer stream descriptor or installation location");
        return -1;
    }
    if (!bundle_path(MECH_ARM_BUNDLE, preparation.arm_file, sizeof(preparation.arm_file) / sizeof(*preparation.arm_file)) ||
        !stream_path(MECH_ARM_STREAM_PATH, preparation.arm_stream_file, sizeof(preparation.arm_stream_file) / sizeof(*preparation.arm_stream_file))) {
        message(error, cap, "Cannot resolve the supported stock dozer arm bundle and stream paths");
        return -1;
    }
    if (!mech_unit_material_source_init(&preparation.material_source, error, cap)) return -1;
    worker = CreateThread(NULL, 0, prepare_worker, &preparation, 0, NULL);
    if (!worker) {
        message(error, cap, "Cannot start the dozer preparation worker");
        return -1;
    }
    state = MECH_UNIT_PREPARING;
    return 0;
}

int32_t MechRuntime_UnitPoll(char *error, size_t cap) {
    if (!require_owner(error, cap)) return -1;
    if (state == MECH_UNIT_READY) return 1;
    if (state == MECH_UNIT_FAILED) {
        message(error, cap, failure);
        return -1;
    }
    if (state == MECH_UNIT_PREPARING) {
        int status = join(error, cap);
        if (status != 0) return status == 1 ? 0 : -1;
        if (!preparation.result[MECH_DOZER_ARM].data || !preparation.result[MECH_DOZER_ROOT].data) {
            message(failure, sizeof(failure), preparation.error[0] ? preparation.error : "Dozer preparation produced no unit");
            goto failed;
        }
        state = MECH_UNIT_LOADING;
    }
    if (state == MECH_UNIT_LOADING) {
        if (progress[MECH_DOZER_ARM] == UNIT_UNSUBMITTED) {
            int materials = mech_unit_engine_material_poll(&preparation.materials, failure, sizeof(failure));
            if (materials < 0) goto failed;
            if (materials == 0) return 0;
        }
        /* Finalize the arm before submitting the root. */
        for (MechDozerUnit unit = MECH_DOZER_ARM; unit < MECH_DOZER_UNIT_COUNT; ++unit) {
            if (progress[unit] == UNIT_UNSUBMITTED) {
                const MechRigidUnitResult *result = &preparation.result[unit];
                if (!mech_unit_engine_submit(unit, result->data, result->size, failure, sizeof(failure))) goto failed;
                progress[unit] = UNIT_SUBMITTED;
            }
            if (progress[unit] == UNIT_SUBMITTED) {
                int status = mech_unit_engine_ready(unit, failure, sizeof(failure));
                if (status < 0) goto failed;
                if (status == 0) return 0;
                progress[unit] = UNIT_FINALIZED;
            }
        }
        state = MECH_UNIT_READY;
        return 1;
    }
    message(error, cap, "No active dozer preparation request");
    return -1;
failed:
    state = MECH_UNIT_FAILED;
    message(error, cap, failure);
    return -1;
}

/* Retire in reverse dependency order, one resource per update. */
static int release_step(char *error, size_t cap) {
    for (int unit = MECH_DOZER_ROOT; unit >= MECH_DOZER_ARM; --unit) {
        if (progress[unit] == UNIT_UNSUBMITTED) continue;
        int status = mech_unit_engine_drop((MechDozerUnit)unit, error, cap);
        if (status < 0) return -1;
        if (status == 1) progress[unit] = UNIT_UNSUBMITTED;
        return 1;
    }
    int materials = mech_unit_engine_material_drop(&preparation.materials, error, cap);
    if (materials <= 0) return materials < 0 ? -1 : 1;
    mech_unit_material_pack_free(&preparation.materials);
    for (size_t i = 0; i < MECH_DOZER_UNIT_COUNT; ++i) MechRigidUnit_Free(&preparation.result[i]);
    memset(&preparation, 0, sizeof(preparation));
    failure[0] = '\0';
    state = MECH_UNIT_IDLE;
    return 0;
}

int32_t MechRuntime_UnitRelease(char *error, size_t cap) {
    if (!require_owner(error, cap)) return -1;
    if (state == MECH_UNIT_IDLE) return 0;
    state = MECH_UNIT_RELEASING;
    int status = join(error, cap);
    return status == 0 ? release_step(error, cap) : status;
}

int32_t MechRuntime_UnitReleaseSync(char *error, size_t cap) {
    if (!require_owner(error, cap)) return -1;
    if (state == MECH_UNIT_IDLE) return 0;
    state = MECH_UNIT_RELEASING;
    if (worker) {
        state = MECH_UNIT_RELEASING;
        const DWORD wait = WaitForSingleObject(worker, 5000);
        if (wait != WAIT_OBJECT_0) {
            message(error, cap, wait == WAIT_TIMEOUT ? "Timed out waiting for the dozer preparation worker at exit"
                                                    : "Unable to wait for the dozer preparation worker at exit");
            return -1;
        }
    }
    if (join(error, cap) != 0) return -1;
    int status;
    do {
        status = release_step(error, cap);
    } while (status == 1);
    return status;
}
