#!/usr/bin/env bash
# Structural checks for the port research tree (spec §8).
# Usage: scripts/check-research-tree-core.sh [--require-owner-review] [repo-root]
#
# Table dialect (spec §8): one pipe table per file; every row has leading and
# trailing pipes; no '|' inside a cell; a header row, then a |---| separator.
# Columns are located by header name, never by position.
set -uf
require_review=0
[ "${1:-}" = "--require-owner-review" ] && { require_review=1; shift; }
root="${1:-$(cd "$(dirname "$0")/.." && pwd)}"

exec python3 - "$require_review" "$root" <<'PY'
import collections
import pathlib
import re
import sys

require_review = sys.argv[1] == "1"
root = pathlib.Path(sys.argv[2])
index_path = root / "research/CLAUDE.md"
ledger_path = root / "docs/port/COMMONALITY.md"
registry_path = root / "docs/port/PARAMETERS.md"
review_path = root / "docs/port/OWNER-REVIEW.md"
runbook_path = root / "research/RUNBOOK.md"
topics_dir = root / "research/topics"

SLUG_RE = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")
R_ID_RE = re.compile(r"^R[0-9]{2}$")
F_ID_RE = re.compile(r"^F[0-9]{3}$")
PROMPT_ID_RE = re.compile(r"^- id: (R[0-9]{2})$")
PROMPT_LINK_RE = re.compile(r"topics/[^) ]+\.prompt\.md")
PARENT_RE = re.compile(r"parent: (F[0-9]{3})")
OV_VERDICT_RE = re.compile(r"^COMMON → OVERRIDE \((OV-[0-9]{2})\)$")
DATE_RE = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$")
ARG_RE = re.compile(r"^\*\*Argument:\*\* *\S")
OPT_RE = re.compile(r"^\*\*Options:\*\* *\S")

AREAS = {
    "ci-workflows",
    "release-versioning",
    "lint-format",
    "static-analysis",
    "testing-coverage",
    "cli-framework-ux",
    "config-env-logging",
    "docs-system",
    "git-hooks-commit-hygiene",
    "packaging-distribution",
    "web-service",
    "dev-experience-repo-hygiene",
    "workspace-architecture",
}
FIXED_REQUIRED = ("msrv-policy", "rust-edition", "target-os-matrix", "license")
WANT_SECTIONS = (
    "## Objective|## Context|## Out of scope|## Couplings|"
    "## Questions|## Required evidence|## Answer template|## Constraints"
)

fail = 0


def err(msg: str) -> None:
    global fail
    print(f"FAIL: {msg}")
    fail = 1


def rel(p: pathlib.Path) -> str:
    try:
        return p.relative_to(root).as_posix()
    except ValueError:
        return p.as_posix()


def parse_table(path: pathlib.Path) -> tuple[list[str], list[dict[str, str]]]:
    header: list[str] = []
    rows: list[dict[str, str]] = []
    seen_header = False
    seen_sep = False
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.split("|")[1:-1]]
        if not seen_header:
            header = cells
            seen_header = True
            continue
        if not seen_sep:
            seen_sep = True
            continue
        row = {name: (cells[i] if i < len(cells) else "") for i, name in enumerate(header)}
        rows.append(row)
    return header, rows


def check_header(path: pathlib.Path, header: list[str], required: tuple[str, ...]) -> None:
    hdr_set = set(header)
    for col in required:
        if col not in hdr_set:
            err(f"{rel(path)}: table lacks column '{col}'")


def list_prompts() -> list[pathlib.Path]:
    if not topics_dir.is_dir():
        return []
    return sorted(topics_dir.rglob("*.prompt.md"))


for req_file in (index_path, ledger_path, registry_path, runbook_path):
    if not req_file.is_file():
        err(f"missing {rel(req_file)}")

prompt_files = list_prompts()
prompt_texts = {p: p.read_text(encoding="utf-8").splitlines() for p in prompt_files}

# 1. index: columns, ids, enums, prompt links in both directions, prompt id agreement
index_rows_meta: list[tuple[str, str, str]] = []
idx_status_map: dict[str, str] = {}
if index_path.is_file():
    hdr, rows = parse_table(index_path)
    check_header(
        index_path, hdr, ("id", "slug", "kind", "origin", "verdict", "owns", "prompt", "status")
    )
    for r in rows:
        rid = r.get("id", "")
        kind = r.get("kind", "")
        prompt = r.get("prompt", "")
        status = r.get("status", "")
        if not R_ID_RE.match(rid):
            err(f"index: bad id '{rid}'")
        if kind not in {"crate", "pattern", "bundle"}:
            err(f"index {rid}: kind '{kind}' not in crate|pattern|bundle")
        if status not in {"open", "in-progress", "resolved", "dropped"}:
            err(f"index {rid}: status '{status}' not in open|in-progress|resolved|dropped")
        m = PROMPT_LINK_RE.search(prompt)
        link = m.group(0) if m else ""
        if not link:
            err(f"index {rid}: prompt cell has no topics/…/*.prompt.md link")
        else:
            pfile = root / "research" / link
            if not pfile.is_file():
                err(f"index {rid}: links missing prompt research/{link}")
            else:
                lines = prompt_texts.get(pfile)
                if lines is None:
                    lines = pfile.read_text(encoding="utf-8").splitlines()
                pid = ""
                for ln in lines:
                    pm = PROMPT_ID_RE.match(ln)
                    if pm:
                        pid = pm.group(1)
                        break
                if pid != rid:
                    err(f"index {rid}: prompt research/{link} declares '- id: {pid or '<none>'}'")
        index_rows_meta.append((rid, status, link))
        idx_status_map.setdefault(rid, status)
    if not rows:
        err("index: no R## rows")
    for dup, cnt in sorted(collections.Counter(rid for rid, _, _ in index_rows_meta).items()):
        if dup and cnt > 1:
            err(f"index: duplicate id {dup}")
    linked_prompts = {link for _, _, link in index_rows_meta}
    for pf in prompt_files:
        rel_res = pf.relative_to(root / "research").as_posix()
        if rel_res not in linked_prompts:
            err(f"prompt not linked from index: {rel(pf)}")

# 2. every prompt has exactly the eight H2 sections of §7, in order, outside fenced code
for pf in prompt_files:
    fence = False
    sections: list[str] = []
    for ln in prompt_texts[pf]:
        if ln.startswith("```"):
            fence = not fence
            continue
        if not fence and ln.startswith("## "):
            sections.append(ln)
    got = "|".join(sections)
    if got != WANT_SECTIONS:
        err(f"{rel(pf)}: H2 sections are [{got}], expected [{WANT_SECTIONS}]")

# 3. parameter registry (spec §6.3): slugs, kinds, owners, required fixed parameters
reg_entries: list[tuple[str, str, str, str]] = []
reg_map: dict[str, tuple[str, str, str]] = {}
if registry_path.is_file():
    hdr, rows = parse_table(registry_path)
    check_header(registry_path, hdr, ("param", "kind", "owner", "value", "description"))
    for r in rows:
        p = r.get("param", "")
        k = r.get("kind", "")
        o = r.get("owner", "")
        v = r.get("value", "")
        if not SLUG_RE.match(p):
            err(f"registry: parameter '{p}' is not a lowercase-kebab slug")
        if k == "fixed":
            if o != "owner":
                err(f"registry {p}: fixed parameters are owned by 'owner', not '{o}'")
            if not v or v == "—":
                err(f"registry {p}: fixed parameter has no value")
        elif k == "researched":
            if not R_ID_RE.match(o):
                err(f"registry {p}: researched parameter needs an R## owner, got '{o}'")
            if o not in idx_status_map:
                err(f"registry {p}: owner {o} is not in the index")
        else:
            err(f"registry {p}: kind '{k}' not in fixed|researched")
        reg_entries.append((p, k, o, v))
        reg_map.setdefault(p, (k, o, v))
    for dup, cnt in sorted(collections.Counter(p for p, _, _, _ in reg_entries).items()):
        if dup and cnt > 1:
            err(f"registry: parameter '{dup}' registered twice")
    for p in FIXED_REQUIRED:
        if reg_map.get(p, ("", "", ""))[0] != "fixed":
            err(f"registry: required fixed parameter '{p}' missing")

# 4. couplings (spec §6.3)
owned_pairs: list[tuple[str, str]] = []
for pf in prompt_files:
    lines = prompt_texts[pf]
    rid = ""
    for ln in lines:
        pm = PROMPT_ID_RE.match(ln)
        if pm:
            rid = pm.group(1)
            break
    if not rid:
        err(f"{rel(pf)}: Couplings has no '- id: R##' line")
        continue
    for ln in lines:
        if ln.startswith("- owns:"):
            for raw_p in ln[len("- owns:") :].split(","):
                p = raw_p.strip()
                if not p:
                    continue
                if not SLUG_RE.match(p):
                    err(f"{rel(pf)}: owned parameter '{p}' is not a lowercase-kebab slug")
                    continue
                info = reg_map.get(p)
                if info is None:
                    err(f"{rel(pf)}: owns unregistered parameter '{p}'")
                elif info[0] == "researched":
                    if info[1] != rid:
                        err(f"{rel(pf)}: owns '{p}' but the registry names {info[1]} as owner")
                elif info[0] == "fixed":
                    err(f"{rel(pf)}: owns '{p}', which is a fixed (owner-decided) parameter")
                else:
                    err(f"{rel(pf)}: owns unregistered parameter '{p}'")
                owned_pairs.append((p, rid))
        elif ln.startswith("- consumes:"):
            for raw_c in ln[len("- consumes:") :].split(";"):
                c = raw_c.strip()
                if not c:
                    continue
                if ":" in c:
                    c_rid, c_par = c.split(":", 1)
                    c_rid, c_par = c_rid.strip(), c_par.strip()
                else:
                    c_rid, c_par = c, c
                if c_rid == "owner":
                    if reg_map.get(c_par, ("", "", ""))[0] != "fixed":
                        err(
                            f"{rel(pf)}: consumes 'owner: {c_par}' but '{c_par}' is not a fixed parameter"
                        )
                elif R_ID_RE.match(c_rid):
                    if c_rid == rid:
                        err(f"{rel(pf)}: consumes its own parameter '{c_par}'")
                    if reg_map.get(c_par, ("", "", ""))[1] != c_rid:
                        err(f"{rel(pf)}: consumes '{c}' but {c_rid} does not own '{c_par}'")
                else:
                    err(f"{rel(pf)}: consumes '{c}' — expected 'R##: param' or 'owner: param'")

for dup, cnt in sorted(collections.Counter(p for p, _ in owned_pairs).items()):
    if dup and cnt > 1:
        err(f"parameter owned by more than one prompt: {dup}")
owned_set = set(owned_pairs)
for p, k, o, _ in reg_entries:
    if k == "researched" and (p, o) not in owned_set:
        err(f"registry: researched parameter '{p}' is not declared by '- owns:' in {o}'s prompt")

# 5. ledger (spec §3)
if ledger_path.is_file():
    ledger_lines = ledger_path.read_text(encoding="utf-8").splitlines()
    hdr, rows = parse_table(ledger_path)
    check_header(ledger_path, hdr, ("ID", "Feature", "Area", "Origin", "Verdict", "Item", "Notes"))
    lrows: list[tuple[str, str, str]] = []
    parents: list[tuple[str, str]] = []
    for r in rows:
        fid = r.get("ID", "")
        area = r.get("Area", "")
        origin = r.get("Origin", "")
        verdict = r.get("Verdict", "")
        item = r.get("Item", "")
        notes = r.get("Notes", "")
        if not F_ID_RE.match(fid):
            err(f"ledger: bad ID '{fid}'")
        if area not in AREAS:
            err(f"ledger {fid}: area '{area}' is not one of the 13 areas")
        if origin not in {"same", "different", "py-only", "ts-only", "none"}:
            err(f"ledger {fid}: origin '{origin}' not in same|different|py-only|ts-only|none")
        ov = ""
        research = False
        legal: set[str] | None = None
        if verdict == "COMMON → REUSE":
            legal = {"same"}
            if "rust-ok: yes" not in notes:
                err(f"ledger {fid}: REUSE row lacks 'rust-ok: yes' in Notes")
        elif verdict == "COMMON → SUBSTITUTE":
            legal = {"same"}
            research = True
            pm = PARENT_RE.search(notes)
            if pm:
                parents.append((fid, pm.group(1)))
            else:
                err(f"ledger {fid}: SUBSTITUTE row lacks 'parent: F###' in Notes")
        elif OV_VERDICT_RE.match(verdict):
            legal = {"same"}
            research = True
            ov = OV_VERDICT_RE.match(verdict).group(1)  # type: ignore[union-attr]
        elif verdict == "ADOPT":
            legal = {"py-only", "ts-only"}
        elif verdict == "DIVERGENT":
            legal = {"different", "py-only", "ts-only"}
            research = True
        elif verdict == "RUST-ONLY":
            legal = {"none"}
            research = True
        elif verdict == "OMIT":
            legal = {"same", "different", "py-only", "ts-only"}
        else:
            err(f"ledger {fid}: verdict outside closed set: '{verdict}'")
        if legal is not None and origin not in legal:
            err(f"ledger {fid}: verdict '{verdict}' is not legal for origin '{origin}'")
        if research:
            if R_ID_RE.match(item):
                st = idx_status_map.get(item, "")
                if not st:
                    err(f"ledger {fid}: item {item} is not in the index")
                elif st == "dropped":
                    err(f"ledger {fid}: item {item} is dropped; re-verdict the row")
            else:
                err(f"ledger {fid}: '{verdict}' needs an R## item, got '{item}'")
        else:
            if item != "—":
                err(f"ledger {fid}: '{verdict}' takes no research item; Item must be '—', got '{item}'")
        lrows.append((fid, item, ov))

    fids = [fid for fid, _, _ in lrows]
    fid_set = set(fids)
    for dup, cnt in sorted(collections.Counter(fids).items()):
        if dup and cnt > 1:
            err(f"ledger: duplicate ID {dup}")
    for fid, parent in parents:
        if parent not in fid_set:
            err(f"ledger {fid}: parent {parent} does not exist")
    ovs = [ov for _, _, ov in lrows if ov]
    for dup, cnt in sorted(collections.Counter(ovs).items()):
        if cnt > 1:
            err(f"ledger: {dup} used by more than one row")

    # Pre-index `### OV-##` sections in ledger_lines once.
    ov_sections: dict[str, list[list[str]]] = collections.defaultdict(list)
    cur_heading: str | None = None
    cur_body: list[str] = []
    for ln in ledger_lines:
        if ln.startswith("### "):
            if cur_heading is not None:
                ov_sections[cur_heading].append(cur_body)
            cur_heading = ln
            cur_body = []
        elif cur_heading is not None:
            cur_body.append(ln)
    if cur_heading is not None:
        ov_sections[cur_heading].append(cur_body)

    for ov in sorted(set(ovs)):
        heading = f"### {ov}"
        bodies = ov_sections.get(heading, [])
        if not bodies:
            err(f"ledger: no '{heading}' section")
            continue
        if len(bodies) != 1:
            err(f"ledger: '{heading}' appears {len(bodies)} times")
        body = bodies[0]
        if not any(ARG_RE.match(ln) for ln in body):
            err(f"ledger: {ov} lacks a non-empty '**Argument:**' line")
        if not any(OPT_RE.match(ln) for ln in body):
            err(f"ledger: {ov} lacks a non-empty '**Options:**' line")

    ledger_items = {item for _, item, _ in lrows}
    for rid, st, _ in index_rows_meta:
        if not rid or st == "dropped":
            continue
        if rid not in ledger_items:
            err(f"index {rid}: no COMMONALITY.md row maps to it")

# 6. resolved items carry DECISION.md (with its three sections) and both audits
for rid, st, link in index_rows_meta:
    if st != "resolved":
        continue
    tdir = root / "research" / link.split("/prompts/", 1)[0]
    for need in ("DECISION.md", "audit-fable.md"):
        p = tdir / need
        if not (p.is_file() and p.stat().st_size > 0):
            err(f"index {rid}: resolved but {rel(tdir)}/{need} is missing or empty")
    codex_p = tdir / "audit-codex.md"
    claude_p = tdir / "audit-claude.md"
    if not (
        (codex_p.is_file() and codex_p.stat().st_size > 0)
        or (claude_p.is_file() and claude_p.stat().st_size > 0)
    ):
        err(
            f"index {rid}: resolved but no empirical audit (audit-codex.md or audit-claude.md) is present and non-empty"
        )
    dec_p = tdir / "DECISION.md"
    if dec_p.is_file() and dec_p.stat().st_size > 0:
        dec_lines = set(dec_p.read_text(encoding="utf-8").splitlines())
        for sec in ("## Decision", "## Parameters", "## Empirical check"):
            if sec not in dec_lines:
                err(f"index {rid}: DECISION.md lacks '{sec}'")

# 7. owner review (Phase 3.5) — enforced only with --require-owner-review
if require_review:
    if not review_path.is_file():
        err(f"missing {rel(review_path)} (--require-owner-review)")
    else:
        hdr, rows = parse_table(review_path)
        check_header(review_path, hdr, ("item", "disposition", "rationale", "date"))
        rv_counts: collections.Counter[str] = collections.Counter()
        for r in rows:
            item = r.get("item", "")
            disp = r.get("disposition", "")
            rat = r.get("rationale", "")
            date = r.get("date", "")
            if disp not in {"accept", "narrow", "force", "drop"}:
                err(f"owner review {item}: disposition '{disp}' not in accept|narrow|force|drop")
            if not rat:
                err(f"owner review {item}: empty rationale")
            if not DATE_RE.match(date):
                err(f"owner review {item}: date '{date}' is not YYYY-MM-DD")
            st = idx_status_map.get(item, "")
            if not st:
                err(f"owner review: {item} is not in the index")
            elif disp == "drop" and st != "dropped":
                err(f"owner review {item}: disposition drop but index status is '{st}'")
            elif disp != "drop" and st == "dropped":
                err(f"owner review {item}: index status is dropped but disposition is '{disp}'")
            rv_counts[item] += 1
        for rid, _, _ in index_rows_meta:
            if not rid:
                continue
            c = rv_counts.get(rid, 0)
            if c != 1:
                err(f"owner review: {rid} has {c} rows, expected exactly 1")

if fail == 0:
    print("OK: research tree structure valid")
sys.exit(fail)
PY
