#include "WorldCommon.h"

// Procedural grass and flowers around the camera, generated entirely in the vertex shader.

struct GrassParams {
    float4 grid;     // xy grid origin cell (world cell index), z spacing (m), w blades per side
    float4 params;   // x radius, y height scale, z density, w flower amount
};

constant uint kBladeIndex[15] = {0, 1, 2, 1, 3, 2, 2, 3, 4, 3, 5, 4, 4, 5, 6};

vertex LitVOut grassVertex(uint vertexID [[vertex_id]],
                             constant FrameUniforms& U [[buffer(0)]],
                             constant GrassParams& G [[buffer(1)]],
                             constant TerrainStyle& S [[buffer(2)]],
                             texture2d<float, access::read> heightTex [[texture(0)]],
                             texture2d<float> biomeTex [[texture(1)]],
                             texture2d<float> normalTex [[texture(2)]]) {
    constexpr sampler lin(filter::linear, address::clamp_to_edge);
    uint iid = vertexID / 15;
    uint vid = kBladeIndex[vertexID % 15];
    LitVOut o;
    o.foliage = 1.0;
    o.alpha = 1.0;
    uint n = uint(G.grid.w);
    int2 cell = int2(G.grid.xy) + int2(int(iid % n), int(iid / n));
    float spacing = G.grid.z;
    float r0 = hash21(cell, 11U), r1 = hash21(cell, 12U), r2 = hash21(cell, 13U), r3 = hash21(cell, 14U);
    float2 xz = (float2(cell) + float2(r0, r1)) * spacing;
    float worldSize = U.fogParams.w;
    float dist = length(xz - U.cameraPos.xz);
    float fade = 1.0 - smoothstep(G.params.x * 0.55, G.params.x, dist);

    float2 uv = worldUV(xz, worldSize, float(normalTex.get_width()));
    float4 biome = biomeTex.sample(lin, uv, level(0));
    float3 tn = normalize(normalTex.sample(lin, uv, level(0)).xyz * 2.0 - 1.0);
    float h = worldHeight(heightTex, xz, worldSize);
    float slope = 1.0 - tn.y;
    float nMid = vnoise(xz * 0.08, 5U);
    float beach = 1.0 - smoothstep(S.params.x + 0.3, S.params.x + 2.5, h + (nMid - 0.5) * 2.2);
    float rock = smoothstep(S.params.w - 0.12, S.params.w - 0.02, slope);
    float snow = snowAmount(h, slope, biome, vnoise(xz * 0.012, 3U) - 0.5, S, U);
    float patchy = smoothstep(0.25, 0.55, vnoise(xz * 0.15, 19U) + biome.x * 0.35);
    float mask = (1.0 - beach) * (1.0 - rock) * (1.0 - snow) * patchy * (1.0 - biome.z * 0.45);
    bool visible = fade > 0.01 && mask > 0.05 && r2 < G.params.z * mask && h > U.fogParams.z + 0.4;
    if (!visible || !all(xz > 0.0) || !all(xz < worldSize)) {
        o.position = float4(0.0, 0.0, -10.0, 1.0);
        o.worldPos = float3(0.0);
        o.normal = float3(0, 1, 0);
        o.color = float4(0.0);
        return o;
    }

    bool flower = r3 < G.params.w * (1.0 - biome.z) * smoothstep(0.3, 0.7, biome.x);
    float height = (0.28 + r2 * 0.55) * G.params.y * (0.6 + biome.x * 0.6) * fade;
    if (flower) height *= 1.25;
    float width = (flower ? 0.05 : 0.07) * (0.7 + r0 * 0.6);
    float yaw = r3 * 6.2831853;
    float3 right = float3(cos(yaw), 0.0, sin(yaw));

    uint seg = min(vid / 2, 3u);
    float t = float(seg) / 3.0;
    float side = (vid == 6) ? 0.5 : float(vid & 1u);
    if (vid == 6) t = 1.0;

    // Wind and player push.
    float gust = 0.5 + 0.5 * sin(U.cameraPos.w * 1.7 + xz.x * 0.21 + xz.y * 0.13) * vnoise(xz * 0.05 + U.cameraPos.w * 0.3, 23U);
    float2 bend = U.wind.xy * U.wind.z * (0.15 + gust * 0.35);
    float2 away = xz - U.playerPos.xz;
    float pd = length(away);
    float push = (1.0 - smoothstep(0.0, U.playerPos.w, pd)) * step(abs(U.playerPos.y - h), 2.0);
    if (pd > 1e-3) bend += away / pd * push * 0.9;
    float3 base = float3(xz.x, h, xz.y);
    float3 p = base + right * (side - 0.5) * width * (1.0 - t) * 2.0 + float3(0.0, height * t, 0.0);
    p.xz += bend * height * t * t;
    p.y -= length(bend) * height * t * t * 0.3;

    float3 g = terrainGrassColor(biome, xz, S);
    float3 col = mix(g * 0.55, g * 1.25 + float3(0.04, 0.05, 0.0), t);
    if (flower && t > 0.6) {
        float k = hash21(cell, 15U);
        float3 petals = k < 0.33 ? float3(0.95, 0.85, 0.2) : (k < 0.66 ? float3(0.95, 0.95, 0.95) : float3(0.65, 0.35, 0.85));
        col = petals;
    }
    o.worldPos = p;
    o.position = U.viewProj * float4(p, 1.0);
    o.normal = normalize(tn + float3(0.0, 0.6, 0.0));
    o.color = float4(col, 0.0);
    return o;
}
