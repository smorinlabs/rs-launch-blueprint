#!/usr/bin/env bash
# scan-pushed-commits.sh <remote>: check the commits a push would add for secrets.
# Git tells its pre-push hook what is being pushed on standard input, one line for each branch or
# tag: <local ref> <local commit> <remote ref> <remote commit>. The scan leaves out commits that the
# remote already has, and local branches that aren't being pushed.
set -euo pipefail

# For a URL or a remote with no fetched branches, leave out what any remote has. Otherwise the first
# push there would scan the whole history again.
known="--remotes"
if [ -n "$(git for-each-ref --count=1 "refs/remotes/$1/")" ]; then known="--remotes=$1"; fi

status=0
while read -r _ commit _; do
    [[ "$commit" =~ ^0+$ ]] && continue # deleting a branch or tag adds no commits
    gitleaks git --no-banner --redact --config .gitleaks.toml \
        --log-opts="$commit --not $known" . </dev/null || status=1
done
exit "$status"
