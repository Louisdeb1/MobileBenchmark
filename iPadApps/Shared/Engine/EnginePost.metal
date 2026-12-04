#include "EngineCommon.h"

// HDR post-processing: bloom chain (compute) and final composite (tone mapping).

struct PostUniforms {
    float4 params;   // x exposure, y bloom strength, z vignette, w saturation
    float4 tint;     // rgb multiply, w fade to black (0..1)
    float4 flash;    // rgb added after tone mapping, w unused
    float4 misc;     // x time, y grain, z contrast, w underwater (0..1)
};

struct PostVOut {
    float4 position [[position]];
    float2 uv;
};

vertex PostVOut postVertex(uint vid [[vertex_id]]) {
    float2 p = fullscreenPos(vid);
    PostVOut o;
    o.position = float4(p, 0.0, 1.0);
    o.uv = float2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5);
    return o;
}

inline float3 downsample13(texture2d<float> src, float2 uv, float2 texel) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float3 a = src.sample(s, uv + texel * float2(-2, -2), level(0)).rgb;
    float3 b = src.sample(s, uv + texel * float2(0, -2), level(0)).rgb;
    float3 c = src.sample(s, uv + texel * float2(2, -2), level(0)).rgb;
    float3 d = src.sample(s, uv + texel * float2(-2, 0), level(0)).rgb;
    float3 e = src.sample(s, uv, level(0)).rgb;
    float3 f = src.sample(s, uv + texel * float2(2, 0), level(0)).rgb;
    float3 g = src.sample(s, uv + texel * float2(-2, 2), level(0)).rgb;
    float3 h = src.sample(s, uv + texel * float2(0, 2), level(0)).rgb;
    float3 i = src.sample(s, uv + texel * float2(2, 2), level(0)).rgb;
    float3 j = src.sample(s, uv + texel * float2(-1, -1), level(0)).rgb;
    float3 k = src.sample(s, uv + texel * float2(1, -1), level(0)).rgb;
    float3 l = src.sample(s, uv + texel * float2(-1, 1), level(0)).rgb;
    float3 m = src.sample(s, uv + texel * float2(1, 1), level(0)).rgb;
    float3 r = e * 0.125;
    r += (a + c + g + i) * 0.03125;
    r += (b + d + f + h) * 0.0625;
    r += (j + k + l + m) * 0.125;
    return r;
}

kernel void bloomPrefilter(texture2d<float> src [[texture(0)]],
                           texture2d<float, access::write> dst [[texture(1)]],
                           constant float4& params [[buffer(0)]],
                           uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;
    float2 uv = (float2(gid) + 0.5) / float2(dst.get_width(), dst.get_height());
    float2 texel = 1.0 / float2(src.get_width(), src.get_height());
    float3 c = downsample13(src, uv, texel) * params.z; // pre-exposure
    c = min(c, float3(60.0));
    float br = max(c.r, max(c.g, c.b));
    float threshold = params.x, knee = params.y;
    float soft = clamp(br - threshold + knee, 0.0, 2.0 * knee);
    soft = soft * soft / (4.0 * knee + 1e-4);
    float contrib = max(soft, br - threshold) / max(br, 1e-4);
    dst.write(float4(c * contrib, 1.0), gid);
}

kernel void bloomDownsample(texture2d<float> src [[texture(0)]],
                            texture2d<float, access::write> dst [[texture(1)]],
                            uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;
    float2 uv = (float2(gid) + 0.5) / float2(dst.get_width(), dst.get_height());
    float2 texel = 1.0 / float2(src.get_width(), src.get_height());
    dst.write(float4(downsample13(src, uv, texel), 1.0), gid);
}

kernel void bloomUpsample(texture2d<float> lower [[texture(0)]],
                          texture2d<float> current [[texture(1)]],
                          texture2d<float, access::write> dst [[texture(2)]],
                          uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 uv = (float2(gid) + 0.5) / float2(dst.get_width(), dst.get_height());
    float2 t = 1.0 / float2(lower.get_width(), lower.get_height());
    float3 up = lower.sample(s, uv, level(0)).rgb * 4.0;
    up += lower.sample(s, uv + float2(-t.x, 0), level(0)).rgb * 2.0;
    up += lower.sample(s, uv + float2(t.x, 0), level(0)).rgb * 2.0;
    up += lower.sample(s, uv + float2(0, -t.y), level(0)).rgb * 2.0;
    up += lower.sample(s, uv + float2(0, t.y), level(0)).rgb * 2.0;
    up += lower.sample(s, uv + float2(-t.x, -t.y), level(0)).rgb;
    up += lower.sample(s, uv + float2(t.x, -t.y), level(0)).rgb;
    up += lower.sample(s, uv + float2(-t.x, t.y), level(0)).rgb;
    up += lower.sample(s, uv + float2(t.x, t.y), level(0)).rgb;
    up /= 16.0;
    float3 cur = current.sample(s, uv, level(0)).rgb;
    dst.write(float4(cur + up * 0.85, 1.0), gid);
}

inline float3 acesFitted(float3 x) {
    return saturate((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14));
}

fragment float4 compositeFragment(PostVOut in [[stage_in]],
                                  texture2d<float> hdr [[texture(0)]],
                                  texture2d<float> bloom [[texture(1)]],
                                  constant PostUniforms& P [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float3 c = hdr.sample(s, in.uv).rgb;
    float3 b = bloom.sample(s, in.uv).rgb;
    c = c * P.params.x + b * P.params.y;
    // Underwater absorption.
    if (P.misc.w > 0.0) {
        c = mix(c, c * float3(0.25, 0.65, 0.8) + float3(0.0, 0.03, 0.05), P.misc.w);
    }
    c = acesFitted(c);
    // Contrast and saturation.
    float l = dot(c, float3(0.2126, 0.7152, 0.0722));
    c = mix(float3(l), c, P.params.w);
    c = saturate((c - 0.5) * P.misc.z + 0.5);
    c *= P.tint.rgb;
    // Vignette.
    float2 d = in.uv - 0.5;
    float v = 1.0 - dot(d, d) * P.params.z * 1.6;
    c *= saturate(v);
    c += P.flash.rgb;
    // Film grain hides banding in skies.
    float g = hash21(int2(in.position.xy) + int2(int(P.misc.x * 60.0) * 7, 0), 5U) - 0.5;
    c += g * P.misc.y;
    c *= 1.0 - P.tint.w;
    return float4(max(c, 0.0), 1.0);
}
