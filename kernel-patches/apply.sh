#!/bin/bash
# Apply the davinci UT kernel patch series to a LineageOS 23.2 kernel tree.
#
#   ./apply.sh /path/to/android_kernel_xiaomi_sm6150
#
# The tree must be a clean checkout of lineage-23.2 (4.14.357-openela).
# Patches are applied with `git am`, so authorship and messages are kept.
set -euo pipefail

TREE="${1:?usage: $0 <kernel-tree>}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

cd "$TREE"

if [ -n "$(git status --porcelain)" ]; then
    echo "error: working tree is dirty; commit or stash first" >&2
    exit 1
fi

while read -r patch; do
    [ -n "$patch" ] || continue
    echo "==> $patch"
    git -c user.name="davinci UT" -c user.email="davinci-ut@local" \
        am "$HERE/$patch"
done < "$HERE/series"

echo "done: $(git log --oneline -$(wc -l < "$HERE/series") | tail -1)"
