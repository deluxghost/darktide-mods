#ifndef DTINTUTILS_RESOURCE_LAYOUT_INTERNAL_H
#define DTINTUTILS_RESOURCE_LAYOUT_INTERNAL_H

#include "../dtintutils_internal.h"
#include "../../include/dtintutils_resource.h"

enum {
    DTINTUTILS_RES_REG_RAX = 0,
    DTINTUTILS_RES_REG_RCX = 1,
    DTINTUTILS_RES_REG_RDX = 2,
    DTINTUTILS_RES_REG_RBX = 3,
    DTINTUTILS_RES_REG_RSP = 4,
    DTINTUTILS_RES_REG_RBP = 5,
    DTINTUTILS_RES_REG_RSI = 6,
    DTINTUTILS_RES_REG_RDI = 7,
    DTINTUTILS_RES_REG_R8 = 8,
    DTINTUTILS_RES_REG_R9 = 9,
    DTINTUTILS_RES_REG_R12 = 12,
    DTINTUTILS_RES_REG_R13 = 13,
    DTINTUTILS_RES_REG_R14 = 14,
    DTINTUTILS_RES_REG_R15 = 15,
    DTINTUTILS_RES_X64_REG_COUNT = 16
};

typedef struct DtIntUtilsResMemoryOperand {
    int base_register;
    int32_t displacement;
} DtIntUtilsResMemoryOperand;

static int dtintutils_res_parse_rip_relative(
    const DtIntUtilsInstruction *instruction,
    DtIntUtilsMnemonic mnemonic,
    int store,
    int expected_register,
    const uint8_t **target,
    int *register_value
);
static int dtintutils_res_parse_reg_memory_instruction(
    const DtIntUtilsInstruction *instruction,
    DtIntUtilsMnemonic mnemonic,
    int require_wide,
    int *destination_register,
    DtIntUtilsResMemoryOperand *operand
);
static int dtintutils_res_next_instruction(
    const uint8_t **cursor,
    const uint8_t *limit,
    DtIntUtilsInstruction *instruction
);
static const uint8_t *dtintutils_res_after_last_call(const uint8_t *start, const uint8_t *limit);
static const uint8_t *dtintutils_res_before_next_call(const uint8_t *start, const uint8_t *limit);
static size_t dtintutils_res_collect_entry_registers(
    const DtIntUtilsFunction *function,
    int source_register,
    int *registers,
    size_t capacity
);
static int dtintutils_res_register_in_set(int value, const int *registers, size_t register_count);

#endif
