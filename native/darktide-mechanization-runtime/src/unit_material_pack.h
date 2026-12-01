#ifndef MECH_UNIT_MATERIAL_PACK_H
#define MECH_UNIT_MATERIAL_PACK_H

#include <stddef.h>
#include <stdint.h>

#define MECH_MATERIAL_PACK_MAX_ENTRIES 32u

typedef struct MechUnitMaterialEntry {
    uint64_t name;
    uint8_t *data;
    size_t size;
} MechUnitMaterialEntry;

typedef struct MechUnitMaterialPack {
    uint32_t count;
    MechUnitMaterialEntry entries[MECH_MATERIAL_PACK_MAX_ENTRIES];
} MechUnitMaterialPack;

/* Resolve and pin the installed codec on the owner thread before starting the
 * worker. The worker calls the codec, not the game engine. */
typedef intptr_t (*MechOodleDecode)(const void *, intptr_t, void *, intptr_t,
    int, int, int, void *, intptr_t, void *, void *, void *, intptr_t, int);
typedef intptr_t (*MechOodleEncode)(int, const void *, intptr_t, void *, int,
    void *, void *, void *, void *, intptr_t);
typedef intptr_t (*MechOodleBufferSize)(int, intptr_t);

typedef struct MechUnitMaterialSource {
    wchar_t data_root[4096];
    MechOodleDecode decode;
    MechOodleEncode encode;
    MechOodleBufferSize buffer_size;
} MechUnitMaterialSource;

int mech_unit_material_source_init(MechUnitMaterialSource *source, char *error, size_t cap);
int mech_unit_material_pack_generate(const MechUnitMaterialSource *source, MechUnitMaterialPack *pack, char *error, size_t cap);
void mech_unit_material_pack_free(MechUnitMaterialPack *pack);

#endif
