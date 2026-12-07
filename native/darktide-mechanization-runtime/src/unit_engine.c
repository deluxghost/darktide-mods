#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>

#include "dtintutils_resource.h"
#include "unit_resources.h"
#include "unit_flush_contract.h"
#include "recipes/dozer_recipe.h"
#include "recipes/demolisher_recipe.h"
#include "recipes/chimera_recipe.h"

typedef void (*MechLoadFn)(void *, uint32_t, const uint64_t *, const uint64_t *, void *, uint8_t, uint8_t);
typedef void *(*MechGetRawResourceFn)(void *, const uint64_t *, const uint64_t *);
typedef uint32_t (*MechQueueRequestFn)(void *, void *);
typedef void (*MechQueuePushFn)(void *, const void *);
typedef void (*MechWorkerAllocateFn)(void *, DtIntUtilsResourceWorkerAllocation *, uint64_t, uint64_t);
typedef uint64_t (*MechIoOpenFn)(void *, const char *, uint64_t, uint64_t, uint32_t, void *, uint8_t);
typedef uint64_t (*MechIoSizeFn)(void *, uint64_t);
typedef void (*MechResourceLookupFn)(void *, void *, void *);
typedef void (*MechCaptureFn)(void *, void *, void *);
typedef void (*MechUnloadFn)(void *, uint32_t, const uint64_t *, const uint64_t *, void *, uint8_t);
typedef void (*MechFlushFn)(void *);
typedef void (*MechIoCloseFn)(void *, uint64_t, void *);

typedef struct MechEngineApi {
    uint8_t *load;
    uint8_t *get_raw_resource;
    uint8_t *queue_push;
    uint32_t queue_request_size;
    void **resource_manager_slot;
    uint32_t resource_lookup_user_data_offset;
    uint32_t resource_lookup_callback_offset;
    DtIntUtilsResourceTypeLayout type_layout;
    DtIntUtilsResourceQueueReadShape queue_shape;
    DtIntUtilsResourceStreamRequestShape stream_request_shape;
} MechEngineApi;

enum {
    MECH_IO_CLOSE_SLOT = 0x18,
    MECH_BETA_REQUEST_CONTEXT = 0x18,
    MECH_REQUEST_DESTRUCTOR = 0x70,
    MECH_BETA_REQUEST_CANCELLED = 0x84,
    MECH_REQUEST_RAW = 0x88
};

/* Shared by unit and material admissions. Negative phases both fail polling,
 * but only CANCEL_QUEUED can be drained and quarantined without a raw object. */
enum {
    MECH_READ_CANCEL_QUEUED = -2, MECH_READ_FAILED = -1
};

static DtIntUtilsModule image;
static MechEngineApi engine;
static DtIntUtilsHook queue_hook, capture_hook;
static MechUnloadFn unload_resource;
static MechFlushFn flush_resources;
static uint64_t unit_type;
static char carrier[256];
static int initialized;

/* Source is single-assignment. Published derived bytes are owned by the
 * lifecycle, which drains both loader lanes before clearing the pointer. */
static MechUnitSource cached_sources[MECH_SOURCE_COUNT];
static volatile LONG capture_states[MECH_SOURCE_COUNT];
typedef struct MechDerivedPublication {
    uint64_t name;
    const uint8_t *data;
    size_t size;
    volatile LONG phase; /* 0 absent, 1 armed, 2 accepted; negative as above */
    const char *read_failure;
    void *manager, *raw;
    uint32_t baseline_refs;
    int finalized, admission_drained, unload_issued, unload_drained, quarantined;
} MechDerivedPublication;

/* Derived units across supported rigs. Every other key stays on the existing
 * queue chain. A cancelled admission can quarantine only its own name. */
static MechDerivedPublication units[MECH_DERIVED_UNIT_COUNT];

static const struct {
    MechSourceSlot slot;
    uint64_t hash;
    const MechRigidUnitRecipe *recipe;
} source_specs[MECH_SOURCE_COUNT] = {
    { MECH_SOURCE_DOZER, MECH_DOZER_SOURCE_HASH, &mech_dozer_recipe },
    { MECH_SOURCE_DEMOLISHER, MECH_DEMOLISHER_SOURCE_HASH, &mech_demolisher_recipe },
    { MECH_SOURCE_CHIMERA, MECH_CHIMERA_SOURCE_HASH, &mech_chimera_recipe },
};

/* Only one pack entry is ever in the loader lanes. Owner bookkeeping is not
 * touched by the hook; its request fields are immutable while armed/draining. */
static uint64_t material_type;
static volatile LONG material_publication;
static volatile LONG64 material_request_name;
static const MechUnitMaterialEntry *material_pending;
static const char *material_read_failure;
static void *material_manager;
static int material_admission_drained, material_unload_drained;
static void *material_raw[MECH_MATERIAL_PACK_MAX_ENTRIES];
static uint32_t materials_loaded;
static volatile LONG material_retirement; /* 0 idle, 1 unload issued, 2 destructor returned */
static volatile LONG64 material_retirement_name;
static void *material_retirement_raw;
static const uint8_t *material_destructor;
static uint64_t material_quarantined;

static void mech_set_error(char *buffer, size_t size, const char *format, ...) {
    if (!buffer || !size) return;
    va_list args;
    va_start(args, format);
    vsnprintf(buffer, size, format, args);
    va_end(args);
    buffer[size - 1] = '\0';
}

static int mech_verify_beta_queue_layout(const DtIntUtilsResourceQueueReadShape *s, uint32_t request_size) {
    return request_size == 0xd0 &&
        s->package_id_offset == 4 && s->type_hash_offset == 8 && s->name_hash_offset == 0x10 &&
        s->data_offset == 0xa0 && s->size_offset == 0xa8 && s->handle_offset == 0xb8 &&
        s->io_loader_offset == 0x228 && s->input_queue_offset == 0x180 &&
        s->worker_allocate_slot == 0x80 && s->io_open_slot == 8 && s->io_size_slot == 0x20;
}

static int exact_count(const DtIntUtilsFunction *function, const char *ida, size_t count, const uint8_t **match) {
    DtIntUtilsPatternByte bytes[DTINTUTILS_MAX_IDA_PATTERN_BYTES];
    size_t length = sizeof(bytes) / sizeof(*bytes);
    return dtintutils_parse_ida_pattern(ida, bytes, &length, NULL, 0) &&
        dtintutils_find_pattern(function->start, function->size, bytes, length, match, match ? count : 0) == count;
}

static const uint8_t *call_at(const uint8_t *site) {
    DtIntUtilsInstruction instruction;
    if (site[0] != 0xe8 || !dtintutils_decode(site, 5, &instruction) ||
        instruction.mnemonic != DTINTUTILS_MNEMONIC_CALL || instruction.length != 5 ||
        instruction.operand_count != 1 || !instruction.operands[0].has_absolute) return NULL;
    const uint8_t *target = (const uint8_t *)(uintptr_t)instruction.operands[0].absolute;
    return dtintutils_is_executable_address(&image, target) ? target : NULL;
}

static int verify_capture(const DtIntUtilsFunction *callback) {
    const DtIntUtilsResourceQueueReadShape *shape = &engine.queue_shape;
    /* Independent callback-side reads, not only the producer's queue layout. */
    return shape->data_offset == 0xa0 && shape->size_offset == 0xa8 &&
        exact_count(callback, "8B 07", 1, NULL) &&
        exact_count(callback, "83 F8 01 0F 85 ?? ?? ?? ??", 1, NULL) &&
        exact_count(callback, "48 8B 8F A0 00 00 00 48 8D 05 ?? ?? ?? ?? 8B 97 A8 00 00 00", 1, NULL) &&
        exact_count(callback, "48 8D 47 24 4C 8B 57 68", 1, NULL) &&
        exact_count(callback, "83 F8 02 0F 85 ?? ?? ?? ??", 1, NULL) &&
        exact_count(callback, "4C 8B 4F 60 4C 8B 47 50 48 8B 97 88 00 00 00 48 8B 4F 78 FF 57 70", 1, NULL) &&
        engine.stream_request_shape.flag_offset == 0x21 && engine.stream_request_shape.location_offset == 0x24 &&
        engine.stream_request_shape.path_size == 0x20 && engine.stream_request_shape.range_offset == 0x44 &&
        engine.stream_request_shape.location_size == 0x28;
}

static int verify_queue_dispatch(const DtIntUtilsFunction *queue, const DtIntUtilsFunction *read) {
    const uint8_t *normal, *context;
    /* Both queue_read paths are inside queue_request. The no-context path
     * dereferences a vanilla bundle provider before it reaches queue_read. */
    return exact_count(queue, "45 33 C0 48 8B D6 49 8B CD E8 ?? ?? ?? ?? 44 8B F0", 1, &normal) &&
        exact_count(queue, "4C 8D 45 B0 C6 46 20 01 48 8B D6 49 8B CD E8 ?? ?? ?? ?? 44 8B F0 48 8D 4D D8", 1, &context) &&
        call_at(normal + 9) == read->start && call_at(context + 14) == read->start &&
        exact_count(queue, "83 F8 01 0F 85 ?? ?? ?? ?? 48 8B 4E 18", 1, NULL) &&
        exact_count(queue, "49 8B 4D 58 4C 8B 46 10 48 8B 56 08 48 8B 01 FF 50 58", 1, NULL);
}

static int verify_cancel_and_close(const DtIntUtilsFunction *queue, const DtIntUtilsFunction *transfer,
    const DtIntUtilsFunction *dispatch, const DtIntUtilsFunction *callback) {
    const uint8_t *branch;
    /* All three stages test request +0x84. A cancelled request reaches the
     * output queue, but skips I/O close and the parse/destroy callback. */
    return exact_count(queue, "44 38 B6 84 00 00 00 0F 85 ?? ?? ?? ??", 1, NULL) &&
        exact_count(transfer, "40 38 AE 84 00 00 00 0F 85 ?? ?? ?? ??", 1, NULL) &&
        exact_count(transfer, "48 8B 8F 28 02 00 00 4C 8B C7 48 8B 96 B8 00 00 00 48 8B 01 FF 50 18", 1, NULL) &&
        exact_count(dispatch, "48 8D 55 B0 48 8B CE 44 38 75 34 75 0E 4C 8D 85 80 00 00 00 E8 ?? ?? ?? ?? EB 05 E8 ?? ?? ?? ??", 1, &branch) &&
        call_at(branch + 20) == callback->start &&
        call_at(branch + 27) && call_at(branch + 27) != callback->start;
}

static int verify_lifecycle(const DtIntUtilsFunction *load, const DtIntUtilsFunction *raw, const DtIntUtilsFunction *unload,
    const DtIntUtilsFunction *flush, const DtIntUtilsFunction *wait, const uint8_t *push) {
    const uint8_t *load_op, *unload_op;
    /* Both operation construction sites must use the queue's independently
     * derived push target. Flush requests and waits on both priority lanes. */
    if (!exact_count(load, "C7 44 24 30 01 00 00 00", 1, &load_op) ||
        !exact_count(unload, "C7 45 30 02 00 00 00 4C 89 A5 90 00 00 00", 1, &unload_op) ||
        (size_t)(load->start + load->size - load_op) < 41 || call_at(load_op + 36) != push ||
        (size_t)(unload->start + unload->size - unload_op) < 32 || call_at(unload_op + 27) != push ||
        !exact_count(unload, "48 89 5C 24 10 4C 89 4C 24 20 4C 89 44 24 18", 1, NULL) ||
        !exact_count(raw, "E8 ?? ?? ?? ?? 48 8B 38", 1, NULL) ||
        !mech_verify_flush(&image, flush, wait->start)) return 0;
    return
        /* Unload producer independently supplies the destructor and raw in
         * the same request fields consumed by op2 in verify_capture. */
        engine.queue_request_size >= MECH_REQUEST_RAW + sizeof(void *) &&
        engine.queue_shape.type_hash_offset == 8 && engine.queue_shape.name_hash_offset == 0x10 &&
        exact_count(unload, "48 8B 00 48 89 85 B8 00 00 00", 1, NULL) &&
        exact_count(unload, "49 8B 46 28 48 89 85 A0 00 00 00", 1, NULL);
}

static int readonly_image(const void *p, size_t size) {
    const DtIntUtilsSection *section = dtintutils_section_for_address(&image, p);
    if (!section || size == 0 || size > section->size ||
        (uintptr_t)p - (uintptr_t)section->start > section->size - size) return 0;
    return (section->characteristics & IMAGE_SCN_MEM_READ) != 0 &&
        (section->characteristics & (IMAGE_SCN_MEM_WRITE | IMAGE_SCN_MEM_EXECUTE)) == 0;
}

static int request_identity(const void *request, uint32_t expected_op, uint64_t expected_type, uint64_t expected_name) {
    if (!request || !dtintutils_is_readable_range(request, engine.queue_request_size)) return 0;
    const uint8_t *p = request;
    uint32_t op;
    uint64_t type, name;
    memcpy(&op, p, sizeof(op));
    if (op != expected_op) return 0;
    memcpy(&type, p + engine.queue_shape.type_hash_offset, sizeof(type));
    memcpy(&name, p + engine.queue_shape.name_hash_offset, sizeof(name));
    return type == expected_type && name == expected_name;
}

static int valid_stream_descriptor(const char *path, size_t length, uint64_t stream_range, size_t expected_stream_size) {
    const uint32_t length_word = (uint32_t)(stream_range >> 32);
    if (length != 31 || memcmp(path, "data/", 5) || path[7] != '/' ||
        memcmp(path + 24, ".stream", 7) || path[5] != path[8] || path[6] != path[9] ||
        (length_word != UINT32_MAX && length_word != expected_stream_size)) return 0;
    for (size_t i = 8; i < 24; ++i) {
        const char c = path[i];
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return 0;
    }
    return 1;
}

static void try_capture_source(MechSourceSlot slot, uint64_t expected_hash, const MechRigidUnitRecipe *recipe, void *request) {
    const uint8_t *p = request;
    const DtIntUtilsResourceStreamRequestShape *stream = &engine.stream_request_shape;
    if (InterlockedCompareExchange(&capture_states[slot], 0, 0) == 0 && request_identity(request, 1, unit_type, expected_hash) &&
        p[MECH_BETA_REQUEST_CANCELLED] == 0 &&
        p[stream->flag_offset] == 1 && InterlockedCompareExchange(&capture_states[slot], 1, 0) == 0) {
        const uint8_t *data;
        uint32_t size; /* this consumer loads the DWORD at the shared size slot */
        uint64_t range;
        const char *path = (const char *)p + stream->location_offset;
        const char *end = memchr(path, '\0', stream->path_size);
        memcpy(&data, p + engine.queue_shape.data_offset, sizeof(data));
        memcpy(&size, p + engine.queue_shape.size_offset, sizeof(size));
        memcpy(&range, p + stream->range_offset, sizeof(range));
        if (end && (size_t)(end - path) < sizeof(cached_sources[slot].stream_path) &&
            valid_stream_descriptor(path, (size_t)(end - path), range, recipe->stream_size) &&
            size == recipe->payload_size && dtintutils_is_readable_range(data, size) &&
            dtintutils_stingray_hash64(data, size) == recipe->payload_hash) {
            uint8_t *copy = HeapAlloc(GetProcessHeap(), 0, size);
            if (copy) {
                memcpy(copy, data, size);
                cached_sources[slot].payload = copy;
                cached_sources[slot].payload_size = size;
                memcpy(cached_sources[slot].stream_path, path, (size_t)(end - path) + 1);
                cached_sources[slot].stream_range = range;
                InterlockedExchange(&capture_states[slot], 2);
            }
        }
        InterlockedCompareExchange(&capture_states[slot], 0, 1);
    }
}

static void capture_original(void *worker, void *request, void *allocator) {
    const uint8_t *p = request;
    for (size_t i = 0; i < ARRAYSIZE(source_specs); ++i) {
        try_capture_source(source_specs[i].slot, source_specs[i].hash, source_specs[i].recipe, request);
    }
    int retires_material = 0;
    if (InterlockedCompareExchange(&material_retirement, 0, 0) == 1 &&
        request_identity(request, 2, material_type, (uint64_t)InterlockedCompareExchange64(&material_retirement_name, 0, 0))) {
        const void *raw, *destroy;
        memcpy(&raw, p + MECH_REQUEST_RAW, sizeof(raw));
        memcpy(&destroy, p + MECH_REQUEST_DESTRUCTOR, sizeof(destroy));
        retires_material = raw == material_retirement_raw && destroy == material_destructor;
    }
    ((MechCaptureFn)capture_hook.trampoline)(worker, request, allocator);
    if (retires_material) InterlockedExchange(&material_retirement, 2);
}

static uint32_t queue_derived(void *worker, void *request) {
    MechQueueRequestFn original = (MechQueueRequestFn)queue_hook.trampoline;
    uint64_t type = unit_type, name;
    const uint8_t *data;
    size_t length;
    volatile LONG *phase;
    const char **failure_slot;
    MechDerivedPublication *unit = NULL;
    for (size_t i = 0; i < MECH_DERIVED_UNIT_COUNT; ++i) {
        if (InterlockedCompareExchange(&units[i].phase, 0, 0) == 1 &&
            request_identity(request, 1, type, units[i].name)) {
            unit = &units[i];
            break;
        }
    }
    if (unit) {
        name = unit->name;
        data = unit->data;
        length = unit->size;
        phase = &unit->phase;
        failure_slot = &unit->read_failure;
    } else if (InterlockedCompareExchange(&material_publication, 0, 0) == 1 &&
        request_identity(request, 1, material_type, (uint64_t)InterlockedCompareExchange64(&material_request_name, 0, 0))) {
        const uint8_t *p = request;
        void *context;
        uint32_t package;
        memcpy(&context, p + MECH_BETA_REQUEST_CONTEXT, sizeof(context));
        memcpy(&package, p + engine.queue_shape.package_id_offset, sizeof(package));
        name = material_pending->name;
        if (context || package != (uint32_t)(name >> 32)) return original(worker, request);
        type = material_type;
        data = material_pending->data;
        length = material_pending->size;
        phase = &material_publication;
        failure_slot = &material_read_failure;
    } else {
        return original(worker, request);
    }
    if (((const uint8_t *)request)[MECH_BETA_REQUEST_CANCELLED] != 0) return original(worker, request);
    const DtIntUtilsResourceQueueReadShape *shape = &engine.queue_shape;
    uint8_t *p = request;
    void *io;
    void **worker_vtable, **io_vtable;
    MechWorkerAllocateFn allocate;
    MechIoOpenFn open_carrier;
    MechIoSizeFn get_size;
    MechIoCloseFn close_carrier;
    DtIntUtilsResourceWorkerAllocation allocation = {0};
    uint32_t package_id;
    void *input_queue = NULL;
    const char *diagnostic = "Derived dozer request or loader object layout is unavailable";
    if (!dtintutils_is_writable_range(p, engine.queue_request_size) ||
        !dtintutils_is_readable_range(worker, (size_t)shape->io_loader_offset + sizeof(void *))) goto failed;
    input_queue = (uint8_t *)worker + shape->input_queue_offset;
    if (!dtintutils_is_writable_range(input_queue, 0x20)) {
        input_queue = NULL;
        goto failed;
    }
    void *context;
    memcpy(&context, p + MECH_BETA_REQUEST_CONTEXT, sizeof(context));
    if (context) goto failed;
    memcpy(&package_id, p + shape->package_id_offset, sizeof(package_id));
    if (package_id != (uint32_t)(name >> 32)) goto failed;
    memcpy(&io, (const uint8_t *)worker + shape->io_loader_offset, sizeof(io));
    memcpy(&worker_vtable, worker, sizeof(worker_vtable));
    if (!dtintutils_is_readable_range(io, sizeof(void *))) goto failed;
    memcpy(&io_vtable, io, sizeof(io_vtable));
    size_t io_end = shape->io_open_slot > shape->io_size_slot ? shape->io_open_slot : shape->io_size_slot;
    if (io_end < MECH_IO_CLOSE_SLOT) io_end = MECH_IO_CLOSE_SLOT;
    io_end += sizeof(void *);
    if (!readonly_image(worker_vtable, shape->worker_allocate_slot + sizeof(void *)) || !readonly_image(io_vtable, io_end)) goto failed;
    memcpy(&allocate, (const uint8_t *)worker_vtable + shape->worker_allocate_slot, sizeof(allocate));
    memcpy(&open_carrier, (const uint8_t *)io_vtable + shape->io_open_slot, sizeof(open_carrier));
    memcpy(&get_size, (const uint8_t *)io_vtable + shape->io_size_slot, sizeof(get_size));
    memcpy(&close_carrier, (const uint8_t *)io_vtable + MECH_IO_CLOSE_SLOT, sizeof(close_carrier));
    if (!dtintutils_is_executable_address(&image, (void *)close_carrier) ||
        !dtintutils_is_executable_address(&image, (void *)allocate) ||
        !dtintutils_is_executable_address(&image, (void *)open_carrier) ||
        !dtintutils_is_executable_address(&image, (void *)get_size)) goto failed;
    const uint64_t handle = open_carrier(io, carrier, type, name, package_id, worker, 0);
    if (get_size(io, handle) == 0) {
        diagnostic = "Derived dozer I/O carrier is unavailable; an unconfirmed handle is left for process teardown";
        goto failed;
    }
    allocate(worker, &allocation, length, sizeof(void *));
    if (!dtintutils_is_writable_range(allocation.data, length)) {
        /* Cancellation suppresses native transfer's close. This handle is
         * valid (size query succeeded), so retire it on the input thread. */
        close_carrier(io, handle, worker);
        diagnostic = "Derived dozer loader buffer allocation failed";
        goto failed;
    }
    memcpy(allocation.data, data, length);
    uint64_t size = length;
    memcpy(p + shape->handle_offset, &handle, sizeof(handle));
    memcpy(p + shape->size_offset, &size, sizeof(size));
    memcpy(p + shape->data_offset, &allocation.data, sizeof(allocation.data));
    /* This synthetic key has no stock bundle provider. Match the vanilla
     * queue_request push and its one-buffer return convention. */
    ((MechQueuePushFn)engine.queue_push)(input_queue, request);
    InterlockedExchange(phase, 2);
    return 1;
failed:
    /* Do not forward the unsupported synthetic name into the stock lookup.
     * If the request and queue were validated, enqueue a cancellation; the
     * native transfer then skips I/O retirement and parsing. */
    *failure_slot = diagnostic;
    if (input_queue) {
        p[MECH_BETA_REQUEST_CANCELLED] = 1;
        ((MechQueuePushFn)engine.queue_push)(input_queue, request);
        InterlockedExchange(phase, MECH_READ_CANCEL_QUEUED);
    } else {
        InterlockedExchange(phase, MECH_READ_FAILED);
    }
    return 0;
}

static void *current_manager(char *error, size_t cap) {
    void *manager;
    if (engine.resource_manager_slot && dtintutils_is_readable_range(engine.resource_manager_slot, sizeof(manager))) {
        memcpy(&manager, engine.resource_manager_slot, sizeof(manager));
        if (dtintutils_is_readable_range(manager, 0x100)) return manager;
    }
    mech_set_error(error, cap, "Derived unit ResourceManager is unavailable");
    return NULL;
}

static void *raw_lookup(void *manager, const MechDerivedPublication *unit) {
    return ((MechGetRawResourceFn)engine.get_raw_resource)(manager, &unit_type, &unit->name);
}

static void *material_lookup(void *manager, const MechUnitMaterialEntry *entry) {
    return ((MechGetRawResourceFn)engine.get_raw_resource)(manager, &material_type, &entry->name);
}

static int material_finalizer(MechResourceLookupFn *out, void **user, char *error, size_t cap) {
    uint8_t *record;
    if (!dtintutils_resource_find_type_record(
            engine.resource_manager_slot, &engine.type_layout, material_type, "material", &record, error, cap)) return 0;
    const uint8_t *callback, *destructor;
    if (engine.type_layout.record_size < 0x30) return 0;
    memcpy(&destructor, record + 0x28, sizeof(destructor));
    memcpy(&callback, record + engine.resource_lookup_callback_offset, sizeof(callback));
    memcpy(user, record + engine.resource_lookup_user_data_offset, sizeof(*user));
    /* Offsets are relative to the full type record, not the subrecord at +8.
     * Lookup at +0x48 takes (user, raw, manager); the thunk forwards (raw, manager)
     * to the parent/texture binder. The adjacent +0x50 is cleanup. */
    static const uint8_t thunk[] = {0x48,0x8b,0xca,0x49,0x8b,0xd0,0xe9};
    static const uint8_t destroy_entry[] = {0x48,0x8b,0xc4,0x48,0x89,0x50,0x10,0x56,0x41,0x56,0x48,0x83,0xec,0x48};
    if ((!material_destructor || material_destructor == destructor) &&
        dtintutils_is_executable_address(&image, destructor) && dtintutils_is_readable_range(destructor, sizeof(destroy_entry)) &&
        memcmp(destructor, destroy_entry, sizeof(destroy_entry)) == 0 &&
        engine.resource_lookup_callback_offset == 0x48 && engine.resource_lookup_user_data_offset == 8 &&
        dtintutils_is_executable_address(&image, callback) && dtintutils_is_readable_range(callback, sizeof(thunk) + 4) &&
        memcmp(callback, thunk, sizeof(thunk)) == 0) {
        int32_t displacement;
        memcpy(&displacement, callback + sizeof(thunk), sizeof(displacement));
        uint8_t *binder = (uint8_t *)((uintptr_t)callback + sizeof(thunk) + 4 + (intptr_t)displacement);
        if (dtintutils_is_executable_address(&image, binder) && dtintutils_is_readable_range(binder, 0x100)) {
            const DtIntUtilsFunction shape = { .start = binder, .size = 0x100 };
            if (exact_count(&shape, "4C 8B F1 48 8B 59 08 4C 8B FA", 1, NULL) &&
                exact_count(&shape, "49 BC DF DE 6A 87 97 B4 C0 EA", 1, NULL)) {
                if (!material_destructor) material_destructor = destructor;
                *out = (MechResourceLookupFn)callback;
                return 1;
            }
        }
    }
    mech_set_error(error, cap, "Private dozer material dependency finalizer differs from the verified build");
    return 0;
}

static int setup_carrier(void) {
    wchar_t path[4096];
    DWORD count = GetModuleFileNameW(NULL, path, sizeof(path) / sizeof(*path));
    if (count == 0 || count >= sizeof(path) / sizeof(*path)) return 0;
    wchar_t *name = wcsrchr(path, L'\\');
    if (!name || !name[1]) return 0;
    *name++ = '\0';
    wchar_t *directory = wcsrchr(path, L'\\');
    if (!directory || _wcsicmp(directory + 1, L"binaries") != 0) return 0;
    char prefix[] = "..\\binaries\\";
    memcpy(carrier, prefix, sizeof(prefix));
    return WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, name, -1,
        carrier + sizeof(prefix) - 1, (int)(sizeof(carrier) - (sizeof(prefix) - 1)), NULL, NULL) > 0;
}

int mech_unit_engine_initialize(char *error, size_t cap) {
    if (initialized) return 1;
    enum { LOAD, RAW, QUEUE, READ, TRANSFER, REGISTRATION, LOOKUP, CAPTURE, UNLOAD, FLUSH, DISPATCH, FLUSH_PRIO, COUNT };
    static const char *const anchors[COUNT] = {
        "stingray::ResourceManager::load", "stingray::ResourceManager::get_raw_resource", "queue_request", "queue_read",
        "stingray::ResourceLoader::input_thread_transfer_request_to_callback_thread", "slug_album",
        "stingray::ResourceManager::resource_lookup", "stingray::ResourceLoader::callback_thread_process_request",
        "stingray::ResourceManager::unload", "ResourceManager::flush",
        "stingray::ResourceLoader::callback_thread_get_request", "ResourceManager::flush(prio)"
    };
    static const DtIntUtilsPatternByte beta_queue_entry[] = {
        {0x48,0},{0x8b,0},{0xc4,0},{0x55,0},{0x41,0},{0x56,0},
        {0x48,0},{0x8d,0},{0xa8,0},{0x58,0},{0xfe,0},{0xff,0},{0xff,0},
        {0x48,0},{0x81,0},{0xec,0},{0x98,0},{0x02,0},{0x00,0},{0x00,0},
    };
    static const DtIntUtilsPatternByte beta_get_raw_entry[] = {
        {0x48,0},{0x89,0},{0x5c,0},{0x24,0},{0x08,0},
        {0x48,0},{0x89,0},{0x6c,0},{0x24,0},{0x10,0},
        {0x48,0},{0x89,0},{0x74,0},{0x24,0},{0x18,0},
    };
    static const DtIntUtilsPatternByte capture_entry[] = {
        {0x48,0},{0x8b,0},{0xc4,0},{0x4c,0},{0x89,0},{0x40,0},{0x18,0},
    };
    DtIntUtilsFunction f[COUNT], queue_body, capture_body, raw_body;
    DtIntUtilsResourceTypeLayout alternate;
    const uint8_t *type_lookup, *raw_type_lookup, *push;
    DtIntUtilsEntrySnapshot queue_snapshot, capture_snapshot, raw_snapshot;
    if (!dtintutils_module_init_current(&image, error, cap) ||
        !dtintutils_find_unique_functions_by_exact_strings(&image, anchors, f, COUNT, error, cap)) return 0;
    if (!dtintutils_hook_snapshot_entry(
            f[QUEUE].start, f[QUEUE].size, beta_queue_entry, ARRAYSIZE(beta_queue_entry), &queue_snapshot) ||
        !dtintutils_function_body_after_snapshot(&f[QUEUE], &queue_snapshot, &queue_body)) {
        mech_set_error(error, cap, "queue_request has neither the verified entry nor a recognized chainable detour with an intact tail");
        return 0;
    }
    if (!dtintutils_hook_snapshot_entry(
            f[CAPTURE].start, f[CAPTURE].size, capture_entry, ARRAYSIZE(capture_entry), &capture_snapshot) ||
        !dtintutils_function_body_after_snapshot(&f[CAPTURE], &capture_snapshot, &capture_body)) {
        mech_set_error(error, cap, "callback_thread_process_request has neither the verified entry nor a recognized chainable detour");
        return 0;
    }
    if (!dtintutils_hook_snapshot_entry(
            f[RAW].start, f[RAW].size, beta_get_raw_entry, ARRAYSIZE(beta_get_raw_entry), &raw_snapshot) ||
        !dtintutils_function_body_after_snapshot(&f[RAW], &raw_snapshot, &raw_body)) {
        mech_set_error(error, cap, "get_raw_resource has neither the verified entry nor a recognized chainable detour");
        return 0;
    }
    if (!dtintutils_resource_analyze_type_layout(&image, &f[LOAD], &engine.type_layout, &type_lookup, error, cap) ||
        !dtintutils_resource_analyze_type_layout(&image, &raw_body, &alternate, &raw_type_lookup, error, cap) ||
        !dtintutils_resource_analyze_lookup_shape(&f[LOOKUP], &engine.type_layout, &engine.resource_lookup_user_data_offset,
            &engine.resource_lookup_callback_offset, error, cap) ||
        !dtintutils_resource_locate_manager_slot(&image, &f[REGISTRATION], &engine.resource_manager_slot, error, cap) ||
        !dtintutils_resource_locate_queue_push(&image, &queue_body, &f[TRANSFER], &push, &engine.queue_request_size, error, cap) ||
        !dtintutils_resource_validate_queue_read_shape(&f[READ], engine.queue_request_size, &engine.queue_shape, error, cap) ||
        !dtintutils_resource_analyze_input_queue_offset(&queue_body, push, &engine.queue_shape.input_queue_offset, error, cap) ||
        !dtintutils_resource_analyze_stream_location_shape(&queue_body, &capture_body, engine.queue_request_size,
            &engine.stream_request_shape, error, cap)) return 0;
    const char *mismatch = NULL;
    if (type_lookup != raw_type_lookup || memcmp(&engine.type_layout, &alternate, sizeof(alternate)) != 0)
        mismatch = "load and get_raw_resource do not agree on the ResourceManager type table";
    else if (!mech_verify_beta_queue_layout(&engine.queue_shape, engine.queue_request_size) ||
             engine.type_layout.type_count_offset != 0xa0 || engine.type_layout.type_data_offset != 0xa8 ||
             engine.type_layout.record_size != 0xd8)
        mismatch = "loader and ResourceManager field layout differs from the verified test build";
    else if (!verify_queue_dispatch(&queue_body, &f[READ]))
        mismatch = "queue_request does not expose its verified I/O branch and queue_read calls";
    else if (!verify_capture(&capture_body))
        mismatch = "loader callback does not expose the verified request/stream fields";
    else if (!verify_cancel_and_close(&queue_body, &f[TRANSFER], &f[DISPATCH], &f[CAPTURE]))
        mismatch = "loader request cancellation or I/O close shape differs from the verified build";
    else if (!verify_lifecycle(&f[LOAD], &raw_body, &f[UNLOAD], &f[FLUSH], &f[FLUSH_PRIO], push))
        mismatch = "ResourceManager load/unload/flush do not match the verified lifecycle shapes";
    else if (!setup_carrier())
        mismatch = "could not derive the installation-relative dozer I/O carrier";
    if (mismatch) {
        mech_set_error(error, cap, "%s", mismatch);
        return 0;
    }
    unit_type = dtintutils_stingray_hash64("unit", 4);
    units[MECH_UNIT_DOZER_ROOT].name = dtintutils_stingray_hash64(MECH_DOZER_RESOURCE, sizeof(MECH_DOZER_RESOURCE) - 1);
    units[MECH_UNIT_DOZER_ARM].name = dtintutils_stingray_hash64(MECH_DOZER_ARM_RESOURCE, sizeof(MECH_DOZER_ARM_RESOURCE) - 1);
    units[MECH_UNIT_DEMOLISHER_ROOT].name = dtintutils_stingray_hash64(MECH_DEMOLISHER_RESOURCE, sizeof(MECH_DEMOLISHER_RESOURCE) - 1);
    units[MECH_UNIT_CHIMERA_ROOT].name = dtintutils_stingray_hash64(MECH_CHIMERA_RESOURCE, sizeof(MECH_CHIMERA_RESOURCE) - 1);
    material_type = dtintutils_stingray_hash64("material", 8);
    MechResourceLookupFn finalize_material;
    void *finalize_user;
    if (!dtintutils_resource_validate_type(
            engine.resource_manager_slot, &engine.type_layout, unit_type, "unit", error, cap) ||
        !material_finalizer(&finalize_material, &finalize_user, error, cap)) return 0;
    engine.load = f[LOAD].start;
    engine.get_raw_resource = f[RAW].start;
    engine.queue_push = (uint8_t *)push;
    unload_resource = (MechUnloadFn)f[UNLOAD].start;
    flush_resources = (MechFlushFn)f[FLUSH].start;
    HMODULE pin;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
            (const wchar_t *)(uintptr_t)&capture_original, &pin)) {
        mech_set_error(error, cap, "Could not pin the dozer runtime module for its process-lifetime hooks");
        return 0;
    }
    const DtIntUtilsHookRequest hooks[2] = {
        { &capture_hook, f[CAPTURE].start, (void *)capture_original, capture_snapshot.expected, capture_snapshot.expected_size },
        { &queue_hook, f[QUEUE].start, (void *)queue_derived, queue_snapshot.expected, queue_snapshot.expected_size },
    };
    if (!dtintutils_hooks_install_chainable(hooks, ARRAYSIZE(hooks), error, cap)) return 0;
    initialized = 1;
    return 1;
}

int mech_unit_engine_source(MechSourceSlot slot, MechUnitSource *source) {
    if (slot < 0 || slot >= MECH_SOURCE_COUNT || !source || InterlockedCompareExchange(&capture_states[slot], 0, 0) != 2) return 0;
    *source = cached_sources[slot];
    return 1;
}

static const char *unit_label(MechDerivedUnit which) {
    static const char *const labels[MECH_DERIVED_UNIT_COUNT] = {
        [MECH_UNIT_DOZER_ARM] = "dozer arm",
        [MECH_UNIT_DOZER_ROOT] = "dozer root",
        [MECH_UNIT_DEMOLISHER_ROOT] = "demolisher root",
        [MECH_UNIT_CHIMERA_ROOT] = "chimera root",
    };
    return (which >= 0 && which < MECH_DERIVED_UNIT_COUNT) ? labels[which] : "unknown";
}

static void *owned_manager(const MechDerivedPublication *unit, char *error, size_t cap) {
    void *manager = current_manager(error, cap);
    if (manager && manager == unit->manager) return manager;
    mech_set_error(error, cap, "ResourceManager changed or became unavailable during the derived unit lease");
    return NULL;
}

int mech_unit_engine_submit(MechDerivedUnit which, const uint8_t *data, size_t size, int require_materials, char *error, size_t cap) {
    MechDerivedPublication *unit = &units[which];
    if (unit->quarantined) {
        mech_set_error(error, cap, "Derived %s unit name is quarantined after engine admission; restart the game", unit_label(which));
        return 0;
    }
    if (!initialized || !data || size == 0 || size > UINT32_MAX || InterlockedCompareExchange(&unit->phase, 0, 0) != 0) {
        mech_set_error(error, cap, "Derived %s unit publisher is unavailable or already occupied", unit_label(which));
        return 0;
    }
    void *manager = current_manager(error, cap);
    if (!manager || (require_materials && material_manager != manager)) {
        mech_set_error(error, cap, "Derived %s unit does not share the material lease's ResourceManager", unit_label(which));
        return 0;
    }
    if (raw_lookup(manager, unit)) {
        mech_set_error(error, cap, "The derived %s unit name is already occupied", unit_label(which));
        return 0;
    }
    unit->manager = manager;
    unit->read_failure = NULL;
    unit->data = data;
    unit->size = size;
    InterlockedExchange(&unit->phase, 1);
    ((MechLoadFn)engine.load)(manager, (uint32_t)(unit->name >> 32), &unit_type, &unit->name, NULL, 0, 0);
    return 1;
}

static int read_unit_refs(const void *raw, uint32_t *refs, char *error, size_t cap) {
    if (!dtintutils_is_readable_range(raw, sizeof(*refs))) {
        mech_set_error(error, cap, "Derived unit reference counter is unavailable");
        return 0;
    }
    memcpy(refs, raw, sizeof(*refs));
    return 1;
}

int mech_unit_engine_ready(MechDerivedUnit which, char *error, size_t cap) {
    MechDerivedPublication *unit = &units[which];
    LONG phase = InterlockedCompareExchange(&unit->phase, 0, 0);
    if (phase < 0) {
        mech_set_error(error, cap, "Derived %s unit: %s", unit_label(which),
            unit->read_failure ? unit->read_failure : "queue read failed");
        return -1;
    }
    if (phase != 2) return 0;
    if (unit->finalized) return 1;
    void *manager = owned_manager(unit, error, cap);
    if (!manager) return -1;
    void *raw = raw_lookup(manager, unit);
    if (!raw) return 0;
    unit->raw = raw;
    uint8_t *record;
    if (!dtintutils_resource_find_type_record(
            engine.resource_manager_slot, &engine.type_layout, unit_type, "unit", &record, error, cap)) return -1;
    void *callback, *user;
    memcpy(&callback, record + engine.resource_lookup_callback_offset, sizeof(callback));
    memcpy(&user, record + engine.resource_lookup_user_data_offset, sizeof(user));
    if (callback) {
        if (!dtintutils_is_executable_address(&image, callback)) {
            mech_set_error(error, cap, "Derived %s load finalizer is not executable", unit_label(which));
            return -1;
        }
        ((MechResourceLookupFn)callback)(user, raw, manager);
    }
    uint32_t refs = 0;
    if (!read_unit_refs(raw, &refs, error, cap) || refs > 1) {
        if (refs > 1) {
            mech_set_error(error, cap, "Unexpected initial reference count %u for derived %s unit", refs, unit_label(which));
        }
        return -1;
    }
    unit->baseline_refs = refs;
    unit->finalized = 1;
    return 1;
}

/* Only a barrier started after cancellation proves it drained. If it arrives
 * during an earlier drain, take another barrier before clearing published bytes. */
static int drain_admission(void *manager, int *drained, LONG phase) {
    const int witness = phase == MECH_READ_CANCEL_QUEUED ? MECH_READ_CANCEL_QUEUED : 1;
    if (*drained == witness) return 0;
    flush_resources(manager);
    *drained = witness;
    return 1;
}

int mech_unit_engine_drop(MechDerivedUnit which, char *error, size_t cap) {
    MechDerivedPublication *unit = &units[which];
    LONG phase = InterlockedCompareExchange(&unit->phase, 0, 0);
    if (phase == 0) return 1;
    void *manager = owned_manager(unit, error, cap);
    if (!manager) return -1;
    if (!unit->unload_issued) {
        void *raw = raw_lookup(manager, unit);
        if ((phase != 2 || !raw) && drain_admission(manager, &unit->admission_drained, phase)) {
            phase = InterlockedCompareExchange(&unit->phase, 0, 0);
            raw = raw_lookup(manager, unit);
        }
        if (phase == MECH_READ_CANCEL_QUEUED && !raw) {
            if (unit->admission_drained != MECH_READ_CANCEL_QUEUED) return 0;
            /* A drained cancellation can leave a manager record with no
             * unit. Never pass a missing object to native unload. */
            unit->quarantined = 1;
        } else {
            if (phase != 2 || !raw || (unit->raw && raw != unit->raw)) {
                mech_set_error(error, cap, "Cannot prove ownership of the derived dozer %s unit; keeping the rig lease", unit_label(which));
                return -1;
            }
            uint32_t refs;
            if (!read_unit_refs(raw, &refs, error, cap)) return -1;
            if (refs != unit->baseline_refs) {
                mech_set_error(error, cap, "Destroy all %s instances before release (reference count %u, expected %u)",
                    unit_label(which), refs, unit->baseline_refs);
                return -1;
            }
            unit->raw = raw;
            unit->unload_issued = 1;
            unload_resource(manager, (uint32_t)(unit->name >> 32), &unit_type, &unit->name, NULL, 0);
            return 0;
        }
    } else {
        /* Lookup absence alone does not prove destruction. Budget this
         * remaining global wait on its own release step. */
        if (!unit->unload_drained) {
            flush_resources(manager);
            unit->unload_drained = 1;
        }
        if (raw_lookup(manager, unit)) {
            mech_set_error(error, cap, "ResourceManager still reports the derived dozer %s unit after unload and drain", unit_label(which));
            return -1;
        }
    }
    InterlockedExchange(&unit->phase, 0);
    unit->data = NULL;
    unit->size = 0;
    unit->manager = unit->raw = NULL;
    unit->finalized = unit->admission_drained = unit->unload_issued = unit->unload_drained = 0;
    return 1;
}

static void finish_material_admission(void *raw) {
    InterlockedExchange(&material_publication, 0);
    material_pending = NULL;
    material_admission_drained = 0;
    if (raw) material_raw[materials_loaded++] = raw;
}

int mech_unit_engine_material_poll(const MechUnitMaterialPack *pack, char *error, size_t cap) {
    if (!initialized || !pack->count) {
        mech_set_error(error, cap, "Private dozer material pack is not prepared");
        return -1;
    }
    void *manager = current_manager(error, cap);
    if (!manager) return -1;
    if (!material_manager) {
        for (uint32_t i = 0; i < pack->count; ++i) {
            const MechUnitMaterialEntry *entry = &pack->entries[i];
            if (entry->name == material_quarantined || material_lookup(manager, entry)) {
                mech_set_error(error, cap, "Private dozer material %016llx is already present or quarantined; restart the game before retrying",
                    (unsigned long long)entry->name);
                return -1;
            }
        }
        material_manager = manager;
    }
    if (manager != material_manager) {
        mech_set_error(error, cap, "ResourceManager changed during the private dozer material lease");
        return -1;
    }
    if (material_pending) {
        const LONG phase = InterlockedCompareExchange(&material_publication, 0, 0);
        if (phase < 0) {
            mech_set_error(error, cap, "Private dozer material %016llx: %s",
                (unsigned long long)material_pending->name,
                material_read_failure ? material_read_failure : "queue read failed");
            return -1; /* Release still owns and drains this admission. */
        }
        /* Phase 2 only means our synthetic bytes were copied and pushed.
         * The owner-side raw lookup sees the parsed result only after the
         * manager consumes it, as for the root and arm. No lane barrier. */
        if (phase != 2) return 0;
        void *raw = material_lookup(manager, material_pending);
        if (!raw) return 0;
        finish_material_admission(raw);
        MechResourceLookupFn callback;
        void *user;
        if (!material_finalizer(&callback, &user, error, cap)) return -1;
        callback(user, raw, manager);
    }
    if (materials_loaded == pack->count) return 1;
    const MechUnitMaterialEntry *entry = &pack->entries[materials_loaded];
    if (material_lookup(manager, entry)) {
        mech_set_error(error, cap, "Private dozer material %016llx became occupied before load", (unsigned long long)entry->name);
        return -1;
    }
    material_pending = entry;
    material_read_failure = NULL;
    InterlockedExchange64(&material_request_name, (LONG64)entry->name);
    InterlockedExchange(&material_publication, 1);
    ((MechLoadFn)engine.load)(manager, (uint32_t)(entry->name >> 32), &material_type, &entry->name, NULL, 0, 0);
    return 0;
}

int mech_unit_engine_material_drop(const MechUnitMaterialPack *pack, char *error, size_t cap) {
    if (!material_manager) return 1;
    void *manager = current_manager(error, cap);
    if (manager != material_manager) {
        mech_set_error(error, cap, "ResourceManager unavailable or changed; cannot retire private dozer materials");
        return -1;
    }
    if (material_pending) {
        const MechUnitMaterialEntry *entry = material_pending;
        LONG phase = InterlockedCompareExchange(&material_publication, 0, 0);
        void *raw = material_lookup(manager, entry);
        if ((phase != 2 || !raw) && drain_admission(manager, &material_admission_drained, phase)) {
            phase = InterlockedCompareExchange(&material_publication, 0, 0);
            raw = material_lookup(manager, entry);
        }
        if (phase == MECH_READ_CANCEL_QUEUED && !raw) {
            if (material_admission_drained != MECH_READ_CANCEL_QUEUED) return 0;
            /* The drained cancellation may still have a manager record.
             * Never pass a missing raw object to native unload. */
            material_quarantined = entry->name;
        } else if (phase != 2 || !raw) {
            mech_set_error(error, cap, "Cannot prove admission of private dozer material %016llx; keeping pack and dependencies",
                (unsigned long long)entry->name);
            return -1;
        }
        finish_material_admission(raw);
        return 0;
    }
    if (materials_loaded) {
        const uint32_t index = materials_loaded - 1;
        const MechUnitMaterialEntry *entry = &pack->entries[index];
        if (InterlockedCompareExchange(&material_retirement, 0, 0) == 0) {
            if (material_lookup(manager, entry) != material_raw[index]) {
                mech_set_error(error, cap, "Private dozer material %016llx ownership changed before release", (unsigned long long)entry->name);
                return -1;
            }
            material_retirement_raw = material_raw[index];
            InterlockedExchange64(&material_retirement_name, (LONG64)entry->name);
            InterlockedExchange(&material_retirement, 1);
            unload_resource(manager, (uint32_t)(entry->name >> 32), &material_type, &entry->name, NULL, 0);
            return 0;
        }
        if (!material_unload_drained) {
            flush_resources(manager);
            material_unload_drained = 1;
        }
        /* Raw absence alone can precede deferred destruction. The callback
         * must have returned for this exact type/name/raw/dtor as well. */
        if (material_lookup(manager, entry) || InterlockedCompareExchange(&material_retirement, 0, 0) != 2) {
            mech_set_error(error, cap, "Private dozer material %016llx retirement is unconfirmed; keeping pack and dependencies",
                (unsigned long long)entry->name);
            return -1;
        }
        InterlockedExchange(&material_retirement, 0);
        material_raw[index] = NULL;
        material_unload_drained = 0;
        if (--materials_loaded) return 0;
    }
    material_manager = NULL;
    return 1;
}
