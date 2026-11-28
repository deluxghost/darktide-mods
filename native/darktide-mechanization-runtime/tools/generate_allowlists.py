#!/usr/bin/env python3
"""Generate Mechanization/scripts/mods/Mechanization/runtime/package_allowlists.lua.

Extracts only the target level manifests and root vehicle resources from the local
Darktide bundle directory via limn, computes the minimal dependency closure for each
filtered package entry, and writes package_allowlists.lua with readable comments.

Usage:
    python generate_allowlists.py --bundles "<path-to-Darktide>/bundle"
    python generate_allowlists.py --bundles "<path-to-Darktide>/bundle" --limn "<path-to-limn>"
"""

from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile
import uuid

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[2]
DEFAULT_OUTPUT = (
    REPO_ROOT
    / "Mechanization"
    / "scripts"
    / "mods"
    / "Mechanization"
    / "runtime"
    / "package_allowlists.lua"
)

MACHINERY = "content/environment/artsets/imperial/global/props/machinery/"
PARTICLES = "content/fx/particles/environment/"
AUDIO = "wwise/events/world/"

BARBER = "content/levels/ui/barber_character_mindwipe/barber_character_mindwipe"
CAMERA = "content/levels/cinematics/c_cams/c_cam_no_mans_land/world"
WOLF = "content/levels/expeditions/opportunities/wastes/op_48m_power_station_002/world"
GOLIATH = "content/levels/expeditions/opportunities/wastes/op_32m_aa_turrent_001/world"
ENGINE = AUDIO + "play_tank_mission_engine_loop"

# Filtered package specifications: key -> (package_name, {resource_type: [paths...]})
CASES: dict[str, tuple[str, dict[str, list[str]]]] = {
    "barber_both": (
        BARBER,
        {
            "particles": [
                PARTICLES + "smoke_cooling_ground_directional_thin",
            ],
        },
    ),
    "camera_goliath": (
        CAMERA,
        {
            "wwise_event": [ENGINE],
        },
    ),
    "camera_lionheart": (
        CAMERA,
        {
            "wwise_event": [
                ENGINE,
                AUDIO + "play_tank_mission_turret_fire",
                AUDIO + "play_tank_mission_turret_move_start",
                AUDIO + "play_tank_mission_turret_move_stop",
            ],
            "unit": [
                MACHINERY + "leman_russ_tank/leman_russ_tank_payload_operations",
            ],
            "particles": [
                PARTICLES + "no_mans_land/tank_muzzle_flash",
            ],
        },
    ),
    "wolfquad": (
        WOLF,
        {
            "unit": [
                MACHINERY + "genestealer_quadbike/genestealer_quadbike_01",
                MACHINERY + "genestealer_quadbike/genestealer_tyre_01",
            ],
        },
    ),
    "goliath_truck": (
        GOLIATH,
        {
            "unit": [
                MACHINERY + "goliath_truck/front_01",
                MACHINERY + "goliath_truck/backside_01",
                MACHINERY + "goliath_truck/door_01",
                MACHINERY + "goliath_truck/wheel_01",
            ],
        },
    ),
}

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


def raw_payload(data: bytes, key: tuple[str, str]) -> bytes:
    expected = struct.pack("<QQ", stingray_hash64(key[0]), int(key[1], 16))
    if data[:16] != expected:
        raise ValueError("raw limn envelope does not match resource identity")
    (variants,) = struct.unpack_from("<I", data, 16)
    if variants != 1:
        raise ValueError(f"expected one raw resource variant; found {variants}")
    return data[33:]


def material_refs(data: bytes) -> list[tuple[str, str]]:
    version, offset, _size = struct.unpack_from("<III", data)
    if (version, offset) != (62, 28):
        raise ValueError(f"unrecognized material header: {(version, offset)}")
    a, b, parent_property_count = struct.unpack_from("<QQI", data, offset + 4)
    offset += 24 + parent_property_count * 4
    (count,) = struct.unpack_from("<I", data, offset)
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
    roots: list[tuple[str, str]],
    package_set: set[tuple[str, str]],
    by_hash: dict[int, list[tuple[str, str]]],
    names: dict[tuple[str, str], str | None],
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

        directory = "materials" if kind == "material" else "raw"
        payload_file = cache / directory / f"{digest}.{kind}"
        if not payload_file.is_file():
            missing_payloads.add(key)
            continue

        raw = payload_file.read_bytes()
        deps: set[tuple[str, str]] = set()
        if kind == "material":
            deps.update(material_refs(raw))
        else:
            data = raw_payload(raw, key)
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
        "-- Auto-generated minimal-dependency allowlists for Mechanization filtered packages.",
        "-- Regenerate with: python native/darktide-mechanization-runtime/tools/generate_allowlists.py",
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


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--bundles",
        type=Path,
        required=True,
        help="Path to the Darktide bundle directory",
    )
    parser.add_argument("--limn", type=Path, default=None)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--work-dir", type=Path, default=None)
    args = parser.parse_args()

    bundles = args.bundles.resolve()
    if not bundles.is_dir():
        raise FileNotFoundError(f"Darktide bundle directory not found: {bundles}")
    limn = resolve_limn(args.limn)

    if args.work_dir is not None:
        base_tmp = args.work_dir.resolve()
        base_tmp.mkdir(parents=True, exist_ok=True)
    else:
        base_tmp = Path(tempfile.gettempdir())
    cache = base_tmp / f"mech-allowlists-{uuid.uuid4().hex[:8]}"
    cache.mkdir(parents=True, exist_ok=False)
    try:
        # 1. Dump bundle inventory hashes.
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

        # 2. Extract target level package manifests.
        unique_packages = sorted({pkg for pkg, _ in CASES.values()})
        pkg_digests = {hhex(pkg): pkg for pkg in unique_packages}
        run_limn_extract(limn, bundles, cache / "packages", set(pkg_digests), {"package"}, False)

        manifests: dict[str, set[tuple[str, str]]] = {}
        manifest_counts: dict[str, int] = {}
        names: dict[tuple[str, str], str | None] = {}
        for digest, pkg in pkg_digests.items():
            manifest_path = cache / "packages" / f"{digest}.package.json"
            rows = json.loads(manifest_path.read_text(encoding="utf-8"))
            manifest_counts[pkg] = len(rows)
            manifests[pkg] = {(r["ext"], r["name_hash"]) for r in rows}
            for r in rows:
                if r.get("name"):
                    names[(r["ext"], r["name_hash"])] = r["name"]

        roots_by_case: dict[str, list[tuple[str, str]]] = {}
        for case_key, (_, root_spec) in CASES.items():
            case_roots: list[tuple[str, str]] = []
            for kind, paths in root_spec.items():
                for path in paths:
                    digest = hhex(path)
                    case_roots.append((kind, digest))
                    names[(kind, digest)] = path
            roots_by_case[case_key] = case_roots

        # 3. Iteratively extract needed payloads and compute transitive closures.
        attempted: set[tuple[str, str]] = set()
        closures: dict[str, set[tuple[str, str]]] = {}
        unresolved_by_case: dict[str, set[tuple[str, str]]] = {}
        while True:
            all_missing: set[tuple[str, str]] = set()
            for case_key, (pkg, _) in CASES.items():
                closure, missing = compute_case_closure(
                    cache, roots_by_case[case_key], manifests[pkg], by_hash, names
                )
                closures[case_key] = closure
                unresolved_by_case[case_key] = missing
                all_missing.update(missing)
            pending = (all_missing & inventory) - attempted
            if not pending:
                break
            attempted.update(pending)
            mat_digests = {d for k, d in pending if k == "material"}
            if mat_digests:
                run_limn_extract(limn, bundles, cache / "materials", mat_digests, {"material"}, False)
            raw_items = {(k, d) for k, d in pending if k in (PAYLOAD_TYPES - {"material"})}
            if raw_items:
                run_limn_extract(
                    limn,
                    bundles,
                    cache / "raw",
                    {d for _, d in raw_items},
                    {k for k, _ in raw_items},
                    True,
                )

        # 4. Intersect with each package's manifest and sort deterministically.
        cases_out: dict[str, tuple[str, dict[str, list[str]], list[tuple[str, str]], int]] = {}
        for case_key, (pkg, root_spec) in CASES.items():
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

        output_text = render_lua(cases_out, names)
        args.output.write_text(output_text, encoding="utf-8")
        print(f"Wrote {args.output}")
    finally:
        shutil.rmtree(cache, ignore_errors=True)


if __name__ == "__main__":
    main()
