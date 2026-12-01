#ifndef MECH_RIGID_UNIT_H
#define MECH_RIGID_UNIT_H

#include <stddef.h>
#include <stdint.h>

typedef struct MechRigidUnitComponent {
    uint32_t geometry; /* zero-based source geometry */
    uint32_t part;
    float lower[3], upper[3];
    uint32_t faces;
} MechRigidUnitComponent;

typedef struct MechRigidUnitFaceSlot {
    uint32_t geometry; /* zero-based source geometry; faces must stay on its static body */
    uint32_t original_alias;
    uint64_t original_material;
    const char *name; /* new IdString32 material slot name */
    uint64_t material;
    const uint32_t *face_ids; /* sorted, zero-based source faces in a single batch */
    uint32_t face_count;
    float lower[3], upper[3]; /* measured position envelope */
    float max_normal_y; /* ordered geometric face normal must point forward */
} MechRigidUnitFaceSlot;

typedef struct MechRigidUnitFacePart {
    uint32_t geometry, face, part; /* all zero-based; face is geometry-wide, not batch-relative */
} MechRigidUnitFacePart;

typedef struct MechRigidUnitRecipe {
    size_t payload_size;
    uint64_t payload_hash; /* MurmurHash64A, seed zero */
    uint32_t part_count;
    const char *const *part_names;
    size_t component_count;
    const MechRigidUnitComponent *components;
    const char *mesh_name_prefix;
    size_t stream_size; /* zero permits structurally validated, unpinned raw stream bytes */
    uint64_t stream_hash; /* MurmurHash64A, seed zero; required when stream_size is nonzero */
    uint32_t omit_part_plus_one; /* Zero preserves all faces; otherwise validate this part but do not emit its meshes. */
    const MechRigidUnitFaceSlot *face_slots; /* optional static material splits */
    size_t face_slot_count;
    const MechRigidUnitFacePart *face_parts; /* claimed faces only, strictly sorted by (geometry, face) */
    uint32_t face_part_count;
    uint32_t allow_full_partition; /* 0 by default; 1 permits reusing a fully claimed geometry's original mesh slot */
} MechRigidUnitRecipe;

typedef struct MechRigidUnitResult {
    uint8_t *data;
    size_t size;
} MechRigidUnitResult;

/* Synchronous; inputs are borrowed. Pass the full raw stream range (NULL/0 for
 * inline-only) and a zeroed or freed result. Returns 1 with owned data, or 0
 * with an empty result and an error if a buffer was supplied. */
int MechRigidUnit_Prepare(const void *payload, size_t payload_size,
    const void *stream, size_t stream_size, const MechRigidUnitRecipe *recipe,
    MechRigidUnitResult *out, char *error, size_t error_capacity);
void MechRigidUnit_Free(MechRigidUnitResult *out);

#endif
