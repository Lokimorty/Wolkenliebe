#include "NeuralCloudCommon.glsl"

vec3 Support(float phase)
{
    vec3 width = 0.40824829046 / vec3(textureSize(shadowVolume, 0));
    vec2 halfTurns = fract(phase * vec2(99.0, 198.0));
    vec2 orientation = 2.0 * step(vec2(0.5), halfTurns) - 1.0;
    return width * vec3(orientation, 1.0);
}

vec3 shadowOffset;

// At the ground, only two cubic taps survive clamping. The upper slice has weight 1/48.
float GroundColumn(vec3 point, vec3 planet)
{
    vec3 size = vec3(textureSize(shadowVolume, 0));
    vec3 uv = GetShadowVolumeUV(point, planet, uboShadowVolume.bottomVolumeRadius,
        uboShadowVolume.topVolumeRadius, uboShadowVolume.volumeOrigin.xyz,
        mat3(uboShadowVolume.worldToVolume));
    vec3 a, b, mixA;
    GetTricubicSmoothTaps(uv, size, a, b, mixA);
    float height = (0.5 + 1.0 / 48.0) / size.z;
    float row0 = mix(textureLod(shadowVolume, vec3(b.x, a.y, height), 0.0).r,
        textureLod(shadowVolume, vec3(a.xy, height), 0.0).r, mixA.x);
    float row1 = mix(textureLod(shadowVolume, vec3(b.xy, height), 0.0).r,
        textureLod(shadowVolume, vec3(a.x, b.y, height), 0.0).r, mixA.x);
    return SHADOW_VOLUME_DENSITY_STORAGE_SCALE * mix(row1, row0, mixA.y);
}

float LightFootprint(vec3 position)
{
    float near = textureLod(shadowVolume, position + shadowOffset, 0.0).r;
    float far = textureLod(shadowVolume, position - shadowOffset, 0.0).r;
    return 0.5 * (near + far);
}

float SliceDepth(vec3 point, vec3 planet)
{
    vec3 uv = GetShadowVolumeUV(point, planet, uboShadowVolume.bottomVolumeRadius,
        uboShadowVolume.topVolumeRadius, uboShadowVolume.volumeOrigin.xyz, mat3(uboShadowVolume.worldToVolume));
    return SHADOW_VOLUME_DENSITY_STORAGE_SCALE * LightFootprint(uv);
}

vec2 ProjectShadow(vec3 q)
{
    return 0.5 + q.xy * (0.5 / (length(q) + q.z));
}

vec4 RingColumns(vec3 center, vec3 along, vec3 side, float radialSquared, float distance, float overlying)
{
    float radius = sqrt(radialSquared + distance * distance);
    float height = (radius - uboShadowVolume.bottomVolumeRadius)
        / (uboShadowVolume.topVolumeRadius - uboShadowVolume.bottomVolumeRadius);
    vec3 a = along * distance;
    vec3 b = side * distance;
    vec4 depth = vec4(
        LightFootprint(vec3(ProjectShadow(center + a), height)),
        LightFootprint(vec3(ProjectShadow(center - a), height)),
        LightFootprint(vec3(ProjectShadow(center + b), height)),
        LightFootprint(vec3(ProjectShadow(center - b), height)));
    return NEURAL_CLOUD_WATER_DENSITY * max(SHADOW_VOLUME_DENSITY_STORAGE_SCALE * depth - overlying, vec4(0.0));
}

vec2 HorizonColumns(vec3 center, vec3 along, float radialSquared, float distance, float overlying)
{
    float radius = sqrt(radialSquared + distance * distance);
    float height = (radius - uboShadowVolume.bottomVolumeRadius)
        / (uboShadowVolume.topVolumeRadius - uboShadowVolume.bottomVolumeRadius);
    vec3 offset = along * distance;
    vec2 depth = vec2(LightFootprint(vec3(ProjectShadow(center + offset), height)),
        LightFootprint(vec3(ProjectShadow(center - offset), height)));
    return NEURAL_CLOUD_WATER_DENSITY * max(SHADOW_VOLUME_DENSITY_STORAGE_SCALE * depth - overlying, vec2(0.0));
}

struct Tile
{
    vec3 weight;
    vec3 a;
    vec3 b;
    vec3 c;
};

Tile LocateTile(vec3 point, float scale, float radius)
{
    vec2 uv = UnitVectorToOctahedralUV(normalize(point));
    float count = floor(ANTI_TILING_SCALE_FACTOR * radius * scale);
    ivec2 a, b, c;
    Tile tile;
    TriangleGrid(uv * count, tile.weight, a, b, c);
    vec3 center = point * scale + uboCloudLayerDynamicData.cloudTypesNoiseOffset[0].xyz;
    tile.a = center + FastHash(uvec3(a, a.y));
    tile.b = center + FastHash(uvec3(b, b.y));
    tile.c = center + FastHash(uvec3(c, c.y));
    return tile;
}

float ConeNoise(Tile tile, sampler3D noise, vec3 offset, float mip)
{
    float value = 0.0;
    if (tile.weight.x > 0.0)
        value += tile.weight.x * textureLod(noise, NeuralCloudNoisePlace(tile.a + offset), mip).r;
    if (tile.weight.y > 0.0)
        value += tile.weight.y * textureLod(noise, NeuralCloudNoisePlace(tile.b + offset), mip).r;
    if (tile.weight.z > 0.0)
        value += tile.weight.z * textureLod(noise, NeuralCloudNoisePlace(tile.c + offset), mip).r;
    return value;
}

struct Weather
{
    vec2 uv;
    float coverage;
    float selector;
};

struct Stencil
{
    Weather weather;
    float gradient;
    vec3 point;
    float classification;
    float coverage;
    float shape;
    float height;
    Tile tile;
};

float CloudMass(vec3 point, vec3 planet, float inner, float outer)
{
    vec3 world = (uboCloudLayerDynamicData.worldToCloud * vec4(point, 1.0)).xyz;
    float kind;
    float coverage = GetCoverageAndCloudType(world, inner, kind);
    float height = GetHeightFraction(point, planet, inner, outer);
    return height < 0.0 || height > 1.0 ? -1.0 : coverage + GetVerticalProfile(height, kind).x - 1.0;
}
