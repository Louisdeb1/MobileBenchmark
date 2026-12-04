#include "PrismeCommon.h"

// MARK: - Glowing segments

struct LineOut {
    float4 position [[position]];
    float2 local;          // x along the segment from a, y across
    float length;
    float3 color;
    float width;
    float glow;
    float halo;
    float pixel;
};

vertex LineOut prismeLineVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                const device LineInstance *lines [[buffer(0)]],
                                constant ArenaUniforms &u [[buffer(1)]]) {
    LineInstance l = lines[iid];
    float2 a = l.ab.xy, b = l.ab.zw;
    float2 d = b - a;
    float len = length(d);
    float2 dir = len > 1e-4 ? d / len : float2(1, 0);
    float2 n = float2(-dir.y, dir.x);
    float ext = l.style.x * 0.5 + l.style.y + u.params.y * 1.5;
    float2 corner = float2(vid & 1 ? 1.0 : 0.0, vid & 2 ? 1.0 : -1.0);
    float along = corner.x > 0.5 ? len + ext : -ext;
    float across = corner.y * ext;
    float2 p = a + dir * along + n * across;
    LineOut o;
    o.position = float4((p - u.view.xy) / u.view.zw, 0, 1);
    o.local = float2(along, across);
    o.length = len;
    o.color = l.color.rgb * l.color.w;
    o.width = l.style.x;
    o.glow = max(l.style.y, 1e-3);
    o.halo = l.style.z;
    o.pixel = u.params.y;
    return o;
}

fragment float4 prismeLineFragment(LineOut in [[stage_in]]) {
    float t = clamp(in.local.x, 0.0, in.length);
    float d = length(float2(in.local.x - t, in.local.y));
    float core = 1.0 - smoothstep(in.width * 0.5 - in.pixel, in.width * 0.5 + in.pixel, d);
    float halo = exp(-(d * d) / (in.glow * in.glow * 0.35)) * in.halo;
    return float4(in.color * (core + halo), 0);
}

// MARK: - Backdrop

struct BackOut {
    float4 position [[position]];
    float2 world;
};

vertex BackOut prismeBackVertex(uint vid [[vertex_id]], constant ArenaUniforms &u [[buffer(1)]]) {
    float2 ndc = float2(vid == 2 ? 3.0 : -1.0, vid == 1 ? 3.0 : -1.0);
    BackOut o;
    o.position = float4(ndc, 0, 1);
    o.world = u.view.xy + ndc * u.view.zw;
    return o;
}

static float prismeHash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

fragment float4 prismeBackFragment(BackOut in [[stage_in]], constant ArenaUniforms &u [[buffer(1)]]) {
    // Deep violet wash with faint, slowly drifting specks of dust.
    float2 w = in.world;
    float3 col = mix(float3(0.006, 0.004, 0.018), float3(0.018, 0.006, 0.03), saturate(0.5 + w.y * 0.008));
    float2 cell = floor(w * 0.9 + float2(u.params.x * 0.05, 0));
    float h = prismeHash(cell);
    float2 f = fract(w * 0.9 + float2(u.params.x * 0.05, 0)) - 0.5;
    float speck = step(0.985, h) * exp(-dot(f, f) * 60.0) * 0.35;
    col += float3(0.5, 0.6, 1.0) * speck;
    col += float3(1.0, 0.95, 0.9) * u.params.z * 0.25;
    return float4(col, 1);
}
