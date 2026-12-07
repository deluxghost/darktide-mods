#ifndef MECH_UNIT_FLUSH_CONTRACT_H
#define MECH_UNIT_FLUSH_CONTRACT_H

#include <windows.h>
#include <string.h>

#include "dtintutils.h"

/* Only the values needed by the flush ABI. A known low byte is not a DWORD
 * token; writing a partial register drops its full-width provenance. */
enum {
    MECH_FLUSH_UNKNOWN, MECH_FLUSH_MANAGER, MECH_FLUSH_TOKEN1, MECH_FLUSH_TOKEN0,
    MECH_FLUSH_ZERO, MECH_FLUSH_ONE, MECH_FLUSH_TLS, MECH_FLUSH_TLS_SLOTS
};
typedef struct { uint8_t origin, low; } MechFlushValue;
enum { MECH_FLUSH_AX, MECH_FLUSH_CX, MECH_FLUSH_DX, MECH_FLUSH_SP = 4, MECH_FLUSH_R8 = 8 };

static void mech_flush_clobber_volatile(MechFlushValue *regs) {
    for (int r = 0; r < 16; ++r)
        if (r <= MECH_FLUSH_DX || (r >= MECH_FLUSH_R8 && r <= 11)) regs[r] = (MechFlushValue){0};
}

static int mech_flush_nop(const DtIntUtilsInstruction *in) {
    size_t op = 0;
    while (op < in->length && in->address[op] == 0x66) ++op;
    return (op + 1 == in->length && in->address[op] == 0x90) ||
        (op + 1 < in->length && in->address[op] == 0x0f && in->address[op + 1] == 0x1f);
}

static const uint8_t *mech_flush_direct_call(const DtIntUtilsModule *module, const DtIntUtilsInstruction *in) {
    const DtIntUtilsOperand *arg = in->operands;
    if (in->mnemonic != DTINTUTILS_MNEMONIC_CALL || in->length != 5 || in->address[0] != 0xe8 ||
        in->operand_count != 1 || arg->type != DTINTUTILS_OPERAND_IMMEDIATE ||
        !arg->immediate_is_relative || !arg->has_absolute) return NULL;
    const uint8_t *target = (const uint8_t *)(uintptr_t)arg->absolute;
    return dtintutils_is_executable_address(module, target) ? target : NULL;
}

/* These are the two profiling diamonds around, not within, the barriers.
 * The entry skip may contain the exact flush label LEA and one call; the
 * exit skip may contain one call. Neither may skip any barrier instruction. */
static const uint8_t *mech_flush_profile(const DtIntUtilsModule *module, const uint8_t *p,
    const uint8_t *end, int entering) {
    static const char label[] = "ResourceManager::flush";
    const uint8_t *call = NULL;
    int named = !entering;
    while (p < end) {
        DtIntUtilsInstruction in;
        if (!dtintutils_decode(p, (size_t)(end - p), &in)) return NULL;
        p += in.length;
        if (mech_flush_nop(&in)) continue;
        if (call) return NULL;
        const DtIntUtilsOperand *dst = &in.operands[0], *src = &in.operands[1];
        if (!named && in.mnemonic == DTINTUTILS_MNEMONIC_LEA && in.operand_count == 2 &&
            dst->type == DTINTUTILS_OPERAND_REGISTER && dst->register_id == MECH_FLUSH_CX && dst->size_bits == 64 &&
            src->type == DTINTUTILS_OPERAND_MEMORY && src->memory_base == DTINTUTILS_REGISTER_RIP && src->has_absolute) {
            const uint8_t *text = (const uint8_t *)(uintptr_t)src->absolute;
            const DtIntUtilsSection *section = dtintutils_section_for_address(module, text);
            if (!section || !(section->characteristics & IMAGE_SCN_MEM_READ) ||
                (section->characteristics & (IMAGE_SCN_MEM_EXECUTE | IMAGE_SCN_MEM_WRITE)) ||
                section->size < sizeof(label) || (size_t)(text - section->start) > section->size - sizeof(label) ||
                memcmp(text, label, sizeof(label))) return NULL;
            named = 1;
        } else if (!named || !(call = mech_flush_direct_call(module, &in))) return NULL;
    }
    return call;
}

static int mech_verify_flush(const DtIntUtilsModule *module, const DtIntUtilsFunction *flush,
    const uint8_t *wait) {
    if (!flush->start || !flush->size || flush->size > 256 || !wait) return 0;
    const uint8_t *end = flush->start + flush->size, *make = NULL, *profile_begin = NULL, *profile_end = NULL;
    MechFlushValue regs[16] = {0};
    regs[MECH_FLUSH_CX].origin = MECH_FLUSH_MANAGER;
    unsigned calls = 0;
    unsigned stack_delta = 0, frame = 0, saved_count = 0;
    int saved[8]; /* PUSH saves are below the caller's return address, above our shadow space. */
    int tls_guard = 0;
    for (const uint8_t *p = flush->start; p < end;) {
        DtIntUtilsInstruction in;
        if (!dtintutils_decode(p, (size_t)(end - p), &in)) return 0;
        const uint8_t *at = p;
        p += in.length;
        if (mech_flush_nop(&in)) continue;
        int outer = !profile_begin || calls == 4;
        /* Entry RSP is 8 mod 16. PUSH slots cannot count as outgoing shadow space. */
        int can_call = frame >= 32 && (stack_delta & 15u) == 8;
        int guarded = tls_guard;
        tls_guard = 0;
        const DtIntUtilsOperand *dst = &in.operands[0], *src = &in.operands[1];
        int d = dst->register_id, s = src->register_id;
        size_t rex = (at[0] & 0xf0u) == 0x40u;
        unsigned op = at[rex];
        if (guarded && ((at[0] == 0x74 && in.length == 2) ||
            (at[0] == 0x0f && in.length == 6 && at[1] == 0x84)) &&
            in.operand_count == 1 && dst->type == DTINTUTILS_OPERAND_IMMEDIATE && dst->has_absolute &&
            dst->absolute > (uintptr_t)p && dst->absolute < (uintptr_t)end) {
            const uint8_t *join = (const uint8_t *)(uintptr_t)dst->absolute;
            if (!can_call) return 0;
            if (!profile_begin && !calls) {
                profile_begin = mech_flush_profile(module, p, join, 1);
                if (!profile_begin || profile_begin == wait) return 0;
            } else if (calls == 4 && !profile_end && regs[MECH_FLUSH_CX].origin != MECH_FLUSH_MANAGER) {
                profile_end = mech_flush_profile(module, p, join, 0);
                if (!profile_end || profile_end == wait || profile_end == make || profile_end == profile_begin) return 0;
            } else return 0;
            mech_flush_clobber_volatile(regs); /* merge skip and optional-call paths */
            p = join;
        } else if (in.mnemonic == DTINTUTILS_MNEMONIC_CALL) {
            const uint8_t *target = mech_flush_direct_call(module, &in);
            if (outer || !can_call || !target || regs[MECH_FLUSH_CX].origin != MECH_FLUSH_MANAGER ||
                ((uintptr_t)target >= (uintptr_t)flush->start && (uintptr_t)target < (uintptr_t)end)) return 0;
            uint8_t lane = (calls & 1u) ? MECH_FLUSH_ZERO : MECH_FLUSH_ONE;
            uint8_t token = (calls & 1u) ? MECH_FLUSH_TOKEN0 : MECH_FLUSH_TOKEN1;
            if (calls < 2) {
                if (target == wait || target == profile_begin || (make && target != make) ||
                    regs[MECH_FLUSH_DX].low != lane) return 0;
                make = target;
            } else if (target != wait || regs[MECH_FLUSH_DX].origin != token ||
                regs[MECH_FLUSH_R8].low != lane) return 0;
            mech_flush_clobber_volatile(regs);
            if (calls++ < 2) regs[MECH_FLUSH_AX].origin = token; /* EAX result; upper RAX is unspecified */
        } else if (in.operand_count == 2 && dst->type == DTINTUTILS_OPERAND_REGISTER &&
            d >= 0 && d < 16 && d != MECH_FLUSH_SP && (dst->size_bits == 8 || dst->size_bits == 32 || dst->size_bits == 64)) {
            MechFlushValue value = {0};
            if (in.mnemonic == DTINTUTILS_MNEMONIC_MOV) {
                if (dst->size_bits == 8 && !rex) {
                    /* The shared decoder folds AH..BH into their enclosing GPRs.
                     * Reject legacy high-byte forms before interpreting a lane. */
                    unsigned fields = at[1];
                    if (op >= 0xb0 && op <= 0xb3) { /* AL..BL */ }
                    else if (op == 0xc6 && (fields & 4u) == 0) { /* immediate to AL..BL */ }
                    else if ((op != 0x88 && op != 0x8a) || src->type != DTINTUTILS_OPERAND_REGISTER ||
                        (fields & 0x24u) != 0) return 0;
                }
                if (src->type == DTINTUTILS_OPERAND_REGISTER && s >= 0 && s < 16 && src->size_bits == dst->size_bits)
                    value = regs[s];
                else if (src->type == DTINTUTILS_OPERAND_IMMEDIATE && !src->immediate_is_relative) {
                    uint8_t low = (uint8_t)src->immediate;
                    value.low = low == 0 ? MECH_FLUSH_ZERO : low == 1 ? MECH_FLUSH_ONE : MECH_FLUSH_UNKNOWN;
                } else if (outer && src->type == DTINTUTILS_OPERAND_MEMORY) {
                    if (dst->size_bits == 64 && at[0] == 0x65 && src->memory_base == DTINTUTILS_REGISTER_NONE &&
                        src->memory_index == DTINTUTILS_REGISTER_NONE && src->displacement == 0x58)
                        value.origin = MECH_FLUSH_TLS;
                    else if (dst->size_bits == 64 && src->memory_base >= 0 && src->memory_base < 16 &&
                        regs[src->memory_base].origin == MECH_FLUSH_TLS &&
                        src->memory_index == DTINTUTILS_REGISTER_NONE && src->displacement == 0)
                        value.origin = MECH_FLUSH_TLS_SLOTS;
                } else return 0;
            } else if ((op == 0x31 || op == 0x33) && in.mnemonic == DTINTUTILS_MNEMONIC_OTHER &&
                src->type == DTINTUTILS_OPERAND_REGISTER && d == s && dst->size_bits >= 32 &&
                src->size_bits == dst->size_bits) value.low = MECH_FLUSH_ZERO;
            else return 0;
            if (dst->size_bits == 8 || (dst->size_bits != 64 && value.origin != MECH_FLUSH_TOKEN0 &&
                value.origin != MECH_FLUSH_TOKEN1)) value.origin = MECH_FLUSH_UNKNOWN;
            regs[d] = value;
        } else if (outer && op == 0x83 && in.operand_count == 2 && dst->type == DTINTUTILS_OPERAND_MEMORY &&
            dst->size_bits == 64 && src->type == DTINTUTILS_OPERAND_IMMEDIATE && src->immediate == 0 &&
            (at[rex + 1] & 0x38u) == 0x38u) { /* cmp qword ptr [TLS slots + index], 0 */
            tls_guard = (dst->memory_base >= 0 && dst->memory_base < 16 &&
                regs[dst->memory_base].origin == MECH_FLUSH_TLS_SLOTS) ||
                (dst->memory_index >= 0 && dst->memory_index < 16 && dst->memory_scale == 1 &&
                regs[dst->memory_index].origin == MECH_FLUSH_TLS_SLOTS);
            if (!tls_guard) return 0;
        } else if (!profile_begin && in.mnemonic == DTINTUTILS_MNEMONIC_MOV && rex && op == 0x89 &&
            in.operand_count == 2 && dst->type == DTINTUTILS_OPERAND_MEMORY && dst->memory_base == MECH_FLUSH_SP &&
            dst->memory_index == DTINTUTILS_REGISTER_NONE && dst->size_bits == 64 &&
            src->type == DTINTUTILS_OPERAND_REGISTER && s >= 0 && s < 16 && src->size_bits == 64) {
            int64_t home = dst->displacement - stack_delta;
            if (home < 8 || home > 32 || (home & 7)) return 0; /* incoming home space, not RET/saves */
        } else if (outer && in.operand_count == 2 && dst->type == DTINTUTILS_OPERAND_REGISTER &&
            d == MECH_FLUSH_SP && dst->size_bits == 64 && src->type == DTINTUTILS_OPERAND_IMMEDIATE &&
            src->immediate > 0 && src->immediate <= 0x1000 && !(src->immediate & 7u)) {
            if (!profile_begin && !frame && in.mnemonic == DTINTUTILS_MNEMONIC_SUB) {
                frame = (unsigned)src->immediate;
                stack_delta += frame;
            } else if (profile_end && in.mnemonic == DTINTUTILS_MNEMONIC_ADD && src->immediate == frame) {
                stack_delta -= frame;
                frame = 0;
            } else return 0;
        } else if (outer && !frame && in.operand_count == 1 && dst->type == DTINTUTILS_OPERAND_REGISTER &&
            (d == 3 || (d >= 5 && d <= 7) || (d >= 12 && d <= 15)) && in.length == rex + 1) {
            if (!profile_begin && op >= 0x50 && op <= 0x57 && saved_count < sizeof(saved) / sizeof(*saved)) {
                saved[saved_count++] = d;
                stack_delta += 8;
            } else if (profile_end && op >= 0x58 && op <= 0x5f && saved_count && saved[saved_count - 1] == d) {
                --saved_count;
                stack_delta -= 8;
                regs[d] = (MechFlushValue){0};
            } else return 0;
        } else if (profile_end && at[0] == 0xc3 && p == end) return !stack_delta && !frame && !saved_count;
        else return 0;
    }
    return 0;
}

#endif
