// Shared Metal declarations for the 3D games (Archipel, Refuge, Astral).
// Structs must stay in sync with their Swift twins.
#pragma once
#include <metal_stdlib>
using namespace metal;

struct FrameUniforms {
    float4x4 viewProj;
    float4x4 view;
    float4x4 proj;
    float4x4 invViewProj;
    float4x4 shadowViewProj0;
    float4x4 shadowViewProj1;
    float4 cameraPos;      // xyz camera, w time (s)
    float4 sunDir;         // xyz towards the sun, w night factor (0 day .. 1 night)
    float4 moonDir;        // xyz towards the moon, w moon brightness
    float4 lightDir;       // main directional light (sun or moon), w shadows enabled
    float4 lightColor;     // rgb irradiance, w exposure
    float4 ambientTop;     // rgb sky ambient, w cloud coverage
    float4 ambientBottom;  // rgb bounce ambient, w rain
    float4 fogParams;      // x density, y height falloff, z water level, w world size (m)
    float4 viewport;       // width, height, 1/width, 1/height
    float4 wind;           // xy direction, z strength, w time of day (0..1)
    float4 playerPos;      // xyz player, w grass push radius
    float4 shadowParams;   // x cascade0 radius, y cascade1 radius, z unused, w snow cover
    float4 cameraForward;  // xyz, w unused
};

struct MeshVertex {
    float3 position;
    float3 normal;
    float4 color;          // a = emissive
};

struct PropInstance {
    float4 posScale;       // xyz position, w uniform scale
    float4 params;         // x yaw, y tint variation (-1..1), z wind sway, w emissive boost
};

struct ObjectInstance {
    float4x4 model;
    float4 tint;           // rgb multiplier, a emissive boost
    float4 extra;          // x wind sway, y wetness, z alpha, w unused
};

// ---------------------------------------------------------------- hashing & noise

inline uint eh_hash(uint x) {
    x ^= x >> 16; x *= 0x7feb352dU;
    x ^= x >> 15; x *= 0x846ca68bU;
    x ^= x >> 16;
    return x;
}

inline float hash21(int2 p, uint seed) {
    uint h = eh_hash(uint(p.x) * 1597334677U ^ eh_hash(uint(p.y) * 3812015801U + seed));
    return float(h >> 8) * (1.0 / 16777216.0);
}

inline float hash11(uint x, uint seed) {
    return float(eh_hash(x * 747796405U + seed) >> 8) * (1.0 / 16777216.0);
}

inline float2 gradDir(int2 p, uint seed) {
    float a = hash21(p, seed) * 6.2831853;
    return float2(cos(a), sin(a));
}

/// Gradient noise, roughly in [-1, 1].
inline float gnoise(float2 p, uint seed) {
    float2 i = floor(p);
    float2 f = p - i;
    int2 ii = int2(i);
    float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float a = dot(gradDir(ii, seed), f);
    float b = dot(gradDir(ii + int2(1, 0), seed), f - float2(1, 0));
    float c = dot(gradDir(ii + int2(0, 1), seed), f - float2(0, 1));
    float d = dot(gradDir(ii + int2(1, 1), seed), f - float2(1, 1));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y) * 1.4142;
}

/// Value noise in [0, 1].
inline float vnoise(float2 p, uint seed) {
    float2 i = floor(p);
    float2 f = p - i;
    int2 ii = int2(i);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(ii, seed), b = hash21(ii + int2(1, 0), seed);
    float c = hash21(ii + int2(0, 1), seed), d = hash21(ii + int2(1, 1), seed);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

/// Fractal gradient noise, roughly in [-1, 1].
inline float fbm(float2 p, int octaves, uint seed) {
    float sum = 0.0, amp = 0.5, norm = 0.0;
    const float2x2 rot = float2x2(float2(0.8, 0.6), float2(-0.6, 0.8));
    for (int i = 0; i < octaves; i++) {
        sum += amp * gnoise(p, seed + uint(i) * 1013U);
        norm += amp;
        p = rot * p * 2.03 + float2(17.1, 9.7);
        amp *= 0.5;
    }
    return sum / norm;
}

/// Ridged multifractal in [0, 1] (sharp mountain crests).
inline float ridged(float2 p, int octaves, uint seed) {
    float sum = 0.0, amp = 0.5, norm = 0.0, prev = 1.0;
    const float2x2 rot = float2x2(float2(0.8, 0.6), float2(-0.6, 0.8));
    for (int i = 0; i < octaves; i++) {
        float n = 1.0 - abs(gnoise(p, seed + uint(i) * 7919U));
        n = n * n;
        sum += n * amp * prev;
        norm += amp;
        prev = n;
        p = rot * p * 2.1 + float2(3.3, 41.7);
        amp *= 0.5;
    }
    return sum / norm;
}

// ---------------------------------------------------------------- sky helpers

/// Direction -> UV in the sky-view LUT (longitude, non-linear latitude).
inline float2 skyLutUV(float3 dir) {
    float az = atan2(dir.z, dir.x);
    float u = az * (0.5 / M_PI_F) + 0.5;
    float el = asin(clamp(dir.y, -1.0, 1.0));
    float v = 0.5 + 0.5 * sign(el) * sqrt(abs(el) / (M_PI_F * 0.5));
    return float2(u, 1.0 - v);
}

inline float3 skyLutDir(float2 uv) {
    float az = (uv.x - 0.5) * 2.0 * M_PI_F;
    float v = 1.0 - uv.y;
    float t = (v - 0.5) * 2.0;
    float el = sign(t) * t * t * (M_PI_F * 0.5);
    return float3(cos(el) * cos(az), sin(el), cos(el) * sin(az));
}

inline float3 skyRadiance(texture2d<float> lut, float3 dir) {
    constexpr sampler s(filter::linear, s_address::repeat, t_address::clamp_to_edge);
    return lut.sample(s, skyLutUV(dir)).rgb;
}

/// Cloud density (0..1) of the shared cloud layer above a world position.
inline float cloudDensity(float2 xz, constant FrameUniforms& U) {
    float coverage = U.ambientTop.w;
    float2 p = xz / 2600.0 + U.wind.xy * U.cameraPos.w * 0.0035;
    float n = fbm(p, 5, 911U) * 0.5 + 0.5;
    float shape = fbm(p * 0.27 + 5.0, 3, 377U) * 0.5 + 0.5;
    n = n * 0.75 + shape * 0.35;
    return smoothstep(1.0 - coverage, 1.0 - coverage + 0.28, n);
}

inline float cloudShadow(float3 wp, constant FrameUniforms& U) {
    float3 L = U.sunDir.xyz;
    if (L.y < 0.03 || U.ambientTop.w < 0.01) return 1.0;
    float t = (1800.0 - wp.y) / L.y;
    float d = cloudDensity(wp.xz + L.xz * t, U);
    return 1.0 - d * 0.7;
}

// ---------------------------------------------------------------- lighting

inline float3 ambientLight(float3 N, constant FrameUniforms& U) {
    return mix(U.ambientBottom.rgb, U.ambientTop.rgb, saturate(N.y * 0.5 + 0.5));
}

inline float shadowPCF(depth2d<float> sm, float3 sc) {
    constexpr sampler cmp(coord::normalized, filter::linear, address::clamp_to_edge, compare_func::less_equal);
    float texel = 1.0 / float(sm.get_width());
    float s = 0.0;
    s += sm.sample_compare(cmp, sc.xy + float2(-0.75, -0.75) * texel, sc.z);
    s += sm.sample_compare(cmp, sc.xy + float2(0.75, -0.75) * texel, sc.z);
    s += sm.sample_compare(cmp, sc.xy + float2(-0.75, 0.75) * texel, sc.z);
    s += sm.sample_compare(cmp, sc.xy + float2(0.75, 0.75) * texel, sc.z);
    return s * 0.25;
}

/// Two-cascade sun shadow lookup with normal-offset bias.
inline float sampleShadows(float3 wp, float3 N, constant FrameUniforms& U, depth2d<float> sm0, depth2d<float> sm1) {
    if (U.lightDir.w < 0.5) return 1.0;
    float ndl = abs(dot(N, U.lightDir.xyz));
    float3 p0 = wp + N * (0.06 + 0.18 * (1.0 - ndl));
    float4 c0 = U.shadowViewProj0 * float4(p0, 1.0);
    float2 uv0 = c0.xy * float2(0.5, -0.5) + 0.5;
    if (all(uv0 > 0.02) && all(uv0 < 0.98) && c0.z > 0.0 && c0.z < 1.0) {
        return shadowPCF(sm0, float3(uv0, c0.z - 0.0004));
    }
    float3 p1 = wp + N * (0.4 + 1.2 * (1.0 - ndl));
    float4 c1 = U.shadowViewProj1 * float4(p1, 1.0);
    float2 uv1 = c1.xy * float2(0.5, -0.5) + 0.5;
    if (all(uv1 > 0.0) && all(uv1 < 1.0) && c1.z > 0.0 && c1.z < 1.0) {
        float s = shadowPCF(sm1, float3(uv1, c1.z - 0.0006));
        float2 edge = min(uv1, 1.0 - uv1);
        float fade = smoothstep(0.0, 0.08, min(edge.x, edge.y));
        return mix(1.0, s, fade);
    }
    return 1.0;
}

/// Exponential height fog that takes its colour from the sky (aerial perspective).
inline float3 applyFog(float3 color, float3 wp, constant FrameUniforms& U, texture2d<float> skyLut) {
    float3 d = wp - U.cameraPos.xyz;
    float dist = length(d);
    float3 dir = d / max(dist, 0.001);
    float falloff = U.fogParams.y;
    float density = U.fogParams.x * (1.0 + U.ambientBottom.w * 3.0);
    float camH = max(U.cameraPos.y, 0.0);
    float t = falloff * d.y;
    float k = (abs(t) > 1e-3) ? (1.0 - exp(-t)) / t : 1.0;
    float integral = density * exp(-falloff * camH) * dist * k;
    float fog = 1.0 - exp(-max(integral, 0.0));
    float3 fdir = normalize(float3(dir.x, max(dir.y, 0.03), dir.z));
    float3 fogColor = skyRadiance(skyLut, fdir);
    float mu = max(dot(dir, U.sunDir.xyz), 0.0);
    fogColor += U.lightColor.rgb * pow(mu, 10.0) * 0.06 * (1.0 - U.sunDir.w);
    float grey = dot(fogColor, float3(0.3, 0.5, 0.2));
    fogColor = mix(fogColor, float3(grey), U.ambientBottom.w * 0.6);
    return mix(color, fogColor, saturate(fog));
}

inline float3 rotateY(float3 v, float a) {
    float c = cos(a), s = sin(a);
    return float3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z);
}

inline float2 fullscreenPos(uint vid) {
    return float2(float((vid << 1) & 2), float(vid & 2)) * 2.0 - 1.0;
}
