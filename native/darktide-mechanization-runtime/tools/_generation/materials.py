from collections import defaultdict
from contextlib import ExitStack, contextmanager
import ctypes as C
from hashlib import md5, sha256
from pathlib import Path
import re
from struct import iter_unpack, pack, pack_into, unpack_from
import uuid


ABSENT = 0xffffffff
MAX_SOURCE = 64 * 1024 * 1024
KRAKEN = re.compile(rb'\x8c\x06\x00.{5}DXBC', re.DOTALL)


def require(ok, message):
    if not ok:
        raise ValueError(message)


class Oodle:
    def __init__(self, path):
        self.dll = C.CDLL(str(path))
        self.dec, self.enc = self.dll.OodleLZ_Decompress, self.dll.OodleLZ_Compress
        p, n, i = C.c_void_p, C.c_size_t, C.c_int
        self.dec.argtypes = [p, n, p, n, i, i, i, p, n, p, p, p, n, i]
        self.enc.argtypes = [i, p, n, p, i, p, p, p, p, n]
        self.dec.restype = self.enc.restype = C.c_ssize_t

    def decompress(self, packed):
        require(len(packed) >= 40 and packed[:3] == b'\x8c\x06\x00' and
                int.from_bytes(packed[3:5], 'big') + 6 == len(packed) and packed[8:12] == b'DXBC',
                'Unexpected Kraken header (expected one DXBC quantum)')
        # The DXBC header is in the quantum's literal prefix. Decode the first
        # quantum into a bounded buffer, then require an exact-length decode.
        out = C.create_string_buffer(0x40000)
        def decode(size):
            return self.dec(packed, len(packed), out, size, 1, 0, 0, None, 0, None, None, None, 0, 3)
        decode(len(out))
        require(out.raw[:4] == b'DXBC', 'Kraken decode did not yield DXBC')
        n, = unpack_from('<I', out, 24)
        require(32 <= n <= len(out) and decode(n) == n, 'Invalid Kraken output size')
        return out.raw[:n]

    def compress(self, raw):
        out = C.create_string_buffer(len(raw) * 2 + 131072)
        n = self.enc(8, raw, len(raw), out, 4, None, None, None, None, 0)
        require(0 < n <= len(out), 'Kraken encode failed')
        packed = out.raw[:n]
        require(self.decompress(packed) == raw, 'Kraken round-trip differs')
        return packed


P = C.c_void_p
PP = C.POINTER(P)
HR = C.c_int32


class Buffer(C.Structure):
    _fields_ = [('ptr', P), ('size', C.c_size_t), ('encoding', C.c_uint32)]


def guid(text):
    return uuid.UUID(text).bytes_le


def call(obj, slot, result, types, *args):
    addr = C.cast(obj, C.POINTER(PP))[0][slot]
    return C.WINFUNCTYPE(result, P, *types)(addr)(obj, *args)


def check(hr):
    require(hr >= 0, f'DXC HRESULT 0x{hr & 0xffffffff:08x}')


@contextmanager
def release(obj):
    try:
        yield obj
    finally:
        if obj:
            call(obj, 2, C.c_uint32, [])


def blob_bytes(blob):
    ptr = call(blob, 3, P, [])
    size = call(blob, 4, C.c_size_t, [])
    return C.string_at(ptr, size)


def result_blob(op, slot):
    blob = P()
    check(call(op, slot, HR, [PP], C.byref(blob)))
    return blob


def check_operation(op):
    status = HR()
    check(call(op, 3, HR, [C.POINTER(HR)], C.byref(status)))
    if status.value < 0:
        with release(result_blob(op, 5)) as err:
            if err:
                raise ValueError(blob_bytes(err).decode('utf-8', errors='replace').rstrip('\x00'))
        check(status.value)


class DXC:
    def __init__(self, path, stack):
        self.dll = C.WinDLL(str(path))
        self.signer = C.WinDLL(str(path.with_name('dxil.dll')))
        for name, clsid, iid in (
            ('compiler', '73e22d93-e6ce-47f3-b5bf-f0664f39c1b0', '228b4687-5a6a-4730-900c-9702b2203f54'),
            ('utils', '6245d6af-66e0-48fd-80b4-4d271796748c', '4605c4cb-2019-492a-ada4-65f20bb7d67f'),
            ('validator', '8ca3e215-f728-4cf3-8cdd-88af917587a1', 'a6e82bd2-1fd7-4826-9811-2857e797f49a'),
        ):
            # DXC validation alone does not retail-sign the container; use the DXIL signer.
            create = (self.signer if name == 'validator' else self.dll).DxcCreateInstance
            create.argtypes, create.restype = [P, P, PP], HR
            obj = P()
            check(create(guid(clsid), guid(iid), C.byref(obj)))
            setattr(self, name, stack.enter_context(release(obj)))

    def disassemble(self, raw):
        mem = C.create_string_buffer(raw)
        buf = Buffer(C.addressof(mem), len(raw), 0)
        op = P()
        iid = guid('58346cda-dde7-4497-9461-6f87af5e0659')
        check(call(self.compiler, 4, HR, [C.POINTER(Buffer), P, PP], C.byref(buf), iid, C.byref(op)))
        with release(op):
            check_operation(op)
            with release(result_blob(op, 4)) as blob:
                return blob_bytes(blob).decode('utf-8').rstrip('\x00')


def murmur(data):
    m = 0xc6a4a7935bd1e995
    mask = (1 << 64) - 1
    count = len(data) & ~7
    h = len(data) * m & mask
    for (k,) in iter_unpack('<Q', memoryview(data)[:count]):
        k = k * m & mask
        h = (h ^ (((k ^ (k >> 47)) * m) & mask)) * m & mask
    if count < len(data):
        h = (h ^ int.from_bytes(data[count:], 'little')) * m & mask
    h = (h ^ (h >> 47)) * m & mask
    return h ^ (h >> 47)


def u32(b, p):
    return unpack_from('<I', b, p)[0]


def hex64(i):
    return f'{i:016x}'


def aligned(n, multiple):
    return (n + multiple - 1) & -multiple


def pinned(path, digest):
    require(path.stat().st_size <= MAX_SOURCE, f'Oversized source: {path}')
    data = path.read_bytes()
    require(sha256(data).hexdigest() == digest, f'SHA-256 mismatch: {path}')
    return data


def material_sections(data):
    require(len(data) >= 48, 'Truncated v68 material')
    version, param_off, param_len, shp, shn, auxp, auxn = unpack_from('<7I', data)
    require(version == 68 and param_off == 28 and param_len >= 20 and u32(data, 28) == 0,
            'Unexpected v68 material header or parameter layout')
    p = param_off
    sections = []
    for off, n in ((param_off, param_len), (shp, shn), (auxp, auxn)):
        if n:
            require(off == p and off % 4 == 0 and n <= len(data) - off, 'Invalid v62 section bounds')
            sections.append(data[off:off+n])
            p += n
        else:
            require(off == ABSENT, 'Invalid absent v62 section')
            sections.append(b'')
    require(p == len(data) and (not auxn or shn), 'Unexpected v62 trailing bytes')
    return sections


def write_material(params, shader, aux):
    sh_off = 28 + len(params)
    return pack('<7I', 68, 28, len(params), sh_off if shader else ABSENT, len(shader),
                sh_off + len(shader) if aux else ABSENT, len(aux)) + params + shader + aux


def dxbc_parts(raw):
    require(len(raw) >= 32 and raw[:4] == b'DXBC' and u32(raw, 24) == len(raw), 'Invalid DXBC')
    count = u32(raw, 28)
    p = 32 + count * 4
    require(0 < count <= 32 and p <= len(raw), 'Invalid DXBC part table')
    chunks = {}
    for (off,) in iter_unpack('<I', raw[32:p]):
        require(off == p and off + 8 <= len(raw), 'Invalid DXBC part offset')
        tag = raw[off:off+4]
        end = off + 8 + u32(raw, off + 4)
        require(end <= len(raw) and tag not in chunks, 'Invalid DXBC part length or tag')
        chunks[tag] = raw[off+8:end]
        p = end
    require(p == len(raw) and len(chunks.get(b'DXIL', b'')) >= 24, 'Expected complete DXIL container')
    return chunks


def shader_layout(shader, name):
    require(len(shader) >= 48, 'Truncated embedded shader')
    version, ident, context, nctx, root, footer, key, nkey, attrs, nattrs, dev, size = unpack_from('<12I', shader)
    end = dev + size
    require(version == 45 and ident == name >> 32 and context == 48 and nctx > 0 and nkey > 0 and
            context + 8 * nctx <= root <= key < attrs < dev < end <= footer < len(shader) and
            key + 8 * nkey <= attrs and dev == aligned(attrs + nattrs, 4) and footer == aligned(end, 4) and
            not any(shader[attrs+nattrs:dev]) and not any(shader[end:footer]),
            'Unexpected v45 shader layout, id, or padding')
    return dev, end, footer


def device_records(device, oodle):
    """Rewrite v45 code envelopes and span; descriptors/reflection have no byte relocations."""
    cursor = 0
    for m in KRAKEN.finditer(device):
        start = m.start()
        require(start >= cursor + 8 and u32(device, start - 8) == 1, 'Invalid device shader preamble')
        n = u32(device, start - 4)
        end = start + n
        require(n >= 40 and end + 16 <= len(device), 'Invalid device shader block bounds')
        packed = device[start:end]
        raw = oodle.decompress(packed)
        fmt, raw_n, cache = unpack_from('<IIQ', device, end)
        require(fmt == 5 and raw_n == len(raw) and cache == murmur(packed), 'Invalid device shader trailer')
        yield start - 4, end + 16, raw, cache
        cursor = end + 16
    require(cursor > 0, 'No DXIL records in device section')


def rewrite_shader(shader, name, oodle, transform, private_name):
    dev, end, footer = shader_layout(shader, name)
    device = shader[dev:end]
    rebuilt = bytearray()
    cursor = 0
    for start, stop, raw, cache in device_records(device, oodle):
        rebuilt += device[cursor:start]
        replacement = transform(dev + start + 4, raw, cache)
        if replacement is None:
            rebuilt += device[start:stop]
        else:
            packed = oodle.compress(replacement)
            rebuilt += pack('<I', len(packed)) + packed + pack('<IIQ', 5, len(replacement), murmur(packed))
        cursor = stop
    rebuilt += device[cursor:]
    prefix = bytearray(shader[:dev])
    new_end = dev + len(rebuilt)
    new_footer = aligned(new_end, 4)
    pack_into('<I', prefix, 4, private_name >> 32)
    pack_into('<I', prefix, 20, new_footer)
    pack_into('<I', prefix, 44, len(rebuilt))
    return bytes(prefix + rebuilt + bytes(new_footer - new_end)) + shader[footer:]


def instance_rows(defs, xyz, instance):
    """The three translation scalars are .w of consecutive instance rows."""
    bases, offsets, ranges = set(), [], set()
    for value in xyz:
        row = re.fullmatch(r'extractvalue %dx.types.ResRet.f32 (%\d+), 3', defs.get(value, ''))
        load = row and re.match(r'call %dx.types.ResRet.f32 @dx.op.bufferLoad.f32\(i32 68, '
                                r'%dx.types.Handle (%\d+), i32 (%\d+), i32 0\)', defs.get(row[1], ''))
        if not load:
            return False
        handle = re.match(r'call %dx.types.Handle @dx.op.createHandle\(i32 57, i8 0, i32 (\d+),',
                          defs.get(load[1], ''))
        if not handle:
            return False
        ranges.add(handle[1])
        index = re.fullmatch(r'(?:add|or) i32 (%\d+), (\d+)', defs.get(load[2], ''))
        bases.add(index[1] if index else load[2])
        offsets.append(int(index[2]) if index else 0)
    if len(bases) != 1 or len(ranges) != 1 or sorted(offsets) != list(range(min(offsets), min(offsets) + 3)):
        return False
    stride = re.fullmatch(r'mul i32 (%\d+), (\d+)', defs.get(next(iter(bases)), ''))
    return stride and int(stride[2]) > max(offsets) and defs.get(stride[1], '').startswith(
        f'call i32 @dx.op.loadInput.i32(i32 4, i32 {instance}, i32 0, i8 0,')


def stable_uv(text):
    """Select only two TEXCOORD0.x/y adds of three instance translations."""
    inputs = text.split('; Output signature:')[0]
    sig = re.findall(r'^; TEXCOORD +0 +xy +(\d+)', inputs, re.M)
    instance = re.findall(r'^; SV_InstanceID +0 +x +(\d+)', inputs, re.M)
    if len(sig) != 1 or len(instance) != 1:
        return None
    defs = dict(re.findall(r'^  (%\d+) = (.+)$', text, re.M))
    adds = {k: m.groups() for k, v in defs.items()
            if (m := re.fullmatch(r'fadd fast float (%\d+), (%\d+)', v))}
    uv = []
    for xy in range(2):
        operands = [k for k, v in defs.items() if v.startswith(
            f'call float @dx.op.loadInput.f32(i32 4, i32 {sig[0]}, i32 0, i8 {xy},')]
        if len(operands) != 1:
            return None
        uv.append(operands[0])
    candidates = []
    for offset, (sum_xy, z) in adds.items():
        if sum_xy not in adds:
            continue
        if not instance_rows(defs, (*adds[sum_xy], z), instance[0]):
            continue
        # In the pinned variants the offset is always operand one. Leave
        # the original translation computations and all other uses intact.
        mix = [[k for k, v in adds.items() if v == (offset, channel)] for channel in uv]
        if all(len(k) == 1 for k in mix):
            candidates.append((offset, [k[0] for k in mix]))
    if not candidates:
        return None
    require(len(candidates) == 1, 'Ambiguous instance-translation UV expression')
    offset, outputs = candidates[0]
    for target, operand in zip(outputs, uv):
        old = f'  {target} = fadd fast float {offset}, {operand}\n'
        require(text.count(old) == 1, 'Unexpected DXIL instruction serialization')
    return offset, outputs


def body(text):
    functions = re.findall(r'^define .*?^}', text, re.M | re.S)
    require(len(functions) == 1, 'Expected one DXIL function')
    return functions[0]


def material_ids(recipe):
    order = recipe['pack_order']
    ids = {source: murmur((recipe['name_prefix'] + source).encode()) for source in order}
    require(len(ids) == len(order) and ids.keys() <= recipe['resources'].keys(),
            'Invalid private material pack order')
    originals = {int(h, 16) for h in recipe['resources']}
    require(len(set(ids.values()) | originals) == len(ids) + len(originals) and
            len({v >> 32 for v in ids.values()}) == len(ids) and
            not ({v >> 32 for v in ids.values()} & {v >> 32 for v in originals}),
            'Private material name or shader identity overlaps the source family')
    return ids


def material_slots(recipe, ids):
    slots = {}
    for unit, members in recipe['units'].items():
        slots[unit] = []
        for slot, source in members.items():
            require(source in recipe['resources'] and re.fullmatch('[0-9a-f]{8}', slot),
                    f'Invalid material slot {slot} on {unit}')
            row = {'slot': slot, 'original': source}
            if source in ids:
                alias = recipe['slot_aliases'][slot]
                require(murmur(alias.encode()) >> 32 == int(slot, 16), f'Slot name hash mismatch: {slot}')
                row.update(slot_alias=alias, private_id=hex64(ids[source]), name=recipe['name_prefix'] + source)
            slots[unit].append(row)
    return slots


class Bitcode:
    """Scan LLVM bitstream records and retain the bit ranges of operands."""

    def __init__(self, data):
        require(data[:4] == b'BC\xc0\xde', 'Invalid LLVM bitcode magic')
        self.bits = int.from_bytes(data, 'little')
        self.pos = 32
        self.info = defaultdict(list)
        self.functions = []
        self.block(-1, 2, len(data) * 8)

    def fixed(self, width):
        begin = self.pos
        self.pos += width
        return (self.bits >> begin) & ((1 << width) - 1), begin, width, 0

    def vbr(self, group):
        begin = self.pos
        value = shift = 0
        while True:
            n = self.fixed(group)[0]
            value |= (n & ((1 << (group - 1)) - 1)) << shift
            if n < 1 << (group - 1):
                return value, begin, self.pos - begin, group
            shift += group - 1
            require(shift <= 64, 'Oversized LLVM VBR operand')

    def align(self):
        self.pos = (self.pos + 31) & ~31

    def operand(self, kind, width):
        if kind == 0:
            return width, 0, 0, 0
        if kind == 1:
            return self.fixed(width)
        if kind == 2:
            return self.vbr(width)
        require(kind == 4, 'Unsupported LLVM operand kind')
        return self.fixed(6)

    def abbreviation(self):
        result = []
        for _ in range(self.vbr(5)[0]):
            if self.fixed(1)[0]:
                result.append((0, self.vbr(8)[0]))
            else:
                kind = self.fixed(3)[0]
                result.append((kind, self.vbr(5)[0] if kind in (1, 2) else 0))
        return result

    def block(self, kind, width, stop):
        abbrevs = list(self.info[kind])
        info_kind = None
        records = []
        while self.pos < stop:
            code = self.fixed(width)[0]
            if code == 0:
                self.align()
                break
            if code == 1:
                child, child_width = self.vbr(8)[0], self.vbr(4)[0]
                self.align()
                length = self.fixed(32)[0] * 32
                end = self.pos + length
                require(0 < child_width <= 32 and end <= stop, 'Invalid LLVM block range')
                self.block(child, child_width, end)
                require(self.pos == end, 'LLVM block length disagrees with its records')
                continue
            if code == 2:
                (self.info[info_kind] if kind == 0 else abbrevs).append(self.abbreviation())
                continue
            if code == 3:
                record = self.vbr(6)[0]
                fields = [self.vbr(6) for _ in range(self.vbr(6)[0])]
            else:
                abbrev = abbrevs[code - 4]
                record = self.operand(*abbrev[0])[0]
                fields = []
                i = 1
                while i < len(abbrev):
                    op, width_bits = abbrev[i]
                    i += 1
                    if op == 3:
                        fields.extend(self.operand(*abbrev[i]) for _ in range(self.vbr(6)[0]))
                        i += 1
                    elif op == 5:
                        count = self.vbr(6)[0]
                        self.align()
                        self.pos += count * 8
                        self.align()
                    else:
                        fields.append(self.operand(op, width_bits))
            if kind == 0 and record == 1:
                info_kind = fields[0][0]
            if kind == 12:
                records.append((record, fields))
        if kind == 12:
            self.functions.append(records)

    def edit(self, field, value, base):
        _, at, width, group = field
        if group:
            # Keep the same number of VBR groups. A longer valid representation
            # has its unused final high bits zero, with continuation bits kept.
            require(width % group == 0, 'Invalid VBR field width')
            encoded = 0
            for i in range(width // group):
                encoded |= ((value & ((1 << (group - 1)) - 1)) |
                            (1 << (group - 1) if (i + 1) * group < width else 0)) << (i * group)
                value >>= group - 1
            require(value == 0, 'Operand cannot fit the source VBR width')
            value = encoded
        require(0 < width <= 32 and value < 1 << width, 'New operand does not fit')
        return base * 8 + at, width, (self.bits >> at) & ((1 << width) - 1), value


def sign(dxc, payload):
    pin, operation = P(), P()
    check(call(dxc.utils, 4, HR, [P, C.c_uint32, C.c_uint32, C.POINTER(P)], payload, len(payload), 0, C.byref(pin)))
    with release(pin):
        check(call(dxc.validator, 3, HR, [P, C.c_uint32, C.POINTER(P)], pin, 1, C.byref(operation)))
        with release(operation):
            check_operation(operation)
            with release(result_blob(operation, 4)) as blob:
                return blob_bytes(blob)


def code_edits(dxc, original):
    chunks = dxbc_parts(original)
    if chunks[b'DXIL'][2:4] != b'\x01\0':
        return None
    text = dxc.disassemble(original)
    match = stable_uv(text)
    if not match:
        return None
    offset, outputs = match
    function = body(text)
    uses = [line for line in function.splitlines() if re.search(re.escape(offset) + r'\b', line)]
    require(len(uses) == 3 and all(any(line.strip().startswith(out + ' =') for line in uses) for out in outputs),
            'UV offset has a non-UV use')
    # Instance translations are finite. x-x gives zero without adding a
    # constant or spilling an operand into a longer serialized instruction.
    pattern = r'(?m)^(  ' + re.escape(offset) + r' = )fadd fast float (%\d+), %\d+$'
    wanted, hits = re.subn(pattern, r'\1fsub fast float \2, \2', function)
    require(hits == 1, 'Missing UV offset definition')
    starts = [u32(original, 32 + 4 * i) for i in range(u32(original, 28))]
    offsets = {original[at:at+4]: at for at in starts}
    dxil = offsets[b'DXIL'] + 16
    bit = dxil + u32(original, dxil + 8)
    size = u32(original, dxil + 12)
    hash_at = offsets[b'HASH'] + 12
    bitcode = original[bit:bit+size]
    require(original[hash_at-4:hash_at] == bytes(4) and original[hash_at:hash_at+16] == md5(bitcode).digest(),
            'Source shader HASH is not the code-only hash')
    reader = Bitcode(bitcode)
    require(len(reader.functions) == 1, 'Expected one bitcode function')
    candidates = []
    # Bytecode record IDs and operands are not inferred from disassembly SSA
    # numbers. Try plausible same-width BINOP edits, then demand exact IR diff.
    for code, fields in reader.functions[0]:
        if code != 2 or len(fields) != 4 or [fields[i][0] for i in (0, 2, 3)] != [1, 0, 31]:
            continue
        edits = [reader.edit(fields[1], fields[0][0], bit), reader.edit(fields[2], 1, bit)]
        patched = int.from_bytes(original, 'little')
        for at, width, old, new in edits:
            mask = ((1 << width) - 1) << at
            patched = (patched & ~mask) | (new << at)
        changed = patched.to_bytes(len(original), 'little')
        if body(dxc.disassemble(changed)) == wanted:
            candidates.append((edits, changed))
    require(len(candidates) == 1, 'Missing or ambiguous same-size LLVM patch')
    edits, changed = candidates[0]
    hash_value = md5(changed[bit:bit+size]).digest()
    unsigned = changed[:4] + bytes(16) + changed[20:hash_at] + hash_value + changed[hash_at+16:]
    signed = sign(dxc, unsigned)
    require(signed[:4] == unsigned[:4] and signed[20:] == unsigned[20:] and any(signed[4:20]) and
            signed[4:20] != original[4:20] and body(dxc.disassemble(signed)) == wanted,
            'Retail validator did not sign the otherwise byte-identical container')
    result = dict(edits=edits, hash_at=hash_at, hash_value=hash_value, signature=signed[4:20],
                  source=murmur(original), result=murmur(signed), size=len(original))
    return result, signed


def rules(bundle, source_recipe, dxc, oodle):
    materials = []
    shaders = []
    ids = material_ids(source_recipe)
    patch_counts = source_recipe['patch_counts']
    require(patch_counts.keys() <= ids.keys(), 'Unknown material in patch_counts')
    expected_count = sum(patch_counts.get(source, 0) for source in ids)
    for source, private in ids.items():
        rule = source_recipe['resources'][source]
        file = rule['file']
        require(re.fullmatch('[0-9a-f]{16}', file), 'Invalid stock file locator')
        data = pinned(bundle / 'data' / file[:2] / file, rule['sha256'])
        params, shader, aux = material_sections(data)
        old_parents = unpack_from('<QQ', params, 4)
        require(old_parents == tuple(int(p, 16) if p else 0 for p in rule['parents']), 'Unexpected source parents')
        first = len(shaders)

        def transform(at, raw, old_cache):
            result = code_edits(dxc, raw)
            if result:
                patch, signed = result
                patch.update(at=at + 28 + len(params), cache=old_cache)
                shaders.append(patch)
                return signed
            return None

        if shader:
            shader = rewrite_shader(shader, int(source, 16), oodle, transform, private)
        count = len(shaders) - first
        require(count == patch_counts.get(source, 0), 'Unexpected patched shader count')
        new_parents = b''.join((ids[p] if p else 0).to_bytes(8, 'little') for p in rule['parents'])
        output = write_material(params[:4] + new_parents + params[20:], shader, aux)
        materials.append((source, private, file, data, output, first, count,
                          [list(ids).index(p) if p else -1 for p in rule['parents']]))
    require(len(shaders) == expected_count, f'Expected {expected_count} shader rules')
    return ids, materials, shaders


def header(materials, shaders, symbol):
    def u64(x):
        return f'UINT64_C(0x{x:016x})'

    def pair(x):
        return '{' + ', '.join(u64(w) for w in unpack_from('<QQ', x)) + '}'

    guard = symbol.upper() + '_MATERIAL_RECIPE_H'
    lines = ['/* Generated by generate.py; numeric rules only. */',
             f'#ifndef {guard}', f'#define {guard}', '',
             f'static const MechShaderPatch {symbol}_shader_patches[] = {{']
    for s in shaders:
        edits = ', '.join('{' + f'{at}, {width}, 0x{old:x}, 0x{new:x}' + '}' for at, width, old, new in s['edits'])
        lines += [f'    {{{s["at"]}, {s["size"]}, {s["hash_at"]}, {u64(s["cache"])}, {u64(s["source"])}, {u64(s["result"])},',
                  f'     {{{edits}}}, {pair(s["hash_value"])}, {pair(s["signature"])} }},']
    lines += ['};', '', f'static const MechMaterialRule {symbol}_material_rules[] = {{']
    for name, private, file, source, result, first, count, parents in materials:
        lines += [f'    {{{u64(int(name,16))}, {u64(private)}, L"{file}", {len(source)}, {len(result)},',
                  f'     {u64(murmur(source))}, {u64(murmur(result))}, {first}, {count}, {{{parents[0]}, {parents[1]}}}}},']
    return '\n'.join(lines + ['};', '', '#endif', '']).encode()


def lua_bindings(recipe, ids):
    lines = ['-- Generated by generate.py; do not edit.', 'return {']
    for unit, slots in material_slots(recipe, ids).items():
        lines.append(f'\t["{unit}"] = {{')
        for row in slots:
            if 'private_id' in row:
                lines.append('\t\t{{ slot = 0x{slot}, slot_alias = "{slot_alias}", original = "{original}", '
                             'private_id = "{private_id}", name = "{name}" }},'.format_map(row))
        lines.append('\t},')
    return '\n'.join(lines + ['}', '']).encode()


def render(cfg: dict, game: Path, dxcompiler: Path, symbol: str) -> tuple[bytes, bytes]:
    oodle = game / 'binaries/oo2core_9_win64.dll'
    pinned(oodle, cfg['tools']['oo2core_9_win64.dll'])
    pinned(dxcompiler, cfg['tools']['dxcompiler.dll'])
    pinned(dxcompiler.with_name('dxil.dll'), cfg['tools']['dxil.dll'])
    with ExitStack() as stack:
        ids, materials, shaders = rules(game / 'bundle', cfg, DXC(dxcompiler, stack), Oodle(oodle))
    return header(materials, shaders, symbol), lua_bindings(cfg, ids)
