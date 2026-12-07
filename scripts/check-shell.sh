#!/usr/bin/env bash
# Check tracked shell scripts, including hidden directories and paths with spaces.
# Explicit arguments let git hooks check only staged paths.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
command -v shellcheck >/dev/null 2>&1 || {
    echo "ShellCheck missing: run bash scripts/install-shellcheck.sh and add ~/.local/bin to PATH" >&2
    exit 1
}
sc_args=()
if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    sc_args=(-f gcc)
fi
if [ "$#" -gt 0 ]; then
    exec shellcheck ${sc_args[@]+"${sc_args[@]}"} -- "$@"
fi
# Recorded research evidence predates this check and is validated by its
# recorded run, so a listed script is skipped while its bytes still match.
# A changed or new evidence script is checked in full.
baseline=scripts/shellcheck-evidence-baseline.txt
files=()
research_files=()
while IFS= read -r -d '' file; do
    [ -f "$file" ] || continue
    case "$file" in
        research/runs/*)
            if [ -s "$baseline" ]; then
                research_files+=("$file")
                continue
            fi ;;
    esac
    files+=("$file")
done < <(git ls-files -z -- '*.sh' '*.bash')

# Batch-hash frozen research evidence scripts once instead of forking per file.
if [ "${#research_files[@]}" -gt 0 ]; then
    if command -v sha256sum >/dev/null 2>&1; then
        hash_cmd=(sha256sum --)
    else
        hash_cmd=(shasum -a 256 --)
    fi
    while IFS= read -r file; do
        [ -n "$file" ] && files+=("$file")
    done < <(
        printf '%s\0' "${research_files[@]}" \
            | xargs -0 "${hash_cmd[@]}" \
            | awk '
                NR == FNR { base[$0] = 1; next }
                !($0 in base) {
                    idx = index($0, "  ")
                    if (idx > 0) print substr($0, idx + 2)
                }
            ' "$baseline" -
    )
fi

if [ "${#files[@]}" -gt 0 ]; then
    jobs="${SHELLCHECK_JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)}"
    if [ "${#files[@]}" -le 8 ] || [ "$jobs" -le 1 ]; then
        shellcheck ${sc_args[@]+"${sc_args[@]}"} -- "${files[@]}"
    else
        printf '%s\0' "${files[@]}" \
            | xargs -0 -P "$jobs" -n 8 shellcheck ${sc_args[@]+"${sc_args[@]}"} --
    fi
fi
