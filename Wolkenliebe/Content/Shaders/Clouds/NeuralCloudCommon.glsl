#ifndef NEURAL_CLOUD_COMMON_GLSL_INCLUDED
#define NEURAL_CLOUD_COMMON_GLSL_INCLUDED

// Draine lobe for 20 micrometer droplets, Jendersie and d'Eon, 2023.
float NeuralCloudPhase(float cosTheta)
{
    const float g = 0.59379;
    const float alpha = 27.114;
    float denom = 1.0 + g * g - 2.0 * g * cosTheta;
    return (1.0 / (4.0 * PI)) * (1.0 - g * g) / (denom * sqrt(denom))
        * (1.0 + alpha * cosTheta * cosTheta) / (1.0 + alpha * (1.0 + 2.0 * g * g) / 3.0);
}

#define NEURAL_CLOUD_WATER_DENSITY 6.0

#ifndef NEURAL_CLOUD_GROUND_ALBEDO
#define NEURAL_CLOUD_GROUND_ALBEDO 0.10
#endif

vec3 NeuralGroundRadiance(vec3 sunIrradianceAtGround, vec3 skyRadianceAtGround, float cosSunZenith, float cloudOpticalDepthAbove)
{
    float cloudTransmittance = 1.0 / (1.0 + 0.18 * cloudOpticalDepthAbove);
    vec3 irradiance = sunIrradianceAtGround * max(cosSunZenith, 0.0) * cloudTransmittance + PI * skyRadianceAtGround;
    return (NEURAL_CLOUD_GROUND_ALBEDO / PI) * irradiance;
}

#define NEURAL_CLOUD_HIGHLIGHT_ROLLOFF 1
#define NEURAL_CLOUD_HIGHLIGHT_KNEE 0.6
#define NEURAL_CLOUD_HIGHLIGHT_WHITE 1.15

// The linear tail keeps the inverse finite.
#define NEURAL_CLOUD_HIGHLIGHT_LINEAR 0.98

vec3 NeuralCloudHighlightRolloff(vec3 radiance)
{
#if NEURAL_CLOUD_HIGHLIGHT_ROLLOFF
    float luminance = dot(radiance, vec3(0.2126, 0.7152, 0.0722));
    float excess = luminance - NEURAL_CLOUD_HIGHLIGHT_KNEE;
    if (excess > 0.0)
    {
        float range = NEURAL_CLOUD_HIGHLIGHT_WHITE - NEURAL_CLOUD_HIGHLIGHT_KNEE;
        float linearStart = range * NEURAL_CLOUD_HIGHLIGHT_LINEAR / (1.0 - NEURAL_CLOUD_HIGHLIGHT_LINEAR);
        float rolled = excess <= linearStart ? range * excess / (excess + range)
                                             : range * NEURAL_CLOUD_HIGHLIGHT_LINEAR + (excess - linearStart);
        radiance *= (NEURAL_CLOUD_HIGHLIGHT_KNEE + rolled) / luminance;
    }
#endif
    return radiance;
}

vec3 NeuralCloudHighlightUnroll(vec3 radiance)
{
#if NEURAL_CLOUD_HIGHLIGHT_ROLLOFF
    float luminance = dot(radiance, vec3(0.2126, 0.7152, 0.0722));
    float excess = luminance - NEURAL_CLOUD_HIGHLIGHT_KNEE;
    if (excess > 0.0)
    {
        float range = NEURAL_CLOUD_HIGHLIGHT_WHITE - NEURAL_CLOUD_HIGHLIGHT_KNEE;
        float linearStart = range * NEURAL_CLOUD_HIGHLIGHT_LINEAR;
        float unrolled = excess <= linearStart ? range * excess / (range - excess)
                                               : linearStart / (1.0 - NEURAL_CLOUD_HIGHLIGHT_LINEAR) + (excess - linearStart);
        radiance *= (NEURAL_CLOUD_HIGHLIGHT_KNEE + unrolled) / luminance;
    }
#endif
    return radiance;
}

#endif
