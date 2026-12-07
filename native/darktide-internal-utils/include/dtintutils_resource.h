#ifndef DTINTUTILS_RESOURCE_H
#define DTINTUTILS_RESOURCE_H

#include "dtintutils.h"

#ifdef __cplusplus
extern "C" {
#endif

#define DTINTUTILS_RESOURCE_MIN_STREAM_PATH_SIZE 23u

typedef struct DtIntUtilsResourceTypeLayout {
    uint32_t type_count_offset;
    uint32_t type_data_offset;
    uint32_t record_size;
} DtIntUtilsResourceTypeLayout;

typedef struct DtIntUtilsResourceQueueReadShape {
    uint32_t package_id_offset;
    uint32_t type_hash_offset;
    uint32_t name_hash_offset;
    uint32_t data_offset;
    uint32_t size_offset;
    uint32_t handle_offset;
    uint32_t io_loader_offset;
    uint32_t input_queue_offset;
    uint32_t worker_allocate_slot;
    uint32_t io_open_slot;
    uint32_t io_size_slot;
} DtIntUtilsResourceQueueReadShape;

typedef struct DtIntUtilsResourceStreamRequestShape {
    uint32_t flag_offset;
    uint32_t location_offset;
    uint32_t path_size;
    uint32_t range_offset;
    uint32_t location_size;
} DtIntUtilsResourceStreamRequestShape;

typedef struct DtIntUtilsResourceOpenStreamShape {
    const uint8_t *helper;
    void **file_system_slot;
    uint32_t loader_offset;
    uint32_t loader_subobject_offset;
    uint32_t file_open_mode;
    uint32_t path_size;
    uint32_t range_offset;
    uint32_t handle_offset;
} DtIntUtilsResourceOpenStreamShape;

typedef struct DtIntUtilsResourceWorkerAllocation {
    void *data;
    /* queue_read reserves 0x20 bytes for this allocator result and consumes the first pointer. */
    uint64_t opaque[3];
} DtIntUtilsResourceWorkerAllocation;

#if !defined(__cplusplus)
_Static_assert(sizeof(DtIntUtilsResourceWorkerAllocation) == 0x20,
               "worker allocation result ABI changed");
#endif

uint64_t dtintutils_stingray_hash64(const void *data, size_t size);

int dtintutils_resource_analyze_type_layout(
    const DtIntUtilsModule *module,
    const DtIntUtilsFunction *function,
    DtIntUtilsResourceTypeLayout *layout,
    const uint8_t **lookup_helper,
    char *error,
    size_t error_size
);

int dtintutils_resource_analyze_lookup_shape(
    const DtIntUtilsFunction *function,
    const DtIntUtilsResourceTypeLayout *layout,
    uint32_t *user_data_offset,
    uint32_t *callback_offset,
    char *error,
    size_t error_size
);

int dtintutils_resource_locate_manager_slot(
    const DtIntUtilsModule *module,
    const DtIntUtilsFunction *registration_function,
    void ***slot,
    char *error,
    size_t error_size
);

int dtintutils_resource_find_type_record(
    void *const *resource_manager_slot,
    const DtIntUtilsResourceTypeLayout *type_layout,
    uint64_t requested_type_hash,
    const char *type_name,
    uint8_t **result,
    char *error,
    size_t error_size
);

int dtintutils_resource_validate_type(
    void *const *resource_manager_slot,
    const DtIntUtilsResourceTypeLayout *type_layout,
    uint64_t requested_type_hash,
    const char *type_name,
    char *error,
    size_t error_size
);

int dtintutils_resource_locate_queue_push(
    const DtIntUtilsModule *module,
    const DtIntUtilsFunction *queue_request,
    const DtIntUtilsFunction *input_transfer,
    const uint8_t **queue_push,
    uint32_t *request_size,
    char *error,
    size_t error_size
);

int dtintutils_resource_analyze_input_queue_offset(
    const DtIntUtilsFunction *queue_request,
    const uint8_t *queue_push,
    uint32_t *input_queue_offset,
    char *error,
    size_t error_size
);

int dtintutils_resource_validate_queue_read_shape(
    const DtIntUtilsFunction *queue_read,
    uint32_t request_size,
    DtIntUtilsResourceQueueReadShape *shape,
    char *error,
    size_t error_size
);

int dtintutils_resource_analyze_stream_location_shape(
    const DtIntUtilsFunction *queue_request,
    const DtIntUtilsFunction *callback_process,
    uint32_t request_size,
    DtIntUtilsResourceStreamRequestShape *shape,
    char *error,
    size_t error_size
);

int dtintutils_resource_analyze_open_stream(
    const DtIntUtilsModule *module,
    const DtIntUtilsFunction *function,
    DtIntUtilsResourceOpenStreamShape *shape,
    char *error,
    size_t error_size
);

int dtintutils_resource_analyze_path_join_call(
    const DtIntUtilsModule *module,
    const DtIntUtilsFunction *function,
    const uint8_t **target,
    char *error,
    size_t error_size
);

#ifdef __cplusplus
}
#endif

#endif
