#!/bin/bash
# Sanity-check locally built images before flashing.
#
#   ./scripts/verify-artifacts.sh out/
#
# read-only: parses headers, checks sizes, AVB footer and sparse/ext4 layout.
# Prints the fastboot commands so a truncated or mispacked image is caught here
# instead of on the phone.
set -euo pipefail

DIR="${1:-out}"
[ -d "$DIR" ] || { echo "error: no such directory: $DIR" >&2; exit 1; }

python3 - "$DIR" <<'PY'
import gzip
import os
import struct
import sys

DIR = sys.argv[1]
fail = []


def p(path):
    return os.path.join(DIR, path)


def check(name, cond, detail=""):
    print(("  ok   " if cond else "  FAIL ") + name + ((" — " + detail) if detail else ""))
    if not cond:
        fail.append(name)


def u32le(b, off):
    return struct.unpack_from("<I", b, off)[0]


def u32be(b, off):
    return struct.unpack_from(">I", b, off)[0]


def u64be(b, off):
    return struct.unpack_from(">Q", b, off)[0]


def align(x, a):
    return (x + a - 1) // a * a


# Android boot image header (v0..v2 layout):
#   0 magic, 8 kernel_size, 12 kernel_addr, 16 ramdisk_size, 20 ramdisk_addr,
#   24 second_size, 28 second_addr, 32 tags_addr, 36 page_size,
#   40 header_version, 44 os_version, 48 name[16], 64 cmdline[512],
#   1632 recovery_dtbo_size, 1644 header_size, 1648 dtb_size (v2).
print("== boot.img ==")
boot = p("boot.img")
if not os.path.exists(boot):
    fail.append("boot.img missing")
    print("  FAIL boot.img missing")
else:
    size = os.path.getsize(boot)
    with open(boot, "rb") as f:
        h = f.read(4096)

    print(f"  size {size} bytes ({size / 2**20:.1f} MiB)")
    check("ANDROID! magic", h[:8] == b"ANDROID!")

    ksize = u32le(h, 8)
    kaddr = u32le(h, 12)
    rsize = u32le(h, 16)
    raddr = u32le(h, 20)
    ssize = u32le(h, 24)
    page = u32le(h, 36)
    hv = u32le(h, 40)
    cmdline = h[64:64 + 512].split(b"\0", 1)[0].decode("utf-8", "replace")

    print(f"  header_version {hv}, page {page}")
    print(f"  kernel {ksize} B @ 0x{kaddr:x}, ramdisk {rsize} B @ 0x{raddr:x}, second {ssize} B")

    check("header_version v2", hv == 2, f"got {hv}")
    check("page is a power of two", page > 0 and (page & (page - 1)) == 0, f"got {page}")
    check("kernel present", ksize > 0)
    check("ramdisk present", rsize > 0)
    check("no legacy second stage", ssize == 0, f"got {ssize}")
    check("cmdline has systempart=", "systempart=" in cmdline)
    check("cmdline has selinux=0",
          "selinux=0" in cmdline or "androidboot.selinux=permissive" in cmdline)

    if hv == 2:
        check("header_size 1660", u32le(h, 1644) == 1660, f"got {u32le(h, 1644)}")
        dtb_size = u32le(h, 1648)
        check("dtb present", dtb_size > 0, f"{dtb_size} B")
        print(f"  dtb {dtb_size} B, recovery_dtbo {u32le(h, 1632)} B")

    if page:
        koff = page
        roff = page + align(ksize, page)
        check("kernel + ramdisk fit in file", roff + rsize <= size,
              f"need {roff + rsize}, file {size}")
        with open(boot, "rb") as f:
            f.seek(koff)
            kmag = f.read(2)
            f.seek(roff)
            rmag = f.read(2)
        check("kernel gzip magic", kmag == b"\x1f\x8b", kmag.hex())
        check("ramdisk gzip magic", rmag == b"\x1f\x8b", rmag.hex())
        try:
            with open(boot, "rb") as f:
                f.seek(roff)
                raw = gzip.decompress(f.read(rsize))
            check("initramfs contains scripts/halium", b"scripts/halium" in raw,
                  f"{len(raw)} B unpacked")
        except Exception as e:  # noqa: BLE001
            check("initramfs decompresses", False, repr(e))

    # AVB footer (AvbFooter, big-endian, last 64 bytes of the partition):
    #   0 magic, 4 version, 12 original_image_size, 20 vbmeta_offset,
    #   28 vbmeta_size, 36 reserved[28].  There is no partition_size field.
    with open(boot, "rb") as f:
        f.seek(-64, os.SEEK_END)
        foot = f.read(64)
    if foot[:4] == b"AVBf":
        orig = u64be(foot, 12)
        vboff = u64be(foot, 20)
        vbsz = u64be(foot, 28)
        end = vboff + vbsz + 64
        print(f"  AVB footer: original {orig} B, vbmeta {vbsz} B @ {vboff}, "
              f"pad {size - end} B")
        check("AVB layout fits in file", end <= size, f"need {end}, file {size}")
        check("AVB original image fits before vbmeta", 0 < orig <= vboff,
              f"original {orig}, vbmeta at {vboff}")
        check("boot image padded to page", page > 0 and size % page == 0)
    else:
        print("  no AVB footer")
        check("boot image padded to page", page > 0 and size % page == 0)

# DTBO image header (big-endian):
#   0 magic 0xd7b7ab1e, 4 total_size, 8 header_size, 12 dt_entry_size,
#   16 dt_entry_count, 20 dt_entries_offset, 24 page_size, 28 version.
print("\n== dtbo.img ==")
dtbo = p("dtbo.img")
if not os.path.exists(dtbo):
    print("  (not built / not copied — optional)")
else:
    size = os.path.getsize(dtbo)
    with open(dtbo, "rb") as f:
        h = f.read(32)
    magic = u32be(h, 0)
    total = u32be(h, 4)
    hsize = u32be(h, 8)
    esize = u32be(h, 12)
    count = u32be(h, 16)
    eoff = u32be(h, 20)
    pgsz = u32be(h, 24)
    ver = u32be(h, 28)
    print(f"  size {size} B")
    check("DTBO magic 0xd7b7ab1e", magic == 0xD7B7AB1E, f"got 0x{magic:08x}")
    check("total_size matches file", total == size, f"{total} vs {size}")
    check("header_size 32", hsize == 32, f"got {hsize}")
    check("entry size 32", esize == 32, f"got {esize}")
    check("at least one overlay", count >= 1, f"got {count}")
    check("overlay table fits in file", eoff + count * esize <= size,
          f"need {eoff + count * esize}, file {size}")
    print(f"  {count} overlay(s), page_size {pgsz}, version {ver}")

# AVB vbmeta header (big-endian): magic at 0, flags at 120.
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
    flags = u32be(b, 120)
    alg = u32be(b, 28)
    check("verification disabled (flags & 3 == 3)", (flags & 3) == 3,
          f"flags=0x{flags:x}")
    check("size multiple of 4096", size % 4096 == 0, f"got {size}")
    print(f"  flags 0x{flags:x}, algorithm {alg}, size {size} B")

# system.img is produced by system-image-from-ota.sh via img2simg, i.e. an
# Android sparse image.  Parse its header and compare the raw size with the
# real system partition (3584 MiB on davinci); deviceinfo requests 3072M.
print("\n== system.img ==")
sysimg = p("system.img")
SPARSE_MAGIC = 0xED26FF3A
if not os.path.exists(sysimg):
    print("  (not built — kernel-only run)")
else:
    size = os.path.getsize(sysimg)
    with open(sysimg, "rb") as f:
        head = f.read(28)
    magic = u32le(head, 0)
    if magic == SPARSE_MAGIC:
        major, minor, fhdr, chdr, blk = struct.unpack_from("<HHHHI", head, 4)
        total_blks, total_chunks, _ = struct.unpack_from("<III", head, 16)
        raw = total_blks * blk
        print(f"  sparse {major}.{minor}, block {blk} B, {total_chunks} chunks, "
              f"{size / 2**20:.0f} MiB on disk")
        print(f"  raw size {raw / 2**20:.0f} MiB")
        check("raw image fits 3584 MiB system partition", raw <= 3584 * 2**20,
              f"{raw / 2**20:.0f} MiB")
        check("raw image at least 3072 MiB (deviceinfo)", raw >= 3072 * 2**20,
              f"{raw / 2**20:.0f} MiB")
    else:
        with open(sysimg, "rb") as f:
            f.seek(0x438)
            m = f.read(2)
        check("ext4 magic 0x53ef", m == b"\x53\xef")
        check("fits 3584 MiB system partition", size <= 3584 * 2**20,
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
[ -f "$DIR/system.img" ] && echo "  fastboot flash system system.img   # destroys stock system + Droidian container"
echo "  fastboot reboot"
