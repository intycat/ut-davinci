#!/bin/bash
# Clone LineageOS 23.2 kernel and apply the davinci Ubuntu Touch patch series.
#
# Usage:
#   ./scripts/prepare-kernel.sh                 # kernel-src/
#   KERNEL_DIR=/path ./scripts/prepare-kernel.sh
#
# The resulting repository has a branch `ut-halium-11` with the patches and
# `arch/arm64/configs/halium.config`. deviceinfo points at it via
# UT_KERNEL_SOURCE=file://... in CI (or at a GitHub fork with the same branch).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KERNEL_DIR="${KERNEL_DIR:-$HERE/kernel-src}"
UPSTREAM="${UT_UPSTREAM_KERNEL:-https://github.com/LineageOS/android_kernel_xiaomi_sm6150.git}"
UPSTREAM_BRANCH="${UT_UPSTREAM_BRANCH:-lineage-23.2}"
BRANCH="${UT_KERNEL_BRANCH:-ut-halium-11}"

if [ ! -d "$KERNEL_DIR/.git" ]; then
    echo "==> cloning $UPSTREAM ($UPSTREAM_BRANCH)"
    mkdir -p "$(dirname "$KERNEL_DIR")"
    git clone --depth 1 --branch "$UPSTREAM_BRANCH" "$UPSTREAM" "$KERNEL_DIR"
fi

cd "$KERNEL_DIR"
git fetch --depth 1 origin "$UPSTREAM_BRANCH"
git checkout -B "$BRANCH" FETCH_HEAD
git reset --hard FETCH_HEAD
git clean -fd

"$HERE/kernel-patches/apply.sh" "$KERNEL_DIR"

echo "==> installing halium.config"
cp "$HERE/kernel-fragments/halium.config" arch/arm64/configs/halium.config

if ! grep -q '^CONFIG_MACH_XIAOMI_DAVINCI=y' arch/arm64/configs/vendor/davinci.config; then
    echo "warning: davinci device fragment does not set CONFIG_MACH_XIAOMI_DAVINCI" >&2
fi

git add arch/arm64/configs/halium.config
git -c user.name="davinci UT" -c user.email="davinci-ut@local" \
    commit -q -m "arm64: configs: add Halium 11 / Ubuntu Touch fragment for davinci"

echo "==> kernel ready: $KERNEL_DIR ($(git rev-parse --short HEAD))"
git log --oneline -10
