#ifndef SUN_TRANSMITTANCE_GLSL_INCLUDED
#define SUN_TRANSMITTANCE_GLSL_INCLUDED

#include "Global.glsl"

// GlobalShaderBindings.SunTransmittanceFloatCount
#define SUN_TILE_SIZE 64

layout (set = SET_GLOBAL, binding = 2, std430) buffer SunTransmittanceBuffer
{
    float sunAverageTransmittance;
    float sunTile[SUN_TILE_SIZE * SUN_TILE_SIZE];
};

struct SunTile
{
    vec2 center;
    float radius;
    float depth;
    int spacing;
    ivec2 corner;
};

SunTile GetSunTile(ivec2 dim)
{
    vec4 sunClip = global.camera.viewProjection * vec4(global.lighting.sunPosition.xyz, 1.0);
    float pixelsPerRadian = 0.5 * abs(global.camera.projection[1][1]) * float(dim.y);

    SunTile tile;

    tile.center = clamp((sunClip.xy / sunClip.w * 0.5 + 0.5) * vec2(dim), vec2(0.0), vec2(dim));
    tile.radius = max(global.lighting.sunRadius / length(global.lighting.sunPosition.xyz) * pixelsPerRadian, 1.0);
    tile.depth = clamp(sunClip.z / sunClip.w, 0.0, 1.0);
    tile.spacing = max(1, int(ceil(2.0 * tile.radius / float(SUN_TILE_SIZE))));
    tile.corner = ivec2(floor(tile.center)) - (SUN_TILE_SIZE / 2) * tile.spacing;
    return tile;
}

int GetSunTileIndex(ivec2 pixel, SunTile tile)
{
    ivec2 offset = pixel - tile.corner;
    if (any(greaterThanEqual(uvec2(offset), uvec2(SUN_TILE_SIZE * tile.spacing))))
        return -1;
    ivec2 texel = offset / tile.spacing;
    if (texel * tile.spacing != offset)
        return -1;

    return texel.y * SUN_TILE_SIZE + texel.x;
}

// One writer per tile entry per pass.
void MultiplySunTransmittance(ivec2 screenCoords, ivec2 dim, float transmittance)
{
    int index = GetSunTileIndex(screenCoords, GetSunTile(dim));
    if (index >= 0)
        sunTile[index] *= transmittance;
}

float GetSunTransmittance(ivec2 pixel, ivec2 dim)
{
    SunTile tile = GetSunTile(dim);
    vec2 texel = round(vec2(pixel - tile.corner) / float(tile.spacing));
    ivec2 closest = clamp(ivec2(texel), ivec2(0), ivec2(SUN_TILE_SIZE - 1));
    return sunTile[closest.y * SUN_TILE_SIZE + closest.x];
}

#endif
