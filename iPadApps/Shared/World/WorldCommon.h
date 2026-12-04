// Declarations shared by the open-world shaders (Archipel, Refuge).
#pragma once
#include "EngineCommon.h"

struct WorldGenParams {
    uint resolution;
    uint seed;
    float worldSize;
    float cellSize;
    uint style;            // 0 = archipelago, 1 = continent
    float seaFloor;
    float mountainHeight;
    float hillHeight;
    float islandRadius;
    float riverAmount;
    float lakeAmount;
    float pad;
};

struct LitVOut {
    float4 position [[position]];
    float3 worldPos;
    float3 normal;
    float4 color;      // rgb albedo, a emissive
    float foliage;     // 1 for wind-swayed vegetation
    float alpha;
};

struct DepthVOut {
    float4 position [[position]];
};

/// Colour palette and thresholds of a world's ground (Swift twin: TerrainStyle).
struct TerrainStyle {
    float4 sand;
    float4 sandWet;
    float4 grassLush;
    float4 grassDry;
    float4 forestFloor;
    float4 rock;
    float4 rockDark;
    float4 snow;
    float4 params;   // x beach height, y snow line, z snow max slope, w rock slope threshold
    float4 params2;  // x grass density, y flower amount, z autumn tint, w snow from temperature
};

/// Bilinear height lookup that matches the CPU-side WorldData.height(x:z:).
inline float worldHeight(texture2d<float, access::read> hm, float2 xz, float worldSize) {
    uint res = hm.get_width();
    float cell = worldSize / float(res - 1);
    float2 t = clamp(xz / cell, float2(0.0), float2(float(res - 1) - 0.001));
    uint2 i = uint2(floor(t));
    float2 f = t - float2(i);
    float a = hm.read(i).r;
    float b = hm.read(i + uint2(1, 0)).r;
    float c = hm.read(i + uint2(0, 1)).r;
    float d = hm.read(i + uint2(1, 1)).r;
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

/// Normalized texture coordinate of a world position in the per-sample world maps.
inline float2 worldUV(float2 xz, float worldSize, float res) {
    float cell = worldSize / (res - 1.0);
    return (xz / cell + 0.5) / res;
}

inline float3 terrainGrassColor(float4 biome, float2 xz, constant TerrainStyle& S) {
    float3 g = mix(S.grassDry.rgb, S.grassLush.rgb, smoothstep(0.2, 0.75, biome.x));
    float n = vnoise(xz * 0.025, 71U);
    float n2 = vnoise(xz * 0.21, 73U);
    g *= 0.8 + 0.3 * n + 0.12 * n2;
    g = mix(g, S.forestFloor.rgb, biome.z * 0.7);
    // Autumn / dry patches.
    g = mix(g, g * float3(1.35, 1.0, 0.45), S.params2.z * smoothstep(0.4, 0.8, n));
    return g;
}

/// Snow amount at a point (height, slope, temperature and global snow cover).
inline float snowAmount(float h, float slope, float4 biome, float noise, constant TerrainStyle& S, constant FrameUniforms& U) {
    float line = S.params.y + noise * 60.0;
    float byHeight = smoothstep(line - 30.0, line + 25.0, h);
    float byCold = S.params2.w * smoothstep(0.32, 0.18, biome.y + noise * 0.05);
    float s = max(byHeight, byCold);
    s = max(s, U.shadowParams.w * smoothstep(0.0, 3.0, h));
    return s * (1.0 - smoothstep(S.params.z, S.params.z + 0.15, slope));
}
