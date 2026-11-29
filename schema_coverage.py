"""Check that a module exposes every argument and block of the provider resources it manages.

For every resource block in the module's own .tf files whose type is in the provider schema, list
the schema's settable arguments and nested blocks the module never sets (directly or through a
dynamic block), any deprecated argument it still sets, any argument the provider no longer has,
and a missing timeouts block where the resource supports one. Deliberate gaps are listed, with a
reason, in .schema-coverage.yaml; an entry that no longer matches a gap is reported too, so the
file stays honest. Exits 1 when anything is reported.

Run it through `just schema-coverage`, which writes the provider schema first:

    terraform providers schema -json > .ldo/schema.json
    uv run --no-project --with python-hcl2==8.2.0 --with pyyaml==6.0.3 python -I schema_coverage.py .ldo/schema.json .
"""

import json
import sys
from pathlib import Path

import hcl2
import yaml

# Optional and computed in every schema, and never set by a module.
IGNORED = {"id"}
META = {"for_each", "count", "depends_on", "lifecycle", "provider", "provisioner", "connection"}


def unquote(name: str) -> str:
    return name.strip('"')


def is_block(value: object) -> bool:
    return isinstance(value, list) and bool(value) and all(isinstance(v, dict) and v.get("__is_block__") for v in value)


def body_keys(body: dict) -> tuple[set, dict]:
    """The arguments and nested blocks a resource body sets, dynamic blocks included."""
    attrs, blocks = set(), {}
    for key, value in body.items():
        key = unquote(key)
        if key.startswith("__"):
            continue
        if key == "dynamic":
            for dyn in value if isinstance(value, list) else [value]:
                for name, spec in dyn.items():
                    name = unquote(name)
                    if name.startswith("__"):
                        continue
                    content = spec.get("content") or [{}]
                    blocks.setdefault(name, []).append(content[0] if isinstance(content, list) else content)
        elif is_block(value):
            blocks.setdefault(key, []).extend(value)
        else:
            attrs.add(key)
    return attrs, blocks


def compare(prefix: str, schema_block: dict, body: dict, found: list) -> None:
    attributes = schema_block.get("attributes", {})
    settable = {k: v for k, v in attributes.items() if v.get("required") or v.get("optional")}
    block_types = schema_block.get("block_types", {})
    used_attrs, used_blocks = body_keys(body)
    # Some attributes (lists of objects) may be written in block syntax; count those as set.
    for name in list(used_blocks):
        if name not in block_types and name in settable:
            used_attrs.add(name)
            del used_blocks[name]
    for name, spec in sorted(settable.items()):
        if name in IGNORED:
            continue
        if name not in used_attrs:
            found.append(("missing", f"{prefix}{name}"))
        elif spec.get("deprecated"):
            found.append(("deprecated", f"{prefix}{name}"))
    for name in sorted(used_attrs - set(attributes) - META):
        found.append(("unknown", f"{prefix}{name}"))
    for name, spec in sorted(block_types.items()):
        if name not in used_blocks:
            found.append(("no timeouts" if name == "timeouts" else "missing", f"{prefix}{name}"))
            continue
        if spec["block"].get("deprecated"):
            found.append(("deprecated", f"{prefix}{name}"))
        if name == "timeouts":
            continue
        for content in used_blocks[name]:
            compare(f"{prefix}{name}.", spec["block"], content if isinstance(content, dict) else {}, found)
    for name in sorted(set(used_blocks) - set(block_types) - {"lifecycle"}):
        found.append(("unknown", f"{prefix}{name}"))


def resource_schemas(schema_file: Path) -> dict:
    """Resource schemas of every provider the module uses, except Terraform's built-in one
    (terraform_data), which manages nothing in the cloud."""
    schemas = {}
    for address, provider in json.loads(schema_file.read_text(encoding="utf-8")).get("provider_schemas", {}).items():
        if address.endswith("terraform.io/builtin/terraform"):
            continue
        schemas.update(provider.get("resource_schemas", {}))
    return schemas


def load_exclusions(module: Path) -> dict:
    path = module / ".schema-coverage.yaml"
    if not path.is_file():
        return {}
    entries = (yaml.safe_load(path.read_text(encoding="utf-8")) or {}).get("exclusions") or []
    exclusions = {}
    for entry in entries:
        if not isinstance(entry, dict) or not entry.get("path") or not str(entry.get("reason") or "").strip():
            raise SystemExit(f"{path}: every exclusion needs a path and a reason: {entry!r}")
        exclusions[str(entry["path"])] = str(entry["reason"])
    return exclusions


def main() -> int:
    schema_file, module = Path(sys.argv[1]), Path(sys.argv[2] if len(sys.argv) > 2 else ".")
    schemas = resource_schemas(schema_file)
    exclusions = load_exclusions(module)
    used_exclusions, problems, checked = set(), [], 0
    for tf in sorted(module.glob("*.tf")):
        with tf.open(encoding="utf-8") as handle:
            parsed = hcl2.load(handle)
        for resource in parsed.get("resource", []):
            for rtype, instances in resource.items():
                rtype = unquote(rtype)
                if rtype not in schemas:
                    continue
                for label, body in instances.items():
                    label = unquote(label)
                    if label.startswith("__"):
                        continue
                    checked += 1
                    found: list = []
                    compare("", schemas[rtype]["block"], body, found)
                    for kind, path in found:
                        key = f"{rtype}.{path}"
                        if kind == "missing" and key in exclusions:
                            used_exclusions.add(key)
                            continue
                        problems.append(f"{tf.name}: {rtype}.{label}: {kind}: {path}")
    for key in sorted(set(exclusions) - used_exclusions):
        problems.append(f".schema-coverage.yaml: {key} is excluded but is not a gap any more; remove the entry")
    for line in problems:
        print(line)
    print(f"schema coverage: {checked} resource blocks checked, {len(problems)} problems, {len(used_exclusions)} documented exclusions")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
