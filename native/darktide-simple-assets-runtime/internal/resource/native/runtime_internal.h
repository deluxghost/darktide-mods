#ifndef SIMPLE_ASSETS_RESOURCE_RUNTIME_INTERNAL_H
#define SIMPLE_ASSETS_RESOURCE_RUNTIME_INTERNAL_H

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif

#include <windows.h>

#include <stddef.h>
#include <stdint.h>

#include "dtintutils_resource.h"

#define SA_ARRAY_COUNT(values) (sizeof(values) / sizeof((values)[0]))

#define SA_MAX_STREAM_PATH 4096
#define SA_STREAM_IDENTITY_SIZE DTINTUTILS_RESOURCE_MIN_STREAM_PATH_SIZE

typedef DtIntUtilsModule SaImage;
typedef DtIntUtilsFunction SaFunction;
typedef DtIntUtilsResourceTypeLayout SaTypeLayout;
typedef DtIntUtilsResourceQueueReadShape SaQueueReadShape;
typedef DtIntUtilsResourceStreamRequestShape SaStreamRequestShape;
typedef DtIntUtilsResourceOpenStreamShape SaOpenStreamShape;
typedef DtIntUtilsResourceWorkerAllocation SaWorkerAllocation;

typedef struct {
    uint8_t *load;
    uint8_t *get_raw_resource;
    uint8_t *queue_push;
    uint32_t queue_request_size;
    void **resource_manager_slot;
    void **file_system_slot;
    uint8_t *file_open;
    uint32_t loader_offset;
    uint32_t loader_subobject_offset;
    uint32_t file_open_mode;
    uint32_t stream_path_size;
    uint32_t stream_range_offset;
    uint32_t stream_handle_offset;
    uint32_t resource_lookup_user_data_offset;
    uint32_t resource_lookup_callback_offset;
    SaTypeLayout type_layout;
    SaQueueReadShape queue_shape;
    SaStreamRequestShape stream_request_shape;
} SaEngineApi;

typedef void (*SaLoadFn)(void *, uint32_t, const uint64_t *, const uint64_t *, void *, uint8_t, uint8_t);
typedef void *(*SaGetRawResourceFn)(void *, const uint64_t *, const uint64_t *);
typedef void *(*SaOpenStreamFn)(void *, void *, const uint64_t *, const uint64_t *, uint32_t);
typedef int (*SaFileOpenFn)(void *, uint8_t, void *, void *);
typedef uint32_t (*SaQueueRequestFn)(void *, void *);
typedef void (*SaQueuePushFn)(void *, const void *);
typedef void (*SaWorkerAllocateFn)(void *, SaWorkerAllocation *, uint64_t, uint64_t);
typedef uint64_t (*SaIoOpenFn)(void *, const char *, uint64_t, uint64_t, uint32_t, void *, uint8_t);
typedef uint64_t (*SaIoSizeFn)(void *, uint64_t);
typedef void (*SaResourceLookupFn)(void *, void *, void *);

extern SaEngineApi g_engine;
extern SaImage g_image;
extern DtIntUtilsHook g_queue_request_hook_state;

void sa_set_error(char *buffer, size_t buffer_size, const char *format, ...);
uint64_t sa_resource_hash(const void *data, size_t size);
int sa_ensure_resource_runtime(char *error, size_t error_size);

int sa_finalize_external_resource(
    uint64_t type_hash,
    void *raw_resource,
    char *error,
    size_t error_size
);

int sa_replace_resource(
    const char *resource_type,
    const char *target_resource_name,
    const char *source_resource_name,
    char *error,
    size_t error_size
);

enum {
    SA_BETA_QUEUE_ENTRY_SIZE = 20,
    SA_BETA_GET_RAW_ENTRY_SIZE = 15,
    SA_BETA_CALLBACK_ENTRY_SIZE = 7,
    SA_BETA_REQUEST_CONTEXT = 0x18,
    SA_BETA_REQUEST_CANCELLED = 0x84,
};
extern const DtIntUtilsPatternByte sa_beta_queue_entry[SA_BETA_QUEUE_ENTRY_SIZE];
extern const DtIntUtilsPatternByte sa_beta_get_raw_entry[SA_BETA_GET_RAW_ENTRY_SIZE];
extern const DtIntUtilsPatternByte sa_beta_callback_entry[SA_BETA_CALLBACK_ENTRY_SIZE];
int sa_make_bundle_relative_path(const char *absolute_path, char *relative_path, size_t capacity);
uint32_t sa_queue_request_hook(void *worker, void *request);
int sa_validate_resource_data(
    const char *resource_type,
    const void *data,
    size_t data_size,
    char *error,
    size_t error_size
);
int sa_validate_texture_data(
    const void *data,
    size_t data_size,
    char *error,
    size_t error_size
);
int sa_ensure_stream_runtime(char *error, size_t error_size);
int sa_load_external_resource(
    const char *resource_type,
    const char *resource_name,
    const char *file_path,
    const char *io_carrier_path,
    const void *resource_data,
    size_t resource_data_size,
    const char *stream_path,
    uint64_t stream_range,
    char *error_buffer,
    size_t error_buffer_size
);

int sa_find_resource_data(
    uint64_t type_hash,
    uint64_t resource_hash,
    char *io_path,
    size_t io_path_size,
    const uint8_t **resource_data,
    size_t *resource_data_size
);
int sa_find_resource_stream(
    uint64_t type_hash,
    uint64_t resource_hash,
    char *path,
    size_t path_size,
    uint64_t *range
);
int sa_format_resource_stream_identity(
    uint64_t type_hash,
    uint64_t resource_hash,
    char *identity,
    size_t identity_size
);
int sa_resolve_resource_stream_identity(
    const char *identity,
    char *path,
    size_t path_size
);
int sa_is_resource_stream_path(const char *path);
int sa_register_resource_mapping(
    uint64_t type_hash,
    uint64_t resource_hash,
    const char *type_name,
    const char *resource_name,
    const char *file_path,
    const char *io_path,
    const void *resource_data,
    size_t resource_data_size,
    const char *stream_path,
    uint64_t stream_range,
    int *already_registered,
    char *error,
    size_t error_size
);
int sa_check_resource_mapping(
    uint64_t type_hash,
    uint64_t resource_hash,
    const char *type_name,
    const char *resource_name,
    const char *file_path,
    const char *io_path,
    const void *resource_data,
    size_t resource_data_size,
    const char *stream_path,
    uint64_t stream_range,
    int *registered,
    char *error,
    size_t error_size
);
int sa_resource_mapping_state(
    uint64_t type_hash,
    uint64_t resource_hash,
    const char *type_name,
    const char *resource_name,
    int *state,
    char *error,
    size_t error_size
);
int sa_begin_resource_finalization(
    uint64_t type_hash,
    uint64_t resource_hash,
    int *acquired,
    char *error,
    size_t error_size
);
void sa_mark_resource_ready(uint64_t type_hash, uint64_t resource_hash);
void sa_fail_resource(uint64_t type_hash, uint64_t resource_hash, const char *format, ...);

#endif
