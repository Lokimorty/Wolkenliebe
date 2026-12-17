#ifndef NEURAL_TRAIL_LIGHTING_GLSL_INCLUDED
#define NEURAL_TRAIL_LIGHTING_GLSL_INCLUDED

#include "../Clouds/NeuralCloudCommon.glsl"

vec3 g_neuralTrailGroundComponent = vec3(0.0);

// Bulk reflectance to single-scattering albedo.
float NeuralTrailAlbedo(float tone)
{
    tone = clamp(tone, 0.0, 1.0);
    float s = (1.0 - tone) / (1.0 + 0.5 * tone);
    return (1.0 - s * s) / (1.0 - 0.83 * s * s);
}

vec3 NeuralTrailScatterColor(vec3 sampleColor, out float albedo)
{
    float tone = dot(sampleColor, vec3(1.0 / 3.0));
    albedo = NeuralTrailAlbedo(tone);
    return tone > 1e-4 ? sampleColor * (albedo / tone) : vec3(albedo);
}

// Local offsets use radii measured from the trail axis or the fireball center.
vec3 g_neuralTrailAxis;
vec3 g_neuralTrailRadial;
float g_neuralTrailWeight;
float g_neuralTrailBallRadius;
float g_neuralTrailBallWeight;

void NeuralTrailResetGeometry()
{
    g_neuralTrailAxis = vec3(0.0);
    g_neuralTrailRadial = vec3(0.0);
    g_neuralTrailWeight = 0.0;
    g_neuralTrailBallRadius = 0.0;
    g_neuralTrailBallWeight = 0.0;
}

void NeuralTrailAccumulateBall(vec3 offset, float radius, float weight)
{
    g_neuralTrailRadial += weight * offset;
    g_neuralTrailWeight += weight;
    g_neuralTrailBallRadius += weight * radius;
    g_neuralTrailBallWeight += weight;
}

void NeuralTrailAccumulateSegment(vec3 direction, vec3 offset, float weight)
{
    float squared = dot(direction, direction);
    if (squared > 1e-8)
        g_neuralTrailAxis += weight * direction * inversesqrt(squared);
    g_neuralTrailRadial += weight * offset;
    g_neuralTrailWeight += weight;
}

float NeuralTrailRadius()
{
    return g_neuralTrailBallRadius / max(g_neuralTrailBallWeight, 1.0e-12);
}

#endif
