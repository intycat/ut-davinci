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

exec ./build/build.sh "$@"
