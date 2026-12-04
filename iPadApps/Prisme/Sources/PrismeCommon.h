#pragma once
#include "EngineCommon.h"

struct ArenaUniforms {
    float4 view;      // x, y: camera centre (world units), z, w: half extents
    float4 params;    // x time, y world units per pixel, z flash, w unused
};

/// One glowing segment: a capsule of `width` with a soft halo of `glow`.
struct LineInstance {
    float4 ab;        // a.xy, b.xy (world units)
    float4 color;     // rgb, w intensity
    float4 style;     // x width, y glow radius, z halo strength, w unused
};
