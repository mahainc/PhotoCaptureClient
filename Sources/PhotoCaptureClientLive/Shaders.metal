#include <metal_stdlib>
using namespace metal;

// MARK: - Framing Uniform

/// Passed from CPU to map screen to texture coordinates for the framing (fit, fill or between) and zoom.
struct FramingUniforms {
    float2 uvScale;      // Scale factor to crop the texture (> 1.0 means crop)
    float2 uvOffset;     // Offset to center the cropped region
    float  zoomFactor;   // Visual zoom level (1.0 = no zoom, >1.0 = zoomed in)
    float  _pad;         // Padding for 16-byte alignment
    float2 zoomAnchor;   // Screen-space anchor point for zoom (0-1, top-left origin)
    float2 frameSize;    // The frame's size as a fraction of the view; the picture outside is dimmed
};

// MARK: - Camera Frame Rendering (fullscreen textured quad with the framing)

struct CameraVertexOut {
    float4 position [[position]];
    float2 texCoord;
    // The screen position relative to the frame: -1...1 on each axis inside it.
    float2 framePosition;
};

// Fullscreen triangle that covers the viewport (no vertex buffer needed).
// Vertex IDs 0,1,2 produce a triangle larger than the screen; the rasterizer clips it.
vertex CameraVertexOut cameraVertex(uint vertexID [[vertex_id]],
                                     constant FramingUniforms& uniforms [[buffer(0)]]) {
    CameraVertexOut out;
    // Triangle covering [-1,-1] to [3,3] in clip space
    float2 pos = float2((vertexID << 1) & 2, vertexID & 2);
    out.position = float4(pos * 2.0 - 1.0, 0.0, 1.0);
    // Flip Y for top-left origin
    float2 uv = float2(pos.x, 1.0 - pos.y);
    out.framePosition = (uv - 0.5) / (uniforms.frameSize * 0.5);
    // Apply zoom anchored at zoomAnchor in screen space
    uv = (uv - uniforms.zoomAnchor) / uniforms.zoomFactor + uniforms.zoomAnchor;
    // Then apply the framing scale and offset
    out.texCoord = uv * uniforms.uvScale + uniforms.uvOffset;
    return out;
}

/// A fitted still leaves the view past its edges; that letterbox is drawn black.
static bool isOutsideTexture(float2 texCoord) {
    return any(texCoord < 0.0) || any(texCoord > 1.0);
}

/// How bright the live picture stays outside the frame photos are cropped to.
constant float outsideFrameBrightness = 0.25;

static bool isOutsideFrame(float2 framePosition) {
    return any(abs(framePosition) > 1.0);
}

fragment float4 cameraFragment(CameraVertexOut in [[stage_in]],
                                texture2d<float> cameraTexture [[texture(0)]]) {
    constexpr sampler texSampler(mag_filter::linear, min_filter::linear,
                                  address::clamp_to_edge);
    if (isOutsideTexture(in.texCoord)) {
        return float4(0.0, 0.0, 0.0, 1.0);
    }
    float4 color = cameraTexture.sample(texSampler, in.texCoord);
    if (isOutsideFrame(in.framePosition)) {
        color.rgb *= outsideFrameBrightness;
    }
    return color;
}

/// A released still drawn over the returning camera, premultiplied by `opacity` as it fades out.
fragment float4 fadingStillFragment(CameraVertexOut in [[stage_in]],
                                    texture2d<float> still [[texture(0)]],
                                    constant float& opacity [[buffer(0)]]) {
    constexpr sampler texSampler(mag_filter::linear, min_filter::linear,
                                  address::clamp_to_edge);
    if (isOutsideTexture(in.texCoord)) {
        return float4(0.0);
    }
    return float4(still.sample(texSampler, in.texCoord).rgb * opacity, opacity);
}

// MARK: - Channel-Gain Filter (pure pixel transform)

/// Per-channel RGBA gain, applied once to produce the filtered texture that both the preview and
/// the histogram then read. `1` leaves a channel unchanged. This is the filter; measuring the
/// result is the histogram's separate job.
// Must match `PreviewFilterUniforms` in PreviewUniforms.swift exactly.
struct PreviewFilterUniforms {
    float4 gain;
    float brightness;
    float contrast;
    float saturation;
    float highlights;
    float shadows;
    float warmth;
    float vignette;
    float sharpness;
    float grain;
    float grainSeed;
    float _pad0;
    float _pad1;
};

// Rec. 709 luma weights.
constant float3 lumaWeights = float3(0.2126, 0.7152, 0.0722);
// How far a full (±1) brightness, highlight or shadow adjustment moves a tone.
constant float toneReach = 0.25;
// How far a full (±1) warmth moves red up and blue down (or the reverse).
constant float warmthReach = 0.1;
// How much of the way to black (or white) a full vignette takes the very corners.
constant float vignetteReach = 0.7;
// Where, as a fraction of the centre-to-corner distance, the vignette starts and reaches full strength.
constant float vignetteStart = 0.35;
constant float vignetteEnd = 1.0;
// How far a full grain moves a pixel either way.
constant float grainReach = 0.12;

// A repeatable pseudo-random value in 0...1 for a pixel and seed.
float grainNoise(uint2 gid, float seed) {
    return fract(sin(dot(float2(gid) + seed, float2(12.9898, 78.233))) * 43758.5453);
}

// The four neighbours' average around `gid`, edges clamped, through the same channel gain.
float3 neighbourAverage(texture2d<float, access::read> source, uint2 gid, float4 gain) {
    uint2 last = uint2(source.get_width() - 1, source.get_height() - 1);
    float3 sum = source.read(uint2(gid.x, max(gid.y, 1u) - 1)).rgb
        + source.read(uint2(gid.x, min(gid.y + 1, last.y))).rgb
        + source.read(uint2(max(gid.x, 1u) - 1, gid.y)).rgb
        + source.read(uint2(min(gid.x + 1, last.x), gid.y)).rgb;
    return sum * 0.25 * gain.rgb;
}

// How strongly the vignette reaches `gid`: 0 in the middle, 1 in the corners.
float vignetteFalloff(uint2 gid, uint2 size) {
    float2 fromCentre = (float2(gid) + 0.5) / float2(size) - 0.5;
    return smoothstep(vignetteStart, vignetteEnd, length(fromCentre) / length(float2(0.5)));
}

// The preview filter: per-channel gain, sharpness, warmth, brightness, contrast, highlights / shadows on
// luma, saturation, vignette and grain. Every adjustment at 0 (and gain at 1) returns the source pixel
// unchanged.
kernel void applyPreviewFilter(texture2d<float, access::read> source [[texture(0)]],
                               texture2d<float, access::write> destination [[texture(1)]],
                               constant PreviewFilterUniforms& filter [[buffer(0)]],
                               uint2 gid [[thread_position_in_grid]]) {
    uint2 size = uint2(source.get_width(), source.get_height());
    if (gid.x >= size.x || gid.y >= size.y) {
        return;
    }
    float4 pixel = source.read(gid) * filter.gain;
    float3 colour = pixel.rgb;
    if (filter.sharpness != 0.0) {
        // Unsharp mask: push away from the neighbours to sharpen, toward them to soften.
        colour += (colour - neighbourAverage(source, gid, filter.gain)) * filter.sharpness;
    }
    colour += float3(filter.warmth, 0.0, -filter.warmth) * warmthReach;
    colour += filter.brightness * toneReach;
    colour = (colour - 0.5) * (1.0 + filter.contrast) + 0.5;

    float luma = dot(colour, lumaWeights);
    float shadowWeight = 1.0 - smoothstep(0.0, 0.5, luma);
    float highlightWeight = smoothstep(0.5, 1.0, luma);
    colour += (filter.shadows * shadowWeight + filter.highlights * highlightWeight) * toneReach;

    float grey = dot(colour, lumaWeights);
    colour = mix(float3(grey), colour, 1.0 + filter.saturation);

    float3 vignetteTarget = filter.vignette > 0.0 ? float3(0.0) : float3(1.0);
    colour = mix(colour, vignetteTarget, abs(filter.vignette) * vignetteReach * vignetteFalloff(gid, size));
    colour += (grainNoise(gid, filter.grainSeed) - 0.5) * max(filter.grain, 0.0) * grainReach;
    destination.write(float4(saturate(colour), pixel.a), gid);
}

// MARK: - Bounding Box Overlay Rendering

// `color` (16-byte aligned) is first so the layout has no padding (must match the Swift struct).
struct BoxVertex {
    float4 color;
    float2 position;   // Clip-space position (-1..1)
    float2 localPos;   // Pixel position within the box, relative to its center
    float2 halfSize;   // Box half-extent in pixels
    float2 params;     // x = corner radius (px), y = border width (px)
};

struct BoxVertexOut {
    float4 position [[position]];
    float4 color;
    float2 localPos;
    float2 halfSize;
    float2 params;
};

vertex BoxVertexOut boxVertex(uint vertexID [[vertex_id]],
                              const device BoxVertex* vertices [[buffer(0)]]) {
    BoxVertex v = vertices[vertexID];
    BoxVertexOut out;
    out.position = float4(v.position, 0.0, 1.0);
    out.color = v.color;
    out.localPos = v.localPos;
    out.halfSize = v.halfSize;
    out.params = v.params;
    return out;
}

// Signed distance from point `p` to a rounded rectangle centered at the origin.
// Negative inside, zero on the edge, positive outside.
float sdRoundBox(float2 p, float2 halfSize, float radius) {
    float2 q = abs(p) - halfSize + radius;
    return min(max(q.x, q.y), 0.0) + length(max(q, float2(0.0))) - radius;
}

fragment float4 boxFragment(BoxVertexOut in [[stage_in]]) {
    float radius = in.params.x;
    float border = in.params.y;
    float dist = sdRoundBox(in.localPos, in.halfSize, radius);
    // Anti-alias over ~1px; the border ring is the band [-border, 0] of the SDF.
    float aa = max(fwidth(dist), 1e-4);
    float outer = 1.0 - smoothstep(-aa, aa, dist);
    float inner = 1.0 - smoothstep(-aa, aa, dist + border);
    float ring = clamp(outer - inner, 0.0, 1.0);
    float4 color = in.color;
    color.a *= ring;
    return color;
}

// MARK: - Text Overlay Rendering

// Must match `TextVertex` in PreviewUniforms.swift; `background` first so the layout has no padding.
struct TextVertex {
    float4 background;
    float2 position;   // Normalized camera-texture coordinates (top-left origin)
    float2 localPos;   // Pixels from the cover's center
    float2 halfSize;   // Cover half-extent in pixels
    float2 spriteUV;   // Text sprite coordinates; outside 0..1 there are no glyphs
    float2 params;     // x = corner radius (px), y = opacity
};

struct TextVertexOut {
    float4 position [[position]];
    float2 cameraUV;
    float4 background;
    float2 localPos;
    float2 halfSize;
    float2 spriteUV;
    float2 params;
};

// The inverse of cameraVertex's mapping, so text lands exactly on the pixels it was read from.
vertex TextVertexOut textVertex(uint vertexID [[vertex_id]],
                                const device TextVertex* vertices [[buffer(0)]],
                                constant FramingUniforms& uniforms [[buffer(1)]]) {
    TextVertex v = vertices[vertexID];
    float2 screen = (v.position - uniforms.uvOffset) / uniforms.uvScale;
    screen = (screen - uniforms.zoomAnchor) * uniforms.zoomFactor + uniforms.zoomAnchor;
    TextVertexOut out;
    out.position = float4(screen.x * 2.0 - 1.0, 1.0 - screen.y * 2.0, 0.0, 1.0);
    out.cameraUV = v.position;
    out.background = v.background;
    out.localPos = v.localPos;
    out.halfSize = v.halfSize;
    out.spriteUV = v.spriteUV;
    out.params = v.params;
    return out;
}

// Premultiplied output: glyphs over a rounded frosted cover (the blurred camera, tinted by
// `background`), both scaled by opacity.
// Small type is mostly anti-aliased edge, which reads gray on the dark cover; raising the
// coverage keeps the text's own color solid and the edges crisp.
constant float glyphCoverageGain = 1.6;

float4 solidGlyphs(float4 premultiplied) {
    float alpha = saturate(premultiplied.a * glyphCoverageGain);
    float3 color = premultiplied.a > 0.0 ? premultiplied.rgb / premultiplied.a : float3(0.0);
    return float4(color * alpha, alpha);
}

fragment float4 textFragment(TextVertexOut in [[stage_in]],
                             texture2d<float> sprite [[texture(0)]],
                             texture2d<float> backdrop [[texture(1)]]) {
    constexpr sampler spriteSampler(mag_filter::linear, min_filter::linear, address::clamp_to_zero);
    constexpr sampler backdropSampler(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
    float dist = sdRoundBox(in.localPos, in.halfSize, in.params.x);
    float aa = max(fwidth(dist), 1e-4);
    float coverage = 1.0 - smoothstep(-aa, aa, dist);
    float3 frosted = mix(backdrop.sample(backdropSampler, in.cameraUV).rgb, in.background.rgb, in.background.a);
    float4 background = float4(frosted, 1.0) * coverage;
    float4 glyphs = solidGlyphs(sprite.sample(spriteSampler, in.spriteUV));
    return (glyphs + background * (1.0 - glyphs.a)) * in.params.y;
}
