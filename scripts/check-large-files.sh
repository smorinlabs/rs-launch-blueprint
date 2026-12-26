#!/bin/sh
# check-large-files.sh - R14 reference: one rule, two tiers.
#   --staged           hook tier: every blob the index would commit (added or modified)
#   --range BASE HEAD  CI tier: every blob any commit in BASE..HEAD introduces;
#                      an empty or all-zero BASE checks all of HEAD's history
# Rule: a blob larger than 1048576 bytes (1 MiB) fails unless .gitattributes
# gives its path the attribute large-file-ok. Git LFS pointers are small blobs.
# Exit 0 pass, 1 violation, 2 usage or git error (fails closed).
set -eu
max=1048576
tmp=$(mktemp) || exit 2
trap 'rm -f "$tmp" "$tmp.sizes" "$tmp.objs"' EXIT

extract_raw_blobs() {
  awk -F '\t' '
    function unquote(p,    out, i, c, n) {
      if (substr(p, 1, 1) != "\"" || substr(p, length(p), 1) != "\"") return p
      p = substr(p, 2, length(p) - 2)
      out = ""
      for (i = 1; i <= length(p); i++) {
        c = substr(p, i, 1)
        if (c == "\\" && i < length(p)) {
          i++
          n = substr(p, i, 1)
          if (n == "t") out = out "\t"
          else if (n == "\\" || n == "\"") out = out n
          else out = out "\\" n
        } else {
          out = out c
        }
      }
      return out
    }
    NF == 2 {
      split($1, m, " ")
      if (m[2] != "160000") print m[4] " " unquote($2)
    }
  ' "$1"
}

list_staged() {
  # :oldmode newmode oldsha newsha status<TAB>path ; gitlinks (160000) are not blobs
  git -c core.quotePath=false diff --cached --no-renames --no-ext-diff --raw \
    --diff-filter=AMT >"$tmp" || exit 2
  extract_raw_blobs "$tmp" >"$tmp.objs" || exit 2
  mv "$tmp.objs" "$tmp"
}

list_range() {
  base=$1 head=$2
  case "$base" in ''|0000000000000000000000000000000000000000) range=$head ;; *) range="$base..$head" ;; esac
  git -c core.quotePath=false log --root -m --format= --raw --no-renames --no-abbrev \
    --diff-filter=AMT "$range" >"$tmp" || exit 2
  extract_raw_blobs "$tmp" | LC_ALL=C sort -u >"$tmp.objs" || exit 2
  mv "$tmp.objs" "$tmp"
}

case "${1:-}" in
  --staged) [ $# -eq 1 ] || exit 2; list_staged ;;
  --range) [ $# -eq 3 ] || exit 2; list_range "$2" "$3" ;;
  *) echo "usage: $0 --staged | --range BASE HEAD" >&2; exit 2 ;;
esac

git cat-file --batch-check='%(objecttype) %(objectsize) %(rest)' <"$tmp" >"$tmp.sizes" || exit 2
status=0
while IFS=' ' read -r type size path; do
  [ "$type" = blob ] && [ "$size" -gt "$max" ] || continue
  if [ "$(git check-attr --cached large-file-ok -- "$path" | sed 's/.*: large-file-ok: //')" = set ]; then
    echo "ALLOW: $path is $size bytes (large-file-ok)"
    continue
  fi
  echo "FAIL: $path is $size bytes (> $max). Remove it, track it with Git LFS, or mark it large-file-ok in .gitattributes." >&2
  status=1
done <"$tmp.sizes"
rm -f "$tmp.sizes"
exit "$status"
