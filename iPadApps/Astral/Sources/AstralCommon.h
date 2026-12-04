// Metal declarations shared by Astral's shaders. Each struct has a Swift twin in SpaceTypes.swift.
#pragma once
#include "EngineCommon.h"

/// Per-frame uniforms. Everything is camera-relative: the camera sits at the origin.
struct SpaceUniforms {
    float4x4 viewProj;
    float4x4 invViewProj;
    float4 starPos;      // xyz star (or black hole), w star radius
    float4 starColor;    // rgb light reaching objects, w time (s)
    float4 ambient;      // rgb ambient light, w angular size of a pixel (rad)
    float4 nebulaA;      // rgb, w unused
    float4 nebulaB;      // rgb, w unused
    float4 shadow0;      // xyz centre, w radius of a body that can shadow objects
    float4 shadow1;
    float4 hole;         // xyz black hole, w Schwarzschild radius (0 = no hole)
    float4 holeDisk;     // xyz accretion disk normal, w outer radius (Schwarzschild radii)
    float4 cameraFwd;    // xyz forward, w unused
    float4 dust;         // xyz camera position modulo the dust cell, w streak time (s)
    float4 dustVel;      // xyz camera velocity (m/s), w dust brightness
};

/// One planet, moon or star (also used for its atmosphere shell and ring).
struct PlanetParams {
    float4x4 model;      // translation (camera-relative) * rotation * scale
    float4x4 rotation;   // rotation only (object to world)
    float4 center;       // xyz camera-relative centre, w radius (m)
    float4 atmo;         // rgb scattering colour, w thickness (fraction of radius)
    float4 glow;         // rgb night lights / lava / star colour, w strength
    float4 params;       // x sea level, y cloud angle, z kind, w ocean specular
    float4 ring;         // x inner, y outer (planet radii), z opacity, w seed
    float4 ringColor;    // rgb, w unused
    float4 detail;       // x relief, y detail frequency, z cloud opacity, w cube face size
    float4 cloudColor;   // rgb, w unused
};

/// Camera-facing quad: dot, streak, ring or corona (additive).
struct SpriteInstance {
    float4 posSize;      // xyz camera-relative position, w half size (m)
    float4 color;        // rgb, a intensity
    float4 axis;         // xyz stretch vector (m), w shape
};

/// Parameters of the cube-map bakes (planet surfaces and the nebula sky).
struct BakeParams {
    float4 c0;
    float4 c1;
    float4 c2;
    float4 c3;
    float4 p;            // x kind, y seed, z sea level / nebula strength, w cloud cover / galaxy strength
    float4 q;            // x face size, y polar ice, z glow density, w craters
};

// ---------------------------------------------------------------- 3D noise

inline float hash31(int3 p, uint seed) {
    uint h = eh_hash(uint(p.x) * 1597334677U ^ eh_hash(uint(p.y) * 3812015801U ^ eh_hash(uint(p.z) * 2798796415U + seed)));
    return float(h >> 8) * (1.0 / 16777216.0);
}

/// Value noise in [0, 1].
inline float vnoise3(float3 p, uint seed) {
    float3 i = floor(p);
    float3 f = p - i;
    int3 c = int3(i);
    float3 u = f * f * (3.0 - 2.0 * f);
    float a = hash31(c, seed);
    float b = hash31(c + int3(1, 0, 0), seed);
    float d = hash31(c + int3(0, 1, 0), seed);
    float e = hash31(c + int3(1, 1, 0), seed);
    float g = hash31(c + int3(0, 0, 1), seed);
    float h = hash31(c + int3(1, 0, 1), seed);
    float k = hash31(c + int3(0, 1, 1), seed);
    float l = hash31(c + int3(1, 1, 1), seed);
    return mix(mix(mix(a, b, u.x), mix(d, e, u.x), u.y), mix(mix(g, h, u.x), mix(k, l, u.x), u.y), u.z);
}

/// Fractal value noise in [0, 1].
inline float fbm3(float3 p, int octaves, uint seed) {
    const float3x3 rot = float3x3(float3(0.00, 0.80, 0.60), float3(-0.80, 0.36, -0.48), float3(-0.60, -0.48, 0.64));
    float sum = 0.0, amp = 0.5, norm = 0.0;
    for (int i = 0; i < octaves; i++) {
        sum += amp * vnoise3(p, seed + uint(i) * 131U);
        norm += amp;
        p = rot * p * 2.03 + float3(1.7, 9.2, 3.1);
        amp *= 0.5;
    }
    return sum / norm;
}

/// Ridged noise in [0, 1]: thin bright crests along the zero lines of the noise.
inline float ridged3(float3 p, int octaves, uint seed) {
    const float3x3 rot = float3x3(float3(0.00, 0.80, 0.60), float3(-0.80, 0.36, -0.48), float3(-0.60, -0.48, 0.64));
    float sum = 0.0, amp = 0.5, norm = 0.0, prev = 1.0;
    for (int i = 0; i < octaves; i++) {
        float n = 1.0 - abs(vnoise3(p, seed + uint(i) * 977U) * 2.0 - 1.0);
        n = n * n;
        sum += n * amp * prev;
        norm += amp;
        prev = n;
        p = rot * p * 2.1 + float3(3.3, 41.7, 8.9);
        amp *= 0.5;
    }
    return sum / norm;
}

/// Direction of a texel of a cube map face (Metal face order +X, -X, +Y, -Y, +Z, -Z).
inline float3 cubeDir(uint3 gid, float size) {
    float2 uv = (float2(gid.xy) + 0.5) / size * 2.0 - 1.0;
    float u = uv.x, v = uv.y;
    float3 d;
    switch (gid.z) {
        case 0: d = float3(1.0, -v, -u); break;
        case 1: d = float3(-1.0, -v, u); break;
        case 2: d = float3(u, 1.0, v); break;
        case 3: d = float3(u, -1.0, -v); break;
        case 4: d = float3(u, -v, 1.0); break;
        default: d = float3(-u, -v, -1.0); break;
    }
    return normalize(d);
}

/// Soft shadow of a sphere (xyz centre, w radius) on point p lit from direction L.
inline float sphereShadow(float3 p, float3 L, float4 s) {
    if (s.w <= 0.0) return 1.0;
    float3 oc = s.xyz - p;
    float t = dot(oc, L);
    if (t <= 0.0) return 1.0;
    float d = sqrt(max(dot(oc, oc) - t * t, 0.0));
    return smoothstep(s.w * 0.97, s.w * 1.04, d);
}
