"""Generate selected vehicles and the shared package dependency table."""

import argparse
import json
from pathlib import Path
import re
import subprocess

from _generation import materials, packages, units

TOOLS = Path(__file__).resolve().parent
PROJECT = TOOLS.parent
MOD = TOOLS.parents[2] / "Mechanization/scripts/mods/Mechanization"
RECIPES = TOOLS / "recipes"
SDK = Path("C:/Program Files (x86)/Windows Kits/10/bin/10.0.26100.0/x64/dxcompiler.dll")


def recipe(path):
    source = (RECIPES / path).resolve()
    if not source.is_relative_to(RECIPES.resolve()):
        raise ValueError(f"Recipe outside the recipe directory: {path}")
    return json.loads(source.read_text(encoding="utf-8"))


def targets(vehicle, spec):
    if not re.fullmatch(r"[a-z][a-z0-9_]*", spec["symbol"]):
        raise ValueError(f"Invalid C symbol: {spec['symbol']}")
    for key, suffix in (("header", ".h"), ("lua", ".lua")):
        name = spec[key]
        if Path(name).name != name or not name.endswith(suffix):
            raise ValueError(f"Invalid {key} output: {name}")
    return PROJECT / "src/recipes" / spec["header"], MOD / "vehicles" / vehicle / spec["lua"]


def validate(manifest):
    references, outputs = set(), set()
    for vehicle, config in manifest["vehicles"].items():
        if not re.fullmatch(r"[a-z][a-z0-9_]*", vehicle):
            raise ValueError(f"Invalid vehicle ID: {vehicle}")
        references.update(config["filtered_packages"])
        for spec in config.get("units", []):
            if spec["kind"] not in ("tracked", "clamp_arm"):
                raise ValueError(f"Unsupported unit transformation: {spec['kind']}")
        specs = list(config.get("units", []))
        if "materials" in config:
            specs.append(config["materials"])
        for spec in specs:
            recipe(spec["recipe"])
            for path in targets(vehicle, spec):
                if path in outputs:
                    raise ValueError(f"Duplicate generated output: {path}")
                outputs.add(path)
    if references != set(manifest["packages"]):
        raise ValueError("Filtered package references and package recipes differ")
    for key, spec in manifest["packages"].items():
        if not spec["package"] or not spec["roots"]:
            raise ValueError(f"Empty package recipe: {key}")
        if spec.get("unit_dependencies", "full") not in ("full", "materials"):
            raise ValueError(f"Unsupported unit dependency policy: {key}")
        if not set(spec["roots"]) <= packages.TERMINALS | packages.PAYLOAD_TYPES:
            raise ValueError(f"Unsupported resource type: {key}")


def main():
    manifest = recipe("vehicles.json")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game", required=True, type=Path, help="Darktide installation directory")
    parser.add_argument("--vehicle", nargs="+", choices=tuple(manifest["vehicles"]),
                        help="Vehicle IDs; omitted means all vehicles")
    parser.add_argument("--limn", type=Path, help="limn executable; defaults to PATH")
    parser.add_argument("--dxcompiler", type=Path, default=SDK, help="SDK dxcompiler.dll with adjacent dxil.dll")
    parser.add_argument("--check", action="store_true", help="Verify all outputs without writing them")
    args = parser.parse_args()
    try:
        validate(manifest)
        game = args.game.resolve()
        if not (game / "bundle").is_dir():
            raise ValueError(f"Game bundle directory not found: {game}")
        limn = packages.resolve_limn(args.limn.resolve() if args.limn else None)
        selected = args.vehicle or tuple(manifest["vehicles"])
        outputs = {}
        for vehicle in dict.fromkeys(selected):
            config = manifest["vehicles"][vehicle]
            for spec in config.get("units", []):
                data = units.render(spec["kind"], recipe(spec["recipe"]), spec["symbol"])
                outputs.update(zip(targets(vehicle, spec), data))
            if "materials" in config:
                spec = config["materials"]
                data = materials.render(recipe(spec["recipe"]), game, args.dxcompiler.resolve(), spec["symbol"])
                outputs.update(zip(targets(vehicle, spec), data))
        # This table is shared by every vehicle; selection must not truncate it.
        outputs[MOD / "runtime/package_allowlists.lua"] = packages.render(manifest["packages"], game / "bundle", limn)
        changed = [path for path, data in outputs.items() if not path.is_file() or path.read_bytes() != data]
        if args.check and changed:
            parser.error("Missing or stale generated outputs:\n" + "\n".join(str(path) for path in changed))
        if not args.check:
            for path in changed:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(outputs[path])
        print(f"{'Verified' if args.check else 'Generated'} {len(outputs)} outputs for {', '.join(selected)}")
    except (KeyError, OSError, TypeError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
