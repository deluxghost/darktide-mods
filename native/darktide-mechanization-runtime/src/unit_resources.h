#ifndef MECH_UNIT_RESOURCES_H
#define MECH_UNIT_RESOURCES_H

#include <stddef.h>
#include <stdint.h>

#include "unit_material_pack.h"

#define MECH_DOZER_RESOURCE "mechanization/derived/dozer_01"
#define MECH_DOZER_ARM_RESOURCE "mechanization/derived/dozer_02"
#define MECH_DOZER_SOURCE_HASH UINT64_C(0xed09441eddaa747c)
#define MECH_DEMOLISHER_RESOURCE "mechanization/derived/demolisher_01"
#define MECH_DEMOLISHER_SOURCE_HASH UINT64_C(0x21dac8219c9ec07e)
#define MECH_CHIMERA_RESOURCE "mechanization/derived/chimera_01"
#define MECH_CHIMERA_SOURCE_HASH UINT64_C(0x853bdcf7c814dfbb)

enum MechUnitResourceState {
    MECH_UNIT_IDLE = 0,
    MECH_UNIT_PREPARING = 1,
    MECH_UNIT_LOADING = 2,
    MECH_UNIT_READY = 3,
    MECH_UNIT_RELEASING = 4,
    MECH_UNIT_FAILED = 5
};

typedef enum MechDerivedUnit {
    MECH_UNIT_DOZER_ARM = 0,
    MECH_UNIT_DOZER_ROOT,
    MECH_UNIT_DEMOLISHER_ROOT,
    MECH_UNIT_CHIMERA_ROOT,
    MECH_DERIVED_UNIT_COUNT
} MechDerivedUnit;

typedef enum MechSourceSlot {
    MECH_SOURCE_DOZER = 0,
    MECH_SOURCE_DEMOLISHER = 1,
    MECH_SOURCE_CHIMERA = 2,
    MECH_SOURCE_COUNT
} MechSourceSlot;

typedef struct MechUnitSource {
    const uint8_t *payload;
    size_t payload_size;
    uint64_t stream_range;
    char stream_path[40];
} MechUnitSource;

/* Engine boundary; initialize/submit/ready/drop on the owner thread.
 * Source is published by the loader callback and immutable for the process. */
int mech_unit_engine_initialize(char *error, size_t cap);
int mech_unit_engine_source(MechSourceSlot slot, MechUnitSource *source);
int mech_unit_engine_submit(MechDerivedUnit unit, const uint8_t *data, size_t size, int require_materials, char *error, size_t cap);
int mech_unit_engine_ready(MechDerivedUnit unit, char *error, size_t cap);
/* Drop advances one retirement step: 1 done, 0 progress, -1 retain lease. */
int mech_unit_engine_drop(MechDerivedUnit unit, char *error, size_t cap);
/* Poll and drop borrow the same immutable pack until drop reports success.
 * Material drop has the same one-step result contract as unit drop. */
int mech_unit_engine_material_poll(const MechUnitMaterialPack *pack, char *error, size_t cap);
int mech_unit_engine_material_drop(const MechUnitMaterialPack *pack, char *error, size_t cap);

#endif
