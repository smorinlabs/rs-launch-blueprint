#!/usr/bin/env bash
# R08 revision 3 — re-freeze this run's inputs/ against the current policy
# and prompt under the controller ruling for revision 3 (Q17.A authority).
#
# This is the file-level equivalent of
#   run migrate-engines R08 --run-id <run> --from codex --to muse ...
# performed without invoking the runner CLI. It reproduces
# scripts/research_runner.py refresh_input_snapshots byte for byte: the
# canonical prompt, EXECUTION.json, CLAUDE.md and PARAMETERS.md are copied
# verbatim; parameters.json and prerequisites.json are written with the
# runner's write_json format; policy_item and parameters_semantic are digests
# of sort_keys JSON. Read-only helpers (prompt_path, semantic_parameters,
# research_prereqs) are imported from the runner so the selection logic is
# the runner's own; every write is done here.
#
# manifest.json: input_hashes (all eight), required_engines and updated_at
# are rewritten, and one event is appended in the runner's migration shape
# with previous_required_engines, previous_input_hashes and previous_tier, so
# the pre-re-freeze state stays recoverable. state and operations are not
# touched. Idempotent: if the manifest already requires muse, nothing is
# written and only the verification runs.
#
# Verification: the runner's own freshness_errors (read-only) must return no
# errors for this manifest. Exit 1 otherwise.
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
run=$(cd "$here/../.." && pwd)
root=$(cd "$run/../../../.." && pwd)
echo "== run:  $run"
echo "== root: $root"
date -u +%FT%TZ
python3 --version

python3 - "$run" "$root" <<'PY'
import hashlib, importlib.util, json, os, sys, tempfile
from datetime import datetime, timezone
from pathlib import Path

run, root = Path(sys.argv[1]), Path(sys.argv[2])
sys.path.insert(0, str(root / "scripts"))
spec =importlib.util.spec_from_file_location("research_runner", root / "scripts/research_runner.py")
rr = importlib.util.module_from_spec(spec); spec.loader.exec_module(rr)

KEY = "R08"
ACTOR = "synth-opus-R08-r3-2026-09-27"
MODEL = "claude-opus-5-5"
REASON = ("inputs re-freeze under the R08 revision 3 controller ruling: owner decision "
          "Q17.A (2026-09-27, research/RUNBOOK.md) extends the Muse-for-Codex substitution "
          "to R08; hand-applied file-level equivalent of run migrate-engines, not the runner CLI")

def digest(b): return hashlib.sha256(b).hexdigest()
def sha(p): return digest(Path(p).read_bytes())
def now(): return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
def atomic(path, data):
    fd, name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    with os.fdopen(fd, "wb") as f:
        f.write(data); f.flush(); os.fsync(f.fileno())
    os.replace(name, path)
def jbytes(v): return (json.dumps(v, indent=2, sort_keys=True) + "\n").encode()

mpath = run / "manifest.json"
manifest = json.loads(mpath.read_text())
entry = json.loads((root / "research/EXECUTION.json").read_text())["items"][KEY]
print(f"live items.{KEY}={entry}")
print(f"manifest before: required_engines={manifest['required_engines']} tier={manifest['tier']} state={manifest['state']}")
print(f"manifest before: operations={manifest['operations']}")
print("manifest before: input_hashes=" + json.dumps(manifest["input_hashes"], sort_keys=True))

if manifest["required_engines"] == entry["engines"]:
    print("\n== already re-frozen: required_engines matches the live policy; no write")
else:
    required = manifest["required_engines"]
    migrated = ["muse" if e == "codex" else e for e in required]
    # The same refusals migrate_engines applies.
    assert manifest.get("state") != "published", "published run"
    assert "codex" in required and "muse" not in required, required
    assert migrated == entry["engines"], (migrated, entry["engines"])
    assert "codex" not in manifest["operations"] and "muse" not in manifest["operations"], manifest["operations"]

    inputs = run / "inputs"
    prompt = rr.prompt_path(root, KEY).read_bytes()
    atomic(inputs / "prompt.md", prompt)
    snap = {"prompt": digest(prompt),
            "policy_item": digest(json.dumps(entry, sort_keys=True).encode())}
    params = rr.semantic_parameters(root, KEY)
    snap["parameters_semantic"] = digest(json.dumps(params, sort_keys=True).encode())
    for label, src in {"policy": root / "research/EXECUTION.json",
                       "registry": root / "research/CLAUDE.md",
                       "parameters": root / "docs/port/PARAMETERS.md"}.items():
        data = src.read_bytes(); atomic(inputs / src.name, data); snap[label] = digest(data)
    atomic(inputs / "parameters.json", jbytes(params))
    snap["parameters_semantic_file"] = sha(inputs / "parameters.json")
    pre = {p: {"decision": sha(rr.topic_dir(root, p) / "DECISION.md"),
               "acceptance": sha(rr.topic_dir(root, p) / "acceptance.json")}
           for p in sorted(rr.research_prereqs(root, KEY))}
    atomic(inputs / "prerequisites.json", jbytes(pre))
    snap["prerequisites"] = sha(inputs / "prerequisites.json")

    migration = {"from": "codex", "to": "muse", "reason": REASON,
                 "previous_required_engines": required,
                 "previous_input_hashes": dict(manifest["input_hashes"]),
                 "previous_tier": manifest.get("tier")}
    manifest["tier"] = entry.get("tier")
    manifest["required_engines"] = migrated
    manifest["input_hashes"] = snap
    manifest["updated_at"] = now()
    manifest["events"].append({"at": manifest["updated_at"], "state": manifest["state"],
                               "actor": ACTOR, "model": MODEL, "migration": migration})
    atomic(mpath, jbytes(manifest))
    print("\n== re-frozen: inputs/ rewritten, manifest.json input_hashes and required_engines updated, migration event appended")

manifest = json.loads(mpath.read_text())
print(f"\nmanifest after: required_engines={manifest['required_engines']} tier={manifest['tier']} state={manifest['state']} updated_at={manifest['updated_at']}")
print("manifest after: input_hashes=" + json.dumps(manifest["input_hashes"], sort_keys=True))
print("manifest after: last event=" + json.dumps(manifest["events"][-1], sort_keys=True))
for name in sorted(os.listdir(run / "inputs")):
    print(f"inputs/{name} sha256={sha(run / 'inputs' / name)}")

print("\n== runner freshness_errors (read-only) for this manifest")
errors = rr.freshness_errors(root, KEY, manifest)
for e in errors: print(f"  {e}")
print(("PASS" if not errors else "FAIL") + f" R-fresh — runner freshness_errors returned {len(errors)} error(s)")
sys.exit(1 if errors else 0)
PY
