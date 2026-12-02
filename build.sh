#!/bin/bash
# Wrapper around halium-generic-adaptation-build-tools' build.sh.
#
#   ./build.sh -k        # kernel + boot.img only
#   ./build.sh           # + device tarball for the rootfs
#   ./build.sh -b DIR    # custom workdir
#
# The tools are cloned into ./build/ on first run. Everything heavy lives in
# workdir/ (kernel clone, clang, ramdisk, ~30 GiB) and must not be committed.
set -euo pipefail

[ -f deviceinfo ] || { echo "error: run from the device repo root" >&2; exit 1; }
[ -d build ] || git clone https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools build

# Use the locally prepared kernel by default, so `./scripts/prepare-kernel.sh
# && ./build.sh -k` works without extra environment. CI sets UT_KERNEL_SOURCE
# explicitly to the same checkout.
if [ -z "${UT_KERNEL_SOURCE:-}" ] && [ -d kernel-src/.git ]; then
    export UT_KERNEL_SOURCE="file://$PWD/kernel-src"
    export UT_KERNEL_BRANCH="${UT_KERNEL_BRANCH:-ut-halium-11}"
fi

exec ./build/build.sh "$@"
