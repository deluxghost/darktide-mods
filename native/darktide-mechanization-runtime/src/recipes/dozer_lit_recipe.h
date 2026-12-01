#ifndef MECH_DOZER_LIT_RECIPE_H
#define MECH_DOZER_LIT_RECIPE_H

#include "dozer_recipe.h"

/* Source geometries 1..4 are the four LODs; 0 is the shared wheel overlay.
 * The lenses share a slot with non-lens faces, so split only the side lens
 * component and the front faces of the fused main housing. Bounds and normals
 * are in authored space, before the root's pi rotation. */
static const uint32_t mech_dozer_side_lod0[] = {44693,44694,44695,44696,44697,44698,44699,44700,44701,44702,44703};
static const uint32_t mech_dozer_side_lod1[] = {22413,22414,22415,22416,22417,22418,22419,22420,22421};
static const uint32_t mech_dozer_side_lod2[] = {11172,11173,11174,11175};
static const uint32_t mech_dozer_side_lod3[] = {5560,5561,5562};
static const uint32_t mech_dozer_main_lod0[] = {
    44753,44754,44755,44756,44757,44758,44759,44760,44761,44762,44763,44764,44765,44767,44768,44769,
    44770,44772,44775,44788,44795,44796,44797,44798,44800,44841,44842,44843,44844,44845,44846,44847,
    44848,44849,44850,44851,44852,44853,44854,44855,44856,44857,44858,44859,44860,44861,44863,44864,
    44875,44876,44878,44883,44884,44889,44890,44891,44892,44893,44894,44895,44896,44897,44898,44899
};
static const uint32_t mech_dozer_main_lod1[] = {22436,22439,22445,22448,22449,22450,22451,22452,22453,22456,22463,22465,22466,22467};
static const uint32_t mech_dozer_main_lod2[] = {11176,11178,11179,11182,11183};
static const uint32_t mech_dozer_main_lod3[] = {5564,5565,5566};

/* Target material is the stock basic_il_white_01. */
#define MECH_LENS(geo, lens, lod) \
    geo, UINT32_C(0xe018d2bd), UINT64_C(0x85d96f14db726a0f), "mechanization_lens_" #lens, \
    UINT64_C(0x0854a84c2fdb965e), mech_dozer_##lens##_lod##lod, \
    sizeof(mech_dozer_##lens##_lod##lod) / sizeof(uint32_t)

static const MechRigidUnitFaceSlot mech_dozer_lens_faces[] = {
    {MECH_LENS(1, side, 0), { .437744140625f,-1.2236328125f,1.7177734375f}, {.62939453125f,-1.2236328125f,1.9072265625f}, -.996f},
    {MECH_LENS(1, main, 0), {-.1019287109375f,-1.6201171875f,1.8388671875f}, {.1019287109375f,-1.609375f,2.041015625f}, -.85f},
    {MECH_LENS(2, side, 1), { .43017578125f,-1.228515625f,1.7099609375f}, {.63720703125f,-1.224609375f,1.916015625f}, -.996f},
    {MECH_LENS(2, main, 1), {-.10955810546875f,-1.6201171875f,1.8369140625f}, {.098876953125f,-1.6015625f,2.04296875f}, -.85f},
    {MECH_LENS(3, side, 2), { .43408203125f,-1.228515625f,1.7099609375f}, {.62939453125f,-1.224609375f,1.919921875f}, -.996f},
    {MECH_LENS(3, main, 2), {-.1044921875f,-1.6201171875f,1.845703125f}, {.1192626953125f,-1.59765625f,2.05078125f}, -.85f},
    {MECH_LENS(4, side, 3), { .43408203125f,-1.228515625f,1.7099609375f}, {.64794921875f,-1.224609375f,1.919921875f}, -.996f},
    {MECH_LENS(4, main, 3), {-.1219482421875f,-1.6171875f,1.8134765625f}, {.10595703125f,-1.5888671875f,2.03125f}, -.85f},
};
#undef MECH_LENS

static const MechRigidUnitRecipe mech_dozer_lit_recipe = {
    MECH_DOZER_RECIPE_BASE,
    mech_dozer_lens_faces, sizeof(mech_dozer_lens_faces) / sizeof(*mech_dozer_lens_faces),
    NULL, 0, /* face_parts, face_part_count */
    0, /* allow_full_partition */
};

#endif
