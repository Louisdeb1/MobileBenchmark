#include "WorldCommon.h"

struct WaterStyle {
    float4 shallow;   // rgb shallow colour
    float4 deep;      // rgb deep colour
    float4 params;    // x wave strength, y clarity, z foam amount, w ice (0..1)
};

struct WaterVOut {
    float4 position [[position]];
    float3 worldPos;
};

vertex WaterVOut waterVertex(uint vid [[vertex_id]], constant FrameUniforms& U [[buffer(0)]]) {
    // Two triangles, 80 km wide, following the camera.
    const float2 corners[6] = { float2(-1, -1), float2(1, -1), float2(1, 1), float2(-1, -1), float2(1, 1), float2(-1, 1) };
    float2 c = corners[vid] * 40000.0 + floor(U.cameraPos.xz / 100.0) * 100.0;
    WaterVOut o;
    o.worldPos = float3(c.x, U.fogParams.z, c.y);
    o.position = U.viewProj * float4(o.worldPos, 1.0);
    return o;
}

inline float2 waveGradient(float2 p, float t, float strength) {
    float2 g = float2(0.0);
    const float2 dirs[6] = { float2(0.8, 0.6), float2(-0.5, 0.86), float2(0.2, -0.98), float2(-0.9, -0.3), float2(0.6, -0.8), float2(-0.3, 0.95) };
    const float freqs[6] = { 0.06, 0.11, 0.19, 0.31, 0.53, 0.83 };
    const float amps[6] = { 0.45, 0.28, 0.16, 0.1, 0.06, 0.035 };
    for (int i = 0; i < 6; i++) {
        float ph = dot(dirs[i], p) * freqs[i] + t * sqrt(9.81 * freqs[i]) * 1.2;
        g += dirs[i] * cos(ph) * amps[i] * freqs[i] * 6.0;
    }
    // Small ripples from noise.
    float2 q = p * 1.3 + float2(t * 0.4, t * 0.3);
    const float e = 0.25;
    g.x += (vnoise(q + float2(e, 0), 31U) - vnoise(q - float2(e, 0), 31U)) * 0.35;
    g.y += (vnoise(q + float2(0, e), 31U) - vnoise(q - float2(0, e), 31U)) * 0.35;
    return g * strength;
}

fragment float4 waterFragment(WaterVOut in [[stage_in]],
                              constant FrameUniforms& U [[buffer(0)]],
                              constant WaterStyle& W [[buffer(1)]],
                              texture2d<float> skyLut [[texture(0)]],
                              texture2d<float, access::read> heightTex [[texture(1)]],
                              depth2d<float> sm0 [[texture(2)]],
                              depth2d<float> sm1 [[texture(3)]],
                              texture2d<float> horizonTex [[texture(4)]]) {
    constexpr sampler lin(filter::linear, address::clamp_to_edge);
    float3 wp = in.worldPos;
    float3 toCam = U.cameraPos.xyz - wp;
    float dist = length(toCam);
    float3 V = toCam / max(dist, 0.001);
    float t = U.cameraPos.w;
    float worldSize = U.fogParams.w;

    float strength = W.params.x / (1.0 + dist * 0.0035);
    strength *= 1.0 + U.ambientBottom.w * 0.8;
    float2 g = waveGradient(wp.xz, t, strength);
    float3 N = normalize(float3(-g.x, 1.0, -g.y));

    bool inside = all(wp.xz > 0.0) && all(wp.xz < worldSize);
    float ground = inside ? worldHeight(heightTex, wp.xz, worldSize) : -60.0;
    float depth = max(U.fogParams.z - ground, 0.0);

    float3 L = U.lightDir.xyz;
    float sh = sampleShadows(wp, float3(0, 1, 0), U, sm0, sm1);
    if (dot(L, U.sunDir.xyz) > 0.99) {
        if (inside) sh *= horizonTex.sample(lin, wp.xz / worldSize).r;
        sh *= cloudShadow(wp, U);
    }

    float fresnel = 0.02 + 0.98 * pow(1.0 - saturate(dot(N, V)), 5.0);
    float3 R = reflect(-V, N);
    R.y = abs(R.y) + 0.02;
    float3 reflection = skyRadiance(skyLut, normalize(R));
    float spec = pow(saturate(dot(normalize(R), L)), 700.0) * 60.0 + pow(saturate(dot(normalize(R), L)), 60.0) * 0.4;
    reflection += U.lightColor.rgb * spec * sh;
    // Glitter: tiny facets catching the sun, very bright so they bloom.
    float glint = pow(saturate(dot(normalize(R), L)), 14.0);
    float sparkleN = vnoise(wp.xz * 3.1 + float2(t * 1.7, -t * 1.3), 47U) * vnoise(wp.xz * 4.7 - float2(t * 1.1, t * 0.9), 49U);
    float sparkle = smoothstep(0.5, 0.72, sparkleN) * glint * (1.0 - smoothstep(40.0, 600.0, dist));
    reflection += U.lightColor.rgb * sparkle * 30.0 * sh * (1.0 - U.sunDir.w);

    float3 body = mix(W.shallow.rgb * 1.15, W.deep.rgb, smoothstep(0.0, 16.0, depth));
    // Lagoon glow: very shallow water over sand turns bright turquoise.
    body = mix(body, W.shallow.rgb * float3(1.1, 1.25, 1.15), smoothstep(3.0, 0.4, depth) * 0.5);
    float3 bodyLight = U.ambientTop.rgb * 0.45 + U.lightColor.rgb * max(L.y, 0.0) * 0.12 * sh;
    body *= bodyLight;
    // Light scattering in wave crests facing the sun.
    float sss = pow(saturate(dot(V, -L) * 0.5 + 0.5), 4.0) * saturate(g.x * 0.5 + 0.5);
    body += W.shallow.rgb * U.lightColor.rgb * sss * 0.04 * sh;

    float3 col = mix(body, reflection, fresnel);

    // Shore foam.
    float foamBand = smoothstep(1.4, 0.0, depth) * W.params.z;
    float foamNoise = vnoise(wp.xz * 0.7 + float2(t * 0.3, 0.0), 41U);
    float waves = 0.5 + 0.5 * sin(depth * 5.0 - t * 1.8 + foamNoise * 5.0);
    float foam = foamBand * smoothstep(0.45, 0.8, waves * 0.7 + foamNoise * 0.5);
    float3 foamCol = float3(0.9) * (U.ambientTop.rgb * 0.5 + U.lightColor.rgb * max(L.y, 0.0) * 0.35 * sh);
    col = mix(col, foamCol, foam);

    // Ice (cold worlds).
    if (W.params.w > 0.0) {
        float ice = W.params.w * smoothstep(0.4, 0.6, vnoise(wp.xz * 0.02, 43U));
        float3 iceCol = float3(0.75, 0.85, 0.95) * (U.ambientTop.rgb * 0.6 + U.lightColor.rgb * max(L.y, 0.0) * 0.5 * sh);
        col = mix(col, iceCol, ice);
        foam = max(foam, ice);
    }

    float clarity = W.params.y;
    float alpha = 1.0 - exp(-depth * clarity);
    alpha = saturate(max(alpha, fresnel) + foam);
    alpha = mix(alpha, 1.0, smoothstep(200.0, 900.0, dist));
    col = applyFog(col, wp, U, skyLut);
    return float4(col, alpha);
}
