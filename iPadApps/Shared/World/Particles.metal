#include "WorldCommon.h"

// Billboard particles: CPU-simulated bursts and stateless weather around the camera.
// Every particle outputs premultiplied colour; alpha 0 means purely additive.

struct Particle {
    float4 posSize;   // xyz position, w half size (m)
    float4 color;     // rgb premultiplied radiance, a coverage
};

struct WeatherParams {
    float4 a;   // x type (0 rain, 1 snow, 2 fireflies, 3 pollen), y count, z box size, w intensity
    float4 b;   // x seed
};

struct ParticleVOut {
    float4 position [[position]];
    float2 uv;
    float4 color;
};

inline float3 viewRight(constant FrameUniforms& U) { return float3(U.view[0][0], U.view[1][0], U.view[2][0]); }
inline float3 viewUp(constant FrameUniforms& U) { return float3(U.view[0][1], U.view[1][1], U.view[2][1]); }

inline float2 quadCorner(uint vid) { return float2((vid & 1u) ? 1.0 : -1.0, (vid & 2u) ? 1.0 : -1.0); }

inline ParticleVOut hiddenParticle() {
    ParticleVOut o;
    o.position = float4(0.0, 0.0, -10.0, 1.0);
    o.uv = float2(0.0);
    o.color = float4(0.0);
    return o;
}

vertex ParticleVOut particleVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                   device const Particle* parts [[buffer(0)]],
                                   constant FrameUniforms& U [[buffer(1)]]) {
    Particle p = parts[iid];
    float2 c = quadCorner(vid);
    float3 wp = p.posSize.xyz + (viewRight(U) * c.x + viewUp(U) * c.y) * p.posSize.w;
    ParticleVOut o;
    o.position = U.viewProj * float4(wp, 1.0);
    o.uv = c;
    o.color = p.color;
    return o;
}

vertex ParticleVOut weatherVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                  constant FrameUniforms& U [[buffer(0)]],
                                  constant WeatherParams& W [[buffer(1)]],
                                  texture2d<float, access::read> heightTex [[texture(0)]]) {
    uint type = uint(W.a.x);
    float box = W.a.z;
    float intensity = W.a.w;
    uint seed = uint(W.b.x);
    float t = U.cameraPos.w;
    float3 cam = U.cameraPos.xyz;
    float3 r = float3(hash11(iid, seed), hash11(iid, seed + 1U), hash11(iid, seed + 2U));
    float r4 = hash11(iid, seed + 3U);
    float worldSize = U.fogParams.w;

    float3 vel;
    float3 p;
    if (type == 0) {
        vel = float3(U.wind.x * U.wind.z * 2.5, -11.0 - r4 * 3.0, U.wind.y * U.wind.z * 2.5);
        p = r * box + vel * t;
    } else if (type == 1) {
        vel = float3(U.wind.x * U.wind.z * 1.2, -1.1 - r4 * 0.6, U.wind.y * U.wind.z * 1.2);
        p = r * box + vel * t;
        p.x += sin(t * 0.9 + r4 * 30.0) * 0.6;
        p.z += cos(t * 0.7 + r.x * 25.0) * 0.6;
    } else {
        vel = float3(0.0);
        p = r * box;
        p.x += sin(t * (0.3 + r4 * 0.4) + r.y * 20.0) * 2.0;
        p.z += cos(t * (0.25 + r.x * 0.3) + r4 * 17.0) * 2.0;
    }
    // Repeat the volume so that the copy nearest the camera is used.
    p = p - box * round((p - cam) / box);

    float h = 0.0;
    if (all(p.xz > 0.0) && all(p.xz < worldSize)) h = worldHeight(heightTex, p.xz, worldSize);
    float ground = max(h, U.fogParams.z);
    if (type >= 2) {
        // Fireflies and pollen hover close to the ground.
        p.y = ground + 0.4 + r.y * (type == 2 ? 2.2 : 3.5) + sin(t * 1.3 + r4 * 40.0) * 0.25;
        if (h < U.fogParams.z + 0.5) return hiddenParticle();
    } else if (p.y < ground) {
        return hiddenParticle();
    }

    float dist = length(p - cam);
    float fade = 1.0 - smoothstep(box * 0.32, box * 0.5, dist);
    fade *= smoothstep(0.4, 1.5, dist);
    if (float(iid) > W.a.y * intensity || fade <= 0.0) return hiddenParticle();

    float2 c = quadCorner(vid);
    float3 wp;
    float4 col;
    float3 ambient = U.ambientTop.rgb * 0.6 + U.lightColor.rgb * 0.08;
    if (type == 0) {
        float3 axis = normalize(vel);
        float3 toCam = normalize(cam - p);
        float3 side = normalize(cross(axis, toCam));
        wp = p + side * c.x * 0.012 + axis * c.y * 0.45;
        col = float4(ambient * 0.35, 0.28) * fade;
    } else if (type == 1) {
        wp = p + (viewRight(U) * c.x + viewUp(U) * c.y) * (0.025 + r4 * 0.02);
        col = float4(ambient * 0.9, 0.9) * fade;
    } else if (type == 2) {
        float blink = smoothstep(0.55, 1.0, sin(t * (1.5 + r4 * 2.0) + r.x * 50.0));
        wp = p + (viewRight(U) * c.x + viewUp(U) * c.y) * 0.06;
        col = float4(float3(0.7, 1.0, 0.25) * 6.0 * blink, 0.0) * fade;
    } else {
        wp = p + (viewRight(U) * c.x + viewUp(U) * c.y) * 0.02;
        float sun = saturate(U.lightDir.y) * (1.0 - U.sunDir.w);
        col = float4(U.lightColor.rgb * 0.05 * sun + ambient * 0.05, 0.0) * fade;
    }
    ParticleVOut o;
    o.position = U.viewProj * float4(wp, 1.0);
    o.uv = c;
    o.color = col;
    return o;
}

fragment float4 particleFragment(ParticleVOut in [[stage_in]]) {
    float d = dot(in.uv, in.uv);
    float a = saturate(1.0 - d);
    a *= a;
    return in.color * a;
}
