#ifndef NEURAL_GODRAYS_GLSL_INCLUDED
#define NEURAL_GODRAYS_GLSL_INCLUDED

vec3 NeuralGodraysQuarter(vec3 worldViewDir, float atmosphereStartDistance, float atmosphereEndDistance,
    float rayDithering, int iterations, int first, sampler2DArray transmittanceLut, float lutLayer,
    ShadowUBO shadowUbo, out vec2 along)
{
    vec3 shadowedInscatter = vec3(0.0);
    along = vec2(0.0);
    vec2 transmittanceLutDimensions = textureSize(transmittanceLut, 0).xy;
    float inAtmosphereDistance = atmosphereEndDistance - atmosphereStartDistance;

    if (inAtmosphereDistance < 0.0)
        return shadowedInscatter;

    vec3 planetPosition = atmosphereDataUbo.planetPositionAndPackedScreenStartCoords.xyz;
    AtmosphereData atmosphereData = atmosphereDataUbo.atmosphereData;
    float height = length(planetPosition) - atmosphereData.bottomRadius;
    float scale = atmosphereData.rayleighCoefficientsAndScaleHeight.w;
    float focus = smoothstep(8.0 * scale, 32.0 * scale, inAtmosphereDistance)
        * (1.0 - smoothstep(2.0 * scale, 4.0 * scale, height));
    float meanStep = inAtmosphereDistance / float(iterations);
    float gradient = focus / float(iterations);

    vec3 directionToSun = normalize(global.lighting.sunPosition.xyz - planetPosition);
    float dotViewDirSunDir = dot(worldViewDir, normalize(global.lighting.sunPosition.xyz));

    float rPhase = RayleighPhaseFunction(dotViewDirSunDir);
    vec3 mPhase = MiePhaseFunction(dotViewDirSunDir, atmosphereData.miePhaseFunctionAsymmetry.xyz);
#ifndef GODRAYS_NO_CLOUD_SHADOWS
    mPhase *= 0.95;
#endif

    vec3 rayleighAbsorption = atmosphereData.rayleighCoefficientsAndScaleHeight.xyz;
    vec3 mieAbsorption = atmosphereData.mieCoefficientsAndScaleHeight.xyz * atmosphereData.mieAbsorptionMultiplier;

    float rayleighScaleHeight = atmosphereData.rayleighCoefficientsAndScaleHeight.w;
    float mieScaleHeight = atmosphereData.mieCoefficientsAndScaleHeight.w;

    vec3 rayleighCoefficients = atmosphereData.rayleighCoefficientsAndScaleHeight.xyz;
    vec3 mieCoefficients = atmosphereData.mieCoefficientsAndScaleHeight.xyz;

    vec3 transmission = vec3(1.0);

    for (int stepIndex = first; stepIndex < iterations; stepIndex += 4)
    {
        float k = float(stepIndex - first);
        float width = min(4.0, float(iterations) - k);
        float start = k * meanStep * (1.0 - focus + k * gradient);
        float currentStepSize = meanStep * (1.0 - focus + (2.0 * k + width) * gradient);
        float distance = atmosphereStartDistance + start + currentStepSize * (float(first + 1) - rayDithering);
        vec3 rayPosition = worldViewDir * distance;
        vec3 planetRelativePosition = rayPosition - planetPosition;
        float distanceFromPlanetCenter = length(planetRelativePosition);
        vec3 zenithDirection = planetRelativePosition / distanceFromPlanetCenter;

        float seaLevelAltitude = max(distanceFromPlanetCenter - atmosphereData.bottomRadius, 0.0);
        vec2 densityFalloff = exp(-seaLevelAltitude / vec2(rayleighScaleHeight, mieScaleHeight));
        float ozoneDensity = saturate(1.0 - abs(seaLevelAltitude - atmosphereData.ozoneCoefficientsAndAltitude.w) / atmosphereData.ozoneExtent);
        vec3 localAbsorption = rayleighAbsorption * densityFalloff.x + mieAbsorption * densityFalloff.y + atmosphereData.ozoneCoefficientsAndAltitude.xyz * ozoneDensity;
        vec3 stepTransmittance = exp(-localAbsorption * currentStepSize);
        vec3 squared = stepTransmittance * stepTransmittance;
        vec3 totalTransmittance = transmission * (first == 0 ? vec3(1.0) : first == 1 ? stepTransmittance
            : first == 2 ? squared : squared * stepTransmittance);

        vec3 lightReceived = GetTransmittanceFromLut(atmosphereDataUbo.planetRadius, atmosphereData.bottomRadius, atmosphereData.topRadius,
            distanceFromPlanetCenter, dot(zenithDirection, directionToSun), transmittanceLut, lutLayer, transmittanceLutDimensions);

        float sunShadowFactor = 0.0;
        if (any(notEqual(lightReceived, vec3(0.0))))
        {
            sunShadowFactor = getSunShadow(shadowUbo, rayPosition, zenithDirection) *
                GetTrailShadowTransmittance(rayPosition);
        }

        float cloudShadowFactor = 1.0;
#ifndef GODRAYS_NO_CLOUD_SHADOWS
        vec3 shadowVolumeIntersection;
        if (sunShadowFactor != 0.0 && GetShadowVolumeSamplePosition(rayPosition, planetPosition,
            directionToSun, uboShadowVolume.bottomVolumeRadius, uboShadowVolume.topVolumeRadius, shadowVolumeIntersection))
        {
            float shadowVolumeDensity = SampleShadowVolumeDensity(shadowVolumeIntersection, planetPosition, shadowVolume,
                uboShadowVolume.bottomVolumeRadius, uboShadowVolume.topVolumeRadius, uboShadowVolume.volumeOrigin.xyz,
                mat3(uboShadowVolume.worldToVolume));

            cloudShadowFactor = exp(-shadowVolumeDensity);
        }
#endif

        vec3 lightShadowed = (1.0 - sunShadowFactor * cloudShadowFactor) * lightReceived;
        vec3 integrationWeight = lightShadowed * totalTransmittance * (vec3(1.0) - stepTransmittance) / localAbsorption;

        shadowedInscatter += integrationWeight * (rPhase * densityFalloff.x * rayleighCoefficients + mPhase * densityFalloff.y * mieCoefficients);

        float densityWeight = length(totalTransmittance * (densityFalloff.x * rayleighCoefficients + densityFalloff.y * mieCoefficients));
        along += densityWeight * currentStepSize * vec2(distance, 1.0);

        transmission *= squared * squared;
    }

    return shadowedInscatter;
}

#define NEURAL_GODRAYS_GROUP 8

shared vec4 neuralGodraysOfRay[NEURAL_GODRAYS_GROUP * NEURAL_GODRAYS_GROUP];
shared vec2 neuralGodraysAlongRay[NEURAL_GODRAYS_GROUP * NEURAL_GODRAYS_GROUP];

#define NEURAL_GODRAYS_SAME_AIR 0.1

int NeuralGodraysFirst(uvec2 ray)
{
    return int(ray.x & 1u) + 2 * int(ray.y & 1u);
}

// Nonpositive lengths mark inactive rays at the workgroup barrier.
vec4 ResolveShadowedAir(vec3 steps, float reach, vec2 along)
{
    neuralGodraysOfRay[gl_LocalInvocationIndex] = vec4(steps, reach);
    neuralGodraysAlongRay[gl_LocalInvocationIndex] = along;
    barrier();
    ivec2 center = ivec2(gl_LocalInvocationID.xy);
    vec3 haze = vec3(0.0);
    vec2 moments = vec2(0.0);
    const int iterations = VOLUMETRIC_TERRAIN_SHADOWS_RAYMARCHING_ITERATIONS;
    float samples = 0.0;
    for (int y = -1; y <= 1; ++y)
    {
        for (int x = -1; x <= 1; ++x)
        {
            ivec2 pos = abs(center + ivec2(x, y));
            pos = min(pos, 2 * (NEURAL_GODRAYS_GROUP - 1) - pos);
            int at = pos.x + NEURAL_GODRAYS_GROUP * pos.y;
            vec4 ray = neuralGodraysOfRay[at];
            if (ray.w <= 0.0 || abs(ray.w - reach) > NEURAL_GODRAYS_SAME_AIR * reach)
                continue;
            float weight = (x == 0 ? 1.0 : 0.5) * (y == 0 ? 1.0 : 0.5);
            int phase = NeuralGodraysFirst(uvec2(pos));
            haze += weight * ray.xyz;
            moments += weight * neuralGodraysAlongRay[at];
            samples += weight * float((iterations + 3 - phase) / 4);
        }
    }
    float scale = float(iterations) / max(samples, 1.0);
    return vec4(haze * scale, moments.y > 0.0 ? moments.x / moments.y : 0.0);
}

#endif
