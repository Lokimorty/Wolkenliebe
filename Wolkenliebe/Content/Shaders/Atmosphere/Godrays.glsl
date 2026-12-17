#ifndef GODRAYS_GLSL_INCLUDED
#define GODRAYS_GLSL_INCLUDED

#include "AtmosphereData.glsl"
#include "AtmosphereLuts.glsl"
#include "../Clouds/ShadowVolume/ShadowVolume.glsl"
#include "../VolumetricTrail/TrailShadows.glsl"

vec3 GetVolumetricTerrainShadowsShadowedInscatter(vec3 worldViewDir, float atmosphereStartDistance,
    float atmosphereEndDistance, float rayDithering, int iterations, sampler2DArray transmittanceLut,
    float lutLayer, ShadowUBO shadowUbo, out vec3 weightedPosition)
{
    vec3 shadowedInscatter = vec3(0.0);
    vec2 transmittanceLutDimensions = textureSize(transmittanceLut, 0).xy;
    float inAtmosphereDistance = atmosphereEndDistance - atmosphereStartDistance;

    if (inAtmosphereDistance < 0.0)
        return shadowedInscatter;

    float currentStepSize = inAtmosphereDistance / iterations;
    vec3 rayPosition = worldViewDir * atmosphereStartDistance;

    vec3 planetPosition = atmosphereDataUbo.planetPositionAndPackedScreenStartCoords.xyz;
    AtmosphereData atmosphereData = atmosphereDataUbo.atmosphereData;

    vec3 directionToSun = normalize(global.lighting.sunPosition.xyz - planetPosition);
    float dotViewDirSunDir = dot(worldViewDir, normalize(global.lighting.sunPosition.xyz));

    float rPhase = RayleighPhaseFunction(dotViewDirSunDir);
    vec3 mPhase = MiePhaseFunction(dotViewDirSunDir, atmosphereData.miePhaseFunctionAsymmetry.xyz);

    vec3 rayleighAbsorption = atmosphereData.rayleighCoefficientsAndScaleHeight.xyz;
    vec3 mieAbsorption = atmosphereData.mieCoefficientsAndScaleHeight.xyz * atmosphereData.mieAbsorptionMultiplier;

    float rayleighScaleHeight = atmosphereData.rayleighCoefficientsAndScaleHeight.w;
    float mieScaleHeight = atmosphereData.mieCoefficientsAndScaleHeight.w;

    vec3 rayleighCoefficients = atmosphereData.rayleighCoefficientsAndScaleHeight.xyz;
    vec3 mieCoefficients = atmosphereData.mieCoefficientsAndScaleHeight.xyz;

    vec3 totalTransmittance = vec3(1.0);

    float totalShadow = 0.0;

    rayPosition -= worldViewDir * currentStepSize * rayDithering;

    weightedPosition = vec3(0.0);
    float totalWeight = 0.0;

    for (int iteration = 0; iteration < iterations; iteration++)
    {
        rayPosition += worldViewDir * currentStepSize;

        vec3 planetRelativePosition = rayPosition - planetPosition;
        float distanceFromPlanetCenter = length(planetRelativePosition);
        vec3 zenithDirection = planetRelativePosition / distanceFromPlanetCenter;

        float sunShadowFactor = getSunShadow(shadowUbo, rayPosition, zenithDirection) *
            GetTrailShadowTransmittance(rayPosition);

        float seaLevelAltitude = max(distanceFromPlanetCenter - atmosphereData.bottomRadius, 0.0);
        vec2 densityFalloff = exp(-seaLevelAltitude / vec2(rayleighScaleHeight, mieScaleHeight));
        float ozoneDensity = saturate(1.0 - abs(seaLevelAltitude - atmosphereData.ozoneCoefficientsAndAltitude.w) / atmosphereData.ozoneExtent);
        vec3 localAbsorption = rayleighAbsorption * densityFalloff.x + mieAbsorption * densityFalloff.y + atmosphereData.ozoneCoefficientsAndAltitude.xyz * ozoneDensity;
        vec3 stepTransmittance = exp(-localAbsorption * currentStepSize);

        vec3 lightReceived = GetTransmittanceFromLut(atmosphereDataUbo.planetRadius, atmosphereData.bottomRadius, atmosphereData.topRadius,
            distanceFromPlanetCenter, dot(zenithDirection, directionToSun), transmittanceLut, lutLayer, transmittanceLutDimensions);

        vec3 lightShadowed = (1.0 - sunShadowFactor) * lightReceived;
        vec3 integrationWeight = lightShadowed * totalTransmittance * (vec3(1.0) - stepTransmittance) / localAbsorption;

        shadowedInscatter += integrationWeight * (rPhase * densityFalloff.x * rayleighCoefficients + mPhase * densityFalloff.y * mieCoefficients);

        float densityWeight = length(totalTransmittance * (densityFalloff.x * rayleighCoefficients + densityFalloff.y * mieCoefficients));
        totalTransmittance *= stepTransmittance;

        weightedPosition += densityWeight * rayPosition;
        totalWeight += densityWeight;
    }

    if (totalWeight > 0.0)
    {
        weightedPosition /= totalWeight;
    }

    return shadowedInscatter;
}

vec3 GetVolumetricTerrainAndCloudShadows(vec3 worldViewDir, float atmosphereStartDistance,
    float atmosphereEndDistance, float rayDithering, int iterations, sampler2DArray transmittanceLut,
    float lutLayer, ShadowUBO shadowUbo, sampler3D shadowVolume, mat3 worldToVolume, vec3 volumeOrigin, float volumeMinRadius,
    float volumeMaxRadius, out vec3 weightedPosition)
{
    vec3 shadowedInscatter = vec3(0.0);
    vec2 transmittanceLutDimensions = textureSize(transmittanceLut, 0).xy;
    float inAtmosphereDistance = atmosphereEndDistance - atmosphereStartDistance;

    if (inAtmosphereDistance < 0.0)
        return shadowedInscatter;

    float currentStepSize = inAtmosphereDistance / iterations;
    vec3 rayPosition = worldViewDir * atmosphereStartDistance;

    vec3 planetPosition = atmosphereDataUbo.planetPositionAndPackedScreenStartCoords.xyz;
    AtmosphereData atmosphereData = atmosphereDataUbo.atmosphereData;

    vec3 directionToSun = normalize(global.lighting.sunPosition.xyz - planetPosition);
    float dotViewDirSunDir = dot(worldViewDir, normalize(global.lighting.sunPosition.xyz));

    float rPhase = RayleighPhaseFunction(dotViewDirSunDir);
    vec3 mPhase = MiePhaseFunction(dotViewDirSunDir, atmosphereData.miePhaseFunctionAsymmetry.xyz);

    mPhase *= 0.95;

    vec3 rayleighAbsorption = atmosphereData.rayleighCoefficientsAndScaleHeight.xyz;
    vec3 mieAbsorption = atmosphereData.mieCoefficientsAndScaleHeight.xyz * atmosphereData.mieAbsorptionMultiplier;

    float rayleighScaleHeight = atmosphereData.rayleighCoefficientsAndScaleHeight.w;
    float mieScaleHeight = atmosphereData.mieCoefficientsAndScaleHeight.w;

    vec3 rayleighCoefficients = atmosphereData.rayleighCoefficientsAndScaleHeight.xyz;
    vec3 mieCoefficients = atmosphereData.mieCoefficientsAndScaleHeight.xyz;

    vec3 totalTransmittance = vec3(1.0);

    float totalShadow = 0.0;

    rayPosition -= worldViewDir * currentStepSize * rayDithering;

    weightedPosition = vec3(0.0);
    float totalWeight = 0.0;

    for (int iteration = 0; iteration < iterations; iteration++)
    {
        rayPosition += worldViewDir * currentStepSize;

        vec3 planetRelativePosition = rayPosition - planetPosition;
        float distanceFromPlanetCenter = length(planetRelativePosition);
        vec3 zenithDirection = planetRelativePosition / distanceFromPlanetCenter;

        float sunShadowFactor = getSunShadow(shadowUbo, rayPosition, zenithDirection) *
            GetTrailShadowTransmittance(rayPosition);

        float seaLevelAltitude = max(distanceFromPlanetCenter - atmosphereData.bottomRadius, 0.0);
        vec2 densityFalloff = exp(-seaLevelAltitude / vec2(rayleighScaleHeight, mieScaleHeight));
        float ozoneDensity = saturate(1.0 - abs(seaLevelAltitude - atmosphereData.ozoneCoefficientsAndAltitude.w) / atmosphereData.ozoneExtent);
        vec3 localAbsorption = rayleighAbsorption * densityFalloff.x + mieAbsorption * densityFalloff.y + atmosphereData.ozoneCoefficientsAndAltitude.xyz * ozoneDensity;
        vec3 stepTransmittance = exp(-localAbsorption * currentStepSize);

        if (sunShadowFactor != 0.0)
        {
            vec3 intersection;
            if (GetShadowVolumeSamplePosition(rayPosition, planetPosition, directionToSun,
                volumeMinRadius, volumeMaxRadius, intersection))
            {
                float density = SampleShadowVolumeDensity(intersection, planetPosition,
                    shadowVolume, volumeMinRadius, volumeMaxRadius, volumeOrigin, worldToVolume);
                sunShadowFactor *= exp(-density);
            }
        }

        float blocked = 1.0 - sunShadowFactor;
        if (blocked != 0.0)
        {
            vec3 light = GetTransmittanceFromLut(atmosphereDataUbo.planetRadius,
                atmosphereData.bottomRadius, atmosphereData.topRadius, distanceFromPlanetCenter,
                dot(zenithDirection, directionToSun), transmittanceLut, lutLayer, transmittanceLutDimensions);
            vec3 weight = blocked * light * totalTransmittance * (vec3(1.0) - stepTransmittance) / localAbsorption;
            shadowedInscatter += weight * (rPhase * densityFalloff.x * rayleighCoefficients
                + mPhase * densityFalloff.y * mieCoefficients);
        }

        float densityWeight = length(totalTransmittance * (densityFalloff.x * rayleighCoefficients + densityFalloff.y * mieCoefficients));
        totalTransmittance *= stepTransmittance;

        weightedPosition += densityWeight * rayPosition;
        totalWeight += densityWeight;
    }

    if (totalWeight > 0.0)
    {
        weightedPosition /= totalWeight;
    }

    return shadowedInscatter;
}

#endif
