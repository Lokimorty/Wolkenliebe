#ifndef SCATTERING_FUNCTIONS_GLSL_INCLUDED
#define SCATTERING_FUNCTIONS_GLSL_INCLUDED

float BeerAbsorption(float density)
{
    return exp(-density);
}

// Wrenninge, Oz the Great and Volumetric, 2013.
float BeerAbsorptionMultipleScattering(float density)
{
    return 1.0 / (1.0 + 0.35 * density + 0.065 * density * density);
}

// Henyey and Greenstein, Astrophysical Journal 93, 1941.
float HenyeyGreensteinPhaseFunction(float eccentricity, float viewDirDotLight)
{
    return (1.0 - eccentricity * eccentricity) / (4.0 * PI * pow(1.0 + eccentricity * eccentricity
                                                 - 2.0 * eccentricity * viewDirDotLight, 3.0/2.0));
}

// Multi-lobe phase function adapted from the Red Dead Redemption 2 presentation, 2019.
void GetPhaseFunctions(float dotLight, out float directLightingPhaseFunction, out float indirectLightingPhaseFunction)
{
    directLightingPhaseFunction = 0.2 * HenyeyGreensteinPhaseFunction(0.8, dotLight);

    indirectLightingPhaseFunction = 2.5 * HenyeyGreensteinPhaseFunction(0.2, dotLight) +
                                    0.7 * HenyeyGreensteinPhaseFunction(-0.4, dotLight);
}

// Dark edge approximation adapted from Nubis, SIGGRAPH 2023.
float GetMultipleScatteringEdgeEffect(float dimensionalProfile, float noiseProfile)
{
    float depth = saturate(noiseProfile + dimensionalProfile);
    return smoothstep(0.0, 1.0, depth);
}

float GetCloudScatteredLight(float densityToLight, float directLightingPhaseFunction, float indirectLightingPhaseFunction,
    float multipleScatteringEdgeEffect, float multipleScatteringBrightness)
{
    return BeerAbsorption(densityToLight) * directLightingPhaseFunction +
        BeerAbsorptionMultipleScattering(densityToLight) * indirectLightingPhaseFunction * multipleScatteringEdgeEffect * multipleScatteringBrightness;
}

float GetSkyComponentOcclusion(float dimensionalProfile)
{
    return BeerAbsorptionMultipleScattering(dimensionalProfile * 3.0);
}

vec3 GetCloudSkyLight(vec3 skyAmbient)
{
    float skyLightBrightness = 0.6; float skyLightSaturation = 0.6;
    return mix(vec3(length(skyAmbient)), skyAmbient, skyLightSaturation) * skyLightBrightness;
}

float GetAmbientVolumeSkyVisibility(float ambientVolumeDensity)
{
    return BeerAbsorptionMultipleScattering(ambientVolumeDensity) * 0.7 + 0.3;
}

#define CLOUD_SUN_LIGHT_BRIGHTNESS (8.0 / 9.0)
#define CLOUD_SKY_LIGHT_BRIGHTNESS 8.0

vec3 GetCloudLight(vec3 sunLitComponent, vec3 skyLitComponent, vec3 sunToCloudTransmittance, vec3 skyLight)
{
    return CLOUD_SUN_LIGHT_BRIGHTNESS * sunLitComponent * sunToCloudTransmittance +
        CLOUD_SKY_LIGHT_BRIGHTNESS * skyLitComponent * skyLight;
}

// Ambient approximation adapted from the Horizon Zero Dawn presentation, 2015.
float ApplyErosion(float highDetail, float lowDetail, float erosionMaxDepth, float edgeSharpness, out float erodedValue)
{
    highDetail = highDetail * erosionMaxDepth + (1.0 - erosionMaxDepth);

    float threshold = 1.0 - lowDetail;
    erodedValue = highDetail - threshold;

    return clamp(erodedValue / (1.0 - edgeSharpness), 0.0, 1.0);
}

#endif
