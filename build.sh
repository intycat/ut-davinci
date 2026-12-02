#!/bin/bash
# Wrapper around halium-generic-adaptation-build-tools' build.sh.
#
#   ./build.sh -k        # kernel + boot.img and dtbo.img only
#   ./build.sh           # + device tarball for the rootfs
#   ./build.sh -b DIR    # custom workdir
#
# Two things on top of build/build.sh:
#
#  * The 4.14 kernel links its host tools (fixdep, kconfig, ...) by asking
#    clang for the default linker "ld". The prebuilt clang only ships
#    ld.lld, and the tools restrict PATH to the toolchain dirs, so the link
#    dies with: clang-11: error: unable to execute command: Executable "ld"
#    doesn't exist. Seed clang's bin/ld -> ld.lld, same workaround as the
#    laurel_sprout port wrapper.
#
#  * Use the locally prepared kernel-src by default, so `./scripts/
#    prepare-kernel.sh && ./build.sh -k` works without extra environment.
#    CI sets UT_KERNEL_SOURCE explicitly to the same checkout.
set -euo pipefail

[ -f deviceinfo ] || { echo "error: run from the device repo root" >&2; exit 1; }
[ -d build ] || git clone https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools build

BUILD_DIR=workdir
args=("$@")
for ((i = 0; i < ${#args[@]}; ++i)); do
    case "${args[i]}" in
        -b) BUILD_DIR="${args[i + 1]:?-b needs a directory}" ;;
    esac
done
BUILD_DIR="$(realpath -m "$BUILD_DIR")"

if [ -z "${UT_KERNEL_SOURCE:-}" ] && [ -d kernel-src/.git ]; then
    export UT_KERNEL_SOURCE="file://$PWD/kernel-src"
    export UT_KERNEL_BRANCH="${UT_KERNEL_BRANCH:-ut-halium-11}"
fi

# One clone-only pass so the clang prebuilt is on disk and CLANG_PATH known.
if [ ! -d "$BUILD_DIR/downloads/linux-x86" ]; then
    ./build/build.sh -c -b "$BUILD_DIR"
fi
for d in "$BUILD_DIR"/downloads/linux-x86/clang-*; do
    [ -d "$d/bin" ] && ln -sf ld.lld "$d/bin/ld"
done

exec ./build/build.sh "${args[@]}" -b "$BUILD_DIR"
