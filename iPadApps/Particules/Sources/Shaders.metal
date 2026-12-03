#include <metal_stdlib>
using namespace metal;

// MARK: - Shared layouts (must match the Swift structs in Renderer.swift)

struct Particle {
    float2 position;   // pixels
    float2 velocity;   // pixels / second
};

struct SimUniforms {
    float2 resolution;
    float dt;
    float time;
    float2 gravity;
    float damping;
    float strength;
    uint touchCount;
    uint mode;
    uint particleCount;
    uint edgeMode;
};

struct RenderUniforms {
    float2 resolution;
    float pointSize;
    float intensity;
    float4 color0;
    float4 color1;
    float4 color2;
    uint paletteMode;
    float speedScale;
    float2 padding;
};

struct InitUniforms {
    float2 resolution;
    uint count;
    uint seed;
    uint shape;
    uint padding;
};

struct TouchPoint {
    float4 position;   // xy = pixels, z = pressure 0...1
    float4 velocity;   // xy = pixels / second
};

constant float TAU = 6.28318530718;

// MARK: - Random

inline uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

inline float rand01(thread uint &state) {
    state = pcgHash(state);
    return float(state) * (1.0 / 4294967296.0);
}

inline float3 hsv2rgb(float h, float s, float v) {
    float3 k = float3(1.0, 2.0 / 3.0, 1.0 / 3.0);
    float3 p = abs(fract(float3(h) + k) * 6.0 - 3.0);
    return v * mix(float3(1.0), saturate(p - 1.0), s);
}

// MARK: - Simulation

kernel void initParticles(device Particle *particles [[buffer(0)]],
                          constant InitUniforms &u [[buffer(1)]],
                          uint id [[thread_position_in_grid]])
{
    if (id >= u.count) { return; }
    uint state = pcgHash(id ^ (u.seed * 0x9E3779B9u));
    float r1 = rand01(state);
    float r2 = rand01(state);
    float r3 = rand01(state);
    float r4 = rand01(state);
    float r5 = rand01(state);

    float2 res = u.resolution;
    float2 center = res * 0.5;
    float minDim = min(res.x, res.y);
    float2 pos;
    float2 vel = float2(0.0);

    switch (u.shape) {
        case 1: { // Galaxy: three spiral arms, slowly rotating
            float arm = floor(r3 * 3.0);
            float radius = pow(r1, 0.7) * minDim * 0.46 + 4.0;
            float spread = (r2 - 0.5) * (0.35 + 0.6 * (1.0 - r1));
            float angle = arm * TAU / 3.0 + radius / minDim * 7.0 + spread;
            float2 dir = float2(cos(angle), sin(angle));
            pos = center + dir * radius + (float2(r4, r5) - 0.5) * 18.0;
            vel = float2(-dir.y, dir.x) * radius * 0.35;
            break;
        }
        case 2: { // Big Bang: everything leaves the centre
            float angle = r1 * TAU;
            float speed = sqrt(r2) * 2600.0;
            float2 dir = float2(cos(angle), sin(angle));
            pos = center + dir * r3 * 6.0;
            vel = dir * speed;
            break;
        }
        case 3: { // Ring
            float angle = r1 * TAU;
            float radius = minDim * 0.33 + (r2 - 0.5) * minDim * 0.06;
            float2 dir = float2(cos(angle), sin(angle));
            pos = center + dir * radius;
            vel = float2(-dir.y, dir.x) * (220.0 + r3 * 120.0);
            break;
        }
        default: { // Rain: uniform dust
            pos = float2(r1, r2) * res;
            vel = (float2(r3, r4) - 0.5) * 40.0;
            break;
        }
    }

    particles[id].position = pos;
    particles[id].velocity = vel;
}

kernel void updateParticles(device Particle *particles [[buffer(0)]],
                            constant SimUniforms &u [[buffer(1)]],
                            constant TouchPoint *touches [[buffer(2)]],
                            uint id [[thread_position_in_grid]])
{
    if (id >= u.particleCount) { return; }
    Particle p = particles[id];
    float2 acc = u.gravity;

    for (uint i = 0; i < u.touchCount; i++) {
        TouchPoint t = touches[i];
        float2 d = t.position.xy - p.position;
        float dist = length(d) + 0.001;
        float2 dir = d / dist;
        float pressure = t.position.z;
        float k = u.strength * (0.4 + 1.2 * pressure);

        switch (u.mode) {
            case 0: { // Attract
                acc += dir * (700000.0 / (dist + 60.0)) * k;
                break;
            }
            case 1: { // Repel (local)
                acc -= dir * (2500000.0 / (dist + 40.0)) * exp(-dist / 420.0) * k;
                break;
            }
            case 2: { // Vortex: swirl + gentle pull
                float2 tangent = float2(-dir.y, dir.x);
                acc += (tangent + dir * 0.35) * (700000.0 / (dist + 60.0)) * k;
                break;
            }
            default: { // Stir: drag particles along with the finger
                float radius = 180.0 * (0.6 + pressure);
                float w = exp(-(dist * dist) / (radius * radius));
                acc += (t.velocity.xy - p.velocity) * w * 14.0 * k;
                break;
            }
        }
    }

    p.velocity += acc * u.dt;
    p.velocity *= exp(-u.damping * u.dt);
    float speed = length(p.velocity);
    if (speed > 6000.0) { p.velocity *= 6000.0 / speed; }
    p.position += p.velocity * u.dt;

    float2 res = u.resolution;
    if (u.edgeMode == 0) {
        if (p.position.x < 0.0)   { p.position.x = -p.position.x;            p.velocity.x =  abs(p.velocity.x) * 0.6; }
        if (p.position.x > res.x) { p.position.x = 2.0 * res.x - p.position.x; p.velocity.x = -abs(p.velocity.x) * 0.6; }
        if (p.position.y < 0.0)   { p.position.y = -p.position.y;            p.velocity.y =  abs(p.velocity.y) * 0.6; }
        if (p.position.y > res.y) { p.position.y = 2.0 * res.y - p.position.y; p.velocity.y = -abs(p.velocity.y) * 0.6; }
        p.position = clamp(p.position, float2(0.0), res);
    } else {
        p.position = p.position - res * floor(p.position / res);
    }

    particles[id] = p;
}

// MARK: - Rendering

struct PointOut {
    float4 position [[position]];
    float pointSize [[point_size]];
    float3 color;
};

vertex PointOut particleVertex(uint vid [[vertex_id]],
                               const device Particle *particles [[buffer(0)]],
                               constant RenderUniforms &u [[buffer(1)]])
{
    Particle p = particles[vid];
    float2 ndc = p.position / u.resolution * 2.0 - 1.0;
    ndc.y = -ndc.y;

    float s = saturate(length(p.velocity) * u.speedScale);
    float3 c;
    if (u.paletteMode == 1) {
        float h = atan2(p.velocity.y, p.velocity.x) / TAU + 0.5;
        c = hsv2rgb(h, 0.85, 1.0) * (0.3 + 0.7 * s);
    } else if (s < 0.5) {
        c = mix(u.color0.rgb, u.color1.rgb, s * 2.0);
    } else {
        c = mix(u.color1.rgb, u.color2.rgb, (s - 0.5) * 2.0);
    }

    PointOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.pointSize = u.pointSize;
    out.color = c * u.intensity;
    return out;
}

fragment float4 particleFragment(PointOut in [[stage_in]],
                                 float2 pc [[point_coord]])
{
    float d = length(pc - 0.5) * 2.0;
    float a = 1.0 - smoothstep(0.55, 1.0, d);
    return float4(in.color * a, 0.0);
}

struct FullscreenOut {
    float4 position [[position]];
    float2 uv;
};

vertex FullscreenOut fullscreenVertex(uint vid [[vertex_id]])
{
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    FullscreenOut out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    out.uv = float2(p.x, 1.0 - p.y);
    return out;
}

// Copies the previous frame, faded, into the new frame (trails).
// Values are clamped so a hot spot can never get stuck at infinity.
fragment float4 decayFragment(FullscreenOut in [[stage_in]],
                              texture2d<float, access::read> previous [[texture(0)]],
                              constant float &keep [[buffer(0)]])
{
    if (keep <= 0.0) { return float4(0.0); }
    uint2 p = min(uint2(in.position.xy), uint2(previous.get_width() - 1, previous.get_height() - 1));
    float4 c = min(previous.read(p), float4(64.0));
    return c * keep;
}

fragment float4 presentFragment(FullscreenOut in [[stage_in]],
                                texture2d<float, access::read> accum [[texture(0)]],
                                constant float &exposure [[buffer(0)]])
{
    uint2 p = min(uint2(in.position.xy), uint2(accum.get_width() - 1, accum.get_height() - 1));
    float3 c = max(accum.read(p).rgb, float3(0.0));
    c = 1.0 - exp(-c * exposure);
    return float4(c, 1.0);
}
