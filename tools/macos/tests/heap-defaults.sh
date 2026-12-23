#!/bin/sh
# Check the launcher's shared buffer heap size without starting Wine.
set -eu
cd "$(dirname "$0")/../../.."
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/tools/macos"
cp tools/macos/play-main-mac.sh "$root/tools/macos/"
cat > "$root/tools/macos/winmac.sh" <<'STUB'
#!/bin/sh
printf '%s\n' "${WINMAC_METAL_BUF_HEAP_MB-unset}"
STUB
chmod +x "$root/tools/macos/winmac.sh"
check() {
    expected=$1
    shift
    actual=$(env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin WINMAC_GPU=metal RAYS=0 "$@" sh "$root/tools/macos/play-main-mac.sh" test.exe 2>/dev/null)
    [ "$actual" = "$expected" ] || { echo "Expected $expected for '$*', got $actual" >&2; exit 1; }
}
check 32
check 256 WINMAC_METAL_BUF_HEAP_MB=256
check 64 WINMAC_SET=16gb
check 32 WINMAC_SET=16gb WINMAC_METAL_BUF_HEAP_MB=32
# The 16 GB set says the same, for a start without the launcher.
grep -qx 'WINMAC_METAL_BUF_HEAP_MB=64' tools/macos/sets/16gb.txt || { echo "The 16gb set has another buffer heap size" >&2; exit 1; }
# Apple family 9 has no alias barriers (they restart its GPU) and larger heaps; the caller's switch still wins.
mkdir -p "$root/target/metal"
printf '#!/bin/sh\necho "$TEST_FAMILY"\n' > "$root/target/metal/gpu-family"
chmod +x "$root/target/metal/gpu-family"
check 256 TEST_FAMILY=1009
check 32 TEST_FAMILY=1010
check 64 TEST_FAMILY=1009 WINMAC_SET=16gb
check 32 TEST_FAMILY=1009 WINMAC_METAL_BUF_HEAP_MB=32
printf '#!/bin/sh\necho "${WINMAC_METALFX_FG_PROJECT-unset} ${WINMAC_MTL4_ALIAS_VISIBILITY-unset}"\n' > "$root/tools/macos/winmac.sh"
check '1 0' TEST_FAMILY=1009
check '1 unset' TEST_FAMILY=1010
check '0 1' TEST_FAMILY=1009 WINMAC_METALFX_FG_PROJECT=0 WINMAC_MTL4_ALIAS_VISIBILITY=1
echo 'Buffer heap defaults passed'
