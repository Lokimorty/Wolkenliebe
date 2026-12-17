#ifndef ATMOSPHERE_FUNCTIONS_GLSL_INCLUDED
#define ATMOSPHERE_FUNCTIONS_GLSL_INCLUDED

#include "AtmosphereData.glsl"
#include "AtmosphereLuts.glsl"

float RayleighPhaseFunction(float cosLight)
{
    return (3.0 / (16.0 * PI)) * (1.0 + cosLight * cosLight);
}

vec3 MiePhaseFunction(float cosLight, vec3 asymmetry)
{
    vec3 asymmetrySq = asymmetry * asymmetry;

    vec3 denom = 1.0 + asymmetrySq - 2.0 * asymmetry * cosLight;
    float numerator = 1.0 + cosLight * cosLight;

    return 1.5 / (4.0 * PI) * (1.0 - asymmetrySq) * pow(denom, vec3(-1.5)) * numerator / (2.0 + asymmetrySq);
}

void RaymarchAtmosphere(vec3 worldViewDir, float startDistance, float distanceToTravel, vec3 planetPosition,
    vec3 directionToSun, float planetRadius, AtmosphereData atmosphereData, int iterations, sampler2DArray transmittanceLut,
    float lutLayer, vec2 transmittanceLutDimensions, out vec3 inscatter, out vec3 transmittance,
    out vec3 multipleScatteringTransferFactor, out vec3 inscatterIsotropic
    #ifdef USE_MULTIPLE_SCATTERING_LUT
    , sampler2DArray multipleScatteringLut
    #endif
)
{
    vec3 currentPosition = worldViewDir * startDistance;
    float stepSize = distanceToTravel / iterations;

    vec3 totalTransmittance  = vec3(1.0);
    vec3 rayleighInscatter = vec3(0.0);
    vec3 mieInscatter = vec3(0.0);

    multipleScatteringTransferFactor = vec3(0.0);
    inscatter = vec3(0.0);
    inscatterIsotropic = vec3(0.0);

    vec3 rayleighAbsorption = atmosphereData.rayleighCoefficientsAndScaleHeight.xyz;
    vec3 mieAbsorption = atmosphereData.mieCoefficientsAndScaleHeight.xyz * atmosphereData.mieAbsorptionMultiplier;

    for (int i = 0; i < iterations; i++)
    {
        currentPosition += stepSize * worldViewDir;

        vec3 planetRelativePosition = currentPosition - planetPosition;
        float distanceFromPlanetCenter = length(planetRelativePosition);
        vec3 zenithDirection = planetRelativePosition / distanceFromPlanetCenter;

        float seaLevelAltitude = max(distanceFromPlanetCenter - atmosphereData.bottomRadius, 0.0);
        vec2 densityFalloff = exp(-seaLevelAltitude / vec2(atmosphereData.rayleighCoefficientsAndScaleHeight.w, atmosphereData.mieCoefficientsAndScaleHeight.w));
        float ozoneDensity = saturate(1.0 - abs(seaLevelAltitude - atmosphereData.ozoneCoefficientsAndAltitude.w) / atmosphereData.ozoneExtent);
        vec3 localAbsorption = rayleighAbsorption * densityFalloff.x + mieAbsorption * densityFalloff.y + atmosphereData.ozoneCoefficientsAndAltitude.xyz * ozoneDensity;
        vec3 stepTransmittance = exp(-localAbsorption * stepSize);

        float sunCosZenith = dot(zenithDirection, directionToSun);
        vec3 lightReceived = GetTransmittanceFromLut(planetRadius, atmosphereData.bottomRadius, atmosphereData.topRadius,
                                distanceFromPlanetCenter, sunCosZenith, transmittanceLut, lutLayer, transmittanceLutDimensions);

        vec3 integrationWeight = totalTransmittance * (vec3(1.0) - stepTransmittance) / localAbsorption;

        vec3 currentRayleighInscatter = densityFalloff.x * atmosphereData.rayleighCoefficientsAndScaleHeight.xyz;
        vec3 currentMieInscatter      = densityFalloff.y * atmosphereData.mieCoefficientsAndScaleHeight.xyz;

        multipleScatteringTransferFactor += integrationWeight * (currentRayleighInscatter + currentMieInscatter);

        #if defined(USE_MULTIPLE_SCATTERING_LUT)
            vec2 multipleScatteringLutCoords = GetMultiScatteringLutCoordsFromPhysicalParameters(sunCosZenith,
                                    seaLevelAltitude, atmosphereData.bottomRadius, atmosphereData.topRadius);

            vec3 multipleScatteringLight = textureLod(multipleScatteringLut, vec3(multipleScatteringLutCoords, lutLayer), 0.0).rgb;

            inscatter += integrationWeight * multipleScatteringLight * (currentRayleighInscatter + currentMieInscatter);
        #endif

        integrationWeight *= lightReceived;
        rayleighInscatter += integrationWeight * currentRayleighInscatter;
        mieInscatter      += integrationWeight * currentMieInscatter;

        totalTransmittance *= stepTransmittance;
    }

    float dotViewDirSunDir = dot(worldViewDir, directionToSun);

    float uniformPhase = 1.0 / (4.0 * PI);
    vec3 miePhase = MiePhaseFunction(dotViewDirSunDir, atmosphereData.miePhaseFunctionAsymmetry.xyz);
    float rayleighPhase = RayleighPhaseFunction(dotViewDirSunDir);

    inscatter += rayleighInscatter * rayleighPhase + mieInscatter * miePhase;
    inscatterIsotropic += uniformPhase * (rayleighInscatter + mieInscatter);

    transmittance = totalTransmittance;
}

vec3 RaymarchTransmittance(vec3 worldViewDir, float startDistance, float distanceToTravel, vec3 planetPosition,
                            AtmosphereData atmosphereData, int iterations)
{
    vec3 currentPosition = worldViewDir * startDistance;
    float stepSize = distanceToTravel / iterations;

    vec3 rayleighAbsorption = atmosphereData.rayleighCoefficientsAndScaleHeight.xyz;
    vec3 mieAbsorption = atmosphereData.mieCoefficientsAndScaleHeight.xyz * atmosphereData.mieAbsorptionMultiplier;

    vec3 transmittance  = vec3(1.0);

    for (int i = 0; i < iterations; i++)
    {
        currentPosition += stepSize * worldViewDir;

        vec3 planetRelativePosition = currentPosition - planetPosition;
        float distanceFromPlanetCenter = length(planetRelativePosition);

        float seaLevelAltitude = max(distanceFromPlanetCenter - atmosphereData.bottomRadius, 0.0);
        vec2 densityFalloff = exp(-seaLevelAltitude / vec2(atmosphereData.rayleighCoefficientsAndScaleHeight.w, atmosphereData.mieCoefficientsAndScaleHeight.w));
        float ozoneDensity = saturate(1.0 - abs(seaLevelAltitude - atmosphereData.ozoneCoefficientsAndAltitude.w) / atmosphereData.ozoneExtent);

        vec3 localAbsorption = rayleighAbsorption * densityFalloff.x + mieAbsorption * densityFalloff.y + atmosphereData.ozoneCoefficientsAndAltitude.xyz * ozoneDensity;
        vec3 stepTransmittance = exp(-localAbsorption * stepSize);

        transmittance *= stepTransmittance;
    }

    return transmittance;
}

#endif
