#include "rigid_unit.h"
#include <float.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MECH_MAX_INPUT (32u * 1024u * 1024u)
#define MECH_MAX_OUTPUT (64u * 1024u * 1024u)
#define MECH_MAX_PARTS 254u
#define MECH_MAX_FACE_SLOTS 16u
#define MECH_TERMINAL_MESH UINT32_C(0x4000)
#define MECH_STREAMED_MESH UINT32_C(0x10000)
#define MECH_RIGID_UNIT_VERSION 118u

_Static_assert(sizeof(float) == 4 && FLT_RADIX == 2, "Unit format requires binary32 floats");

typedef struct { const uint8_t *data; size_t size, offset; int failed; } MechReader;
typedef struct { uint8_t *data; size_t size, capacity; int failed; } MechWriter;
typedef struct { const uint8_t *data; uint32_t size; } MechBytes;
typedef struct { MechBytes data; uint32_t header[4]; } MechStream;
typedef struct {
    uint32_t version, stream_count, channel_count, index_header[4], batch_count;
    MechStream *streams;
    MechBytes channels, indices, batches, bounds, material_aliases;
    uint32_t trailer, part_faces;
    uint32_t added_aliases[MECH_MAX_FACE_SLOTS], added_alias_count;
} MechGeometry;
typedef struct { uint8_t data[72]; } MechMesh;
typedef struct { MechBytes range, meshes; } MechStep;
typedef struct {
    MechBytes header, bounds;
    MechStep *steps;
    uint32_t step_count;
    MechBytes stream_order;
} MechLod;

static const uint8_t *mech_take(MechReader *reader, size_t size) {
    const uint8_t *result;
    if (reader->failed || size > reader->size - reader->offset) {
        reader->failed = 1;
        return NULL;
    }
    result = reader->data != NULL ? reader->data + reader->offset : NULL;
    reader->offset += size;
    return result;
}

static uint32_t mech_u32(MechReader *reader) {
    const uint8_t *p = mech_take(reader, 4);
    if (p == NULL) return 0;
    return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

static uint32_t mech_word(const void *data) {
    const uint8_t *p = data;
    return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

static MechBytes mech_slice(MechReader *reader, size_t size) {
    if (size > UINT32_MAX) reader->failed = 1;
    MechBytes result = { mech_take(reader, size), (uint32_t)size };
    return result;
}

static MechBytes mech_blob(MechReader *reader) {
    uint32_t size = mech_u32(reader);
    return mech_slice(reader, size);
}

static MechBytes mech_words(MechReader *reader) {
    uint32_t count = mech_u32(reader);
    if (count > UINT32_MAX / 4) reader->failed = 1;
    return mech_slice(reader, (size_t)count * 4);
}

static void mech_write(MechWriter *writer, const void *data, size_t size) {
    if (writer->failed) return;
    if (size > MECH_MAX_OUTPUT - writer->size || (size != 0 && data == NULL)) {
        writer->failed = 1;
        return;
    }
    if (writer->size + size > writer->capacity) {
        const size_t needed = writer->size + size;
        size_t capacity = writer->capacity ? writer->capacity * 2 : 4096;
        if (capacity > MECH_MAX_OUTPUT) capacity = MECH_MAX_OUTPUT;
        if (capacity < needed) capacity = needed;
        uint8_t *replacement = realloc(writer->data, capacity);
        if (replacement == NULL) {
            writer->failed = 1;
            return;
        }
        writer->data = replacement;
        writer->capacity = capacity;
    }
    if (size != 0) memcpy(writer->data + writer->size, data, size);
    writer->size += size;
}

static void mech_set_word(void *out, uint32_t value) {
    uint8_t *p = out;
    for (unsigned i = 0; i < 4; ++i) p[i] = (uint8_t)(value >> (i * 8));
}

static void mech_put(MechWriter *writer, uint32_t value) {
    uint8_t bytes[4];
    mech_set_word(bytes, value);
    mech_write(writer, bytes, sizeof(bytes));
}
static void mech_copy(MechWriter *writer, MechBytes bytes) { mech_write(writer, bytes.data, bytes.size); }
static void mech_put_blob(MechWriter *writer, MechBytes bytes) { mech_put(writer, bytes.size); mech_copy(writer, bytes); }

static void mech_read_geometry(MechReader *reader, MechGeometry *geometry) {
    uint32_t index;
    geometry->version = mech_u32(reader);
    geometry->stream_count = mech_u32(reader);
    if (geometry->version != 1 || geometry->stream_count > 32) { reader->failed = 1; return; }
    if (geometry->stream_count) {
        geometry->streams = calloc(geometry->stream_count, sizeof(*geometry->streams));
        if (geometry->streams == NULL) { reader->failed = 1; return; }
    }
    for (index = 0; index < geometry->stream_count; ++index) {
        geometry->streams[index].data = mech_blob(reader);
        const void *header = mech_take(reader, 16);
        if (header == NULL) return;
        for (unsigned j = 0; j < 4; ++j) geometry->streams[index].header[j] = mech_word((const uint8_t *)header + j * 4);
    }
    geometry->channel_count = mech_u32(reader);
    if (geometry->channel_count > 128) { reader->failed = 1; return; }
    geometry->channels = mech_slice(reader, (size_t)geometry->channel_count * 17);
    const void *header = mech_take(reader, 16);
    if (header == NULL) return;
    for (unsigned j = 0; j < 4; ++j) geometry->index_header[j] = mech_word((const uint8_t *)header + j * 4);
    geometry->indices = mech_blob(reader);
    geometry->batch_count = mech_u32(reader);
    if (geometry->batch_count > 8192) { reader->failed = 1; return; }
    geometry->batches = mech_slice(reader, (size_t)geometry->batch_count * 16);
    geometry->bounds = mech_slice(reader, 40);
    geometry->material_aliases = mech_words(reader);
    geometry->trailer = mech_u32(reader);
}

static void mech_write_geometry(MechWriter *writer, const MechGeometry *geometry) {
    uint32_t index;
    mech_put(writer, geometry->version);
    mech_put(writer, geometry->stream_count);
    for (index = 0; index < geometry->stream_count; ++index) {
        mech_put_blob(writer, geometry->streams[index].data);
        for (unsigned j = 0; j < 4; ++j) mech_put(writer, geometry->streams[index].header[j]);
    }
    mech_put(writer, geometry->channel_count);
    mech_copy(writer, geometry->channels);
    for (unsigned j = 0; j < 4; ++j) mech_put(writer, geometry->index_header[j]);
    mech_put_blob(writer, geometry->indices);
    mech_put(writer, geometry->batch_count);
    mech_copy(writer, geometry->batches);
    mech_copy(writer, geometry->bounds);
    mech_put(writer, geometry->material_aliases.size / 4 + geometry->added_alias_count);
    mech_copy(writer, geometry->material_aliases);
    for (uint32_t i = 0; i < geometry->added_alias_count; ++i) mech_put(writer, geometry->added_aliases[i]);
    mech_put(writer, geometry->trailer);
}

static float mech_half(uint16_t value) {
    uint32_t sign = (uint32_t)(value & 0x8000) << 16;
    uint32_t exponent = (value >> 10) & 31;
    uint32_t fraction = value & 1023;
    uint32_t bits;
    float result;
    if (exponent == 0) {
        result = ldexpf((float)fraction, -24);
        return sign != 0 ? -result : result;
    }
    bits = sign | (exponent == 31 ? 0x7f800000 : (exponent + 112) << 23) | fraction << 13;
    memcpy(&result, &bits, 4);
    return result;
}

typedef struct { int32_t key[3]; uint32_t index; float position[3]; } MechVertex;
static int mech_vertex_compare(const void *first, const void *second) {
    const MechVertex *a = first, *b = second;
    for (int axis = 0; axis < 3; ++axis) {
        if (a->key[axis] != b->key[axis]) return a->key[axis] < b->key[axis] ? -1 : 1;
    }
    return 0;
}
static uint32_t mech_root(uint32_t *parent, uint32_t index) {
    while (parent[index] != index) {
        parent[index] = parent[parent[index]];
        index = parent[index];
    }
    return index;
}
static uint32_t mech_index(const MechGeometry *geometry, uint32_t index) {
    if (geometry->index_header[2] == 0) {
        const uint8_t *p = geometry->indices.data + (size_t)index * 2;
        return (uint32_t)p[0] | (uint32_t)p[1] << 8;
    }
    return mech_word(geometry->indices.data + (size_t)index * 4);
}

static int mech_filter_geometry(const MechGeometry *source, const uint8_t *selected, uint32_t part, MechGeometry *result) {
    uint32_t vertices = source->streams[0].header[2];
    uint32_t *remap = malloc((size_t)vertices * 4);
    uint32_t *reverse = malloc((size_t)vertices * 4);
    uint32_t *indices = malloc((size_t)source->index_header[3] * 4);
    uint8_t *batches = malloc((size_t)source->batch_count * 16);
    uint32_t kept_vertices = 0, kept_indices = 0, kept_batches = 0;
    int ok = 0;
    if (remap == NULL || reverse == NULL || indices == NULL || batches == NULL) goto finish;
    for (uint32_t index = 0; index < vertices; ++index) remap[index] = UINT32_MAX;
    for (uint32_t batch = 0; batch < source->batch_count; ++batch) {
        const uint8_t *record = source->batches.data + (size_t)batch * 16;
        uint32_t begin = mech_word(record + 4), count = mech_word(record + 8), old_count = kept_indices;
        if ((uint64_t)begin + count > source->index_header[3] / 3) goto finish;
        for (uint32_t face = begin; face < begin + count; ++face) {
            if (selected[face] != part) continue;
            for (uint32_t corner = 0; corner < 3; ++corner) {
                uint32_t vertex = mech_index(source, face * 3 + corner);
                if (vertex >= vertices) goto finish;
                if (remap[vertex] == UINT32_MAX) {
                    reverse[kept_vertices] = vertex;
                    remap[vertex] = kept_vertices++;
                }
                indices[kept_indices++] = remap[vertex];
            }
        }
        if (old_count == kept_indices) continue;
        uint8_t *destination = batches + (size_t)kept_batches * 16;
        memcpy(destination, record, 16);
        mech_set_word(destination + 4, old_count / 3);
        mech_set_word(destination + 8, (kept_indices - old_count) / 3);
        ++kept_batches;
    }
    if (kept_indices == 0 || kept_batches == 0) goto finish;
    *result = *source;
    result->streams = calloc(source->stream_count, sizeof(*result->streams));
    result->indices.data = NULL;
    result->batches.data = NULL;
    if (result->streams == NULL) goto finish;
    for (uint32_t stream = 0; stream < source->stream_count; ++stream) {
        if (source->streams[stream].header[2] != vertices) goto finish;
        uint32_t stride = source->streams[stream].header[3];
        uint8_t *data = malloc((size_t)kept_vertices * stride);
        if (data == NULL) goto finish;
        result->streams[stream] = source->streams[stream];
        result->streams[stream].data.data = data;
        result->streams[stream].data.size = kept_vertices * stride;
        result->streams[stream].header[2] = kept_vertices;
        for (uint32_t vertex = 0; vertex < kept_vertices; ++vertex) {
            memcpy(data + (size_t)vertex * stride, source->streams[stream].data.data + (size_t)reverse[vertex] * stride, stride);
        }
    }
    uint32_t width = source->index_header[2] == 0 ? 2 : 4;
    uint8_t *encoded = malloc((size_t)kept_indices * width);
    if (encoded == NULL) goto finish;
    result->indices = (MechBytes){ encoded, kept_indices * width };
    for (uint32_t index = 0; index < kept_indices; ++index) {
        if (width == 2 && indices[index] > UINT16_MAX) goto finish;
        for (uint32_t byte = 0; byte < width; ++byte)
            encoded[(size_t)index * width + byte] = (uint8_t)(indices[index] >> (byte * 8));
    }
    result->index_header[3] = kept_indices;
    result->batch_count = kept_batches;
    result->batches = (MechBytes){ batches, kept_batches * 16 };
    result->part_faces = part ? kept_indices / 3 : 0;
    batches = NULL;
    ok = 1;
finish:
    free(remap); free(reverse); free(indices); free(batches);
    return ok;
}

static int mech_skip_actors(MechReader *reader) {
    uint32_t actors = mech_u32(reader);
    for (uint32_t actor = 0; actor < actors && !reader->failed; ++actor) {
        mech_take(reader, 16);
        uint32_t shapes = mech_u32(reader);
        for (uint32_t shape = 0; shape < shapes && !reader->failed; ++shape) {
            uint32_t type = mech_u32(reader);
            const uint32_t sizes[] = { 4, 12, 8, 0, 0, 21 };
            if (type >= sizeof(sizes) / sizeof(sizes[0])) return 0;
            mech_take(reader, 72);
            mech_blob(reader);
            mech_take(reader, 8 + sizes[type]);
        }
        mech_take(reader, 28);
    }
    return !reader->failed;
}

static uint64_t mech_hash64(const void *data, size_t size) {
    const uint8_t *p = data;
    const uint64_t mul = UINT64_C(0xc6a4a7935bd1e995);
    uint64_t hash = (uint64_t)size * mul;
    while (size >= 8) {
        uint64_t key = mech_word(p) | (uint64_t)mech_word(p + 4) << 32;
        key *= mul;
        key ^= key >> 47;
        key *= mul;
        hash = (hash ^ key) * mul;
        size -= 8;
        p += 8;
    }
    for (size_t i = 0; i < size; ++i) hash ^= (uint64_t)p[i] << (i * 8);
    if (size) hash *= mul;
    hash ^= hash >> 47;
    hash *= mul;
    return hash ^ (hash >> 47);
}

static uint32_t mech_hash32(const char *name) {
    // IdString32 uses the high word of the engine's MurmurHash64A.
    return (uint32_t)(mech_hash64(name, strlen(name)) >> 32);
}

typedef struct { uint32_t alias; uint64_t resource; const char *name; } MechMaterial;

/* The verified v118 material tail has a blob and default material before
 * sorted, packed (IdString32, IdString64) entries and eight zero words after. */
static int mech_read_materials(MechReader *reader, MechBytes *before, MechBytes *records, MechBytes *after) {
    size_t start = reader->offset;
    mech_blob(reader);
    mech_take(reader, 8); /* default material */
    *before = (MechBytes){reader->data + start, (uint32_t)(reader->offset - start)};
    uint32_t count = mech_u32(reader);
    if (count > 8192) return 0;
    *records = mech_slice(reader, (size_t)count * 12);
    if (reader->failed) return 0;
    for (uint32_t i = 1; i < count; ++i)
        if (mech_word(records->data + (size_t)i * 12) <= mech_word(records->data + (size_t)(i - 1) * 12)) return 0;
    start = reader->offset;
    /* Secondary material map, bindings, blob, optional records, skeleton ID, final records. */
    for (unsigned i = 0; i < 8; ++i) if (mech_u32(reader) != 0) return 0;
    if (reader->failed || reader->offset != reader->size) return 0;
    *after = (MechBytes){reader->data + start, (uint32_t)(reader->offset - start)};
    return 1;
}

static int mech_material_overrides(const MechRigidUnitRecipe *recipe, MechBytes records,
    MechMaterial *added, uint32_t *count) {
    for (size_t i = 0; i < recipe->face_slot_count; ++i) {
        const MechRigidUnitFaceSlot *edit = &recipe->face_slots[i];
        uint32_t alias = mech_hash32(edit->name);
        int source_found = 0;
        for (uint32_t j = 0; j < records.size / 12; ++j) {
            const uint8_t *row = records.data + (size_t)j * 12;
            uint32_t original = mech_word(row);
            if (original == alias) return 0;
            if (original == edit->original_alias)
                source_found = (mech_word(row + 4) | (uint64_t)mech_word(row + 8) << 32) == edit->original_material;
        }
        if (!source_found) return 0;
        uint32_t at = 0;
        while (at < *count && added[at].alias < alias) ++at;
        if (at < *count && added[at].alias == alias) {
            if (strcmp(added[at].name, edit->name) != 0 || added[at].resource != edit->material) return 0;
        } else {
            memmove(&added[at + 1], &added[at], (size_t)(*count - at) * sizeof(*added));
            added[at] = (MechMaterial){alias, edit->material, edit->name};
            ++*count;
        }
    }
    return 1;
}

static void mech_write_materials(MechWriter *writer, MechBytes records, const MechMaterial *added, uint32_t count) {
    uint32_t original = 0, old_count = records.size / 12;
    mech_put(writer, old_count + count);
    for (uint32_t i = 0; i < count; ++i) {
        while (original < old_count && mech_word(records.data + (size_t)original * 12) < added[i].alias)
            mech_write(writer, records.data + (size_t)original++ * 12, 12);
        mech_put(writer, added[i].alias);
        mech_put(writer, (uint32_t)added[i].resource);
        mech_put(writer, (uint32_t)(added[i].resource >> 32));
    }
    if (original < old_count) mech_write(writer, records.data + (size_t)original * 12, (size_t)(old_count - original) * 12);
}

static void mech_free_filtered(MechGeometry *geometry) {
    if (geometry->streams == NULL) return;
    for (uint32_t stream = 0; stream < geometry->stream_count; ++stream) free((void *)geometry->streams[stream].data.data);
    free(geometry->streams);
    free((void *)geometry->indices.data);
    free((void *)geometry->batches.data);
    memset(geometry, 0, sizeof(*geometry));
}

static float mech_position(const uint8_t *data, uint32_t type, unsigned axis) {
    float result;
    if (type == 2) {
        uint32_t bits = mech_word(data + axis * 4);
        memcpy(&result, &bits, sizeof(result));
        return result;
    }
    const uint8_t *p = data + axis * 2;
    return mech_half((uint16_t)(p[0] | (uint16_t)(p[1] << 8)));
}

/* Rebatch the already filtered body, without touching its vertex order or any
 * vertex/channel bytes. Source face IDs are still available via selected[]. */
static int mech_split_face_slots(uint32_t geometry_index, const MechRigidUnitRecipe *recipe,
    const MechGeometry *source, const uint8_t *selected, const MechStream *positions,
    uint32_t position_type, MechGeometry *body) {
    uint32_t slots[MECH_MAX_FACE_SLOTS], aliases[MECH_MAX_FACE_SLOTS], slot_count = 0;
    uint32_t source_faces = source->index_header[3] / 3;
    uint32_t aliases_count = source->material_aliases.size / 4;
    uint8_t *labels = NULL, *indices = NULL, *batches = NULL;
    int ok = 0;
    for (size_t i = 0; i < recipe->face_slot_count; ++i) {
        const MechRigidUnitFaceSlot *edit = &recipe->face_slots[i];
        if (edit->geometry != geometry_index) continue;
        uint32_t first = edit->face_ids[0], last = edit->face_ids[edit->face_count - 1];
        if (first > last || last >= source_faces) goto finish;
        uint32_t batch;
        for (batch = 0; batch < source->batch_count; ++batch) {
            const uint8_t *record = source->batches.data + (size_t)batch * 16;
            uint32_t alias_index = mech_word(record), begin = mech_word(record + 4), count = mech_word(record + 8);
            if (first < begin || last >= begin + count) continue;
            if (alias_index >= aliases_count ||
                mech_word(source->material_aliases.data + (size_t)alias_index * 4) != edit->original_alias) goto finish;
            break;
        }
        if (batch == source->batch_count) goto finish;
        uint32_t alias = mech_hash32(edit->name);
        for (uint32_t j = 0; j < slot_count; ++j) if (aliases[j] == alias) goto finish;
        slots[slot_count] = batch;
        aliases[slot_count++] = alias;
        if (labels == NULL) labels = calloc(source_faces, 1);
        if (labels == NULL) goto finish;
        float lower[3] = {INFINITY, INFINITY, INFINITY}, upper[3] = {-INFINITY, -INFINITY, -INFINITY};
        for (uint32_t j = 0; j < edit->face_count; ++j) {
            uint32_t face = edit->face_ids[j];
            if (face >= source_faces || (j && edit->face_ids[j - 1] >= face) || selected[face] || labels[face]) goto finish;
            labels[face] = (uint8_t)slot_count;
            float p[3][3];
            for (unsigned corner = 0; corner < 3; ++corner) {
                uint32_t vertex = mech_index(source, face * 3 + corner);
                const uint8_t *data = positions->data.data + (size_t)vertex * positions->header[3];
                for (unsigned axis = 0; axis < 3; ++axis) {
                    p[corner][axis] = mech_position(data, position_type, axis);
                    lower[axis] = fminf(lower[axis], p[corner][axis]);
                    upper[axis] = fmaxf(upper[axis], p[corner][axis]);
                }
            }
            float a[3], b[3];
            for (unsigned axis = 0; axis < 3; ++axis) {
                a[axis] = p[1][axis] - p[0][axis];
                b[axis] = p[2][axis] - p[0][axis];
            }
            float x = a[1] * b[2] - a[2] * b[1], y = a[2] * b[0] - a[0] * b[2], z = a[0] * b[1] - a[1] * b[0];
            if (!(y < edit->max_normal_y * sqrtf(x*x + y*y + z*z))) goto finish;
        }
        for (unsigned axis = 0; axis < 3; ++axis)
            if (fabsf(lower[axis] - edit->lower[axis]) > .00001f || fabsf(upper[axis] - edit->upper[axis]) > .00001f) goto finish;
    }
    if (slot_count == 0) return 1;
    if (body->batch_count + slot_count > 8192) goto finish;
    indices = malloc(body->indices.size);
    batches = malloc((size_t)(body->batch_count + slot_count) * 16);
    if (indices == NULL || batches == NULL) goto finish;
    size_t face_bytes = source->index_header[2] == 0 ? 6 : 12;
    uint32_t input = 0, output = 0, batch_count = 0;
    for (uint32_t batch = 0; batch < source->batch_count; ++batch) {
        const uint8_t *record = source->batches.data + (size_t)batch * 16;
        uint32_t begin = mech_word(record + 4), end = begin + mech_word(record + 8), next = input;
        for (uint32_t slot = 0; slot <= slot_count; ++slot) {
            if (slot && slots[slot - 1] != batch) continue;
            uint32_t first = output;
            next = input;
            for (uint32_t f = begin; f < end; ++f) {
                if (selected[f]) continue;
                if (labels[f] == slot) {
                    memcpy(indices + (size_t)output * face_bytes, body->indices.data + (size_t)next * face_bytes, face_bytes);
                    ++output;
                }
                ++next;
            }
            if (first == output) continue;
            uint8_t *dst = batches + (size_t)batch_count++ * 16;
            memcpy(dst, record, 16);
            if (slot) mech_set_word(dst, aliases_count + slot - 1);
            mech_set_word(dst + 4, first);
            mech_set_word(dst + 8, output - first);
        }
        input = next;
    }
    if (input != body->index_header[3] / 3 || output != input) goto finish;
    free((void *)body->indices.data);
    free((void *)body->batches.data);
    body->indices.data = indices;
    body->batches = (MechBytes){ batches, batch_count * 16 };
    body->batch_count = batch_count;
    body->added_alias_count = slot_count;
    memcpy(body->added_aliases, aliases, (size_t)slot_count * 4);
    indices = batches = NULL;
    ok = 1;
finish:
    free(labels); free(indices); free(batches);
    return ok;
}

static int mech_partition(uint32_t geometry_index, const MechRigidUnitRecipe *recipe,
    uint32_t face_part_begin, uint32_t face_part_end,
    const MechGeometry *geometry, MechGeometry *body, MechGeometry *parts, uint32_t *part_faces,
    uint8_t *reuse_part) {
    uint32_t position_stream = UINT32_MAX, position_type = 0;
    uint32_t vertices = geometry->streams[0].header[2];
    uint32_t faces = geometry->index_header[3] / 3;
    MechVertex *sorted = NULL;
    uint32_t *parent = NULL;
    float *lower = NULL, *upper = NULL;
    uint8_t *selected = NULL, *component_parts = NULL;
    int ok = 0;
    *part_faces = 0;
    for (uint32_t channel = 0; channel < geometry->channel_count; ++channel) {
        const uint8_t *record = geometry->channels.data + (size_t)channel * 17;
        if (mech_word(record) == 0) {
            if (position_stream != UINT32_MAX || mech_word(record + 8) != 0) return 0;
            position_type = mech_word(record + 4);
            position_stream = mech_word(record + 12);
        }
    }
    if (position_stream >= geometry->stream_count || (position_type != 17 && position_type != 8 && position_type != 2)) return 0;
    if (geometry->streams[position_stream].header[3] < (position_type == 2 ? 12u : 6u)) return 0;
    sorted = malloc((size_t)vertices * sizeof(*sorted));
    parent = malloc((size_t)vertices * 4);
    lower = malloc((size_t)vertices * 3 * sizeof(float));
    upper = malloc((size_t)vertices * 3 * sizeof(float));
    selected = calloc(faces, 1);
    if (sorted == NULL || parent == NULL || lower == NULL || upper == NULL || selected == NULL) goto finish;
    const MechStream *stream = &geometry->streams[position_stream];
    for (uint32_t vertex = 0; vertex < vertices; ++vertex) {
        const uint8_t *data = stream->data.data + (size_t)vertex * stream->header[3];
        sorted[vertex].index = vertex;
        parent[vertex] = vertex;
        for (int axis = 0; axis < 3; ++axis) {
            float position = mech_position(data, position_type, (unsigned)axis);
            if (!isfinite(position) || fabsf(position) > 100000) goto finish;
            sorted[vertex].position[axis] = position;
            sorted[vertex].key[axis] = (int32_t)lrintf(position * 10000);
            lower[vertex * 3 + axis] = INFINITY;
            upper[vertex * 3 + axis] = -INFINITY;
        }
    }
    qsort(sorted, vertices, sizeof(*sorted), mech_vertex_compare);
    for (uint32_t vertex = 1; vertex < vertices; ++vertex) {
        if (mech_vertex_compare(&sorted[vertex - 1], &sorted[vertex]) == 0) parent[sorted[vertex].index] = mech_root(parent, sorted[vertex - 1].index);
    }
    for (uint32_t face = 0; face < faces; ++face) {
        uint32_t first = mech_index(geometry, face * 3);
        if (first >= vertices) goto finish;
        first = mech_root(parent, first);
        for (uint32_t corner = 1; corner < 3; ++corner) {
            uint32_t vertex = mech_index(geometry, face * 3 + corner);
            if (vertex >= vertices) goto finish;
            parent[mech_root(parent, vertex)] = first;
        }
    }
    for (uint32_t vertex = 0; vertex < vertices; ++vertex) {
        uint32_t component = mech_root(parent, sorted[vertex].index);
        for (int axis = 0; axis < 3; ++axis) {
            lower[component * 3 + axis] = fminf(lower[component * 3 + axis], sorted[vertex].position[axis]);
            upper[component * 3 + axis] = fmaxf(upper[component * 3 + axis], sorted[vertex].position[axis]);
        }
    }
    uint32_t expected[MECH_MAX_PARTS] = {0}, actual[MECH_MAX_PARTS] = {0};
    component_parts = calloc(vertices, 1);
    if (component_parts == NULL) goto finish;
    for (size_t record = 0; record < recipe->component_count; ++record) {
        const MechRigidUnitComponent *component = &recipe->components[record];
        if (component->geometry != geometry_index) continue;
        if (component->faces > faces - expected[component->part]) goto finish;
        expected[component->part] += component->faces;
        uint32_t matches = 0;
        for (uint32_t root = 0; root < vertices; ++root) {
            if (!isfinite(lower[root * 3])) continue;
            int equal = 1;
            for (int axis = 0; axis < 3; ++axis) {
                equal &= fabsf(lower[root * 3 + axis] - component->lower[axis]) < .0002f;
                equal &= fabsf(upper[root * 3 + axis] - component->upper[axis]) < .0002f;
            }
            if (equal) {
                if (component_parts[root]) goto finish;
                component_parts[root] = (uint8_t)(component->part + 1);
                ++matches;
            }
        }
        if (matches != 1) goto finish;
    }
    for (uint32_t face = 0; face < faces; ++face) {
        uint32_t component = mech_root(parent, mech_index(geometry, face * 3));
        selected[face] = component_parts[component];
        if (selected[face]) { ++actual[selected[face] - 1]; ++*part_faces; }
    }
    for (uint32_t part = 0; part < recipe->part_count; ++part)
        if (expected[part] != actual[part]) goto finish;
    /* Validate welded component counts before moving faces between parts. */
    for (uint32_t i = face_part_begin; i < face_part_end; ++i) {
        const MechRigidUnitFacePart *move = &recipe->face_parts[i];
        if (move->face >= faces || !selected[move->face]) goto finish;
        --actual[selected[move->face] - 1];
        selected[move->face] = (uint8_t)(move->part + 1);
        ++actual[move->part];
    }
    if (*part_faces == 0) goto finish;
    const int full_partition = *part_faces == faces;
    if (full_partition) {
        if (reuse_part == NULL) goto finish;
    } else if (!mech_filter_geometry(geometry, selected, 0, body)) {
        goto finish;
    }
    if (recipe->face_slot_count && !mech_split_face_slots(geometry_index, recipe, geometry, selected, stream, position_type, body)) goto finish;
    for (uint32_t part = 0; part < recipe->part_count; ++part) {
        if (part + 1 == recipe->omit_part_plus_one || !actual[part]) continue;
        if (!mech_filter_geometry(geometry, selected, part + 1, &parts[part])) goto finish;
        if (full_partition && *reuse_part == 0) *reuse_part = (uint8_t)(part + 1);
    }
    if (full_partition && *reuse_part == 0) goto finish;
    if (recipe->omit_part_plus_one != 0) *part_faces -= actual[recipe->omit_part_plus_one - 1];
    ok = 1;
finish:
    free(sorted); free(parent); free(lower); free(upper); free(selected); free(component_parts);
    return ok;
}

static int mech_validate_geometry(const MechGeometry *geometry) {
    if (geometry->stream_count == 0)
        return geometry->channel_count == 0 && geometry->index_header[3] == 0 &&
            geometry->indices.size == 0 && geometry->batch_count == 0;

    uint32_t vertices = geometry->streams[0].header[2];
    uint32_t index_count = geometry->index_header[3];
    uint32_t width = geometry->index_header[2] == 0 ? 2 : 4;
    if (vertices == 0 || vertices > MECH_MAX_INPUT / 6 || index_count == 0 ||
        index_count % 3 != 0 || (uint64_t)index_count * width != geometry->indices.size)
        return 0;
    for (uint32_t i = 0; i < geometry->stream_count; ++i) {
        const MechStream *stream = &geometry->streams[i];
        if (stream->header[2] != vertices || stream->header[3] == 0 ||
            (uint64_t)vertices * stream->header[3] != stream->data.size) return 0;
    }
    for (uint32_t i = 0; i < geometry->channel_count; ++i) {
        const uint8_t *channel = geometry->channels.data + (size_t)i * 17;
        uint32_t stream = mech_word(channel + 12);
        if (stream >= geometry->stream_count || mech_word(channel + 8) >= geometry->streams[stream].header[3]) return 0;
    }
    uint32_t covered = 0;
    for (uint32_t i = 0; i < geometry->batch_count; ++i) {
        const uint8_t *batch = geometry->batches.data + (size_t)i * 16;
        uint32_t first = mech_word(batch + 4), faces = mech_word(batch + 8);
        if (first != covered || faces > index_count / 3 - covered) return 0;
        covered += faces;
    }
    if (covered != index_count / 3) return 0;
    for (uint32_t i = 0; i < index_count; ++i)
        if (mech_index(geometry, i) >= vertices) return 0;
    return 1;
}

static void mech_put_floats(MechWriter *writer, const float *floats, size_t count) {
    for (size_t i = 0; i < count; ++i) {
        uint32_t bits;
        memcpy(&bits, &floats[i], 4);
        mech_put(writer, bits);
    }
}

static int mech_bind_part_mesh(MechMesh *mesh, const char *prefix, uint32_t source_mesh, uint32_t part, uint32_t source_nodes) {
    char name[96];
    int length = snprintf(name, sizeof(name), "%s_%u_%u", prefix, source_mesh, part);
    if (length < 0 || (size_t)length >= sizeof(name)) return 0;
    mech_set_word(mesh->data, mech_hash32(name));
    mech_set_word(mesh->data + 4, source_nodes + part);
    return 1;
}

void MechRigidUnit_Free(MechRigidUnitResult *out) {
    if (out == NULL) return;
    free(out->data);
    memset(out, 0, sizeof(*out));
}

int MechRigidUnit_Prepare(const void *payload, size_t payload_size,
    const void *stream_data, size_t stream_size, const MechRigidUnitRecipe *recipe,
    MechRigidUnitResult *out, char *error, size_t error_capacity) {
    MechReader reader = { payload, payload_size, 0, 0 }, stream = { stream_data, stream_size, 0, 0 };
    MechWriter writer = {0};
    MechGeometry *geometries = NULL, *body = NULL, *parts_by_geometry = NULL;
    MechMesh *meshes = NULL;
    MechLod *lods = NULL;
    struct { uint32_t first, count; } *part_mesh = NULL;
    uint8_t *streamed = NULL, *recipe_geometry = NULL, *reuse_part = NULL, *deferred_geo = NULL;
    uint32_t *geo_remap = NULL;
    uint32_t geometry_count = 0, mesh_count = 0, lod_count = 0, node_count = 0;
    uint32_t parts = 0, reused_meshes = 0, part_faces = 0;
    uint32_t part_names[MECH_MAX_PARTS];
    MechBytes node_local, node_world, node_parent, node_names, node_extra, middle, tail_before_finder, tail_after_finder;
    MechBytes prefix_meta, material_before = {0}, material_records = {0}, material_after = {0};
    MechMaterial added_materials[MECH_MAX_FACE_SLOTS];
    uint32_t added_material_count = 0;
    int result = 0;
    const char *failure = "Invalid rigid unit arguments or recipe";
    if (error != NULL && error_capacity) error[0] = '\0';
    if (out == NULL) goto finish;
    if (out->data != NULL) {
        if (error != NULL && error_capacity) snprintf(error, error_capacity, "Free the previous rigid unit result first");
        return 0;
    }
    memset(out, 0, sizeof(*out));
    if (recipe == NULL || recipe->part_count == 0 || recipe->part_count > MECH_MAX_PARTS ||
        recipe->omit_part_plus_one > recipe->part_count || recipe->part_names == NULL || recipe->components == NULL || !recipe->component_count ||
        recipe->component_count > 65536 || recipe->mesh_name_prefix == NULL ||
        recipe->face_slot_count > MECH_MAX_FACE_SLOTS ||
        (recipe->face_slot_count && (recipe->face_slots == NULL || recipe->stream_size == 0)) ||
        recipe->allow_full_partition > 1 || (recipe->allow_full_partition && stream_size && !recipe->stream_size) ||
        recipe->face_part_count > MECH_MAX_INPUT / 6 ||
        (recipe->face_part_count && (recipe->face_parts == NULL || (stream_size && !recipe->stream_size))) ||
        strlen(recipe->mesh_name_prefix) > 63 || payload == NULL ||
        payload_size == 0 || payload_size > MECH_MAX_INPUT || stream_size > MECH_MAX_INPUT ||
        (stream_size != 0 && stream_data == NULL)) goto finish;

    const uint32_t part_count = recipe->part_count;
    for (uint32_t part = 0; part < part_count; ++part) {
        const char *name = recipe->part_names[part];
        if (name == NULL || name[0] == '\0' || strlen(name) > 63) goto finish;
        part_names[part] = mech_hash32(name);
        for (uint32_t p = 0; p < part; ++p)
            if (part_names[p] == part_names[part]) goto finish;
    }
    failure = "Original unit fingerprint changed; refresh the component recipe";
    if (payload_size != recipe->payload_size || mech_hash64(payload, payload_size) != recipe->payload_hash) goto finish;
    failure = "Original unit stream fingerprint changed; refresh the component recipe";
    if (recipe->stream_size != 0 &&
        (stream_size != recipe->stream_size || mech_hash64(stream_data, stream_size) != recipe->stream_hash)) goto finish;
    failure = "Unsupported rigid unit header or geometry records";
    if (mech_u32(&reader) != MECH_RIGID_UNIT_VERSION) goto finish;
    geometry_count = mech_u32(&reader);
    if (geometry_count == 0 || geometry_count > 4096) goto finish;
    geometries = calloc(geometry_count, sizeof(*geometries));
    body = calloc(geometry_count, sizeof(*body));
    parts_by_geometry = calloc((size_t)geometry_count * part_count, sizeof(*parts_by_geometry));
    streamed = calloc(geometry_count, 1);
    recipe_geometry = calloc(geometry_count, 1);
    deferred_geo = calloc(geometry_count, 1);
    geo_remap = calloc(geometry_count, sizeof(*geo_remap));
    if (recipe->allow_full_partition) reuse_part = calloc(geometry_count, 1);
    if (geometries == NULL || body == NULL || parts_by_geometry == NULL || streamed == NULL ||
        recipe_geometry == NULL || deferred_geo == NULL || geo_remap == NULL ||
        (recipe->allow_full_partition && reuse_part == NULL)) goto finish;
    for (size_t i = 0; i < recipe->component_count; ++i) {
        const MechRigidUnitComponent *component = &recipe->components[i];
        if (component->geometry >= geometry_count || component->part >= part_count || component->faces == 0) goto finish;
        for (unsigned axis = 0; axis < 3; ++axis)
            if (!isfinite(component->lower[axis]) || !isfinite(component->upper[axis]) ||
                component->lower[axis] > component->upper[axis]) goto finish;
        recipe_geometry[component->geometry] = 1;
    }
    failure = "Invalid face-part recipe ordering or target";
    for (uint32_t i = 0; i < recipe->face_part_count; ++i) {
        const MechRigidUnitFacePart *move = &recipe->face_parts[i];
        if (move->geometry >= geometry_count || !recipe_geometry[move->geometry] || move->part >= part_count) goto finish;
        if (i > 0) {
            const MechRigidUnitFacePart *previous = &recipe->face_parts[i - 1];
            if (previous->geometry > move->geometry ||
                (previous->geometry == move->geometry && previous->face >= move->face)) goto finish;
        }
    }
    failure = "Unsupported rigid unit header or geometry records";
    for (size_t i = 0; i < recipe->face_slot_count; ++i) {
        const MechRigidUnitFaceSlot *edit = &recipe->face_slots[i];
        if (edit->geometry >= geometry_count || !recipe_geometry[edit->geometry] || !edit->original_alias ||
            !edit->original_material || !edit->material || edit->face_ids == NULL || edit->face_count == 0 ||
            edit->face_count > MECH_MAX_INPUT / 6 || edit->name == NULL || edit->name[0] == '\0' || strlen(edit->name) > 63 ||
            !(edit->max_normal_y >= -1 && edit->max_normal_y < 0)) goto finish;
        for (unsigned axis = 0; axis < 3; ++axis)
            if (!isfinite(edit->lower[axis]) || !isfinite(edit->upper[axis]) || edit->lower[axis] > edit->upper[axis]) goto finish;
    }
    for (uint32_t index = 0; index < geometry_count && !reader.failed; ++index) mech_read_geometry(&reader, &geometries[index]);
    if (reader.failed) goto finish;
    /* Skin rigs are not described by the rigid recipe. Non-skinned simple
     * animation tables on static props are stripped because appended part
     * nodes change the scene graph node count. */
    if (mech_u32(&reader) != 0) goto finish;
    mech_blob(&reader);
    uint32_t anim_groups = mech_u32(&reader);
    for (uint32_t g = 0; g < anim_groups && !reader.failed; ++g) {
        mech_u32(&reader);
        mech_words(&reader);
    }
    if (reader.failed) goto finish;
    static const uint8_t empty_prefix_meta[12] = {0};
    prefix_meta = (MechBytes){ empty_prefix_meta, sizeof(empty_prefix_meta) };
    node_count = mech_u32(&reader);
    if (node_count == 0 || node_count > UINT16_MAX - part_count) goto finish;
    node_local = mech_slice(&reader, (size_t)node_count * 60);
    node_world = mech_slice(&reader, (size_t)node_count * 64);
    node_parent = mech_slice(&reader, (size_t)node_count * 4);
    node_names = mech_slice(&reader, (size_t)node_count * 4);
    if (reader.failed) goto finish;
    for (uint32_t node = 0; node < node_count; ++node) {
        uint32_t name = mech_word(node_names.data + (size_t)node * 4);
        for (uint32_t part = 0; part < part_count; ++part)
            if (name == part_names[part]) goto finish;
    }
    size_t extra_offset = reader.offset;
    uint32_t extras = mech_u32(&reader);
    if (extras > (reader.size - reader.offset) / 8) goto finish;
    mech_take(&reader, (size_t)extras * 8);
    node_extra = (MechBytes){ reader.data + extra_offset, (uint32_t)(reader.offset - extra_offset) };
    mesh_count = mech_u32(&reader);
    if (mesh_count == 0 || mesh_count > 8192) goto finish;
    meshes = calloc(mesh_count, sizeof(*meshes));
    part_mesh = calloc(mesh_count, sizeof(*part_mesh));
    if (meshes == NULL || part_mesh == NULL) goto finish;
    const void *mesh_data = mech_take(&reader, (size_t)mesh_count * sizeof(*meshes));
    if (mesh_data == NULL) goto finish;
    memcpy(meshes, mesh_data, (size_t)mesh_count * sizeof(*meshes));
    for (uint32_t mesh = 0; mesh < mesh_count; ++mesh) {
        if (mech_word(meshes[mesh].data + 4) >= node_count || mech_word(meshes[mesh].data + 8) > geometry_count) goto finish;
    }
    failure = "Unsupported rigid unit actor, LOD or tail records";
    size_t middle_offset = reader.offset;
    if (!mech_skip_actors(&reader) || !mech_skip_actors(&reader)) goto finish;
    mech_words(&reader);
    uint32_t cameras = mech_u32(&reader);
    if (cameras > (reader.size - reader.offset) / 32) goto finish;
    mech_take(&reader, (size_t)cameras * 32);
    if (mech_u32(&reader) != 0) goto finish; /* no light records */
    mech_blob(&reader);
    middle = (MechBytes){ reader.data + middle_offset, (uint32_t)(reader.offset - middle_offset) };
    lod_count = mech_u32(&reader);
    if (reader.failed || lod_count == 0 || lod_count > 128) goto finish;
    lods = calloc(lod_count, sizeof(*lods));
    if (lods == NULL) goto finish;
    for (uint32_t index = 0; index < lod_count; ++index) {
        MechLod *lod = &lods[index];
        lod->header = mech_slice(&reader, 16);
        lod->step_count = mech_u32(&reader);
        if (reader.failed || lod->step_count == 0 || lod->step_count > 128) goto finish;
        lod->steps = calloc(lod->step_count, sizeof(*lod->steps));
        if (lod->steps == NULL) goto finish;
        for (uint32_t step = 0; step < lod->step_count; ++step) {
            lod->steps[step].range = mech_slice(&reader, 8);
            lod->steps[step].meshes = mech_words(&reader);
            /* Per-step external ranges are cleared when writing inline geometry. */
            mech_take(&reader, 8);
        }
        lod->bounds = mech_slice(&reader, 48);
        lod->stream_order = mech_words(&reader);
        mech_take(&reader, 5);
        if (reader.failed) goto finish;
    }
    size_t tail_offset = reader.offset;
    for (uint32_t i = 0; i < 5; ++i) if (mech_u32(&reader) != 0) goto finish;
    mech_take(&reader, 1);
    mech_blob(&reader);
    if (mech_blob(&reader).size != 0) goto finish; /* Verified v118 extra empty field. */
    mech_blob(&reader);
    uint32_t visibility_groups = mech_u32(&reader);
    for (uint32_t i = 0; i < visibility_groups && !reader.failed; ++i) { mech_take(&reader, 4); mech_words(&reader); }
    mech_blob(&reader);
    mech_blob(&reader);
    size_t finder_offset = reader.offset;
    mech_blob(&reader);
    if (reader.failed) goto finish;
    tail_before_finder = (MechBytes){ reader.data + tail_offset, (uint32_t)(finder_offset - tail_offset) };
    tail_after_finder = (MechBytes){ reader.data + reader.offset, (uint32_t)(payload_size - reader.offset) };
    if (recipe->face_slot_count) {
        failure = "Unsupported v118 material table or face slot mapping";
        if (!mech_read_materials(&reader, &material_before, &material_records, &material_after) ||
            !mech_material_overrides(recipe, material_records, added_materials, &added_material_count)) goto finish;
        for (uint32_t i = 0; i < geometry_count; ++i) {
            const MechBytes aliases = geometries[i].material_aliases;
            for (uint32_t slot = 0; slot < aliases.size / 4; ++slot)
                for (uint32_t j = 0; j < added_material_count; ++j)
                    if (mech_word(aliases.data + (size_t)slot * 4) == added_materials[j].alias) goto finish;
        }
    }

    failure = "Original unit stream range is missing, truncated or unsupported";
    for (uint32_t index = 0; index < lod_count; ++index) {
        for (uint32_t order = 0; order < lods[index].stream_order.size / 4; ++order) {
            uint32_t mesh = mech_word(lods[index].stream_order.data + (size_t)order * 4);
            if (mesh >= mesh_count) goto finish;
            uint32_t geometry = mech_word(meshes[mesh].data + 8);
            if (geometry == 0 || streamed[geometry - 1]) goto finish;
            streamed[geometry - 1] = 1;
            MechGeometry *current = &geometries[geometry - 1];
            mech_take(&stream, 4);
            for (uint32_t i = 0; i < current->stream_count; ++i) {
                MechStream *vertex = &current->streams[i];
                if (vertex->data.size == 0) vertex->data = mech_blob(&stream);
            }
            if (current->indices.size == 0) current->indices = mech_blob(&stream);
            if (stream.failed) goto finish;
        }
    }
    if (stream.offset != stream.size) goto finish;

    failure = "Original geometry or component recipe did not match";
    uint32_t face_part_cursor = 0;
    for (uint32_t geometry = 0; geometry < geometry_count; ++geometry) {
        MechGeometry *current = &geometries[geometry];
        if (!mech_validate_geometry(current)) goto finish;
        if (!recipe_geometry[geometry]) continue;
        uint32_t begin = face_part_cursor, count;
        while (face_part_cursor < recipe->face_part_count && recipe->face_parts[face_part_cursor].geometry == geometry)
            ++face_part_cursor;
        if (current->stream_count == 0 ||
            !mech_partition(geometry, recipe, begin, face_part_cursor, current, &body[geometry],
                &parts_by_geometry[(size_t)geometry * part_count], &count, reuse_part ? &reuse_part[geometry] : NULL) ||
            count > UINT32_MAX - part_faces) goto finish;
        part_faces += count;
    }
    for (uint32_t mesh = 0; mesh < mesh_count; ++mesh) {
        uint32_t geometry = mech_word(meshes[mesh].data + 8);
        if (geometry == 0) continue;
        uint32_t reused = reuse_part ? reuse_part[geometry - 1] : 0;
        if (!reused && !body[geometry - 1].streams) continue;
        /* A reused geometry must have precisely one source renderable. */
        if (reused && recipe_geometry[geometry - 1] != 1) goto finish;
        recipe_geometry[geometry - 1] = 2;
        part_mesh[mesh].first = mesh_count + parts;
        const MechGeometry *split = &parts_by_geometry[(size_t)(geometry - 1) * part_count];
        for (uint32_t part = 0; part < part_count; ++part)
            if (part + 1 != reused && split[part].part_faces) ++part_mesh[mesh].count;
        parts += part_mesh[mesh].count;
        if (reused) ++reused_meshes;
    }
    for (uint32_t i = 0; i < geometry_count; ++i)
        if (recipe_geometry[i] == 1) goto finish;
    if (parts + reused_meshes == 0 || part_faces == 0) goto finish;

    failure = "Derived rigid unit could not be serialized";
    /* UnitResource::create_render_objects exits its geometry loop early upon
     * encountering a mesh with flag 0x4000. Keep such geometries at the end of
     * the geometry table so all appended part geometries are uploaded first. */
    for (uint32_t mesh = 0; mesh < mesh_count; ++mesh) {
        uint32_t geometry = mech_word(meshes[mesh].data + 8);
        if (geometry != 0 && (mech_word(meshes[mesh].data + 16) & MECH_TERMINAL_MESH) != 0 && !recipe_geometry[geometry - 1]) {
            deferred_geo[geometry - 1] = 1;
        }
    }
    mech_put(&writer, MECH_RIGID_UNIT_VERSION);
    mech_put(&writer, geometry_count + parts);
    uint32_t written_geos = 0;
    for (uint32_t index = 0; index < geometry_count; ++index) {
        if (deferred_geo[index]) continue;
        uint32_t reused = reuse_part ? reuse_part[index] : 0;
        const MechGeometry *current = body[index].streams ? &body[index] : &geometries[index];
        if (reused) current = &parts_by_geometry[(size_t)index * part_count + reused - 1];
        mech_write_geometry(&writer, current);
        geo_remap[index] = ++written_geos;
    }
    const uint32_t added_geo_base = written_geos;
    for (uint32_t mesh = 0; mesh < mesh_count; ++mesh) {
        if (part_mesh[mesh].count == 0) continue;
        uint32_t geometry = mech_word(meshes[mesh].data + 8) - 1;
        uint32_t reused = reuse_part ? reuse_part[geometry] : 0;
        const MechGeometry *split = &parts_by_geometry[(size_t)geometry * part_count];
        for (uint32_t part = 0; part < part_count; ++part) {
            if (part + 1 != reused && split[part].part_faces) {
                mech_write_geometry(&writer, &split[part]);
                ++written_geos;
            }
        }
    }
    for (uint32_t index = 0; index < geometry_count; ++index) {
        if (!deferred_geo[index]) continue;
        mech_write_geometry(&writer, &geometries[index]);
        geo_remap[index] = ++written_geos;
    }
    if (written_geos != geometry_count + parts) goto finish;
    mech_copy(&writer, prefix_meta);
    mech_put(&writer, node_count + part_count);
    const float local_identity[15] = { 1,0,0, 0,1,0, 0,0,1, 0,0,0, 1,1,1 };
    const float world_identity[16] = { 1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1 };
    mech_copy(&writer, node_local);
    for (uint32_t part = 0; part < part_count; ++part) mech_put_floats(&writer, local_identity, 15);
    mech_copy(&writer, node_world);
    for (uint32_t part = 0; part < part_count; ++part) mech_put_floats(&writer, world_identity, 16);
    mech_copy(&writer, node_parent);
    for (uint32_t part = 0; part < part_count; ++part) mech_put(&writer, 1); /* encoded parent: root */
    mech_copy(&writer, node_names);
    for (uint32_t part = 0; part < part_count; ++part) mech_put(&writer, part_names[part]);
    mech_copy(&writer, node_extra);
    mech_put(&writer, mesh_count + parts);
    for (uint32_t mesh = 0; mesh < mesh_count; ++mesh) {
        mech_set_word(meshes[mesh].data + 16, mech_word(meshes[mesh].data + 16) & ~MECH_STREAMED_MESH);
        uint32_t geometry = mech_word(meshes[mesh].data + 8);
        uint32_t reused = reuse_part && geometry ? reuse_part[geometry - 1] : 0;
        if (reused && !mech_bind_part_mesh(&meshes[mesh], recipe->mesh_name_prefix, mesh, reused - 1, node_count)) goto finish;
        MechMesh out_mesh = meshes[mesh];
        if (geometry != 0) mech_set_word(out_mesh.data + 8, geo_remap[geometry - 1]);
        mech_write(&writer, out_mesh.data, sizeof(out_mesh.data));
    }
    uint32_t added = 0;
    for (uint32_t mesh = 0; mesh < mesh_count; ++mesh) {
        if (part_mesh[mesh].count == 0) continue;
        uint32_t geometry = mech_word(meshes[mesh].data + 8) - 1;
        uint32_t reused = reuse_part ? reuse_part[geometry] : 0;
        const MechGeometry *split = &parts_by_geometry[(size_t)geometry * part_count];
        for (uint32_t index = 0; index < part_count; ++index) {
            if (index + 1 == reused || !split[index].part_faces) continue;
            MechMesh part = meshes[mesh];
            if (!mech_bind_part_mesh(&part, recipe->mesh_name_prefix, mesh, index, node_count)) goto finish;
            mech_set_word(part.data + 8, added_geo_base + ++added);
            mech_write(&writer, part.data, sizeof(part.data));
        }
    }
    mech_copy(&writer, middle);
    mech_put(&writer, lod_count);
    for (uint32_t index = 0; index < lod_count; ++index) {
        const MechLod *lod = &lods[index];
        mech_copy(&writer, lod->header);
        mech_put(&writer, lod->step_count);
        for (uint32_t step = 0; step < lod->step_count; ++step) {
            const MechStep *current = &lod->steps[step];
            uint32_t count = current->meshes.size / 4, expanded = count;
            for (uint32_t item = 0; item < count; ++item) {
                uint32_t mesh = mech_word(current->meshes.data + (size_t)item * 4);
                if (mesh >= mesh_count || UINT32_MAX - expanded < part_mesh[mesh].count) goto finish;
                expanded += part_mesh[mesh].count;
            }
            mech_copy(&writer, current->range);
            mech_put(&writer, expanded);
            mech_copy(&writer, current->meshes);
            for (uint32_t item = 0; item < count; ++item) {
                uint32_t mesh = mech_word(current->meshes.data + (size_t)item * 4);
                for (uint32_t part = 0; part < part_mesh[mesh].count; ++part)
                    mech_put(&writer, part_mesh[mesh].first + part);
            }
            mech_put(&writer, 0);
            mech_put(&writer, 0);
        }
        mech_write(&writer, lod->bounds.data, 40);
        mech_put(&writer, mech_word(lod->bounds.data + 40) & ~MECH_STREAMED_MESH);
        mech_write(&writer, lod->bounds.data + 44, 4);
        mech_put(&writer, 0);
        mech_put(&writer, 0);
        const uint8_t no_stream = 0;
        mech_write(&writer, &no_stream, 1);
    }
    mech_copy(&writer, tail_before_finder);
    /* The old static triangle finder refers to the original, unsplit geometry. */
    mech_put(&writer, 0);
    if (recipe->face_slot_count) {
        mech_copy(&writer, material_before);
        mech_write_materials(&writer, material_records, added_materials, added_material_count);
        mech_copy(&writer, material_after);
    } else {
        mech_copy(&writer, tail_after_finder);
    }
    if (writer.failed) goto finish;
    *out = (MechRigidUnitResult){ .data = writer.data, .size = writer.size };
    writer.data = NULL;
    result = 1;
finish:
    if (!result && error != NULL && error_capacity)
        snprintf(error, error_capacity, "%s (payload offset %zu, stream offset %zu)", failure, reader.offset, stream.offset);
    if (geometries) for (uint32_t i = 0; i < geometry_count; ++i) free(geometries[i].streams);
    if (body) for (uint32_t i = 0; i < geometry_count; ++i) mech_free_filtered(&body[i]);
    if (parts_by_geometry) for (size_t i = 0; i < (size_t)geometry_count * recipe->part_count; ++i) mech_free_filtered(&parts_by_geometry[i]);
    if (lods) for (uint32_t i = 0; i < lod_count; ++i) free(lods[i].steps);
    free(reuse_part); free(recipe_geometry); free(deferred_geo); free(geo_remap); free(streamed); free(geometries); free(body); free(parts_by_geometry);
    free(meshes); free(lods); free(part_mesh); free(writer.data);
    return result;
}
