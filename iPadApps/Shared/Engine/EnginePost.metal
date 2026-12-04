#include "EngineCommon.h"

// HDR post-processing: bloom chain (compute) and final composite (tone mapping).

struct PostUniforms {
    float4 params;   // x exposure, y bloom strength, z vignette, w saturation
    float4 tint;     // rgb multiply, w fade to black (0..1)
    float4 flash;    // rgb added after tone mapping, w unused
    float4 misc;     // x time, y grain, z contrast, w underwater (0..1)
    float4 rays;     // xy light position (uv), z light shafts strength, w aspect ratio
    float4 rayColor; // rgb light colour, w lens flare strength
    float4 grade;    // x vibrance, y sharpen, z chromatic aberration, w split toning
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

// Light shafts: sky pixels around the sun, blurred radially towards it (two passes ≈ 576 taps).
kernel void godRayMask(texture2d<float> hdr [[texture(0)]],
                       depth2d<float> depth [[texture(1)]],
                       texture2d<float, access::write> dst [[texture(2)]],
                       constant PostUniforms& P [[buffer(0)]],
                       constant float4& opts [[buffer(1)]],
                       uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    constexpr sampler sn(filter::nearest, address::clamp_to_edge);
    float2 size = float2(dst.get_width(), dst.get_height());
    float2 uv = (float2(gid) + 0.5) / size;
    float3 c = hdr.sample(s, uv, level(0)).rgb * P.params.x;
    float sky;
    if (opts.x > 0.5) {
        // Reversed depth: the sky never writes depth, so it stays at the clear value 0.
        float2 o = 0.25 / size;
        sky = 0.0;
        sky += depth.sample(sn, uv + float2(-o.x, -o.y)) <= 0.0 ? 0.25 : 0.0;
        sky += depth.sample(sn, uv + float2(o.x, -o.y)) <= 0.0 ? 0.25 : 0.0;
        sky += depth.sample(sn, uv + float2(-o.x, o.y)) <= 0.0 ? 0.25 : 0.0;
        sky += depth.sample(sn, uv + float2(o.x, o.y)) <= 0.0 ? 0.25 : 0.0;
    } else {
        float l = dot(c, float3(0.2126, 0.7152, 0.0722));
        sky = smoothstep(0.8, 2.2, l);
    }
    float2 d = (uv - P.rays.xy) * float2(P.rays.w, 1.0);
    float focus = exp(-dot(d, d) * 3.0);
    c = min(c, float3(6.0)) * sky * focus;
    dst.write(float4(c, sky), gid);
}

kernel void godRayBlur(texture2d<float> src [[texture(0)]],
                       texture2d<float, access::write> dst [[texture(1)]],
                       constant PostUniforms& P [[buffer(0)]],
                       constant float4& opts [[buffer(1)]],
                       uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 uv = (float2(gid) + 0.5) / float2(dst.get_width(), dst.get_height());
    float2 delta = (P.rays.xy - uv) * opts.x;
    float4 acc = float4(0.0);
    float w = 1.0, wsum = 0.0;
    float2 p = uv;
    for (int i = 0; i < 24; i++) {
        acc += src.sample(s, p, level(0)) * w;
        wsum += w;
        w *= opts.y;
        p += delta;
    }
    dst.write(acc / wsum, gid);
}

constant float kGhostPos[6] = { 0.35, 0.62, 0.9, 1.22, 1.55, 1.95 };
constant float kGhostSize[6] = { 0.035, 0.018, 0.07, 0.03, 0.11, 0.05 };
constant float3 kGhostColor[6] = {
    float3(1.0, 0.75, 0.4), float3(0.4, 1.0, 0.6), float3(0.5, 0.6, 1.0),
    float3(1.0, 0.5, 0.8), float3(0.45, 0.75, 1.0), float3(1.0, 0.9, 0.5)
};

inline float3 lensFlare(float2 uv, constant PostUniforms& P) {
    float aspect = P.rays.w;
    float2 sun = P.rays.xy;
    float2 toCenter = float2(0.5) - sun;
    float3 f = float3(0.0);
    for (int i = 0; i < 6; i++) {
        float2 pos = sun + toCenter * kGhostPos[i] * 2.0;
        float r = length((uv - pos) * float2(aspect, 1.0));
        float disc = smoothstep(kGhostSize[i], kGhostSize[i] * 0.55, r);
        float rim = smoothstep(kGhostSize[i] * 0.7, kGhostSize[i], r) * disc;
        f += kGhostColor[i] * (disc * 0.05 + rim * 0.06);
    }
    float2 ds = (uv - sun) * float2(aspect, 1.0);
    float dist = length(ds);
    // Rainbow halo ring.
    float rq = (dist - 0.32) * 22.0;
    float ring = exp(-rq * rq);
    f += float3(0.9 + 0.3 * sin(dist * 60.0), 0.8, 1.0 - 0.3 * sin(dist * 60.0)) * ring * 0.035;
    // Anamorphic streak and glare.
    f += float3(0.55, 0.75, 1.0) * exp(-abs(ds.y) * 110.0) * exp(-abs(ds.x) * 3.0) * 0.22;
    f += float3(1.0, 0.85, 0.65) * exp(-dist * 9.0) * 0.18;
    return f;
}

inline float3 acesFitted(float3 x) {
    return saturate((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14));
}

fragment float4 compositeFragment(PostVOut in [[stage_in]],
                                  texture2d<float> hdr [[texture(0)]],
                                  texture2d<float> bloom [[texture(1)]],
                                  texture2d<float> rays [[texture(2)]],
                                  constant PostUniforms& P [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 uv = in.uv;
    float3 c = hdr.sample(s, uv).rgb;
    // Subtle chromatic aberration towards the edges.
    if (P.grade.z > 0.0) {
        float2 dir = uv - 0.5;
        float k = P.grade.z * dot(dir, dir) * 4.0;
        c.r = hdr.sample(s, uv - dir * k).r;
        c.b = hdr.sample(s, uv + dir * k).b;
    }
    // Contrast-adaptive sharpening (restores crispness lost to upscaling).
    if (P.grade.y > 0.0) {
        float2 px = 1.0 / float2(hdr.get_width(), hdr.get_height());
        float3 n = hdr.sample(s, uv + float2(px.x, 0)).rgb + hdr.sample(s, uv - float2(px.x, 0)).rgb
                 + hdr.sample(s, uv + float2(0, px.y)).rgb + hdr.sample(s, uv - float2(0, px.y)).rgb;
        float3 blur = n * 0.25;
        float3 limit = (blur + 0.02) * 0.35;
        float3 detail = clamp(c - blur, -limit, limit);
        c = max(c + detail * P.grade.y * 1.6, 0.0);
    }
    float3 b = bloom.sample(s, uv).rgb;
    c = c * P.params.x + b * P.params.y;
    if (P.rays.z > 0.0) {
        c += rays.sample(s, uv).rgb * P.rays.z * P.rayColor.rgb;
    }
    // Underwater absorption.
    if (P.misc.w > 0.0) {
        c = mix(c, c * float3(0.25, 0.65, 0.8) + float3(0.0, 0.03, 0.05), P.misc.w);
    }
    c = acesFitted(c);
    // Grading: saturation, vibrance (boosts muted colours most), split toning, contrast.
    float l = dot(c, float3(0.2126, 0.7152, 0.0722));
    c = mix(float3(l), c, P.params.w);
    float mx = max(c.r, max(c.g, c.b)), mn = min(c.r, min(c.g, c.b));
    c = mix(float3(l), c, 1.0 + P.grade.x * (1.0 - saturate(mx - mn)));
    float3 toneTint = mix(float3(0.93, 0.98, 1.08), float3(1.06, 1.0, 0.9), smoothstep(0.15, 0.75, l));
    c *= mix(float3(1.0), toneTint, P.grade.w);
    c = saturate((c - 0.5) * P.misc.z + 0.5);
    c *= P.tint.rgb;
    // Lens flare (after tone mapping, scaled by how visible the sun is).
    if (P.rayColor.w > 0.0) {
        float vis = rays.sample(s, P.rays.xy).a;
        c += lensFlare(uv, P) * P.rayColor.w * vis * normalize(P.rayColor.rgb + 0.001) * 1.4;
    }
    // Vignette.
    float2 d = uv - 0.5;
    float v = 1.0 - dot(d, d) * P.params.z * 1.6;
    c *= saturate(v);
    c += P.flash.rgb;
    // Film grain hides banding in skies.
    float g = hash21(int2(in.position.xy) + int2(int(P.misc.x * 60.0) * 7, 0), 5U) - 0.5;
    c += g * P.misc.y;
    c *= 1.0 - P.tint.w;
    return float4(max(c, 0.0), 1.0);
}
