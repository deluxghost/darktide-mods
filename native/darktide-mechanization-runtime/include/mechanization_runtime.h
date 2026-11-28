#ifndef MECHANIZATION_RUNTIME_H
#define MECHANIZATION_RUNTIME_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define MECH_RUNTIME_ABI_VERSION 1u

typedef enum MechRuntime_FilterState {
    MECH_FILTER_STATE_UNKNOWN = 0,
    MECH_FILTER_STATE_ARMED = 1,
    MECH_FILTER_STATE_CLAIMED = 2,
    MECH_FILTER_STATE_APPLIED = 3,
    MECH_FILTER_STATE_FAILED = 4,
    MECH_FILTER_STATE_CANCELLED = 5
} MechRuntime_FilterState;

typedef struct MechRuntime_ResourceKey {
    uint64_t type_hash;
    uint64_t name_hash;
} MechRuntime_ResourceKey;

typedef struct MechRuntime_FilterInfo {
    uint32_t state;
    uint32_t batches;
    uint32_t original_count;
    uint32_t kept_count;
} MechRuntime_FilterInfo;

__declspec(dllexport) uint32_t MechRuntime_AbiVersion(void);

__declspec(dllexport) int32_t MechRuntime_Initialize(
    char *error,
    size_t error_capacity
);

__declspec(dllexport) int32_t MechRuntime_FilterAttach(
    const void *package_userdata,
    const char *package_name,
    const MechRuntime_ResourceKey *allowlist,
    uint32_t allowlist_count,
    uint64_t *out_ticket,
    char *error,
    size_t error_capacity
);

__declspec(dllexport) int32_t MechRuntime_FilterPoll(
    uint64_t ticket,
    MechRuntime_FilterInfo *out_info,
    char *error,
    size_t error_capacity
);

__declspec(dllexport) int32_t MechRuntime_FilterDetach(
    uint64_t ticket,
    char *error,
    size_t error_capacity
);

#ifdef __cplusplus
}
#endif

#endif
