"""Resolve filtered package dependencies for the shared generator."""

from __future__ import annotations

from collections import Counter, defaultdict
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile
import uuid

TERMINALS = {"texture", "bones", "ies", "wwise_stream"}
PAYLOAD_TYPES = {
    "material",
    "unit",
    "particles",
    "state_machine",
    "animation",
    "flow",
    "wwise_event",
    "wwise_bank",
}
RESOURCE_PATH = re.compile(rb"(?:content|wwise)/[A-Za-z0-9_./-]+")
# limn emits a stray opening brace and omits the closing brace for unrecognized
# resource types in some converted package manifests. Match only that record.
BROKEN_PACKAGE_ROW = re.compile(
    r'(\{"name_hash":"[0-9a-f]{16}"(?:,"name":"(?:[^"\\]|\\.)*")?),'
    r'\{"ext_hash":"([0-9a-f]{16})",(?=,\{"name_hash"|\])'
)


def package_rows(manifest_path: Path) -> list[dict[str, str]]:
    text = manifest_path.read_text(encoding="utf-8")
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        repaired, count = BROKEN_PACKAGE_ROW.subn(r'\1,"ext_hash":"\2"}', text)
        if not count:
            raise
        return json.loads(repaired)


def stingray_hash64(text: str) -> int:
    """Stingray 64-bit MurmurHash2 (seed = 0, little-endian 64-bit blocks)."""
    data = text.encode("utf-8")
    m = 0xC6A4A7935BD1E995
    mask = 0xFFFFFFFFFFFFFFFF
    r = 47
    h = (len(data) * m) & mask
    nblocks = len(data) // 8
    for i in range(nblocks):
        (k,) = struct.unpack_from("<Q", data, i * 8)
        k = (k * m) & mask
        k ^= k >> r
        k = (k * m) & mask
        h ^= k
        h = (h * m) & mask
    tail = data[nblocks * 8 :]
    for idx in range(len(tail) - 1, -1, -1):
        h ^= tail[idx] << (idx * 8)
    if tail:
        h = (h * m) & mask
    h ^= h >> r
    h = (h * m) & mask
    h ^= h >> r
    return h


def hhex(text: str) -> str:
    return f"{stingray_hash64(text):016x}"


def resolve_limn(explicit: Path | None) -> Path:
    if explicit is not None:
        if not explicit.is_file():
            raise FileNotFoundError(f"limn executable not found: {explicit}")
        return explicit
    on_path = shutil.which("limn")
    if on_path:
        return Path(on_path)
    raise FileNotFoundError(
        "Could not locate limn on PATH; pass --limn <path-to-limn>"
    )


def run_limn_extract(
    limn: Path,
    bundles: Path,
    out_dir: Path,
    digests: set[str],
    types: set[str],
    raw: bool,
) -> None:
    if not digests or not types:
        return
    out_dir.mkdir(parents=True, exist_ok=True)
    selection = out_dir / "selection.txt"
    selection.write_text(
        "".join(f"@{digest}={digest}\n" for digest in sorted(digests)),
        encoding="utf-8",
    )
    cmd = [str(limn), "-i", str(bundles), "-o", str(out_dir), "--dict", str(selection)]
    if raw:
        cmd.append("--dump-raw")
    cmd.extend(sorted(types))
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)


def raw_payload(data: bytes, key: tuple[str, str], bundles: Path) -> bytes:
    expected = struct.pack("<QQ", stingray_hash64(key[0]), int(key[1], 16))
    if data[:16] != expected:
        raise ValueError("raw limn envelope does not match resource identity")
    (variants,) = struct.unpack_from("<I", data, 16)
    if variants != 1:
        raise ValueError(f"expected one raw resource variant; found {variants}")
    if len(data) >= 38 and data[28] == 1:
        (path_size,) = struct.unpack_from("<I", data, 29)
        if 38 + path_size == len(data) and data[-1] == 0:
            rel = data[38:-1].decode("ascii")
            ext_file = bundles / rel
            if ext_file.is_file():
                return ext_file.read_bytes()
    return data[33:]


def material_refs(data: bytes) -> list[tuple[str, str]]:
    version, offset, size = struct.unpack_from("<III", data)
    if (version, offset) != (68, 28) or size < 28 or size > len(data) - offset:
        raise ValueError(f"unrecognized material header: {(version, offset, size)}")
    end = offset + size
    a, b, parent_property_count = struct.unpack_from("<QQI", data, offset + 4)
    offset += 24 + parent_property_count * 4
    if offset + 4 > end:
        raise ValueError("material parent properties extend beyond the parameter section")
    (count,) = struct.unpack_from("<I", data, offset)
    if count > (end - offset - 4) // 12:
        raise ValueError("material textures extend beyond the parameter section")
    textures = [
        struct.unpack_from("<IQ", data, offset + 4 + i * 12)[1] for i in range(count)
    ]
    return [("material", f"{i:016x}") for i in (a, b) if i] + [
        ("texture", f"{i:016x}") for i in textures if i
    ]


def wwise_streamed_media(data: bytes) -> set[int]:
    if struct.unpack_from("<I", data, 5)[0] != 29 or data[65:69] != b"BKHD":
        raise ValueError("unrecognized Wwise event version or bank offset")
    sections: dict[bytes, bytes] = {}
    pos = 65
    while pos + 8 <= len(data):
        section, size = struct.unpack_from("<4sI", data, pos)
        end = pos + 8 + size
        if end > len(data) or section in sections:
            raise ValueError("invalid Wwise bank section range")
        sections[section] = data[pos + 8 : end]
        pos = end
    if any(data[pos:]) or b"HIRC" not in sections:
        raise ValueError("invalid Wwise bank trailer or missing HIRC")
    didx = {
        i: (offset, size)
        for i, offset, size in struct.iter_unpack("<III", sections.get(b"DIDX", b""))
    }
    hirc = sections[b"HIRC"]
    (objects,) = struct.unpack_from("<I", hirc)
    pos = 4
    streamed: set[int] = set()
    for _ in range(objects):
        kind, size, _obj_id = struct.unpack_from("<BII", hirc, pos)
        end = pos + 5 + size
        if end > len(hirc) or size < 4:
            raise ValueError("invalid HIRC object range")
        if kind == 2:
            codec, mode, media, _in_mem = struct.unpack_from("<IBII", hirc, pos + 9)
            if codec != 0x00040001 or mode not in (0, 1, 2) or size < 17:
                raise ValueError(f"unrecognized sound source: codec={codec:#x}, mode={mode}")
            if mode in (1, 2):
                streamed.add(media)
            elif media not in didx:
                raise ValueError(f"embedded Wwise media {media} missing from DIDX")
        pos = end
    if pos != len(hirc):
        raise ValueError("unconsumed HIRC bytes")
    return streamed


def scan_references(
    data: bytes,
    key: tuple[str, str],
    package_set: set[tuple[str, str]],
    by_hash: dict[int, list[tuple[str, str]]],
    names: dict[tuple[str, str], str | None],
    global_hash_types: set[str],
) -> set[tuple[str, str]]:
    hits: set[tuple[str, str]] = set()
    for dep in package_set:
        if dep[1] != key[1] and data.find(struct.pack("<Q", int(dep[1], 16))) >= 0:
            hits.add(dep)
    if global_hash_types:
        for offset in range(8):
            end = offset + (len(data) - offset) // 8 * 8
            if end <= offset:
                continue
            for (digest,) in struct.iter_unpack("<Q", data[offset:end]):
                for dep in by_hash.get(digest, ()):
                    if dep[0] in global_hash_types and dep[1] != key[1]:
                        hits.add(dep)
    for match in RESOURCE_PATH.finditer(data):
        path = match.group().decode("ascii")
        stem, dot, extension = path.rpartition(".")
        explicit = extension if dot and extension in (TERMINALS | PAYLOAD_TYPES) else None
        if explicit:
            path = stem
        digest = hhex(path)
        if digest == key[1]:
            continue
        candidates = {dep for dep in package_set if dep[1] == digest} | set(
            by_hash.get(int(digest, 16), ())
        )
        if explicit or path.startswith("wwise/events/"):
            expected = explicit or "wwise_event"
            candidates = {dep for dep in candidates if dep[0] == expected}
        for dep in candidates:
            if not names.get(dep):
                names[dep] = path
            hits.add(dep)
    return hits


def compute_case_closure(
    cache: Path,
    bundles: Path,
    roots: list[tuple[str, str]],
    package_set: set[tuple[str, str]],
    by_hash: dict[int, list[tuple[str, str]]],
    names: dict[tuple[str, str], str | None],
    material_only_units: set[str],
) -> tuple[set[tuple[str, str]], set[tuple[str, str]]]:
    checked: set[tuple[str, str]] = set()
    missing_payloads: set[tuple[str, str]] = set()
    pending = list(roots)
    while pending:
        key = pending.pop()
        if key in checked:
            continue
        checked.add(key)
        kind, digest = key
        if kind in TERMINALS:
            continue

        directory = "raw"
        payload_file = cache / directory / f"{digest}.{kind}"
        if not payload_file.is_file():
            missing_payloads.add(key)
            continue

        raw = payload_file.read_bytes()
        deps: set[tuple[str, str]] = set()
        if kind == "material":
            data = raw_payload(raw, key, bundles)
            try:
                deps.update(material_refs(data))
            except ValueError:
                deps.update(scan_references(data, key, package_set, by_hash, names, {"material", "texture"}))
        elif kind == "unit" and digest in material_only_units:
            # Rigid units with explicit children need only their material references.
            data = raw_payload(raw, key, bundles)
            deps.update(
                dep for dep in package_set
                if dep[0] == "material" and struct.pack("<Q", int(dep[1], 16)) in data
            )
        else:
            data = raw_payload(raw, key, bundles)
            outside_types = (
                {"material", "texture", "unit", "particles", "wwise_event"}
                if key not in package_set and kind in {"particles", "flow"}
                else set()
            )
            deps.update(
                scan_references(data, key, package_set, by_hash, names, outside_types)
            )
            if kind == "unit":
                # Also allow companion bones/state_machine and Flow-triggered assets.
                for companion in (("bones", digest), ("state_machine", digest)):
                    if companion in package_set:
                        deps.add(companion)
                deps.update(
                    scan_references(
                        data,
                        key,
                        package_set,
                        by_hash,
                        names,
                        {"particles", "unit", "wwise_event", "wwise_bank", "flow"},
                    )
                )
            elif kind == "wwise_event":
                for media in wwise_streamed_media(data):
                    path = f"wwise/{media}"
                    dep = ("wwise_stream", hhex(path))
                    names.setdefault(dep, path)
                    deps.add(dep)

        for dep in deps:
            if dep not in checked:
                pending.append(dep)

    return checked, missing_payloads


def render_lua(
    cases_out: dict[str, tuple[str, dict[str, list[str]], list[tuple[str, str]], int]],
    names: dict[tuple[str, str], str | None],
) -> str:
    lines: list[str] = [
        "-- Generated by generate.py; do not edit.",
        "return {",
    ]
    for case_key, (package_name, root_spec, entries, original_count) in cases_out.items():
        type_counts = Counter(kind for kind, _ in entries)
        summary = ", ".join(f"{kind}:{count}" for kind, count in sorted(type_counts.items()))
        lines.append(f"\t{case_key} = {{")
        lines.append(f'\t\tname = "{package_name}",')
        lines.append(f"\t\t-- {original_count} -> {len(entries)} in-manifest items ({summary})")
        for kind, paths in root_spec.items():
            for path in paths:
                lines.append(f"\t\t-- root {kind}: {path}")
        lines.append("\t\tallowlist = {")
        for kind, digest in entries:
            type_hex = hhex(kind)
            label = names.get((kind, digest))
            if label:
                comment = f" -- {kind}: {label}"
            else:
                comment = f" -- {kind}"
            lines.append(f'\t\t\t{{ "{type_hex}", "{digest}" }},{comment}')
        lines.append("\t\t},")
        lines.append("\t},")
    lines.append("}")
    lines.append("")
    return "\n".join(lines)


def resolve_root_digest(path: str) -> tuple[str, str | None]:
    if path.startswith("@") and len(path) == 17:
        return path[1:].lower(), None
    return hhex(path), path


def render(specifications: dict, bundles: Path, limn: Path | None) -> bytes:
    if not bundles.is_dir():
        raise FileNotFoundError(f"Darktide bundle directory not found: {bundles}")
    limn = resolve_limn(limn)
    cases = {key: (spec["package"], spec["roots"]) for key, spec in specifications.items()}
    material_only = {
        key: {resolve_root_digest(path)[0] for path in spec["roots"].get("unit", ())}
        if spec.get("unit_dependencies") == "materials" else set()
        for key, spec in specifications.items()
    }
    cache = Path(tempfile.gettempdir()) / f"mech-assets-{uuid.uuid4().hex}"
    cache.mkdir(parents=True, exist_ok=False)
    try:
        subprocess.run(
            [str(limn), "-i", str(bundles), "--dump-hashes"],
            cwd=cache,
            check=True,
            stdout=subprocess.DEVNULL,
        )
        known_types = {stingray_hash64(kind): kind for kind in (TERMINALS | PAYLOAD_TYPES)}
        inventory: set[tuple[str, str]] = {
            (known_types[kind], f"{digest:016x}")
            for kind, digest in struct.iter_unpack("<QQ", (cache / "hashes.bin").read_bytes())
            if kind in known_types
        }
        by_hash: dict[int, list[tuple[str, str]]] = defaultdict(list)
        for key in sorted(inventory):
            by_hash[int(key[1], 16)].append(key)

        unique_packages = sorted({pkg for pkg, _ in cases.values()})
        pkg_digests = {hhex(pkg): pkg for pkg in unique_packages}
        run_limn_extract(limn, bundles, cache / "packages", set(pkg_digests), {"package"}, False)

        manifests: dict[str, set[tuple[str, str]]] = {}
        manifest_counts: dict[str, int] = {}
        names: dict[tuple[str, str], str | None] = {}
        for digest, pkg in pkg_digests.items():
            manifest_path = cache / "packages" / f"{digest}.package.json"
            rows = package_rows(manifest_path)
            manifest_counts[pkg] = len(rows)
            manifests[pkg] = set()
            for row in rows:
                kind = row.get("ext")
                if kind is None:
                    kind = known_types.get(int(row["ext_hash"], 16))
                    if kind is None:
                        continue
                key = (kind, row["name_hash"])
                manifests[pkg].add(key)
                if row.get("name"):
                    names[key] = row["name"]

        roots_by_case: dict[str, list[tuple[str, str]]] = {}
        for case_key, (_, root_spec) in cases.items():
            case_roots: list[tuple[str, str]] = []
            for kind, paths in root_spec.items():
                for path in paths:
                    digest, label = resolve_root_digest(path)
                    case_roots.append((kind, digest))
                    if label is not None:
                        names[(kind, digest)] = label
            roots_by_case[case_key] = case_roots

        attempted: set[tuple[str, str]] = set()
        closures: dict[str, set[tuple[str, str]]] = {}
        unresolved_by_case: dict[str, set[tuple[str, str]]] = {}
        while True:
            all_missing: set[tuple[str, str]] = set()
            for case_key, (pkg, _) in cases.items():
                closure, missing = compute_case_closure(
                    cache, bundles, roots_by_case[case_key], manifests[pkg], by_hash, names, material_only[case_key]
                )
                closures[case_key] = closure
                unresolved_by_case[case_key] = missing
                all_missing.update(missing)
            pending = (all_missing & inventory) - attempted
            if not pending:
                break
            attempted.update(pending)
            raw_items = {(k, d) for k, d in pending if k in PAYLOAD_TYPES}
            if raw_items:
                run_limn_extract(
                    limn,
                    bundles,
                    cache / "raw",
                    {d for _, d in raw_items},
                    {k for k, _ in raw_items},
                    True,
                )

        cases_out: dict[str, tuple[str, dict[str, list[str]], list[tuple[str, str]], int]] = {}
        for case_key, (pkg, root_spec) in cases.items():
            pkg_set = manifests[pkg]
            missing_roots = set(roots_by_case[case_key]) - pkg_set
            if missing_roots:
                raise RuntimeError(f"{case_key}: roots absent from manifest: {sorted(missing_roots)}")
            unresolved_required = unresolved_by_case[case_key] & (pkg_set | inventory)
            if unresolved_required:
                raise RuntimeError(
                    f"{case_key}: failed to extract/read required payloads: {sorted(unresolved_required)}"
                )
            in_manifest = sorted(
                closures[case_key] & pkg_set,
                key=lambda item: (item[0], item[1]),
            )
            cases_out[case_key] = (pkg, root_spec, in_manifest, manifest_counts[pkg])
            print(f"{case_key}: {manifest_counts[pkg]} -> {len(in_manifest)}")

        return render_lua(cases_out, names).encode("utf-8")
    finally:
        shutil.rmtree(cache, ignore_errors=True)
