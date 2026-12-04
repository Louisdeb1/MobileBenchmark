#include "WorldCommon.h"

// Instanced static props (trees, rocks, buildings) and dynamic objects (characters, animals, items).

inline float3 swayOffset(float3 local, float3 base, float sway, constant FrameUniforms& U) {
    float hgt = max(local.y, 0.0);
    float phase = U.cameraPos.w * 1.6 + base.x * 0.071 + base.z * 0.053;
    float gust = 0.6 + 0.4 * sin(U.cameraPos.w * 0.37 + base.x * 0.01);
    float amt = sway * U.wind.z * gust * hgt * hgt * 0.0045 * (sin(phase) + 0.45 * sin(phase * 2.31 + 1.3));
    return float3(U.wind.x * amt, 0.0, U.wind.y * amt);
}

inline float3 propWorld(MeshVertex v, PropInstance p, constant FrameUniforms& U, thread float3& normalOut) {
    float s = p.posScale.w;
    float3 lp = v.position * s;
    float3 rp = rotateY(lp, p.params.x);
    normalOut = rotateY(v.normal, p.params.x);
    if (p.params.z > 0.0) rp += swayOffset(v.position * s, p.posScale.xyz, p.params.z, U);
    return p.posScale.xyz + rp;
}

vertex LitVOut propVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                          device const MeshVertex* verts [[buffer(0)]],
                          device const PropInstance* inst [[buffer(1)]],
                          constant FrameUniforms& U [[buffer(2)]]) {
    MeshVertex v = verts[vid];
    PropInstance p = inst[iid];
    float3 n;
    float3 wp = propWorld(v, p, U, n);
    LitVOut o;
    o.worldPos = wp;
    o.position = U.viewProj * float4(wp, 1.0);
    o.normal = n;
    float var = p.params.y;
    float3 c = v.color.rgb * (1.0 + var * 0.18);
    // Hue shift of foliage towards yellow / blue-green.
    if (p.params.z > 0.0) c = mix(c, c * float3(1.15, 1.05, 0.7), saturate(var) * 0.5);
    o.color = float4(c, v.color.a * (1.0 + p.params.w));
    o.foliage = p.params.z > 0.0 ? 1.0 : 0.0;
    o.alpha = 1.0;
    return o;
}

vertex DepthVOut propShadowVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                  device const MeshVertex* verts [[buffer(0)]],
                                  device const PropInstance* inst [[buffer(1)]],
                                  constant FrameUniforms& U [[buffer(2)]],
                                  constant float4x4& lightVP [[buffer(3)]]) {
    float3 n;
    float3 wp = propWorld(verts[vid], inst[iid], U, n);
    DepthVOut o;
    o.position = lightVP * float4(wp, 1.0);
    return o;
}

vertex LitVOut objectVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                            device const MeshVertex* verts [[buffer(0)]],
                            device const ObjectInstance* inst [[buffer(1)]],
                            constant FrameUniforms& U [[buffer(2)]]) {
    MeshVertex v = verts[vid];
    ObjectInstance o = inst[iid];
    float4 wp4 = o.model * float4(v.position, 1.0);
    float3 wp = wp4.xyz;
    if (o.extra.x > 0.0) wp += swayOffset(v.position, o.model[3].xyz, o.extra.x, U);
    LitVOut r;
    r.worldPos = wp;
    r.position = U.viewProj * float4(wp, 1.0);
    r.normal = normalize((o.model * float4(v.normal, 0.0)).xyz);
    r.color = float4(v.color.rgb * o.tint.rgb, v.color.a + o.tint.a);
    r.foliage = o.extra.x > 0.0 ? 1.0 : 0.0;
    r.alpha = o.extra.z > 0.0 ? o.extra.z : 1.0;
    return r;
}

vertex DepthVOut objectShadowVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                    device const MeshVertex* verts [[buffer(0)]],
                                    device const ObjectInstance* inst [[buffer(1)]],
                                    constant FrameUniforms& U [[buffer(2)]],
                                    constant float4x4& lightVP [[buffer(3)]]) {
    ObjectInstance o = inst[iid];
    float3 wp = (o.model * float4(verts[vid].position, 1.0)).xyz;
    DepthVOut r;
    r.position = lightVP * float4(wp, 1.0);
    return r;
}

inline float4 shadeLit(LitVOut in, constant FrameUniforms& U, texture2d<float> skyLut,
                       depth2d<float> sm0, depth2d<float> sm1, texture2d<float> horizonTex) {
    constexpr sampler lin(filter::linear, address::clamp_to_edge);
    float3 wp = in.worldPos;
    float3 N = normalize(in.normal);
    float3 V = normalize(U.cameraPos.xyz - wp);
    float3 L = U.lightDir.xyz;
    float3 albedo = in.color.rgb;
    float emissive = in.color.a;

    // Snow settles on upward faces when the world is snowy.
    float snow = U.shadowParams.w * smoothstep(0.55, 0.85, N.y) * (1.0 - in.foliage * 0.4);
    albedo = mix(albedo, float3(0.92, 0.94, 0.97), snow);

    float sh = sampleShadows(wp, N, U, sm0, sm1);
    if (dot(L, U.sunDir.xyz) > 0.99) {
        float worldSize = U.fogParams.w;
        if (all(wp.xz > 0.0) && all(wp.xz < worldSize)) sh *= horizonTex.sample(lin, wp.xz / worldSize).r;
        sh *= cloudShadow(wp, U);
    }
    float ndl = dot(N, L);
    float diffuse = in.foliage > 0.5 ? saturate(ndl * 0.55 + 0.45) : saturate(ndl);
    float3 lit = albedo * (U.lightColor.rgb * diffuse * sh + ambientLight(N, U));
    if (in.foliage > 0.5) {
        float back = pow(saturate(dot(V, -L)), 3.0);
        lit += albedo * float3(1.0, 1.1, 0.6) * U.lightColor.rgb * back * 0.35 * sh;
    } else {
        float3 H = normalize(L + V);
        lit += U.lightColor.rgb * pow(saturate(dot(N, H)), 32.0) * 0.06 * sh * (1.0 + U.ambientBottom.w * 3.0);
    }
    if (emissive > 0.0) {
        float boost = 0.35 + U.sunDir.w * 2.5;
        lit += albedo * emissive * boost * 6.0;
    }
    lit = applyFog(lit, wp, U, skyLut);
    return float4(lit, in.alpha);
}

fragment float4 litFragment(LitVOut in [[stage_in]],
                            constant FrameUniforms& U [[buffer(0)]],
                            texture2d<float> skyLut [[texture(0)]],
                            depth2d<float> sm0 [[texture(1)]],
                            depth2d<float> sm1 [[texture(2)]],
                            texture2d<float> horizonTex [[texture(3)]]) {
    return shadeLit(in, U, skyLut, sm0, sm1, horizonTex);
}

/// Unlit, emissive-only variant (glows, magic, UI markers in the world).
fragment float4 glowFragment(LitVOut in [[stage_in]], constant FrameUniforms& U [[buffer(0)]]) {
    float3 V = normalize(U.cameraPos.xyz - in.worldPos);
    float rim = pow(1.0 - saturate(abs(dot(normalize(in.normal), V))), 1.5);
    float3 c = in.color.rgb * (1.0 + in.color.a) * (0.6 + rim * 1.4);
    return float4(c * in.alpha, in.alpha * 0.0);
}
