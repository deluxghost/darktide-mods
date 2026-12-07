#ifndef MECH_PACKAGE_FILTER_CONTRACT_H
#define MECH_PACKAGE_FILTER_CONTRACT_H

#include <windows.h>
#include <stdio.h>
#include <string.h>

#include "dtintutils.h"
#include "unit_flush_contract.h"

/* Package-only proof of the hot blocks in unit-ghidra-contracts.md (Beta SHA aac58005).
 * Follow decoded edges, not byte windows. The diagnostics/allocator branches are not
 * modeled. They cannot supply facts to the checked paths. This is not a CFG merge or
 * general x64 interpreter; a new instruction in a proof block needs explicit review. */
#define PK_MAX_BODY 8192u
#define PK_MAX_BLOCK 64u

enum { PK_RAX, PK_RCX, PK_RDX, PK_RSP = 4, PK_R8 = 8, PK_R9 };
typedef enum PackageValueKind {
    PK_UNKNOWN, PK_STACK, PK_CONST, PK_PACKAGE, PK_RESIDENT, PK_MODE_IN, PK_MODE,
    PK_BATCHES, PK_BATCH_COUNT, PK_BATCH_END, PK_BATCH, PK_BATCH_NEXT,
    PK_REFS, PK_REF_COUNT, PK_REF_BYTES, PK_REF_END, PK_REF_NEXT, PK_RECORD,
    PK_MANAGER, PK_ID_ADDR, PK_ID, PK_CONTEXT, PK_QUEUED, PK_CAPACITY,
    PK_QUEUE_COUNT, PK_QUEUE_NEXT, PK_QUEUE_TWICE, PK_BARRIER_RESULT
} PackageValueKind;

typedef struct PackageValue {
    PackageValueKind kind;
    int64_t offset; /* stack address or immediate; object tokens have no offset */
} PackageValue;

typedef struct PackageInsn {
    DtIntUtilsInstruction decoded;
    unsigned op;
    int nonflat;
    unsigned rex;
    const uint8_t *modrm; /* for byte subregisters and XMM ids absent from shared operands */
} PackageInsn;

typedef struct PackageCode {
    const DtIntUtilsFunction *function;
    uint8_t boundary[PK_MAX_BODY];
} PackageCode;

typedef struct PackageFlow {
    const PackageCode *code;
    size_t pc;
    PackageValue regs[16];
    unsigned vectors;
    struct { int64_t offset; unsigned bits; PackageValue value; } slots[12];
    int mode_saved, queued_written, barrier_saved, stage_written;
    int ref_cursor, batch_cursor;
    size_t batch_deref;
} PackageFlow;

static int pk_decode(const DtIntUtilsFunction *fn, size_t pc, PackageInsn *i) {
    if (pc >= fn->size || !dtintutils_decode(fn->start + pc, fn->size - pc, &i->decoded)) return 0;
    const uint8_t *p = i->decoded.address, *end = p + i->decoded.length;
    i->nonflat = 0;
    i->rex = 0;
    while (p < end) {
        const unsigned b = *p;
        if ((b & 0xf0) == 0x40) { i->rex = *p++; continue; }
        if (b != 0x66 && b != 0x65 && b != 0x64 && b != 0x67 && b != 0x2e && b != 0x36 &&
            b != 0x3e && b != 0x26 && b != 0xf0 && b != 0xf2 && b != 0xf3) break;
        if (b != 0x66 || i->rex) i->nonflat = 1;
        i->rex = 0; /* a REX preceding a legacy prefix is not effective */
        ++p;
    }
    if (p == end) return 0;
    i->op = *p++;
    if (i->op == 0x0f && p != end) i->op = 0x0f00 | *p++;
    i->modrm = p < end ? p : NULL;
    return 1;
}

static int pk_nop(const PackageInsn *i) {
    return i->op == 0x0f1f || (i->op == 0x90 && !i->nonflat && i->decoded.operand_count == 0);
}

static int pk_next(PackageFlow *f, PackageInsn *i) {
    for (unsigned n = 0; n < PK_MAX_BLOCK; ++n) {
        if (!pk_decode(f->code->function, f->pc, i)) return 0;
        f->pc += i->decoded.length;
        if (!pk_nop(i)) return 1;
    }
    return 0;
}

static PackageValue pk_value(PackageValueKind kind, int64_t offset) {
    return (PackageValue){kind, offset};
}

static PackageValue pk_base(const PackageFlow *f, const PackageInsn *i, const DtIntUtilsOperand *o) {
    if (!i->nonflat && o->type == DTINTUTILS_OPERAND_MEMORY && o->memory_base >= 0 && o->memory_base < 16) {
        PackageValue base = f->regs[o->memory_base];
        if (base.kind == PK_STACK) base.offset += o->displacement;
        else base.offset = o->displacement;
        return base;
    }
    return pk_value(PK_UNKNOWN, 0);
}

static PackageValue pk_slot(const PackageFlow *f, int64_t offset, unsigned bits) {
    for (size_t j = 0; j < ARRAYSIZE(f->slots); ++j) {
        if (f->slots[j].bits == bits && f->slots[j].offset == offset) return f->slots[j].value;
    }
    return pk_value(PK_UNKNOWN, 0);
}

static int pk_write_slot(PackageFlow *f, int64_t offset, unsigned bits, PackageValue value) {
    size_t free_slot = ARRAYSIZE(f->slots);
    if (offset < -0x1000 || offset > 0x1000) return 0;
    for (size_t j = 0; j < ARRAYSIZE(f->slots); ++j) {
        if (f->slots[j].bits && offset < f->slots[j].offset + f->slots[j].bits / 8 &&
            f->slots[j].offset < offset + bits / 8) f->slots[j].bits = 0;
        if (!f->slots[j].bits) free_slot = j;
    }
    if (value.kind == PK_UNKNOWN) return 1;
    if (free_slot == ARRAYSIZE(f->slots)) return 0;
    f->slots[free_slot].bits = bits;
    f->slots[free_slot].offset = offset;
    f->slots[free_slot].value = value;
    return 1;
}

static PackageValue pk_read(const PackageFlow *f, const PackageInsn *i, const DtIntUtilsOperand *o) {
    if (o->type == DTINTUTILS_OPERAND_IMMEDIATE && !o->immediate_is_relative)
        return pk_value(PK_CONST, (int64_t)o->immediate);
    if (o->type == DTINTUTILS_OPERAND_REGISTER && o->register_id >= 0 && o->register_id < 16) {
        PackageValue v = f->regs[o->register_id];
        if (o->size_bits == 64 || (o->size_bits == 32 &&
            (v.kind == PK_BATCH_COUNT || v.kind == PK_REF_COUNT || v.kind == PK_ID ||
             v.kind == PK_QUEUE_COUNT || v.kind == PK_QUEUE_NEXT || v.kind == PK_CAPACITY || v.kind == PK_BARRIER_RESULT)) ||
            ((o->size_bits == 32 || o->size_bits == 8) &&
             (v.kind == PK_CONST || v.kind == PK_MODE_IN || v.kind == PK_MODE || v.kind == PK_RESIDENT))) return v;
    }
    if (o->type == DTINTUTILS_OPERAND_MEMORY && o->memory_index == DTINTUTILS_REGISTER_NONE) {
        PackageValue base = pk_base(f, i, o);
        if (base.kind == PK_STACK) return pk_slot(f, base.offset, o->size_bits);
        static const struct { PackageValueKind object; int field; unsigned bits; PackageValueKind value; } fields[] = {
            {PK_PACKAGE, 0x54, 8, PK_MODE_IN}, {PK_PACKAGE, 0x64, 8, PK_MODE},
            {PK_PACKAGE, 0x48, 64, PK_MANAGER}, {PK_PACKAGE, 0x50, 32, PK_ID},
            {PK_PACKAGE, 0x70, 32, PK_BATCH_COUNT}, {PK_PACKAGE, 0x78, 64, PK_BATCHES},
            {PK_BATCHES, 0, 64, PK_BATCH}, {PK_BATCH, 0x20, 64, PK_REFS},
            {PK_BATCH, 0x18, 32, PK_REF_COUNT}, {PK_BATCH, 0x90, 64, PK_CONTEXT},
            {PK_BATCH, 0x30, 32, PK_QUEUE_COUNT}, {PK_BATCH, 0x34, 32, PK_CAPACITY},
            {PK_BATCH, 0x38, 64, PK_QUEUED}, {PK_ID_ADDR, 0, 32, PK_ID}, {PK_REFS, 0, 128, PK_RECORD},
        };
        for (size_t j = 0; j < ARRAYSIZE(fields); ++j) {
            if (base.kind == fields[j].object && base.offset == fields[j].field && o->size_bits == fields[j].bits &&
                (fields[j].value != PK_MODE || f->mode_saved)) return pk_value(fields[j].value, 0);
        }
    }
    return pk_value(PK_UNKNOWN, 0);
}

static int pk_store(PackageFlow *f, const PackageInsn *i, PackageValue value) {
    const DtIntUtilsOperand *o = &i->decoded.operands[0];
    PackageValue base = pk_base(f, i, o);
    if (o->memory_index != DTINTUTILS_REGISTER_NONE) {
        if (base.kind != PK_QUEUED || base.offset || o->memory_index < 0 || o->memory_index >= 16 ||
            f->regs[o->memory_index].kind != PK_QUEUE_TWICE || o->memory_scale != 8 || o->size_bits != 128 ||
            value.kind != PK_RECORD || f->queued_written) return 0;
        return f->queued_written = 1;
    }
    if (base.kind == PK_STACK) return pk_write_slot(f, base.offset, o->size_bits, value);
    if (base.kind != PK_PACKAGE) return 0;
    if (base.offset == 0x64 && o->size_bits == 8 && value.kind == PK_MODE_IN && !f->mode_saved)
        return f->mode_saved = 1;
    if (base.offset == 0x60 && o->size_bits == 32 && value.kind == PK_BARRIER_RESULT && !f->barrier_saved)
        return f->barrier_saved = 1;
    if (base.offset == 0x5c && o->size_bits == 32 && value.kind == PK_CONST && value.offset == 3 &&
        f->barrier_saved && !f->stage_written) return f->stage_written = 1;
    return 0;
}

static int pk_move(PackageFlow *f, const PackageInsn *i) {
    const DtIntUtilsOperand *a = i->decoded.operands, *b = a + 1;
    if (i->decoded.operand_count != 2) return 0;
    if (i->op == 0x0f10 || i->op == 0x0f11) { /* MOVUPS only, including XMM renames */
        const DtIntUtilsOperand *mem = i->op == 0x0f10 ? b : a, *reg = i->op == 0x0f10 ? a : b;
        if (!i->modrm || mem->type != DTINTUTILS_OPERAND_MEMORY || mem->size_bits != 128 ||
            reg->type != DTINTUTILS_OPERAND_REGISTER || reg->size_bits != 128 ||
            i->decoded.address != i->modrm - (i->rex ? 3 : 2)) return 0;
        unsigned bit = 1u << (((*i->modrm >> 3) & 7u) + ((i->rex & 4) ? 8u : 0u));
        if (i->op == 0x0f11) return pk_store(f, i, pk_value((f->vectors & bit) ? PK_RECORD : PK_UNKNOWN, 0));
        f->vectors &= ~bit;
        if (pk_read(f, i, b).kind == PK_RECORD) {
            f->vectors |= bit;
            if (pk_base(f, i, b).kind == PK_REFS) {
                if (f->ref_cursor >= 0 && f->ref_cursor != b->memory_base) return 0;
                f->ref_cursor = b->memory_base;
            }
        }
        return 1;
    }
    if (i->decoded.mnemonic != DTINTUTILS_MNEMONIC_MOV && i->op != 0x0fb6 &&
        i->decoded.mnemonic != DTINTUTILS_MNEMONIC_LEA) return 0;
    PackageValue value = pk_read(f, i, b);
    if (i->op == 0x0fb6 && (b->size_bits != 8 || (b->type == DTINTUTILS_OPERAND_REGISTER &&
        !i->rex && (!i->modrm || (*i->modrm & 7u) >= 4u)))) return 0; /* high byte != low byte */
    if (a->type == DTINTUTILS_OPERAND_MEMORY && i->decoded.mnemonic == DTINTUTILS_MNEMONIC_MOV) {
        if (b->type == DTINTUTILS_OPERAND_REGISTER && (a->size_bits != b->size_bits ||
            (b->size_bits == 8 && (!i->modrm || i->op != 0x88 || (!i->rex && ((*i->modrm >> 3) & 7u) >= 4u))))) return 0;
        return pk_store(f, i, value);
    }
    if (a->type != DTINTUTILS_OPERAND_REGISTER || a->register_id < 0 || a->register_id >= 16 ||
        a->register_id == PK_RSP || (a->size_bits != 32 && a->size_bits != 64)) return 0;
    if (i->decoded.mnemonic == DTINTUTILS_MNEMONIC_LEA) {
        PackageValue base = pk_base(f, i, b);
        PackageValueKind index = b->memory_index >= 0 && b->memory_index < 16 ? f->regs[b->memory_index].kind : PK_UNKNOWN;
        value = pk_value(PK_UNKNOWN, 0);
        if (b->memory_index == DTINTUTILS_REGISTER_NONE) {
            if (a->size_bits == 64 && base.kind == PK_STACK) value = base;
            if (a->size_bits == 64 && base.kind == PK_PACKAGE && base.offset == 0x50) value.kind = PK_ID_ADDR;
            if (a->size_bits == 32 && base.kind == PK_QUEUE_COUNT && base.offset == 1) value.kind = PK_QUEUE_NEXT;
        } else if (a->size_bits == 64 && base.kind == PK_BATCHES && base.offset == 0 &&
                   b->memory_scale == 8 && index == PK_BATCH_COUNT) value.kind = PK_BATCH_END;
    }
    if (value.kind == PK_BATCH && pk_base(f, i, b).kind == PK_BATCHES) {
        if (f->batch_cursor >= 0) return 0;
        f->batch_cursor = b->memory_base;
        f->batch_deref = (size_t)(i->decoded.address - f->code->function->start);
    }
    f->regs[a->register_id] = value;
    return 1;
}

static int pk_moves_to(PackageFlow *f, size_t target) {
    const DtIntUtilsFunction *fn = f->code->function;
    for (unsigned n = 0; n < PK_MAX_BLOCK && f->pc < target; ++n) {
        PackageInsn i;
        if (!pk_decode(fn, f->pc, &i) || i.decoded.length > target - f->pc ||
            (!pk_nop(&i) && !pk_move(f, &i))) return 0;
        f->pc += i.decoded.length;
    }
    return f->pc == target;
}

static int pk_step(PackageFlow *f, const PackageInsn *i) {
    const DtIntUtilsOperand *a = i->decoded.operands, *b = a + 1;
    if (i->decoded.operand_count == 2 && a->type == DTINTUTILS_OPERAND_REGISTER &&
        a->register_id >= 0 && a->register_id < 16) {
        PackageValue u = pk_read(f, i, a), v = pk_read(f, i, b);
        if (i->decoded.mnemonic == DTINTUTILS_MNEMONIC_SUB && a->register_id == PK_RSP &&
            a->size_bits == 64 && u.kind == PK_STACK && v.kind == PK_CONST && v.offset > 0 && v.offset < 0x1000 &&
            f->regs[PK_RSP].offset == 0 && !f->mode_saved) {
            f->regs[PK_RSP].offset -= v.offset;
            return 1;
        }
        if (a->register_id != PK_RSP && a->size_bits == 64) {
            PackageValueKind kind = PK_UNKNOWN;
            if ((i->op == 0xc1 || i->op == 0xd1) && i->modrm && (*i->modrm & 0x38) == 0x20 &&
                u.kind == PK_REF_COUNT && v.kind == PK_CONST && v.offset == 4) kind = PK_REF_BYTES;
            if (i->decoded.mnemonic == DTINTUTILS_MNEMONIC_ADD) {
                if ((u.kind == PK_REF_BYTES && v.kind == PK_REFS) || (u.kind == PK_REFS && v.kind == PK_REF_BYTES)) kind = PK_REF_END;
                if (u.kind == PK_REFS && v.kind == PK_CONST && v.offset == 16) kind = PK_REF_NEXT;
                if (u.kind == PK_BATCHES && v.kind == PK_CONST && v.offset == 8) kind = PK_BATCH_NEXT;
                if (u.kind == PK_QUEUE_COUNT && v.kind == PK_QUEUE_COUNT) kind = PK_QUEUE_TWICE;
            }
            if (kind != PK_UNKNOWN) {
                f->regs[a->register_id] = pk_value(kind, 0);
                return 1;
            }
        }
    }
    return pk_move(f, i);
}

static int pk_cmp(const PackageInsn *i) {
    return i->decoded.operand_count == 2 &&
        ((i->op >= 0x38 && i->op <= 0x3d) || ((i->op == 0x80 || i->op == 0x81 || i->op == 0x83) &&
         i->modrm && (*i->modrm & 0x38) == 0x38));
}

static int pk_to_cmp(PackageFlow *f, PackageInsn *i, PackageValueKind lhs, PackageValueKind rhs, unsigned bits) {
    for (unsigned n = 0; n < PK_MAX_BLOCK && pk_next(f, i); ++n) {
        if (pk_cmp(i)) {
            const DtIntUtilsOperand *a = i->decoded.operands, *b = a + 1;
            if (!bits) return 1; /* entry TLS guard: only the reconverging edges matter */
            PackageValue x = pk_read(f, i, a), y = pk_read(f, i, b);
            if (a->size_bits != bits) return 0;
            if (rhs == PK_CONST) return x.kind == lhs && y.kind == PK_CONST && y.offset == 0;
            return b->size_bits == bits && ((x.kind == lhs && y.kind == rhs) ||
                   (rhs != PK_CAPACITY && x.kind == rhs && y.kind == lhs));
        }
        if (!pk_step(f, i)) return 0;
    }
    return 0;
}

static int pk_edge(const PackageFlow *f, const PackageInsn *i, unsigned op, size_t *target) {
    const DtIntUtilsOperand *o = i->decoded.operands;
    uintptr_t start = (uintptr_t)f->code->function->start;
    if ((i->op != op && i->op != (0x0f00 | (op + 0x10))) || i->decoded.operand_count != 1 ||
        o->type != DTINTUTILS_OPERAND_IMMEDIATE || !o->immediate_is_relative || !o->has_absolute ||
        o->absolute < start || o->absolute - start >= f->code->function->size ||
        !f->code->boundary[o->absolute - start]) return 0;
    *target = (size_t)(o->absolute - start);
    return 1;
}

static const uint8_t *pk_direct_call(const DtIntUtilsModule *module, const PackageInsn *i) {
    const DtIntUtilsOperand *o = i->decoded.operands;
    const uint8_t *target = (const uint8_t *)(uintptr_t)o->absolute;
    return i->op == 0xe8 && i->decoded.mnemonic == DTINTUTILS_MNEMONIC_CALL && i->decoded.operand_count == 1 &&
        o->type == DTINTUTILS_OPERAND_IMMEDIATE && o->immediate_is_relative && o->has_absolute &&
        dtintutils_is_executable_address(module, target) ? target : NULL;
}

static void pk_call(PackageFlow *f, PackageValueKind result) {
    static const unsigned volatile_regs[] = {0, 1, 2, 8, 9, 10, 11};
    for (size_t n = 0; n < ARRAYSIZE(volatile_regs); ++n) f->regs[volatile_regs[n]] = pk_value(PK_UNKNOWN, 0);
    f->regs[PK_RAX] = pk_value(result, 0);
    f->vectors &= ~0x3fu;
    /* Shadow space and all seven outgoing arguments may be written by the callee. */
    pk_write_slot(f, f->regs[PK_RSP].offset, 0x40 * 8, pk_value(PK_UNKNOWN, 0));
}

static const char pk_entry_label[] = "PatchedResourcePackage::start_loading_resources";

static int pk_profile_label(const DtIntUtilsModule *module, const PackageInsn *i) {
    const DtIntUtilsOperand *dst = i->decoded.operands, *src = dst + 1;
    if (i->nonflat || i->decoded.mnemonic != DTINTUTILS_MNEMONIC_LEA || i->decoded.operand_count != 2 ||
        dst->type != DTINTUTILS_OPERAND_REGISTER || dst->register_id != PK_RCX || dst->size_bits != 64 ||
        src->type != DTINTUTILS_OPERAND_MEMORY || src->memory_base != DTINTUTILS_REGISTER_RIP || !src->has_absolute) return 0;
    const uint8_t *label = (const uint8_t *)(uintptr_t)src->absolute;
    const DtIntUtilsSection *s = dtintutils_section_for_address(module, label);
    return s && (s->characteristics & IMAGE_SCN_MEM_READ) && !(s->characteristics & (IMAGE_SCN_MEM_WRITE | IMAGE_SCN_MEM_EXECUTE)) &&
        s->size >= sizeof(pk_entry_label) && (size_t)(label - s->start) <= s->size - sizeof(pk_entry_label) &&
        !memcmp(label, pk_entry_label, sizeof(pk_entry_label));
}

static const uint8_t *pk_flush_barrier(const DtIntUtilsModule *module, const DtIntUtilsFunction *flush,
                                       const DtIntUtilsFunction *wait) {
    const uint8_t *calls[16], *barrier = NULL;
    size_t count = 0, waits = 0;
    if (!mech_verify_flush(module, flush, wait->start)) return NULL;
    for (size_t pc = 0; pc < flush->size;) {
        PackageInsn i;
        if (!pk_decode(flush, pc, &i)) return NULL;
        pc += i.decoded.length;
        if (i.decoded.mnemonic != DTINTUTILS_MNEMONIC_CALL) continue;
        const uint8_t *call = pk_direct_call(module, &i);
        if (!call || count == ARRAYSIZE(calls)) return NULL;
        if (call == wait->start) { ++waits; continue; }
        for (size_t j = 0; j < count; ++j) {
            if (calls[j] != call) continue;
            if (barrier) return NULL;
            barrier = call;
        }
        calls[count++] = call;
    }
    DtIntUtilsFunction target;
    return waits == 2 && barrier && dtintutils_function_containing(module, barrier, &target) && target.start == barrier
        ? barrier : NULL;
}

/* Prove this selected iteration's backedge and exit; do not merge loop state. */
static int pk_outer_exit(PackageFlow *f, size_t finish) {
    PackageInsn i;
    size_t again;
    return f->batch_cursor >= 0 && pk_to_cmp(f, &i, PK_BATCH_NEXT, PK_BATCH_END, 64) &&
        f->regs[f->batch_cursor].kind == PK_BATCH_NEXT && pk_next(f, &i) &&
        pk_edge(f, &i, 0x75, &again) && again == f->batch_deref && pk_moves_to(f, finish);
}

static int pk_barrier(PackageFlow *f, const DtIntUtilsModule *module, const uint8_t *barrier) {
    PackageInsn i;
    for (unsigned n = 0; n < PK_MAX_BLOCK && pk_next(f, &i); ++n) {
        if (i.decoded.mnemonic == DTINTUTILS_MNEMONIC_CALL) {
            if (pk_direct_call(module, &i) != barrier || f->regs[PK_RCX].kind != PK_MANAGER ||
                (f->regs[PK_RDX].kind != PK_MODE && f->regs[PK_RDX].kind != PK_MODE_IN)) return 0;
            pk_call(f, PK_BARRIER_RESULT);
            for (unsigned m = 0; m < PK_MAX_BLOCK && pk_next(f, &i); ++m) {
                if (!pk_move(f, &i)) return 0;
                if (f->stage_written) return 1;
            }
            return 0;
        }
        if (!pk_move(f, &i)) return 0;
    }
    return 0;
}

static int mech_package_filter_validate(const DtIntUtilsModule *module, DtIntUtilsFunction *function, char *error, size_t capacity) {
    static const char *const anchors[] = {
        pk_entry_label, "%s.package: Failed loading `%s` named `%s`",
        "stingray::ResourceManager::load", "ResourceManager::flush", "ResourceManager::flush(prio)",
    };
    DtIntUtilsFunction roots[ARRAYSIZE(anchors)];
    if (!dtintutils_find_unique_functions_by_exact_strings(module, anchors, roots, ARRAYSIZE(anchors), error, capacity)) return 0;
    const char *failure = "same-root anchors / executable extent";
    const DtIntUtilsFunction *fn = &roots[0];
    if (!function || fn->start != roots[1].start || fn->size != roots[1].size || fn->size < 512u || fn->size > PK_MAX_BODY ||
        !dtintutils_is_executable_address(module, fn->start) ||
        dtintutils_section_for_address(module, fn->start) != dtintutils_section_for_address(module, fn->start + fn->size - 1)) goto failed;
    const uint8_t *barrier = pk_flush_barrier(module, &roots[3], &roots[4]);
    failure = "flush corroboration of barrier call target";
    if (!barrier || barrier == roots[2].start) goto failed;

    PackageCode code = {.function = fn};
    PackageInsn i;
    for (size_t pc = 0; pc < fn->size; pc += i.decoded.length) {
        if (!pk_decode(fn, pc, &i)) goto failed;
        code.boundary[pc] = 1;
    }
    PackageFlow f = {.code = &code, .ref_cursor = -1, .batch_cursor = -1};
    f.regs[PK_RCX] = pk_value(PK_PACKAGE, 0);
    f.regs[PK_RDX] = pk_value(PK_RESIDENT, 0);
    f.regs[PK_RSP] = pk_value(PK_STACK, 0);
    size_t join, finish, skip_refs, load, append, repeat;

    failure = "package provenance across entry TLS branch";
    if (!pk_to_cmp(&f, &i, PK_UNKNOWN, PK_UNKNOWN, 0) || !pk_next(&f, &i) || !pk_edge(&f, &i, 0x74, &join) ||
        join <= f.pc || !pk_next(&f, &i) || !pk_profile_label(module, &i) || !pk_next(&f, &i) || f.pc != join) goto failed;
    const uint8_t *profile = pk_direct_call(module, &i);
    if (!profile || dtintutils_section_for_address(module, profile) != module->text ||
        profile == barrier || profile == roots[2].start || profile == roots[4].start ||
        ((uintptr_t)profile >= (uintptr_t)fn->start && (uintptr_t)profile - (uintptr_t)fn->start < fn->size)) goto failed;
    pk_call(&f, PK_UNKNOWN); /* keep only facts that also survive the optional trace call */

    failure = "byte mode transfer and package batch range";
    if (!pk_to_cmp(&f, &i, PK_BATCHES, PK_BATCH_END, 64) || !f.mode_saved ||
        !pk_next(&f, &i) || !pk_edge(&f, &i, 0x74, &finish) || finish <= f.pc) goto failed;
    PackageFlow exit = f;
    exit.pc = finish;
    failure = "empty-batch edge and same-package barrier result/phase stores";
    if (!pk_barrier(&exit, module, barrier)) goto failed;

    failure = "batch dereference and 16-byte resource reference range";
    if (!pk_to_cmp(&f, &i, PK_REFS, PK_REF_END, 64) || !pk_next(&f, &i) ||
        !pk_edge(&f, &i, 0x74, &skip_refs) || skip_refs <= f.pc || skip_refs >= finish) goto failed;
    PackageFlow empty_refs = f;
    empty_refs.pc = skip_refs;
    if (!pk_to_cmp(&f, &i, PK_MODE_IN, PK_CONST, 8) || i.decoded.operands[0].type != DTINTUTILS_OPERAND_MEMORY) goto failed;
    size_t ref_loop = (size_t)(i.decoded.address - fn->start);
    for (unsigned n = 0; ; ++n) {
        if (n == PK_MAX_BLOCK || !pk_next(&f, &i)) goto failed;
        if (pk_edge(&f, &i, 0x75, &load)) break;
        if (!pk_move(&f, &i)) goto failed; /* CMP flags must reach JNZ unchanged */
    }
    if (load <= f.pc || load >= skip_refs) goto failed;
    f.pc = load;

    failure = "bundled path: same-package ResourceManager::load ABI";
    for (unsigned n = 0; ; ++n) {
        if (n == PK_MAX_BLOCK || f.pc >= skip_refs || !pk_next(&f, &i)) goto failed;
        if (i.decoded.mnemonic == DTINTUTILS_MNEMONIC_CALL) break;
        if (!pk_move(&f, &i)) goto failed;
    }
    PackageValue type = f.regs[PK_R8], name = f.regs[PK_R9];
    int64_t sp = f.regs[PK_RSP].offset;
    if (pk_direct_call(module, &i) != roots[2].start || f.regs[PK_RCX].kind != PK_MANAGER || f.regs[PK_RDX].kind != PK_ID ||
        type.kind != PK_STACK || name.kind != PK_STACK || name.offset != type.offset + 8 ||
        pk_slot(&f, type.offset, 128).kind != PK_RECORD || pk_slot(&f, sp + 0x20, 64).kind != PK_CONTEXT ||
        pk_slot(&f, sp + 0x28, 8).kind != PK_MODE || pk_slot(&f, sp + 0x30, 8).kind != PK_RESIDENT) goto failed;
    pk_call(&f, PK_UNKNOWN);
    /* Do not assume the separate queue copy remains valid through a passed pointer. */
    if (!pk_write_slot(&f, type.offset, 128, pk_value(PK_UNKNOWN, 0))) goto failed;

    failure = "queued record count, 16-byte append and reference loop edge";
    if (!pk_to_cmp(&f, &i, PK_QUEUE_NEXT, PK_CAPACITY, 32) || !pk_next(&f, &i) ||
        !pk_edge(&f, &i, 0x76, &append) || append <= f.pc || append >= skip_refs) goto failed;
    f.pc = append;
    for (unsigned n = 0; ; ++n) {
        if (n == PK_MAX_BLOCK || f.pc >= skip_refs || !pk_next(&f, &i)) goto failed;
        if (i.op == 0xff && i.modrm && (*i.modrm & 0x38) == 0) break; /* INC r/m32 */
        if (!pk_step(&f, &i)) goto failed;
    }
    if (!f.queued_written || i.decoded.operand_count != 1 || i.decoded.operands[0].size_bits != 32 ||
        i.decoded.operands[0].type != DTINTUTILS_OPERAND_MEMORY ||
        pk_read(&f, &i, i.decoded.operands).kind != PK_QUEUE_COUNT ||
        !pk_to_cmp(&f, &i, PK_REF_NEXT, PK_REF_END, 64) || f.ref_cursor < 0 || f.regs[f.ref_cursor].kind != PK_REF_NEXT ||
        !pk_next(&f, &i) || !pk_edge(&f, &i, 0x75, &repeat) || repeat != ref_loop) goto failed;

    failure = "outer batch advance/backedge and common barrier exit";
    if (!pk_moves_to(&f, skip_refs) || !pk_outer_exit(&f, finish) || !pk_outer_exit(&empty_refs, finish) ||
        !pk_barrier(&f, module, barrier) || !pk_barrier(&empty_refs, module, barrier)) goto failed;

    *function = *fn;
    return 1;
failed:
    if (error && capacity) snprintf(error, capacity, "PatchedResourcePackage::start_loading_resources: failed %s", failure);
    return 0;
}

#endif
