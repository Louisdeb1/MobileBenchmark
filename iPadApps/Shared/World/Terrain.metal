#include "WorldCommon.h"

struct TerrainInstance {
    float2 origin;
    float size;
    float skirt;
};

struct TerrainVOut {
    float4 position [[position]];
    float3 worldPos;
};

vertex TerrainVOut terrainVertex(uint vid [[vertex_id]],
                                 uint iid [[instance_id]],
                                 device const float4* grid [[buffer(0)]],
                                 device const TerrainInstance* instances [[buffer(1)]],
                                 constant FrameUniforms& U [[buffer(2)]],
                                 texture2d<float, access::read> heightTex [[texture(0)]]) {
    float4 g = grid[vid];
    TerrainInstance t = instances[iid];
    float2 xz = t.origin + g.xy * t.size;
    float h = worldHeight(heightTex, xz, U.fogParams.w) - g.z * t.skirt;
    TerrainVOut o;
    o.worldPos = float3(xz.x, h, xz.y);
    o.position = U.viewProj * float4(o.worldPos, 1.0);
    return o;
}

fragment float4 terrainFragment(TerrainVOut in [[stage_in]],
                                constant FrameUniforms& U [[buffer(0)]],
                                constant TerrainStyle& S [[buffer(1)]],
                                texture2d<float> normalTex [[texture(0)]],
                                texture2d<float> biomeTex [[texture(1)]],
                                texture2d<float> skyLut [[texture(2)]],
                                depth2d<float> sm0 [[texture(3)]],
                                depth2d<float> sm1 [[texture(4)]],
                                texture2d<float> horizonTex [[texture(5)]]) {
    constexpr sampler lin(filter::linear, address::clamp_to_edge);
    float3 wp = in.worldPos;
    float worldSize = U.fogParams.w;
    float2 uv = worldUV(wp.xz, worldSize, float(normalTex.get_width()));
    float4 nt = normalTex.sample(lin, uv);
    float3 N0 = normalize(nt.xyz * 2.0 - 1.0);
    float ao = nt.w;
    float4 biome = biomeTex.sample(lin, uv);
    float dist = length(wp - U.cameraPos.xyz);
    float slope = 1.0 - N0.y;
    float h = wp.y;

    float nLarge = vnoise(wp.xz * 0.012, 3U);
    float nMid = vnoise(wp.xz * 0.08, 5U);
    float nSmall = vnoise(wp.xz * 0.9, 7U);

    // Albedo.
    float3 col = terrainGrassColor(biome, wp.xz, S);
    float beach = 1.0 - smoothstep(S.params.x, S.params.x + 2.5, h + (nMid - 0.5) * 2.2);
    float3 sand = mix(S.sand.rgb, S.sandWet.rgb, smoothstep(0.9, -0.5, h)) * (0.9 + 0.2 * nSmall);
    col = mix(col, sand, beach);
    float rockAmt = smoothstep(S.params.w - 0.08, S.params.w + 0.08, slope + (nMid - 0.5) * 0.14);
    float strata = fract(h * 0.065 + nLarge * 3.0);
    float3 rock = mix(S.rockDark.rgb, S.rock.rgb, saturate(nSmall * 0.55 + strata * 0.55));
    col = mix(col, rock, rockAmt);
    col = mix(col, rock, smoothstep(S.params.y - 200.0, S.params.y - 30.0, h + nLarge * 80.0) * 0.7);
    float snow = snowAmount(h, slope, biome, nLarge - 0.5, S, U);
    col = mix(col, S.snow.rgb * (0.94 + 0.06 * nSmall), snow);
    if (h < 0.0) col = mix(col, S.sandWet.rgb * 0.75, smoothstep(0.0, -2.0, h));
    float wet = U.ambientBottom.w * (1.0 - snow);
    col *= 1.0 - wet * 0.3;

    // Detail normal (close range only).
    float3 N = N0;
    float detailFade = 1.0 - smoothstep(25.0, 140.0, dist);
    if (detailFade > 0.0) {
        float2 p = wp.xz * (0.8 + rockAmt * 0.6);
        const float e = 0.3;
        float hx = vnoise(p + float2(e, 0), 17U) - vnoise(p - float2(e, 0), 17U);
        float hz = vnoise(p + float2(0, e), 17U) - vnoise(p - float2(0, e), 17U);
        N = normalize(N + float3(-hx, 0.0, -hz) * (0.35 + rockAmt * 0.5) * detailFade);
    }

    // Lighting.
    float3 L = U.lightDir.xyz;
    float sh = sampleShadows(wp, N0, U, sm0, sm1);
    if (dot(L, U.sunDir.xyz) > 0.99) {
        sh *= horizonTex.sample(lin, wp.xz / worldSize).r;
        sh *= cloudShadow(wp, U);
    }
    float ndl = saturate(dot(N, L));
    float3 lit = col * (U.lightColor.rgb * ndl * sh + ambientLight(N, U) * ao);
    float3 V = normalize(U.cameraPos.xyz - wp);
    float3 H = normalize(L + V);
    float spec = pow(saturate(dot(N, H)), 60.0) * (snow * 0.2 + wet * 0.6);
    lit += U.lightColor.rgb * spec * sh;
    // Sunlight caustics dancing on the shallow sea floor.
    if (h < 0.4 && h > -14.0) {
        float t = U.cameraPos.w;
        float2 cp = wp.xz * 0.32;
        float c1 = vnoise(cp + float2(t * 0.33, t * 0.21), 91U);
        float c2 = vnoise(cp * 1.37 - float2(t * 0.24, -t * 0.29), 93U);
        float caustic = pow(1.0 - abs(c1 - c2), 9.0);
        float depthFade = smoothstep(0.4, -0.3, h) * exp(h * 0.16) * (1.0 - smoothstep(60.0, 220.0, dist));
        lit += col * U.lightColor.rgb * caustic * sh * depthFade * 2.2 * saturate(L.y + 0.1);
    }
    if (h < 0.0) lit *= exp(h * float3(0.30, 0.10, 0.07));
    lit = applyFog(lit, wp, U, skyLut);
    return float4(lit, 1.0);
}
