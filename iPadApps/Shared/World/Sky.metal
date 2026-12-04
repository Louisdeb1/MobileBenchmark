#include "WorldCommon.h"

// Physically based sky: a sky-view LUT computed each frame (single scattering with
// Rayleigh, Mie and ozone), then a full-screen pass that adds sun, moon, stars and clouds.

struct SkyParams {
    float4 sunDir;    // xyz, w sun intensity
    float4 moonDir;   // xyz, w moon intensity
    float4 camera;    // x altitude (km), y haze multiplier, z star brightness, w moon phase (0..1)
};

constant float kRg = 6360.0;
constant float kRt = 6420.0;
constant float3 kBetaR = float3(5.802e-3, 13.558e-3, 33.1e-3);
constant float kBetaMs = 3.996e-3;
constant float kBetaMe = 4.40e-3;
constant float3 kOzone = float3(0.650e-3, 1.881e-3, 0.085e-3);

inline float raySphereExit(float3 ro, float3 rd, float r) {
    float b = dot(ro, rd);
    float c = dot(ro, ro) - r * r;
    float d = b * b - c;
    if (d < 0.0) return -1.0;
    return -b + sqrt(d);
}

inline float raySphereHit(float3 ro, float3 rd, float r) {
    float b = dot(ro, rd);
    float c = dot(ro, ro) - r * r;
    float d = b * b - c;
    if (d < 0.0) return -1.0;
    float t = -b - sqrt(d);
    return t;
}

inline float3 densities(float h, float haze) {
    return float3(exp(-h / 8.0), exp(-h / 1.2) * haze, max(0.0, 1.0 - abs(h - 25.0) / 15.0));
}

inline float3 sunTransmittance(float3 p, float3 L, float haze) {
    if (raySphereHit(p, L, kRg) > 0.0) return float3(0.0);
    float t = raySphereExit(p, L, kRt);
    float ds = t / 6.0;
    float3 od = float3(0.0);
    for (int i = 0; i < 6; i++) {
        float3 q = p + L * (float(i) + 0.5) * ds;
        od += densities(length(q) - kRg, haze) * ds;
    }
    return exp(-(kBetaR * od.x + kBetaMe * od.y + kOzone * od.z));
}

inline float3 singleScatter(float3 ro, float3 rd, float3 L, float haze) {
    float tTop = raySphereExit(ro, rd, kRt);
    float tGround = raySphereHit(ro, rd, kRg);
    float tMax = tGround > 0.0 ? tGround : tTop;
    if (tMax <= 0.0) return float3(0.0);
    tMax = min(tMax, 400.0);
    const int steps = 20;
    float ds = tMax / float(steps);
    float mu = dot(rd, L);
    float phaseR = 3.0 / (16.0 * M_PI_F) * (1.0 + mu * mu);
    const float g = 0.8;
    float phaseM = 3.0 / (8.0 * M_PI_F) * ((1.0 - g * g) * (1.0 + mu * mu)) / ((2.0 + g * g) * pow(1.0 + g * g - 2.0 * g * mu, 1.5));
    float3 od = float3(0.0);
    float3 sum = float3(0.0);
    for (int i = 0; i < steps; i++) {
        float3 p = ro + rd * (float(i) + 0.5) * ds;
        float h = length(p) - kRg;
        float3 d = densities(h, haze);
        od += d * ds;
        float3 Ts = sunTransmittance(p, L, haze);
        float3 Tv = exp(-(kBetaR * od.x + kBetaMe * od.y + kOzone * od.z));
        sum += Tv * Ts * (kBetaR * d.x * phaseR + kBetaMs * d.y * phaseM) * ds;
    }
    return sum;
}

kernel void skyViewLUT(texture2d<float, access::write> lut [[texture(0)]],
                       constant SkyParams& S [[buffer(0)]],
                       uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= lut.get_width() || gid.y >= lut.get_height()) return;
    float2 uv = (float2(gid) + 0.5) / float2(lut.get_width(), lut.get_height());
    float3 dir = skyLutDir(uv);
    float3 ro = float3(0.0, kRg + clamp(S.camera.x, 0.002, 40.0), 0.0);
    float haze = S.camera.y;
    float3 col = float3(0.0);
    if (S.sunDir.w > 0.0) col += singleScatter(ro, dir, S.sunDir.xyz, haze) * S.sunDir.w;
    if (S.moonDir.w > 0.0) col += singleScatter(ro, dir, S.moonDir.xyz, haze) * S.moonDir.w * float3(0.75, 0.85, 1.0);
    // Faint airglow so nights are never pure black.
    col += float3(0.0012, 0.0016, 0.0028) * (1.0 - saturate(dir.y) * 0.5);
    lut.write(float4(col, 1.0), gid);
}

struct SkyVOut {
    float4 position [[position]];
    float3 dir;
};

vertex SkyVOut skyVertex(uint vid [[vertex_id]], constant FrameUniforms& U [[buffer(0)]]) {
    float2 p = fullscreenPos(vid);
    SkyVOut o;
    o.position = float4(p, 0.0, 1.0);
    float4 nearPoint = U.invViewProj * float4(p, 1.0, 1.0);
    o.dir = nearPoint.xyz / nearPoint.w - U.cameraPos.xyz;
    return o;
}

inline float3 starField(float3 dir, float time) {
    // Stars on a cube-ish grid of the direction, with twinkle.
    float3 a = abs(dir);
    float2 uv;
    uint face;
    if (a.x >= a.y && a.x >= a.z) { uv = dir.yz / a.x; face = dir.x > 0 ? 0 : 1; }
    else if (a.y >= a.z) { uv = dir.xz / a.y; face = dir.y > 0 ? 2 : 3; }
    else { uv = dir.xy / a.z; face = dir.z > 0 ? 4 : 5; }
    float3 col = float3(0.0);
    for (int layer = 0; layer < 2; layer++) {
        float scale = layer == 0 ? 140.0 : 320.0;
        float2 g = uv * scale;
        int2 cellId = int2(floor(g));
        uint seed = face * 131U + uint(layer) * 977U;
        float r = hash21(cellId, seed);
        float threshold = layer == 0 ? 0.92 : 0.965;
        if (r > threshold) {
            float2 pos = float2(hash21(cellId, seed + 1U), hash21(cellId, seed + 2U));
            float d = length(fract(g) - pos);
            float size = layer == 0 ? 0.09 : 0.06;
            float b = smoothstep(size, 0.0, d) * (r - threshold) / (1.0 - threshold);
            float tw = 0.75 + 0.25 * sin(time * (1.5 + r * 4.0) + r * 40.0);
            float t = hash21(cellId, seed + 3U);
            float3 tint = mix(float3(0.7, 0.8, 1.0), float3(1.0, 0.85, 0.65), t);
            col += tint * b * tw * (layer == 0 ? 9.0 : 4.0);
        }
    }
    return col;
}

fragment float4 skyFragment(SkyVOut in [[stage_in]],
                            constant FrameUniforms& U [[buffer(0)]],
                            constant SkyParams& S [[buffer(1)]],
                            texture2d<float> lut [[texture(0)]]) {
    float3 dir = normalize(in.dir);
    float3 col = skyRadiance(lut, dir);
    float night = U.sunDir.w;
    float time = U.cameraPos.w;

    // Stars and the milky way band.
    if (night > 0.01 && dir.y > -0.05) {
        float3 stars = starField(dir, time);
        float3 band = normalize(float3(0.3, 0.75, 0.6));
        float bd = abs(dot(dir, band));
        float milky = exp(-bd * bd * 30.0) * (0.4 + 0.6 * (fbm(dir.xz * 6.0 + dir.y * 3.0, 4, 555U) * 0.5 + 0.5));
        float3 m = float3(0.55, 0.6, 0.8) * milky * 0.06;
        float horizonFade = smoothstep(-0.05, 0.25, dir.y);
        col += (stars * S.camera.z + m) * night * horizonFade * (1.0 - U.ambientTop.w * 0.8);
    }

    // Sun disk with limb darkening.
    float3 Ls = normalize(S.sunDir.xyz);
    float cosSun = dot(dir, Ls);
    const float sunCos = 0.99996;
    if (cosSun > sunCos - 0.00003) {
        float x = saturate((cosSun - sunCos) / (1.0 - sunCos));
        float limb = 0.6 + 0.4 * sqrt(x);
        float edge = smoothstep(sunCos - 0.00003, sunCos + 0.00001, cosSun);
        col += U.lightColor.rgb * (1.0 - night) * 2200.0 * limb * edge / max(S.sunDir.w, 1.0) * float3(1.0, 0.96, 0.9);
    }
    // Soft glow around the sun (helps bloom).
    col += U.lightColor.rgb * (1.0 - night) * pow(max(cosSun, 0.0), 900.0) * 0.6;

    // Moon with a simple phase.
    float3 Lm = normalize(S.moonDir.xyz);
    float cosMoon = dot(dir, Lm);
    const float moonCos = 0.99985;
    if (cosMoon > moonCos) {
        float3 up = abs(Lm.y) < 0.99 ? float3(0, 1, 0) : float3(1, 0, 0);
        float3 right = normalize(cross(Lm, up));
        float3 upv = cross(right, Lm);
        float r = sqrt(max(1.0 - moonCos * moonCos, 1e-8));
        float2 q = float2(dot(dir, right), dot(dir, upv)) / r;
        float z = sqrt(max(1.0 - dot(q, q), 0.0));
        float3 nrm = normalize(q.x * right + q.y * upv + z * Lm);
        float3 phaseDir = normalize(mix(-Lm, Ls, 0.5) + right * (S.camera.w * 2.0 - 1.0) * 1.5);
        float lit = saturate(dot(nrm, phaseDir) * 2.0 + 0.15);
        float craters = 0.8 + 0.2 * vnoise(q * 6.0, 9U);
        float edge = smoothstep(moonCos, moonCos + 0.00002, cosMoon);
        col += float3(0.9, 0.92, 1.0) * lit * craters * edge * 1.6 * (0.3 + night);
    }

    // Cloud layer.
    float coverage = U.ambientTop.w;
    if (dir.y > 0.01 && coverage > 0.01) {
        float camY = U.cameraPos.y;
        float t = (1800.0 - camY) / dir.y;
        if (t > 0.0) {
            float2 xz = U.cameraPos.xz + dir.xz * t;
            float d = cloudDensity(xz, U);
            if (d > 0.001) {
                float3 L = U.sunDir.xyz;
                float dl = cloudDensity(xz + L.xz * 220.0, U);
                float light = exp(-dl * 2.4);
                float mu = dot(dir, L);
                float silver = pow(saturate(mu), 8.0) * 1.5 + 0.35;
                float3 sunPart = U.lightColor.rgb * (0.12 + 0.88 * light) * 0.075 * silver;
                float3 ambPart = U.ambientTop.rgb * 0.16 + U.ambientBottom.rgb * 0.05;
                float3 cloudCol = sunPart * (1.0 - night * 0.9) + ambPart;
                // Moonlit clouds.
                cloudCol += float3(0.02, 0.025, 0.035) * night * light;
                cloudCol = mix(cloudCol, float3(dot(cloudCol, float3(0.33))) * 0.7, U.ambientBottom.w * 0.7);
                float fade = smoothstep(0.01, 0.15, dir.y) * exp(-t / 60000.0);
                col = mix(col, cloudCol, saturate(d * 1.1) * fade);
            }
        }
    }
    // Rain darkens and greys the whole sky.
    float rain = U.ambientBottom.w;
    col = mix(col, float3(dot(col, float3(0.3, 0.5, 0.2))) * 0.55, rain * 0.75);
    return float4(col, 1.0);
}
