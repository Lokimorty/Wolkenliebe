#include "NeuralCloudCommon.glsl"

float NearbyDensity(Stencil s, vec2 properties, vec3 velocity, float slope, sampler3D noise, float t)
{
    vec2 vertical = GetVerticalProfile(s.height + t * slope, s.classification);
    float shape = s.coverage + vertical.x - 1.0;
    if (shape < 0.01)
        return 0.0;
    if (properties.y < 1.0 && shape - CLOUD_EROSION_MAX_DEPTH >= 1.001 * (1.0 - properties.y))
        return properties.x * vertical.y;
    float erosion;
    float value = ConeNoise(s.tile, noise, t * velocity, 0.0);
    float density = ApplyErosion(value, shape, CLOUD_EROSION_MAX_DEPTH, properties.y, erosion);
    return density * properties.x * vertical.y;
}

float BeamDensity(vec3 point, vec3 planet, float inner, float outer, sampler3D noise, vec2 mip)
{
    vec2 weather;
    return GetCloudDensity(point, planet, inner, outer, noise, mip, false, weather);
}

// Segment directions point away from the collision.
float Segment(vec3 point, vec3 planet, vec3 direction, float radius, float width, float inner, float outer)
{
    vec3 end = point + direction * radius;
    float h = GetHeightFraction(end, planet, inner, outer);
    if (h < 0.0 || h > 1.0)
        return 0.0;
    float density = BeamDensity(end, planet, inner, outer, noiseTexture, vec2(0.0));
    return NEURAL_CLOUD_WATER_DENSITY * width * max(density, 0.0);
}

float LocalSegment(Stencil s, vec2 properties, vec3 direction, float radius, float width, vec3 up, float thickness)
{
    float slope = dot(up, direction) / thickness;
    float h = s.height + radius * slope;
    if (h < 0.0 || h > 1.0)
        return 0.0;
    vec3 velocity = mat3(uboCloudLayerDynamicData.worldToCloud) * direction * uboCloudLayer.minInvNoiseScale;
    float density = NearbyDensity(s, properties, velocity, slope, noiseTexture, radius);
    return NEURAL_CLOUD_WATER_DENSITY * width * max(density, 0.0);
}

float UpperDepth(vec3 point, vec3 planet)
{
    return SampleShadowVolumeDensity(point, planet, shadowVolume, uboShadowVolume.bottomVolumeRadius,
        uboShadowVolume.topVolumeRadius, uboShadowVolume.volumeOrigin.xyz, mat3(uboShadowVolume.worldToVolume));
}

vec2 UpperBeam(vec3 point, vec3 planet, vec3 sun, float inner, float outer, sampler3D noise, vec2 mip,
    float reach, float phase)
{
    if (reach <= 0.0)
        return vec2(0.0);
    int count = max(1, uboCloudLayer.lightRaymarchingSamples);
    float width = reach * 3.0 / (exp2(2.0 * float(count)) - 1.0);
    float travelled = 0.0;
    float depth = 0.0;
    for (int i = 0; i < count; ++i)
    {
        float d = travelled + width * fract(phase + float(i) * GOLDEN_RATIO_FRACTIONAL_PART);
        depth += width * BeamDensity(point + sun * d, planet, inner, outer, noise, mip);
        travelled += width;
        width *= 4.0;
    }

    float far = max(0.0, UpperDepth(point + sun * reach, planet));
    return vec2(min(69.07755, depth + far), far);
}
