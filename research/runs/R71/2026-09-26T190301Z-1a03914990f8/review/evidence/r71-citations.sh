#!/usr/bin/env bash
# R71 revision 1 — resolve every `path:line` citation in review/DECISION.md.
# Local cites (raw/…, docs/…, research/…) must name an existing file with at least that many
# lines; the cited line is printed so a reader can check it says what the decision claims.
# External cites (py, crates.io, OAI, oasdiff, adopters) must appear as `<path>:<line>:` in the
# r71-sources.log or r71-figures.log lines this synthesizer captured from api.github.com.
# A bare `:N` span continues the last file cited. Run from anywhere.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN="$(cd "$HERE/../.." && pwd)"
ROOT="$(cd "$RUN/../../../.." && pwd)"
echo "# decision sha256=$(shasum -a 256 "$RUN/review/DECISION.md" | cut -d' ' -f1)"

python3 - "$RUN" "$ROOT" "$HERE" <<'PY'
import re, sys, pathlib
run, root, here = map(pathlib.Path, sys.argv[1:4])
text = (run / "review/DECISION.md").read_text()
logs = (here / "r71-sources.log").read_text() + (here / "r71-figures.log").read_text()
spans = re.findall(r"`([^`\n]+)`", text)
cite = re.compile(r"^([A-Za-z0-9_./-]+\.(?:md|py|yml|yaml|json|rs|go|toml|txt)|(?:[A-Za-z0-9_./-]+/)?(?:Justfile|LICENSE|Dockerfile)|entrypoint\.sh|action\.yml):(\d+)$")
cont = re.compile(r"^:(\d+)$")
cur = None; ok = bad = 0; seen = set()
def local(path):
    for base in (run, root):
        p = base / path
        if p.is_file():
            return p
    return None
for s in spans:
    m = cite.match(s); c = cont.match(s)
    if m:
        cur, n = m.group(1), int(m.group(2))
    elif c and cur:
        n = int(c.group(1))
    else:
        continue
    key = (cur, n)
    if key in seen:
        continue
    seen.add(key)
    p = local(cur)
    if p is not None:
        lines = p.read_text().splitlines()
        if 1 <= n <= len(lines):
            ok += 1
            print(f"OK   local {cur}:{n}: {lines[n-1].strip()[:110]}")
        else:
            bad += 1
            print(f"FAIL local {cur}:{n}: file has {len(lines)} lines")
    else:
        needle = f"{cur}:{n}:"
        hit = [l for l in logs.splitlines() if needle in l]
        if not hit:
            # external cites may be abbreviated to a basename in the decision
            base = cur.rsplit("/", 1)[-1]
            hit = [l for l in logs.splitlines() if re.search(rf"[/:@]{re.escape(base)}:{n}:", l) or f" {base}:{n}:" in l or f"{base}:{n}:" in l]
        if hit:
            ok += 1
            print(f"OK   extern {cur}:{n} <- {hit[0][:120]}")
        else:
            bad += 1
            print(f"FAIL extern {cur}:{n}: not in captured logs")
print(f"# citations resolved={ok} unresolved={bad}")
sys.exit(1 if bad else 0)
PY
