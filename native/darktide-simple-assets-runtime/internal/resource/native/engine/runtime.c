#include "../runtime_internal.h"
#include "../runtime_windows.h"

#include <stdarg.h>
#include <stdio.h>
#include <string.h>

SaEngineApi g_engine;
SaImage g_image;
DtIntUtilsHook g_queue_request_hook_state;

static INIT_ONCE g_initialize_once = INIT_ONCE_STATIC_INIT;
static char g_initialize_error[1024];

void sa_set_error(char *buffer, size_t buffer_size, const char *format, ...) {
    va_list arguments;

    if (buffer == NULL || buffer_size == 0) {
        return;
    }

    va_start(arguments, format);
    vsnprintf(buffer, buffer_size, format, arguments);
    va_end(arguments);
    buffer[buffer_size - 1] = '\0';
}

const DtIntUtilsPatternByte sa_beta_queue_entry[SA_BETA_QUEUE_ENTRY_SIZE] = {
    {0x48,0},{0x8b,0},{0xc4,0},{0x55,0},{0x41,0},{0x56,0},
    {0x48,0},{0x8d,0},{0xa8,0},{0x58,0},{0xfe,0},{0xff,0},{0xff,0},
    {0x48,0},{0x81,0},{0xec,0},{0x98,0},{0x02,0},{0x00,0},{0x00,0},
};

const DtIntUtilsPatternByte sa_beta_get_raw_entry[SA_BETA_GET_RAW_ENTRY_SIZE] = {
    {0x48,0},{0x89,0},{0x5c,0},{0x24,0},{0x08,0},
    {0x48,0},{0x89,0},{0x6c,0},{0x24,0},{0x10,0},
    {0x48,0},{0x89,0},{0x74,0},{0x24,0},{0x18,0},
};

const DtIntUtilsPatternByte sa_beta_callback_entry[SA_BETA_CALLBACK_ENTRY_SIZE] = {
    {0x48,0},{0x8b,0},{0xc4,0},{0x4c,0},{0x89,0},{0x40,0},{0x18,0},
};

static int sa_verify_beta_queue_layout(const SaQueueReadShape *s, uint32_t request_size) {
    return request_size == 0xd0 &&
        s->package_id_offset == 4 && s->type_hash_offset == 8 && s->name_hash_offset == 0x10 &&
        s->data_offset == 0xa0 && s->size_offset == 0xa8 && s->handle_offset == 0xb8 &&
        s->io_loader_offset == 0x228 && s->input_queue_offset == 0x180 &&
        s->worker_allocate_slot == 0x80 && s->io_open_slot == 8 && s->io_size_slot == 0x20;
}

uint64_t sa_resource_hash(const void *data, size_t size) {
    return dtintutils_stingray_hash64(data, size);
}

static BOOL CALLBACK sa_initialize_engine(PINIT_ONCE once, PVOID parameter, PVOID *context) {
    enum {
        SA_FUNCTION_LOAD,
        SA_FUNCTION_GET_RAW_RESOURCE,
        SA_FUNCTION_QUEUE_REQUEST,
        SA_FUNCTION_QUEUE_READ,
        SA_FUNCTION_INPUT_TRANSFER,
        SA_FUNCTION_SLUG_REGISTRATION,
        SA_FUNCTION_RESOURCE_LOOKUP,
        SA_FUNCTION_COUNT
    };
    static const char *const function_anchors[SA_FUNCTION_COUNT] = {
        "stingray::ResourceManager::load",
        "stingray::ResourceManager::get_raw_resource",
        "queue_request",
        "queue_read",
        "stingray::ResourceLoader::input_thread_transfer_request_to_callback_thread",
        "slug_album",
        "stingray::ResourceManager::resource_lookup",
    };
    SaImage image;
    SaFunction functions[SA_FUNCTION_COUNT], queue_body, raw_body;
    SaTypeLayout load_layout;
    SaTypeLayout raw_layout;
    const uint8_t *load_lookup_helper;
    const uint8_t *raw_lookup_helper;
    const uint8_t *queue_push;
    uint32_t request_size;
    uint64_t slug_type_hash;
    DtIntUtilsEntrySnapshot queue_snapshot;
    DtIntUtilsEntrySnapshot raw_snapshot;
    HMODULE pin;

    (void)once;
    (void)parameter;
    (void)context;
    g_initialize_error[0] = '\0';

    slug_type_hash = sa_resource_hash("slug", 4);
    if (!dtintutils_module_init_current(&image, g_initialize_error, sizeof(g_initialize_error)) ||
        !dtintutils_find_unique_functions_by_exact_strings(
            &image, function_anchors, functions, SA_FUNCTION_COUNT,
            g_initialize_error, sizeof(g_initialize_error))) {
        return TRUE;
    }
    if (!dtintutils_hook_snapshot_entry(
            functions[SA_FUNCTION_GET_RAW_RESOURCE].start,
            functions[SA_FUNCTION_GET_RAW_RESOURCE].size,
            sa_beta_get_raw_entry, SA_ARRAY_COUNT(sa_beta_get_raw_entry), &raw_snapshot) ||
        !dtintutils_function_body_after_snapshot(
            &functions[SA_FUNCTION_GET_RAW_RESOURCE], &raw_snapshot, &raw_body)) {
        sa_set_error(g_initialize_error, sizeof(g_initialize_error),
                     "get_raw_resource has neither the verified entry nor a recognized chainable detour");
        return TRUE;
    }
    if (!dtintutils_resource_analyze_type_layout(
            &image, &functions[SA_FUNCTION_LOAD], &load_layout, &load_lookup_helper,
            g_initialize_error, sizeof(g_initialize_error)) ||
        !dtintutils_resource_analyze_type_layout(
            &image, &raw_body, &raw_layout, &raw_lookup_helper,
            g_initialize_error, sizeof(g_initialize_error))) {
        return TRUE;
    }

    if (memcmp(&load_layout, &raw_layout, sizeof(load_layout)) != 0 ||
        load_lookup_helper != raw_lookup_helper) {
        sa_set_error(g_initialize_error, sizeof(g_initialize_error),
                     "load and get_raw_resource derive different ResourceManager type lookup structures");
        return TRUE;
    }
    if (!dtintutils_resource_analyze_lookup_shape(
            &functions[SA_FUNCTION_RESOURCE_LOOKUP], &load_layout,
            &g_engine.resource_lookup_user_data_offset,
            &g_engine.resource_lookup_callback_offset,
            g_initialize_error, sizeof(g_initialize_error))) {
        return TRUE;
    }
    if (!dtintutils_hook_snapshot_entry(
            functions[SA_FUNCTION_QUEUE_REQUEST].start,
            functions[SA_FUNCTION_QUEUE_REQUEST].size,
            sa_beta_queue_entry, SA_ARRAY_COUNT(sa_beta_queue_entry), &queue_snapshot) ||
        !dtintutils_function_body_after_snapshot(
            &functions[SA_FUNCTION_QUEUE_REQUEST], &queue_snapshot, &queue_body)) {
        sa_set_error(g_initialize_error, sizeof(g_initialize_error),
                     "queue_request has neither the verified entry nor a recognized chainable detour with an intact tail");
        return TRUE;
    }
    if (!dtintutils_resource_locate_queue_push(&image, &queue_body,
                                               &functions[SA_FUNCTION_INPUT_TRANSFER],
                                               &queue_push, &request_size,
                                               g_initialize_error, sizeof(g_initialize_error)) ||
        !dtintutils_resource_validate_queue_read_shape(
            &functions[SA_FUNCTION_QUEUE_READ], request_size, &g_engine.queue_shape,
            g_initialize_error, sizeof(g_initialize_error)) ||
        !dtintutils_resource_analyze_input_queue_offset(&queue_body, queue_push,
                                                        &g_engine.queue_shape.input_queue_offset,
                                                        g_initialize_error, sizeof(g_initialize_error)) ||
        !dtintutils_resource_locate_manager_slot(&image, &functions[SA_FUNCTION_SLUG_REGISTRATION],
                                                 &g_engine.resource_manager_slot,
                                                 g_initialize_error, sizeof(g_initialize_error))) {
        return TRUE;
    }

    if (!sa_verify_beta_queue_layout(&g_engine.queue_shape, request_size) ||
        load_layout.type_count_offset != 0xa0 || load_layout.type_data_offset != 0xa8 ||
        load_layout.record_size != 0xd8 || g_engine.resource_lookup_user_data_offset != 8 ||
        g_engine.resource_lookup_callback_offset != 0x48) {
        sa_set_error(g_initialize_error, sizeof(g_initialize_error),
                     "resource loader layout differs from the verified test build");
        return TRUE;
    }

    g_engine.load = functions[SA_FUNCTION_LOAD].start;
    g_engine.get_raw_resource = functions[SA_FUNCTION_GET_RAW_RESOURCE].start;
    g_engine.queue_push = (uint8_t *)queue_push;
    g_engine.queue_request_size = request_size;
    g_engine.type_layout = load_layout;
    g_image = image;
    g_image.text = dtintutils_section(&g_image, ".text");

    {
        const DtIntUtilsHookRequest hook_request = {
            &g_queue_request_hook_state,
            functions[SA_FUNCTION_QUEUE_REQUEST].start,
            (void *)sa_queue_request_hook,
            queue_snapshot.expected,
            queue_snapshot.expected_size,
        };

        if (!dtintutils_resource_validate_type(
                g_engine.resource_manager_slot, &g_engine.type_layout,
                slug_type_hash, "slug", g_initialize_error, sizeof(g_initialize_error))) {
            return TRUE;
        }
        if (!GetModuleHandleExW(
                GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                (LPCWSTR)(uintptr_t)&sa_queue_request_hook, &pin)) {
            sa_set_error(g_initialize_error, sizeof(g_initialize_error),
                         "Could not pin the resource runtime module for its process-lifetime hooks");
            return TRUE;
        }
        if (!dtintutils_hooks_install_chainable(
                &hook_request, 1, g_initialize_error, sizeof(g_initialize_error))) {
            return TRUE;
        }
    }

    return TRUE;
}

int sa_ensure_resource_runtime(char *error, size_t error_size) {
    if (!InitOnceExecuteOnce(&g_initialize_once, sa_initialize_engine, NULL, NULL)) {
        sa_set_error(error, error_size, "InitOnceExecuteOnce failed with Win32 error %lu", GetLastError());
        return 0;
    }
    if (g_initialize_error[0] != '\0' || g_queue_request_hook_state.trampoline == NULL ||
        !g_queue_request_hook_state.active) {
        sa_set_error(error, error_size, "%s",
                     g_initialize_error[0] != '\0' ? g_initialize_error : "resource runtime initialization failed");
        return 0;
    }
    return 1;
}
