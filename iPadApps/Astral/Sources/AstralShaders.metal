#include "AstralCommon.h"

// Astral: starfield and nebula sky (with black-hole lensing), procedural planets, atmospheres,
// rings, lit ships and stations, additive glows and sprites, and the cube-map bakes.

// ================================================================ bakes

kernel void astralBakeSky(texturecube<float, access::write> dst [[texture(0)]],
                          constant BakeParams& P [[buffer(0)]],
                          uint3 gid [[thread_position_in_grid]]) {
    float size = P.q.x;
    if (float(gid.x) >= size || float(gid.y) >= size || gid.z > 5) return;
    float3 d = cubeDir(gid, size);
    uint seed = uint(P.p.y);
    // Galactic band: a great circle with dark dust lanes.
    float3 gn = normalize(P.c3.xyz);
    float lat = dot(d, gn);
    float band = exp(-lat * lat * 16.0);
    float core = exp(-lat * lat * 70.0);
    float n1 = fbm3(d * 2.2, 6, seed);
    float n2 = fbm3(d * 4.5 + n1 * 1.5, 5, seed + 7U);
    float dust = smoothstep(0.42, 0.68, fbm3(d * 6.0 + n1, 5, seed + 11U));
    float3 gal = P.c2.rgb * (band * (0.45 + 0.9 * n2) + core * 0.8) * (1.0 - dust * 0.8 * band);
    // Nebula clouds, domain-warped.
    float3 w = d * 1.3 + (float3(n1, n2, fbm3(d * 3.0, 4, seed + 19U)) - 0.5) * 1.6;
    float neb = smoothstep(0.42, 0.82, fbm3(w, 6, seed + 3U));
    float wisps = smoothstep(0.55, 0.9, ridged3(w * 2.0, 5, seed + 23U));
    float3 col = mix(P.c0.rgb, P.c1.rgb, smoothstep(0.35, 0.65, n2)) * (neb * 0.8 + wisps * neb * 0.9);
    col += P.c1.rgb * pow(neb * n2, 3.0) * 0.8;
    col *= P.p.z;
    col += gal * P.p.w;
    // Unresolved stars, denser in the band.
    float speck = pow(vnoise3(d * 420.0, seed + 5U), 22.0) * (0.25 + band * 1.5);
    col += float3(speck);
    dst.write(float4(col, 1.0), gid.xy, gid.z);
}

/// Crater field: bowls with a raised rim, summed over a 3D cell grid.
inline float craters(float3 p, uint seed) {
    float3 i = floor(p);
    float3 f = p - i;
    int3 c0 = int3(i);
    float h = 0.0;
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                int3 c = c0 + int3(x, y, z);
                if (hash31(c, seed + 4U) < 0.5) continue;
                float3 o = float3(hash31(c, seed), hash31(c, seed + 1U), hash31(c, seed + 2U));
                float r = 0.2 + 0.25 * hash31(c, seed + 3U);
                float k = length(float3(float(x), float(y), float(z)) + o - f) / r;
                if (k < 1.0) {
                    h += (k * k - 1.0) * 0.5 + 0.18 * smoothstep(0.6, 1.0, k);
                } else {
                    h += 0.18 * exp(-(k - 1.0) * (k - 1.0) * 18.0);
                }
            }
        }
    }
    return h;
}

/// Surface of a planet in direction d: albedo (rgb) and height (a); clouds and glow are returned separately.
inline float4 planetSurface(float3 d, constant BakeParams& P, thread float& cloud, thread float& glow) {
    int kind = int(P.p.x + 0.5);
    uint seed = uint(P.p.y);
    float sea = P.p.z;
    float cover = P.p.w;
    float3 c0 = P.c0.rgb, c1 = P.c1.rgb, c2 = P.c2.rgb, c3 = P.c3.rgb;
    float3 albedo = c1;
    float h = 0.5;
    cloud = 0.0;
    glow = 0.0;
    float lat = abs(d.y);
    float3 q = float3(fbm3(d * 1.6, 4, seed), fbm3(d * 1.6 + 5.2, 4, seed + 1U), fbm3(d * 1.6 + 9.7, 4, seed + 2U));

    if (kind == 5) {
        // Gas giant: turbulent latitude bands and one great storm.
        float turb = fbm3(d * float3(2.5, 9.0, 2.5) + q * 2.0, 6, seed + 3U);
        float b = d.y * 6.5 + (turb - 0.5) * 1.6 + (q.x - 0.5) * 0.6;
        float t1 = 0.5 + 0.5 * sin(b * 3.1);
        float t2 = 0.5 + 0.5 * sin(b * 1.3 + 2.0);
        albedo = mix(mix(c0, c1, t1), mix(c2, c0, t1), t2);
        float fine = fbm3(d * float3(6.0, 40.0, 6.0) + q * 3.0, 5, seed + 9U);
        albedo *= 0.82 + 0.36 * fine;
        float3 spot = normalize(float3(0.75, -0.32, 0.55));
        float sd = length((d - spot) * float3(1.0, 2.2, 1.0));
        float swirl = smoothstep(0.24, 0.05, sd);
        albedo = mix(albedo, c3 * (0.85 + 0.3 * fine), swirl);
        float ring = smoothstep(0.26, 0.22, sd) * smoothstep(0.17, 0.22, sd);
        albedo = mix(albedo, c2, ring * 0.6);
        return float4(albedo, 0.5);
    }

    if (kind == 0 || kind == 2 || kind == 7) {
        // Terran, ocean and toxic worlds: warped continents, mountain ranges, biomes, clouds.
        float base = fbm3(d * 1.9 + (q - 0.5) * 1.9, 7, seed + 3U);
        h = saturate((base - 0.5) * 2.7 + 0.5);
        float m = ridged3(d * 4.2 + q, 5, seed + 4U);
        if (h > sea) h = saturate(h + m * 0.22 * smoothstep(sea, sea + 0.18, h));
        if (h < sea) {
            float depth = saturate((sea - h) / max(sea, 0.05) * 2.2);
            albedo = mix(c0 * 1.7 + float3(0.0, 0.03, 0.03), c0 * 0.45, depth);
        } else {
            float e = saturate((h - sea) / max(1.0 - sea, 0.05));
            float dry = smoothstep(0.42, 0.62, fbm3(d * 3.0 + 4.0, 5, seed + 5U) + (0.35 - lat) * 0.5);
            float3 low = mix(c1, c2, dry);
            albedo = mix(low, c2 * 0.8 + c3 * 0.2, smoothstep(0.35, 0.75, e));
            albedo = mix(albedo, c3, smoothstep(0.78, 0.92, e));
            float beach = 1.0 - smoothstep(0.0, 0.02, h - sea);
            albedo = mix(albedo, c2 * 1.2 + 0.05, beach * 0.6);
            albedo *= 0.85 + 0.3 * fbm3(d * 24.0, 4, seed + 6U);
            // Night lights near the coasts.
            if (P.q.z > 0.0) {
                float cities = smoothstep(0.7, 0.92, vnoise3(d * 55.0, seed + 9U)) * smoothstep(0.45, 0.75, fbm3(d * 7.0, 3, seed + 10U));
                glow = cities * (1.0 - smoothstep(0.05, 0.3, e)) * P.q.z;
            }
        }
        // Polar caps.
        float ice = smoothstep(1.0 - P.q.y - 0.05, 1.0 - P.q.y + 0.05, lat + (fbm3(d * 6.0, 4, seed + 8U) - 0.5) * 0.25);
        albedo = mix(albedo, float3(0.86, 0.9, 0.95), ice);
        if (ice > 0.5) h = max(h, sea + 0.01);
        // Clouds: warped, banded by latitude.
        float3 cw = d * 2.6 + (q - 0.5) * 2.2;
        float cl = fbm3(cw, 6, seed + 7U);
        cl = saturate((cl - 0.5) * 2.3 + 0.5) + 0.12 * cos(d.y * 9.0);
        cloud = smoothstep(1.0 - cover, 1.0 - cover + 0.3, cl);
        cloud *= 0.75 + 0.25 * fbm3(d * 14.0, 3, seed + 12U);
        return float4(albedo, h);
    }

    if (kind == 1) {
        // Desert: dunes, canyons, dark basalt plains and small polar caps.
        float base = fbm3(d * 2.2 + (q - 0.5) * 1.5, 7, seed + 3U);
        h = saturate((base - 0.5) * 2.4 + 0.5);
        float canyon = smoothstep(0.82, 0.97, ridged3(d * 3.5 + q * 0.6, 5, seed + 4U));
        h = saturate(h - canyon * 0.25);
        float layers = 0.5 + 0.5 * sin(h * 38.0 + q.y * 6.0);
        albedo = mix(c0, c1, smoothstep(0.25, 0.6, h));
        albedo = mix(albedo, c2, smoothstep(0.6, 0.85, h) * 0.8);
        albedo *= 0.88 + 0.2 * layers;
        albedo = mix(albedo, c0 * 0.7, canyon * 0.7);
        if (P.q.w > 0.0) {
            float cr = craters(d * 7.0, seed + 13U) * P.q.w;
            h = saturate(h + cr * 0.12);
            albedo *= 1.0 + cr * 0.25;
        }
        float ice = smoothstep(1.0 - P.q.y - 0.03, 1.0 - P.q.y + 0.03, lat + (q.z - 0.5) * 0.1);
        albedo = mix(albedo, c3, ice);
        float cl = fbm3(d * 3.0 + q, 5, seed + 7U);
        cloud = smoothstep(1.0 - cover, 1.0 - cover + 0.35, cl) * 0.6;
        return float4(albedo, h);
    }

    if (kind == 3) {
        // Ice world: pale plains crossed by long fractures.
        float base = fbm3(d * 2.4 + (q - 0.5) * 1.2, 6, seed + 3U);
        h = saturate((base - 0.5) * 2.0 + 0.5);
        float cracks = pow(ridged3(d * 4.5 + q * 0.8, 5, seed + 4U), 5.0);
        float fine = pow(ridged3(d * 16.0, 3, seed + 14U), 6.0);
        albedo = mix(c0, c1, smoothstep(0.3, 0.7, h));
        albedo = mix(albedo, c2, saturate(cracks * 1.6 + fine * 0.6));
        h = saturate(h - cracks * 0.15);
        if (P.q.w > 0.0) {
            float cr = craters(d * 6.0, seed + 13U) * P.q.w;
            h = saturate(h + cr * 0.1);
        }
        float cl = fbm3(d * 2.8 + q, 5, seed + 7U);
        cloud = smoothstep(1.0 - cover, 1.0 - cover + 0.3, cl) * 0.7;
        return float4(albedo, h);
    }

    if (kind == 4) {
        // Lava world: cooled basalt crust broken by glowing rivers.
        float base = fbm3(d * 2.0 + (q - 0.5) * 1.6, 6, seed + 3U);
        h = saturate((base - 0.5) * 2.2 + 0.5);
        float rivers = smoothstep(0.78, 0.95, ridged3(d * 3.2 + q * 1.2, 6, seed + 4U));
        float pools = smoothstep(0.32, 0.22, h);
        float lava = saturate(rivers + pools);
        albedo = mix(c0, c1, smoothstep(0.4, 0.8, h)) * (0.8 + 0.4 * fbm3(d * 20.0, 4, seed + 6U));
        albedo = mix(albedo, c2, lava);
        h = saturate(h - lava * 0.12);
        glow = lava * (0.6 + 0.4 * fbm3(d * 12.0, 3, seed + 9U));
        float cl = fbm3(d * 2.4 + q * 1.5, 5, seed + 7U);
        cloud = smoothstep(1.0 - cover, 1.0 - cover + 0.3, cl) * 0.8;
        return float4(albedo, h);
    }

    // Barren moon: grey regolith, maria and craters of two sizes.
    float base = fbm3(d * 2.0 + (q - 0.5), 6, seed + 3U);
    float maria = smoothstep(0.52, 0.6, fbm3(d * 1.2, 4, seed + 15U));
    float cr = craters(d * 5.0, seed + 13U) + craters(d * 14.0, seed + 17U) * 0.5;
    h = saturate(0.5 + (base - 0.5) * 0.8 + cr * 0.1 * P.q.w - maria * 0.05);
    albedo = mix(c0, c1, smoothstep(0.3, 0.7, base));
    albedo = mix(albedo, c2, maria * 0.7);
    albedo *= 1.0 + cr * 0.12;
    albedo *= 0.85 + 0.3 * fbm3(d * 30.0, 3, seed + 6U);
    return float4(albedo, h);
}

kernel void astralBakePlanet(texturecube<float, access::write> surface [[texture(0)]],
                             texturecube<float, access::write> aux [[texture(1)]],
                             constant BakeParams& P [[buffer(0)]],
                             uint3 gid [[thread_position_in_grid]]) {
    float size = P.q.x;
    if (float(gid.x) >= size || float(gid.y) >= size || gid.z > 5) return;
    float3 d = cubeDir(gid, size);
    float cloud = 0.0, glow = 0.0;
    float4 s = planetSurface(d, P, cloud, glow);
    surface.write(float4(saturate(s.rgb), saturate(s.a)), gid.xy, gid.z);
    aux.write(float4(saturate(cloud), saturate(glow), 0.0, 0.0), gid.xy, gid.z);
}

// ================================================================ sky

struct SkyVOut {
    float4 position [[position]];
    float2 ndc;
};

vertex SkyVOut astralSkyVertex(uint vid [[vertex_id]]) {
    float2 p = fullscreenPos(vid);
    SkyVOut o;
    o.position = float4(p, 0.0, 1.0);
    o.ndc = p;
    return o;
}

/// One layer of point stars: one candidate per cell of a grid laid on each cube face.
inline float3 starLayer(float3 d, float cells, uint seed, float pixel, float density, float bright) {
    float3 a = abs(d);
    float2 uv;
    uint face;
    if (a.x >= a.y && a.x >= a.z) { uv = d.yz / a.x; face = d.x > 0.0 ? 0U : 1U; }
    else if (a.y >= a.z) { uv = d.xz / a.y; face = d.y > 0.0 ? 2U : 3U; }
    else { uv = d.xy / a.z; face = d.z > 0.0 ? 4U : 5U; }
    float2 g = (uv * 0.5 + 0.5) * cells;
    int2 cell = int2(floor(g));
    uint s = seed + face * 7919U;
    if (hash21(cell, s) > density) return float3(0.0);
    float2 off = float2(hash21(cell, s + 11U), hash21(cell, s + 23U)) * 0.6 + 0.2;
    float2 suv = (float2(cell) + off) / cells * 2.0 - 1.0;
    float3 sd;
    if (face < 2U) sd = float3(face == 0U ? 1.0 : -1.0, suv.x, suv.y);
    else if (face < 4U) sd = float3(suv.x, face == 2U ? 1.0 : -1.0, suv.y);
    else sd = float3(suv.x, suv.y, face == 4U ? 1.0 : -1.0);
    float ang = length(normalize(sd) - d);
    float sigma = pixel * 0.95;
    float i = exp(-(ang * ang) / (sigma * sigma));
    float m = bright * (0.12 + 0.88 * pow(hash21(cell, s + 37U), 8.0));
    float t = hash21(cell, s + 51U);
    float3 col = t < 0.3 ? float3(0.68, 0.8, 1.0) : (t < 0.82 ? float3(1.0, 0.97, 0.92) : float3(1.0, 0.78, 0.52));
    return col * i * m;
}

inline float3 skyColor(float3 rd, constant SpaceUniforms& U, texturecube<float> nebula) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float3 c = nebula.sample(s, rd).rgb;
    float px = U.ambient.w;
    c += starLayer(rd, 40.0, 101U, px, 0.35, 6.0);
    c += starLayer(rd, 110.0, 202U, px, 0.5, 1.4);
    c += starLayer(rd, 280.0, 303U, px, 0.5, 0.4);
    return c;
}

/// Accretion disk emission where a ray crosses the disk plane (rgb, a = opacity).
inline float4 diskColor(float3 hit, float rr, float3 n, float3 dir, constant SpaceUniforms& U, float outer) {
    float t = U.starColor.w;
    float3 e1 = normalize(cross(n, float3(0.0, 0.0, 1.0)));
    float3 e2 = cross(n, e1);
    float ang = atan2(dot(hit, e2), dot(hit, e1));
    float swirl = ang + t * 2.2 / pow(rr, 1.5) * 3.0;
    float3 np = float3(cos(swirl) * 3.0, sin(swirl) * 3.0, rr * 1.4);
    float tur = vnoise3(np, 5U) * 0.6 + vnoise3(np * 3.1, 9U) * 0.4;
    float x = saturate((rr - 3.0) / (outer - 3.0));
    float3 tangent = normalize(cross(n, hit));
    float speed = 0.9 / sqrt(max(rr, 1.5));
    float doppler = clamp(1.0 + 1.5 * dot(tangent, -dir) * speed, 0.25, 2.2);
    float3 col = mix(float3(1.5, 1.35, 1.2), float3(1.25, 0.42, 0.1), pow(x, 0.55));
    float intensity = pow(1.0 - x, 1.4) * 7.0 * doppler * doppler * doppler * (0.35 + tur);
    float alpha = saturate((0.45 + 0.8 * tur) * smoothstep(0.0, 0.06, x) * smoothstep(1.0, 0.55, x));
    return float4(col * intensity, alpha);
}

/// Sky seen through the gravitational lens of a black hole, with its accretion disk.
inline float3 blackHoleSky(float3 rd, constant SpaceUniforms& U, texturecube<float> nebula) {
    float rs = U.hole.w;
    float3 h = U.hole.xyz / rs;              // hole position, in Schwarzschild radii
    float3 n = normalize(U.holeDisk.xyz);
    float outer = U.holeDisk.w;
    float limit = 60.0;
    float along = dot(h, rd);
    float3 closest = rd * along;
    float b = length(h - closest);
    float dist = length(h);
    if (dist > limit && (b > limit || along < 0.0)) {
        if (along <= 0.0) return skyColor(rd, U, nebula);
        float defl = 2.0 / b * smoothstep(limit, limit * 2.0, b);
        float3 toward = normalize(h - closest);
        return skyColor(normalize(rd + toward * defl), U, nebula);
    }
    float3 pos = -h;                          // camera relative to the hole
    float3 v = rd;
    if (dist > limit) {
        float tca = dot(-pos, v);
        float d2 = dist * dist - tca * tca;
        float thc = sqrt(max(limit * limit - d2, 0.0));
        pos += v * max(tca - thc, 0.0);
    }
    float3 hc = cross(pos, v);
    float h2 = dot(hc, hc);
    float3 acc = float3(0.0);
    float alpha = 0.0;
    bool captured = false;
    for (int i = 0; i < 160; i++) {
        float r2 = dot(pos, pos);
        float r = sqrt(r2);
        if (r < 1.0) { captured = true; break; }
        float dt = clamp(0.08 * r, 0.03, 2.0);
        float3 prev = pos;
        v += -1.5 * h2 * pos / (r2 * r2 * r) * dt;
        pos += v * dt;
        float s0 = dot(prev, n), s1 = dot(pos, n);
        if (s0 * s1 < 0.0 && alpha < 0.98) {
            float f = s0 / (s0 - s1);
            float3 hit = mix(prev, pos, f);
            float rr = length(hit);
            if (rr > 3.0 && rr < outer) {
                float4 dc = diskColor(hit, rr, n, normalize(v), U, outer);
                acc += (1.0 - alpha) * dc.rgb * dc.a;
                alpha += (1.0 - alpha) * dc.a;
            }
        }
        if (r > limit && dot(pos, v) > 0.0) break;
    }
    float3 sky = captured ? float3(0.0) : skyColor(normalize(v), U, nebula);
    return acc + (1.0 - alpha) * sky;
}

fragment float4 astralSkyFragment(SkyVOut in [[stage_in]],
                                  constant SpaceUniforms& U [[buffer(0)]],
                                  texturecube<float> nebula [[texture(0)]]) {
    float4 p = U.invViewProj * float4(in.ndc, 1.0, 1.0);
    float3 rd = normalize(p.xyz / p.w);
    float3 c = U.hole.w > 0.0 ? blackHoleSky(rd, U, nebula) : skyColor(rd, U, nebula);
    return float4(c, 1.0);
}

// ================================================================ planets

struct PlanetVOut {
    float4 position [[position]];
    float3 worldPos;
    float3 dir;
};

vertex PlanetVOut astralPlanetVertex(uint vid [[vertex_id]],
                                     device const MeshVertex* verts [[buffer(0)]],
                                     constant SpaceUniforms& U [[buffer(2)]],
                                     constant PlanetParams& P [[buffer(3)]]) {
    MeshVertex v = verts[vid];
    float3 wp = (P.model * float4(v.position, 1.0)).xyz;
    PlanetVOut o;
    o.position = U.viewProj * float4(wp, 1.0);
    o.worldPos = wp;
    o.dir = v.position;
    return o;
}

fragment float4 astralPlanetFragment(PlanetVOut in [[stage_in]],
                                     constant SpaceUniforms& U [[buffer(0)]],
                                     constant PlanetParams& P [[buffer(1)]],
                                     texturecube<float> surface [[texture(0)]],
                                     texturecube<float> aux [[texture(1)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float3 d = normalize(in.dir);
    float4 surf = surface.sample(s, d);
    float3 albedo = surf.rgb;
    float h = surf.a;
    bool ocean = h < P.params.x;

    // Relief from the height gradient.
    float3 up = abs(d.y) < 0.99 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0);
    float3 T = normalize(cross(up, d));
    float3 B = cross(d, T);
    float e = 2.0 / max(P.detail.w, 1.0);
    float hT = surface.sample(s, normalize(d + T * e)).a;
    float hB = surface.sample(s, normalize(d + B * e)).a;
    float relief = ocean ? 0.0 : P.detail.x;
    float3 nObj = normalize(d - (T * (hT - h) + B * (hB - h)) / e * relief);

    // Fine detail when close to the surface.
    float dist = length(in.worldPos);
    float near = saturate(1.0 - (dist - P.center.w) / (P.center.w * 1.5));
    if (near > 0.0 && P.detail.y > 0.0 && !ocean) {
        float n1 = fbm3(d * P.detail.y, 4, 77U);
        albedo *= 1.0 + (n1 - 0.5) * 0.5 * near;
        float n2 = fbm3(d * P.detail.y + float3(0.0, e * 4.0, 0.0), 4, 77U);
        nObj = normalize(nObj + (T * (n2 - n1)) * near * P.detail.x * 6.0);
    }

    float3x3 R = float3x3(P.rotation[0].xyz, P.rotation[1].xyz, P.rotation[2].xyz);
    float3 N = normalize(R * nObj);
    float3 Ns = normalize(R * d);
    float3 L = normalize(U.starPos.xyz - in.worldPos);
    float3 V = normalize(-in.worldPos);
    float3 Lobj = transpose(R) * L;
    float sl = dot(Ns, L);
    float day = smoothstep(-0.06, 0.12, sl);
    bool hasAtmo = P.atmo.w > 0.0;
    float3 sunset = hasAtmo ? mix(float3(1.0, 0.42, 0.18), float3(1.0), smoothstep(0.0, 0.3, sl)) : float3(1.0);
    float3 light = U.starColor.rgb * sunset;

    float cloudAngle = P.params.y;
    float cloud = aux.sample(s, rotateY(d, cloudAngle)).r * P.detail.z;
    float cloudShadow = aux.sample(s, rotateY(normalize(d + Lobj * 0.012), cloudAngle)).r * P.detail.z;
    float glow = aux.sample(s, d).g;

    float diff = saturate(dot(N, L)) * day;
    float3 c = albedo * (light * diff * (1.0 - cloudShadow * 0.55) + U.ambient.rgb * 0.6);
    if (ocean) {
        float3 H = normalize(L + V);
        float spec = pow(saturate(dot(Ns, H)), 90.0) * 2.5 + pow(saturate(dot(Ns, H)), 12.0) * 0.12;
        c += light * spec * P.params.w * day * (1.0 - cloud);
    }
    // Night lights (cities) or molten rock.
    int kind = int(P.params.z + 0.5);
    float nightness = kind == 4 ? (0.55 + 0.45 * (1.0 - day)) : pow(1.0 - day, 2.0);
    c += P.glow.rgb * glow * P.glow.w * nightness * (1.0 - cloud * 0.8);
    // Clouds.
    float cd = smoothstep(-0.1, 0.25, sl) * (0.3 + 0.7 * saturate(sl + 0.1));
    float3 cloudCol = P.cloudColor.rgb * (light * cd + U.ambient.rgb * 0.5);
    c = mix(c, cloudCol, cloud);
    // Thin haze on the lit limb.
    if (hasAtmo) {
        float fres = pow(1.0 - saturate(dot(Ns, V)), 3.0);
        c += P.atmo.rgb * U.starColor.rgb * fres * day * 0.35;
    }
    return float4(c, 1.0);
}

fragment float4 astralStarFragment(PlanetVOut in [[stage_in]],
                                   constant SpaceUniforms& U [[buffer(0)]],
                                   constant PlanetParams& P [[buffer(1)]]) {
    float3 d = normalize(in.dir);
    float3 V = normalize(-in.worldPos);
    float3 N = normalize(in.worldPos - P.center.xyz);
    float mu = saturate(dot(N, V));
    float t = U.starColor.w;
    float gran = fbm3(d * 70.0 + float3(0.0, t * 0.04, 0.0), 4, 17U);
    float cells = fbm3(d * 16.0 - float3(t * 0.02, 0.0, 0.0), 3, 23U);
    float spots = smoothstep(0.64, 0.72, fbm3(d * 4.0 + float3(t * 0.005, 0.0, 0.0), 4, 29U));
    float limb = 0.3 + 0.7 * sqrt(mu);
    float3 c = P.glow.rgb * P.glow.w * limb * (0.75 + 0.35 * gran + 0.2 * cells) * (1.0 - spots * 0.55);
    c *= mix(float3(1.0, 0.7, 0.45), float3(1.0), mu);
    return float4(c, 1.0);
}

/// Atmosphere shell: integrates the in-scattered light along the view ray (additive).
fragment float4 astralAtmosphereFragment(PlanetVOut in [[stage_in]],
                                         constant SpaceUniforms& U [[buffer(0)]],
                                         constant PlanetParams& P [[buffer(1)]]) {
    float3 rd = normalize(in.worldPos);
    float3 c = P.center.xyz;
    float R = P.center.w;
    float H = P.atmo.w * R;
    float Ra = R + H;
    float b = dot(rd, c);
    float cc = dot(c, c);
    float disc = b * b - (cc - Ra * Ra);
    if (disc <= 0.0) discard_fragment();
    float sq = sqrt(disc);
    float t0 = b - sq, t1 = b + sq;
    float dist = length(in.worldPos);
    // Keep a single face: the near one from outside, the far one from inside.
    if (t0 > 0.0 && abs(dist - t1) < abs(dist - t0)) discard_fragment();
    t0 = max(t0, 0.0);
    float discP = b * b - (cc - R * R);
    if (discP > 0.0) {
        float tp = b - sqrt(discP);
        if (tp > 0.0) t1 = min(t1, tp);
    }
    if (t1 <= t0) discard_fragment();
    float3 L = normalize(U.starPos.xyz - c);
    float seg = (t1 - t0) / 10.0;
    float3 sum = float3(0.0);
    for (int i = 0; i < 10; i++) {
        float t = t0 + seg * (float(i) + 0.5);
        float3 p = rd * t - c;
        float r = length(p);
        float hgt = saturate((r - R) / H);
        float dens = exp(-hgt * 4.5);
        float mu = dot(p / r, L);
        float lit = smoothstep(-0.28, 0.25, mu);
        float3 tint = mix(float3(1.0, 0.38, 0.14), float3(1.0), smoothstep(-0.08, 0.35, mu));
        sum += dens * lit * tint;
    }
    sum *= seg / H * 0.32;
    float mie = pow(saturate(dot(rd, normalize(U.starPos.xyz))), 10.0) * 0.8;
    float3 col = sum * (P.atmo.rgb + mie * float3(1.0, 0.9, 0.75)) * U.starColor.rgb;
    return float4(col, 0.0);
}

fragment float4 astralRingFragment(PlanetVOut in [[stage_in]],
                                   constant SpaceUniforms& U [[buffer(0)]],
                                   constant PlanetParams& P [[buffer(1)]]) {
    float r = length(in.dir.xz) * P.ring.y;
    if (r < P.ring.x || r > P.ring.y) discard_fragment();
    float x = (r - P.ring.x) / (P.ring.y - P.ring.x);
    uint seed = uint(P.ring.w);
    float bands = vnoise(float2(x * 90.0, 0.5), seed) * 0.55 + vnoise(float2(x * 23.0, 1.5), seed + 3U) * 0.6
                + vnoise(float2(x * 320.0, 2.5), seed + 5U) * 0.25;
    float gap = 1.0 - smoothstep(0.0, 0.025, abs(x - 0.63));
    float dens = saturate(bands - 0.3) * smoothstep(0.0, 0.05, x) * smoothstep(1.0, 0.9, x) * (1.0 - gap * 0.92);
    float3 L = normalize(U.starPos.xyz - in.worldPos);
    float sh = P.ringColor.w > 0.5 ? 1.0 : sphereShadow(in.worldPos, L, P.center);
    float3 V = normalize(-in.worldPos);
    float forward = pow(saturate(dot(-V, L)), 5.0) * 1.8;
    float tone = 0.7 + 0.6 * vnoise(float2(x * 40.0, 7.0), seed + 9U);
    float3 col = P.ringColor.rgb * tone * (U.starColor.rgb * sh * (0.4 + forward) + U.ambient.rgb * 0.4);
    float a = dens * P.ring.z;
    return float4(col * a, a);
}

// ================================================================ ships, stations, asteroids

struct ObjVOut {
    float4 position [[position]];
    float3 worldPos;
    float3 normal;
    float3 local;
    float3 localN;
    float4 color;
    float4 extra;
};

vertex ObjVOut astralObjectVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                  device const MeshVertex* verts [[buffer(0)]],
                                  device const ObjectInstance* inst [[buffer(1)]],
                                  constant SpaceUniforms& U [[buffer(2)]]) {
    MeshVertex v = verts[vid];
    ObjectInstance o = inst[iid];
    float3 wp = (o.model * float4(v.position, 1.0)).xyz;
    ObjVOut r;
    r.position = U.viewProj * float4(wp, 1.0);
    r.worldPos = wp;
    r.normal = normalize((o.model * float4(v.normal, 0.0)).xyz);
    r.local = v.position;
    r.localN = v.normal;
    r.color = float4(v.color.rgb * o.tint.rgb, v.color.a + o.tint.a);
    r.extra = o.extra;
    return r;
}

fragment float4 astralLitFragment(ObjVOut in [[stage_in]], constant SpaceUniforms& U [[buffer(0)]]) {
    float3 N = normalize(in.normal);
    float3 V = normalize(-in.worldPos);
    float3 L = normalize(U.starPos.xyz - in.worldPos);
    float sh = sphereShadow(in.worldPos, L, U.shadow0) * sphereShadow(in.worldPos, L, U.shadow1);
    float3 albedo = in.color.rgb;
    float emissive = in.color.a;
    int mode = int(in.extra.x + 0.5);
    float shine = 0.3;
    float gloss = 40.0;
    if (mode == 1) {
        // Hull plating: panel seams and a slight tone change per panel.
        float3 w = abs(in.localN);
        float3 q = in.local * in.extra.y;
        float2 uv = (w.x > w.y && w.x > w.z) ? q.yz : ((w.y > w.z) ? q.xz : q.xy);
        float2 cell = floor(uv);
        float2 f = abs(fract(uv) - 0.5);
        float fw = length(fwidth(uv));
        float seam = smoothstep(0.46, 0.49, max(f.x, f.y)) * saturate(1.0 - fw * 2.5);
        float tone = hash21(int2(cell), 7U);
        albedo *= (0.88 + 0.24 * tone) * (1.0 - seam * 0.45);
        if (emissive <= 0.0 && tone > 0.985 && fw < 0.3) emissive = 0.6;
    } else if (mode == 2) {
        // Rock: triplanar noise, darker crevices.
        float3 w = abs(in.localN);
        w /= (w.x + w.y + w.z);
        float3 p = in.local * 2.6;
        float n = fbm(p.yz, 4, 3U) * w.x + fbm(p.xz, 4, 5U) * w.y + fbm(p.xy, 4, 9U) * w.z;
        albedo *= 0.75 + 0.55 * (n * 0.5 + 0.5);
        shine = 0.04;
        gloss = 10.0;
    }
    float wrap = 0.0;
    if (mode == 3) {
        // Whale skin: blotchy mottling and pale scars, a satin sheen, light wrapping round the body.
        float3 p = in.local * 7.0;
        float n = fbm(p.zy + p.x * 0.6, 3, 21U) * 0.6 + fbm(p.zx * 2.3 + 4.1, 2, 23U) * 0.4;
        albedo *= 0.8 + 0.4 * saturate(n * 0.5 + 0.5);
        float scar = smoothstep(0.34, 0.46, fbm(in.local.zx * float2(5.0, 40.0) + in.local.y * 9.0, 2, 27U));
        albedo = mix(albedo, float3(0.3, 0.34, 0.38), scar * 0.25 * saturate(in.localN.y + 0.4));
        shine = 0.05;
        gloss = 14.0;
        wrap = 0.3;
    }
    float diff = saturate((dot(N, L) + wrap) / (1.0 + wrap));
    float3 H = normalize(L + V);
    float spec = pow(saturate(dot(N, H)), gloss) * shine;
    float3 light = U.starColor.rgb * sh;
    float fill = 0.05 + 0.05 * saturate(dot(N, V));
    // A soft fill from the camera keeps dark hulls readable on their shadow side.
    float3 amb = U.ambient.rgb * (0.7 + 0.3 * N.y) + U.starColor.rgb * fill * 0.2;
    float rim = pow(1.0 - saturate(dot(N, V)), 4.0) * 0.25;
    float3 c = albedo * (light * diff + amb) + light * spec + U.ambient.rgb * rim;
    if (emissive > 0.0) c += albedo * emissive * 4.0;
    return float4(c, 1.0);
}

/// Additive unlit glow: engine flames, lights, gate fields.
fragment float4 astralGlowFragment(ObjVOut in [[stage_in]], constant SpaceUniforms& U [[buffer(0)]]) {
    float3 V = normalize(-in.worldPos);
    float alpha = in.extra.z > 0.0 ? in.extra.z : 1.0;
    int mode = int(in.extra.x + 0.5);
    float3 c;
    if (mode == 3) {
        // Jump gate field: a slow spiral (disc in the local XY plane).
        float r = length(in.local.xy);
        float a = atan2(in.local.y, in.local.x);
        float t = U.starColor.w;
        float sw = 0.5 + 0.5 * sin(a * 5.0 - r * 16.0 + t * 2.4);
        float sw2 = 0.5 + 0.5 * sin(a * 3.0 + r * 9.0 - t * 1.3);
        float edge = smoothstep(1.0, 0.82, r);
        c = in.color.rgb * (0.25 + 0.75 * sw * sw2 + 0.6 * pow(r, 6.0)) * edge * (1.0 + in.color.a);
    } else if (mode == 4) {
        // Energy shield: nearly clear face on, bright at the rim, with slow ripples running along it.
        float ndv = saturate(abs(dot(normalize(in.normal), V)));
        float rim = pow(1.0 - ndv, 2.2);
        float t = U.starColor.w;
        float ripple = 0.5 + 0.5 * sin(in.local.z * 18.0 + in.local.y * 6.0 - t * 3.0);
        c = in.color.rgb * (1.0 + in.color.a) * (0.1 + rim * 2.6 + ripple * ripple * 0.35 * (0.25 + rim));
    } else {
        float rim = pow(1.0 - saturate(abs(dot(normalize(in.normal), V))), 1.5);
        c = in.color.rgb * (1.0 + in.color.a) * (0.6 + rim * 1.4);
    }
    return float4(c * alpha, 0.0);
}

// ================================================================ sprites and dust

struct SpriteVOut {
    float4 position [[position]];
    float2 uv;
    float4 color;
    float shape;
};

inline SpriteVOut makeSprite(float3 p, float size, float3 axis, float4 color, float shape, uint vid,
                             constant SpaceUniforms& U) {
    float2 corner = float2((vid & 1U) != 0U ? 1.0 : -1.0, (vid & 2U) != 0U ? 1.0 : -1.0);
    float3 V = normalize(-p);
    float len = length(axis);
    float3 right, up;
    float3 center = p;
    if (len > 1e-3) {
        float3 a = axis / len;
        float3 side = cross(a, V);
        float sl = length(side);
        right = (sl > 1e-4 ? side / sl : float3(1.0, 0.0, 0.0)) * size;
        up = a * (len * 0.5 + size);
        center = p + axis * 0.5;
    } else {
        float3 wup = abs(V.y) < 0.99 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0);
        right = normalize(cross(wup, V)) * size;
        up = cross(V, right);
    }
    float3 wp = center + right * corner.x + up * corner.y;
    SpriteVOut o;
    o.position = U.viewProj * float4(wp, 1.0);
    o.uv = corner;
    o.color = color;
    o.shape = shape;
    return o;
}

vertex SpriteVOut astralSpriteVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                     device const SpriteInstance* inst [[buffer(1)]],
                                     constant SpaceUniforms& U [[buffer(2)]]) {
    SpriteInstance s = inst[iid];
    return makeSprite(s.posSize.xyz, s.posSize.w, s.axis.xyz, s.color, s.axis.w, vid, U);
}

fragment float4 astralSpriteFragment(SpriteVOut in [[stage_in]], constant SpaceUniforms& U [[buffer(0)]]) {
    float2 uv = in.uv;
    int shape = int(in.shape + 0.5);
    float a;
    if (shape == 1) {
        // Streak / bolt.
        a = exp(-uv.x * uv.x * 5.0) * smoothstep(1.0, 0.55, abs(uv.y));
    } else if (shape == 2) {
        // Shock ring.
        float r = length(uv);
        a = exp(-(r - 0.78) * (r - 0.78) * 90.0) * smoothstep(1.0, 0.9, r);
    } else if (shape == 3) {
        // Star corona with soft streamers.
        float r = length(uv);
        float ang = atan2(uv.y, uv.x);
        float t = U.starColor.w;
        float rays = 0.75 + 0.25 * sin(ang * 11.0 + t * 0.07) * sin(ang * 7.0 - t * 0.05);
        a = (exp(-r * 7.0) * 1.6 + exp(-r * 3.2) * 0.45 * rays + exp(-r * 1.6) * 0.08) * smoothstep(1.0, 0.75, r);
    } else if (shape == 4) {
        // Lens-style four point star (bright beacons); the spikes die out before the quad's edges.
        float r = length(uv);
        float spikes = exp(-abs(uv.x) * 26.0) * exp(-abs(uv.y) * 2.5) + exp(-abs(uv.y) * 26.0) * exp(-abs(uv.x) * 2.5);
        a = exp(-r * r * 20.0) + spikes * 0.5 * smoothstep(1.0, 0.7, max(abs(uv.x), abs(uv.y)));
    } else {
        // Soft dot, brought down to exactly zero at the rim so a very bright one never shows its square.
        a = max(exp(-dot(uv, uv) * 4.0) - 0.0183, 0.0) * 1.0187;
    }
    return float4(in.color.rgb * in.color.a * a, 0.0);
}

/// Space dust around the camera: tiny lit motes that streak with speed (procedural, no buffer).
vertex SpriteVOut astralDustVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                   constant SpaceUniforms& U [[buffer(2)]]) {
    float cell = 260.0;
    float3 h = float3(hash11(iid, 3U), hash11(iid, 7U), hash11(iid, 13U));
    float3 p = h * cell - U.dust.xyz;
    p = p - cell * floor(p / cell + 0.5);
    float3 streak = -U.dustVel.xyz * U.dust.w;
    float sl = length(streak);
    if (sl > 70.0) streak *= 70.0 / sl;
    float fade = saturate(1.0 - length(p) / (cell * 0.5));
    float bright = U.dustVel.w * fade * fade * (0.5 + hash11(iid, 17U));
    float3 col = (U.starColor.rgb * 0.25 + U.ambient.rgb * 2.0) * bright;
    return makeSprite(p, 0.05 + 0.04 * hash11(iid, 19U), streak, float4(col, 1.0), 1.0, vid, U);
}
