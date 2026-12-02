#!/bin/bash
# Sanity-check locally built images before flashing.
#
#   ./scripts/verify-artifacts.sh out/
#
# read-only: parses headers, checks sizes and AVB footers. Prints the fastboot
# commands with the actual sizes so a truncated or unpadded boot.img is caught
# here instead of on the phone.
set -euo pipefail

DIR="${1:-out}"
[ -d "$DIR" ] || { echo "error: no such directory: $DIR" >&2; exit 1; }

python3 - "$DIR" <<'PY'
import os, struct, sys

DIR = sys.argv[1]
fail = []

def p(path):
    return os.path.join(DIR, path)

def check(name, cond, detail=""):
    print(("  ok   " if cond else "  FAIL ") + name + ((" — " + detail) if detail else ""))
    if not cond:
        fail.append(name)

def u32(b, off):
    return struct.unpack_from("<I", b, off)[0]

def u64(b, off):
    return struct.unpack_from("<Q", b, off)[0]

print("== boot.img ==")
boot = p("boot.img")
if not os.path.exists(boot):
    fail.append("boot.img missing")
    print("  FAIL boot.img missing")
else:
    size = os.path.getsize(boot)
    print(f"  size {size} bytes ({size / 2**20:.1f} MiB)")
    with open(boot, "rb") as f:
        head = f.read(4096)

    check("ANDROID! magic", head[:8] == b"ANDROID!")
    ksize, rsize, ssize = u32(head, 8), u32(head, 12), u32(head, 16)
    page = u32(head, 36)
    hv = u32(head, 40)
    cmdline = head[64:64 + 512].split(b"\0", 1)[0].decode("utf-8", "replace")
    print(f"  header_version {hv}, page {page}")
    print(f"  kernel {ksize} B, ramdisk {rsize} B, second {ssize} B")
    check("header_version v2", hv == 2, f"got {hv}")
    check("kernel present", ksize > 0)
    check("ramdisk present", rsize > 0)
    check("cmdline has systempart=", "systempart=" in cmdline)
    check("cmdline has selinux=0", "selinux=0" in cmdline or "androidboot.selinux=permissive" in cmdline)
    if hv == 2:
        check("header_size 1660", u32(head, 1644) == 1660, f"got {u32(head, 1644)}")
        print(f"  dtb {u32(head, 1648)} B")

    # AVB footer: last 64 bytes are an AvbFooter struct, magic "AVBf".
    with open(boot, "rb") as f:
        f.seek(-64, os.SEEK_END)
        foot = f.read(64)
    if foot[:4] == b"AVBf":
        orig = struct.unpack_from(">Q", foot, 12)[0]
        psize = struct.unpack_from(">Q", foot, 20)[0]
        print(f"  AVB footer: original_image_size {orig}, partition_size {psize}")
        check("AVB pad to 128 MiB", psize == 134217728, f"got {psize}")
        check("original image fits partition", 0 < orig <= psize)
    else:
        print("  no AVB footer (fine if the bootloader only needs vbmeta AVB-off)")

print("\n== dtbo.img ==")
dtbo = p("dtbo.img")
if not os.path.exists(dtbo):
    print("  (not built / not copied — optional)")
else:
    with open(dtbo, "rb") as f:
        h = f.read(32)
    size = os.path.getsize(dtbo)
    magic = u32(h, 0)
    total = u32(h, 4)
    hsize = u32(h, 8)
    entries = u32(h, 12)
    e_size = u32(h, 16)
    e_count = u32(h, 20)
    check("DTBO magic 0xd7b7ab1e", magic == 0xD7B7AB1E, f"got 0x{magic:08x}")
    check("total_size matches file", total == size, f"{total} vs {size}")
    check("entry size 32", e_size == 32, f"got {e_size}")
    print(f"  header {hsize} B, entries_size {entries} B, {e_count} overlays")

print("\n== vbmeta.img ==")
vb = p("vbmeta.img")
if not os.path.exists(vb):
    fail.append("vbmeta.img missing")
    print("  FAIL vbmeta.img missing")
else:
    size = os.path.getsize(vb)
    with open(vb, "rb") as f:
        b = f.read(256)
    check("AVB0 magic", b[:4] == b"AVB0")
    flags = u32(b, 120)
    check("flags == 3 (verification + verification error disabled)", flags == 3, f"got {flags}")
    check("size multiple of 4096", size % 4096 == 0, f"got {size}")

print("\n== system.img ==")
sysimg = p("system.img")
if not os.path.exists(sysimg):
    print("  (not built — kernel-only run)")
else:
    size = os.path.getsize(sysimg)
    with open(sysimg, "rb") as f:
        f.seek(0x438)
        m = f.read(2)
    check("ext4 magic 0x53ef", m == b"\x53\xef")
    check("fits 3584 MiB system partition", size < 3584 * 2**20,
          f"{size / 2**20:.0f} MiB")
    print(f"  size {size} bytes ({size / 2**20:.0f} MiB)")

print()
if fail:
    print("FAILURES: " + ", ".join(fail))
    sys.exit(1)

print("all checks passed")
PY

echo
echo "Flashing (device: davinci, unlocked, A-only):"
echo "  fastboot flash vbmeta vbmeta.img"
echo "  fastboot flash boot   boot.img"
echo "  fastboot flash dtbo   dtbo.img"
echo "  fastboot reboot"
