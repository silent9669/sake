#!/bin/sh
# Check how the finished picture is scaled to the window, without starting Wine: the launcher's choice by GPU family, and
# the sizes the bridge uses MetalFX's spatial scaler for.
set -eu
cd "$(dirname "$0")/../../.."
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/tools/macos" "$root/target/metal"
cp tools/macos/play-main-mac.sh "$root/tools/macos/"
cat > "$root/tools/macos/winmac.sh" <<'STUB'
#!/bin/sh
printf '%s\n' "${WINMAC_METAL_PRESENT_FILTER-unset}"
STUB
chmod +x "$root/tools/macos/winmac.sh"
check() {
    expected=$1
    shift
    actual=$(env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin WINMAC_GPU=metal RAYS=0 "$@" sh "$root/tools/macos/play-main-mac.sh" test.exe 2>/dev/null)
    [ "$actual" = "$expected" ] || { echo "Expected $expected for family ${family:-unknown} '$*', got $actual" >&2; exit 1; }
}
# No family helper (an old build): the cheap filter.
check linear
for family in 1007 1008 1009 1010; do
    printf '#!/bin/sh\necho %s\n' "$family" > "$root/target/metal/gpu-family"
    chmod +x "$root/target/metal/gpu-family"
    if [ "$family" = 1010 ]; then check metalfx; else check linear; fi
    for choice in nearest linear metalfx; do check "$choice" "WINMAC_METAL_PRESENT_FILTER=$choice"; done
done

{
    printf '%s\n' '#import <Metal/Metal.h>' '#import <MetalFX/MetalFX.h>' '#include <assert.h>' '#include <stdio.h>' 'static id<MTLDevice> device;'
    # The Objective-C source is embedded in the bridge's build script.
    sed -n '/^static id<MTLFXSpatialScaler> fx_scaler;/,/^}/p' tools/macos/metal-bridge.sh
    cat <<'OBJC'
int main(void)
{
    @autoreleasepool {
        device = MTLCreateSystemDefaultDevice();
        if (!device || ![MTLFXSpatialScalerDescriptor supportsDevice:device]) { puts("no MetalFX spatial scaler here: sizes not checked"); return 0; }
        MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:1920 height:1080 mipmapped:NO];
        d.storageMode = MTLStorageModePrivate;
        id<MTLTexture> plane = [device newTextureWithDescriptor:d];
        assert(!fx_prepare(plane, MTLPixelFormatBGRA8Unorm, 1920, 1080)); // the same size: nothing to scale
        assert(!fx_prepare(plane, MTLPixelFormatBGRA8Unorm, 1512, 850));  // it cannot shrink
        id<MTLTexture> out = fx_prepare(plane, MTLPixelFormatBGRA8Unorm, 3024, 1701);
        assert(out && out.width == 3024 && out.height == 1701);
        assert(fx_prepare(plane, MTLPixelFormatBGRA8Unorm, 3024, 1701) == out); // kept for the next frame
    }
    return 0;
}
OBJC
} > "$root/check.m"
/usr/bin/clang -fobjc-arc -Wall -Werror "$root/check.m" -framework Foundation -framework Metal -framework MetalFX -o "$root/check"
"$root/check"
# linear: a picture as large as its place comes out as it was, a flat one stays flat when scaled, and an edge is
# sharper than one bilinear read makes it.
{
    printf '%s\n' '#import <Metal/Metal.h>' '#include <assert.h>' '#include <stdint.h>' '#include <stdlib.h>'
    sed -n '/^static NSString \*const PRESENT_SOURCE =/,/^    ".*";$/p' tools/metal/bridge/layer-hud.h
    cat <<'OBJC'
static id<MTLDevice> device;
static id<MTLRenderPipelineState> linear;
static void scale(const uint8_t *in, int n, uint8_t *out, int m)
{
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:n height:n mipmapped:NO];
    d.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    id<MTLTexture> src = [device newTextureWithDescriptor:d];
    d.width = d.height = m;
    id<MTLTexture> dst = [device newTextureWithDescriptor:d];
    [src replaceRegion:MTLRegionMake2D(0, 0, n, n) mipmapLevel:0 withBytes:in bytesPerRow:n * 4];
    id<MTLCommandBuffer> cb = [[device newCommandQueue] commandBuffer];
    MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor new];
    rp.colorAttachments[0].texture = dst;
    rp.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> e = [cb renderCommandEncoderWithDescriptor:rp];
    [e setRenderPipelineState:linear];
    [e setFragmentTexture:src atIndex:0];
    [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [e endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    assert(!cb.error);
    [dst getBytes:out bytesPerRow:m * 4 fromRegion:MTLRegionMake2D(0, 0, m, m) mipmapLevel:0];
}
int main(void)
{
    @autoreleasepool {
        device = MTLCreateSystemDefaultDevice();
        if (!device) return 0;
        NSError *err = nil;
        id<MTLLibrary> lib = [device newLibraryWithSource:PRESENT_SOURCE options:nil error:&err];
        MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
        d.vertexFunction = [lib newFunctionWithName:@"present_vertex"];
        d.fragmentFunction = [lib newFunctionWithName:@"present_linear_fragment"];
        d.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
        linear = [device newRenderPipelineStateWithDescriptor:d error:&err];
        assert(linear);
        static uint8_t in[64 * 64 * 4], out[84 * 84 * 4];
        for (int i = 0; i < 64 * 64 * 4; i++) in[i] = i % 4 == 3 ? 255 : rand() & 255;
        scale(in, 64, out, 64);
        for (int i = 0; i < 64 * 64 * 4; i++) assert(abs(in[i] - out[i]) <= 1);
        for (int i = 0; i < 64 * 64 * 4; i++) in[i] = i % 4 == 3 ? 255 : 128;
        scale(in, 64, out, 84);
        for (int i = 0; i < 84 * 84 * 4; i++) assert(i % 4 == 3 || abs(out[i] - 128) <= 1);
        for (int i = 0; i < 64 * 64 * 4; i++) in[i] = i % 4 == 3 ? 255 : (i / 4 % 64 < 32 ? 64 : 192);
        scale(in, 64, out, 84);
        const uint8_t *row = out + 40 * 84 * 4;
        assert(row[42 * 4] - row[41 * 4] >= 103); // one bilinear read gives 97
        assert(row[10 * 4] == 64 && row[70 * 4] == 192);
    }
    return 0;
}
OBJC
} > "$root/linear.m"
/usr/bin/clang -fobjc-arc -Wall -Werror "$root/linear.m" -framework Foundation -framework Metal -o "$root/linear"
"$root/linear"
echo 'Present filter tests passed'
