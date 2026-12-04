#include "WorldCommon.h"

// World generation on the GPU: heights + biome maps, normals and terrain horizon shadows.

inline float landMaskArchipelago(float2 n, float2 w, constant WorldGenParams& P, thread float& mainIsland) {
    float2 c = n - 0.5;
    float2 q = c + w * 0.09;
    float d = length(q * float2(1.0, 1.15)) + fbm(n * 7.0, 4, P.seed + 3U) * 0.05;
    float main = smoothstep(P.islandRadius, P.islandRadius * 0.3, d);
    float isl = 0.0;
    for (uint i = 0; i < 11; i++) {
        float2 ic = float2(hash11(i, P.seed + 10U), hash11(i, P.seed + 11U)) * 0.8 + 0.1;
        float r = 0.03 + hash11(i, P.seed + 12U) * 0.055;
        float dd = length(n - ic) + fbm(n * 14.0 + float2(float(i)), 3, P.seed + 20U + i) * 0.018;
        isl = max(isl, smoothstep(r, r * 0.25, dd));
    }
    mainIsland = main;
    float border = smoothstep(0.5, 0.43, max(abs(c.x), abs(c.y)));
    return max(main, isl) * border;
}

inline float landMaskContinent(float2 n, float2 w, constant WorldGenParams& P) {
    // Ocean along the southern edge, land elsewhere; the other edges become mountains.
    float coast = smoothstep(0.07, 0.17, n.y + w.x * 0.05 + fbm(n * 5.0, 4, P.seed + 5U) * 0.035);
    // A few inland seas.
    float sea = smoothstep(0.62, 0.72, fbm(n * 2.3 + 4.0, 4, P.seed + 6U) * 0.5 + 0.5) * smoothstep(0.25, 0.4, n.y);
    return coast * (1.0 - sea * 0.9);
}

kernel void worldGenerate(constant WorldGenParams& P [[buffer(0)]],
                          device float* heights [[buffer(1)]],
                          device uchar4* biomes [[buffer(2)]],
                          texture2d<float, access::write> heightTex [[texture(0)]],
                          texture2d<float, access::write> biomeTex [[texture(1)]],
                          uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= P.resolution || gid.y >= P.resolution) return;
    float2 world = float2(gid) * P.cellSize;
    float2 n = world / P.worldSize;
    float2 c = n - 0.5;
    float2 w = float2(fbm(n * 3.0, 4, P.seed + 1U), fbm(n * 3.0 + 7.3, 4, P.seed + 2U));

    float mainIsland = 0.0;
    float land = P.style == 0 ? landMaskArchipelago(n, w, P, mainIsland) : landMaskContinent(n, w, P);
    if (P.style == 1) mainIsland = land;

    float hills = fbm(n * 9.0 + w * 2.0, 6, P.seed + 30U) * 0.5 + 0.5;
    float detail = fbm(n * 60.0, 4, P.seed + 33U);
    float mountainMask = smoothstep(0.45, 0.78, fbm(n * 2.2 + w, 3, P.seed + 31U) * 0.5 + 0.5 + mainIsland * 0.22);
    if (P.style == 1) {
        // Northern ranges and mountain walls on the east, west and north borders.
        mountainMask = max(mountainMask, smoothstep(0.55, 0.95, n.y + w.y * 0.1));
        float edge = max(abs(c.x), c.y);
        mountainMask = max(mountainMask, smoothstep(0.38, 0.47, edge));
    }
    float mtn = ridged(n * 5.5 + w * 1.6, 8, P.seed + 32U);

    float h = land * (3.0 + hills * P.hillHeight + detail * 4.0);
    h += pow(land, 1.4) * mountainMask * pow(mtn, 1.55) * P.mountainHeight;
    if (P.style == 1) {
        float edge = max(abs(c.x), c.y);
        h += smoothstep(0.42, 0.5, edge) * 650.0 * land;
    }

    // Gentle plateaus: terrace mid altitudes a little.
    float terr = floor(h / 40.0) * 40.0;
    h = mix(h, terr + smoothstep(0.0, 40.0, h - terr) * 40.0, 0.25 * smoothstep(60.0, 200.0, h));

    // Lakes in low hollows.
    float lake = smoothstep(0.3, 0.18, fbm(n * 6.0 + 9.0, 4, P.seed + 41U) * 0.5 + 0.5) * mainIsland * (1.0 - mountainMask);
    h -= lake * P.lakeAmount;

    // Rivers: meandering zero-crossings of a noise field, carved down to sea level in the lowlands.
    float rn = fbm(n * 3.2 + w * 0.6, 5, P.seed + 40U);
    float river = 1.0 - smoothstep(0.004, 0.03, abs(rn));
    float lowland = smoothstep(170.0, 50.0, h);
    float riverAmt = river * lowland * land * P.riverAmount;
    h = mix(h, min(h, -1.6), riverAmt);

    // Sea floor.
    h -= (1.0 - land) * P.seaFloor;

    // Biomes.
    float moisture = saturate(fbm(n * 4.0 + 13.0, 4, P.seed + 50U) * 0.6 + 0.5 + river * 0.25 + lake * 0.2);
    float temperature = saturate(0.75 - max(h, 0.0) / 1300.0 + fbm(n * 3.0 + 21.0, 3, P.seed + 51U) * 0.12
                                  - (P.style == 1 ? n.y * 0.55 : 0.0));
    float forestNoise = fbm(n * 18.0 + w * 3.0, 4, P.seed + 52U) * 0.5 + 0.5;
    float forest = smoothstep(0.42, 0.62, moisture * 0.65 + forestNoise * 0.55)
                 * smoothstep(2.0, 6.0, h) * (1.0 - smoothstep(380.0, 560.0, h));
    float variation = vnoise(n * 80.0, P.seed + 53U);

    uint idx = gid.y * P.resolution + gid.x;
    heights[idx] = h;
    uchar4 b = uchar4(uchar(moisture * 255.0), uchar(temperature * 255.0), uchar(forest * 255.0), uchar(variation * 255.0));
    biomes[idx] = b;
    heightTex.write(float4(h, 0, 0, 0), gid);
    biomeTex.write(float4(moisture, temperature, forest, variation), gid);
}

kernel void worldNormals(texture2d<float, access::read> heightTex [[texture(0)]],
                         texture2d<float, access::write> normalTex [[texture(1)]],
                         constant float& cellSize [[buffer(0)]],
                         uint2 gid [[thread_position_in_grid]]) {
    uint res = heightTex.get_width();
    if (gid.x >= res || gid.y >= res) return;
    int2 p = int2(gid);
    int m = int(res) - 1;
    float hl = heightTex.read(uint2(clamp(p + int2(-1, 0), int2(0), int2(m)))).r;
    float hr = heightTex.read(uint2(clamp(p + int2(1, 0), int2(0), int2(m)))).r;
    float hd = heightTex.read(uint2(clamp(p + int2(0, -1), int2(0), int2(m)))).r;
    float hu = heightTex.read(uint2(clamp(p + int2(0, 1), int2(0), int2(m)))).r;
    float h = heightTex.read(gid).r;
    float3 nrm = normalize(float3(hl - hr, 2.0 * cellSize, hd - hu));
    // Cheap ambient occlusion from local concavity over a wider footprint.
    float avg = 0.0;
    for (int k = 0; k < 8; k++) {
        float a = float(k) * 0.785398;
        int2 o = int2(round(float2(cos(a), sin(a)) * 4.0));
        avg += heightTex.read(uint2(clamp(p + o, int2(0), int2(m)))).r;
    }
    avg /= 8.0;
    float ao = saturate(1.0 - max(avg - h, 0.0) / (cellSize * 3.0) * 0.5);
    normalTex.write(float4(nrm * 0.5 + 0.5, ao), gid);
}

/// Soft terrain self-shadowing towards the sun, at reduced resolution.
kernel void worldHorizonShadow(texture2d<float, access::read> heightTex [[texture(0)]],
                               texture2d<float, access::write> shadowTex [[texture(1)]],
                               constant float4& sun [[buffer(0)]],      // xyz sun dir, w world size
                               uint2 gid [[thread_position_in_grid]]) {
    uint sres = shadowTex.get_width();
    if (gid.x >= sres || gid.y >= shadowTex.get_height()) return;
    float worldSize = sun.w;
    float2 xz = (float2(gid) + 0.5) / float(sres) * worldSize;
    float h0 = worldHeight(heightTex, xz, worldSize) + 1.0;
    float3 L = sun.xyz;
    if (L.y <= 0.0) { shadowTex.write(float4(0.0), gid); return; }
    float2 dir = normalize(L.xz + float2(1e-5, 0.0));
    float tanE = L.y / max(length(L.xz), 1e-4);
    float vis = 1.0;
    float dist = 6.0;
    for (int i = 0; i < 40; i++) {
        float2 p = xz + dir * dist;
        if (any(p < 0.0) || any(p > worldSize)) break;
        float th = worldHeight(heightTex, p, worldSize);
        float ray = h0 + tanE * dist;
        vis = min(vis, saturate((ray - th) / (dist * 0.06) + 0.5));
        if (vis <= 0.0) break;
        dist *= 1.17;
    }
    shadowTex.write(float4(vis, 0, 0, 0), gid);
}
