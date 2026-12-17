#ifndef EXPLOSION_VOLUME_SHADING_GLSL_INCLUDED
#define EXPLOSION_VOLUME_SHADING_GLSL_INCLUDED

#define SEGMENT_EXPLOSION_DETAIL_TRANSMITTANCE_START 0.4
#define SEGMENT_EXPLOSION_DETAIL_TRANSMITTANCE_END 0.1
#define SEGMENT_EXPLOSION_GAS_STEP_SIZE_SCALE_LIMIT 0.99
#define SEGMENT_EXPLOSION_ERODED_VALUE_PER_TRAIL_STEP (0.15 / 0.18)
#define SEGMENT_EXPLOSION_EMPTY_STEP_GROWTH 3.0
#define SEGMENT_EXPLOSION_FIRE_LIGHT_REACH 0.3
#define SEGMENT_TRAIL_FIRE_LIGHT_PATH_COVERAGE 0.5

#define SEGMENT_EXPLOSION_SKIN_DEPTH 0.15
#define SEGMENT_EXPLOSION_SOOT_SOFTNESS 0.15
#define SEGMENT_EXPLOSION_SOOT_DETAIL_FREQUENCY 3.0
#define SEGMENT_EXPLOSION_SOOT_DETAIL_AMPLITUDE 0.8
#define SEGMENT_EXPLOSION_FLAME_DETAIL 0.12
#define SEGMENT_EXPLOSION_SOOT_CORE_HOLD 0.15
#define SEGMENT_EXPLOSION_SOOT_HOLD_FULL_EMISSION 9.0
#define SEGMENT_EXPLOSION_SOOT_EXTERIOR_MIDPOINT 0.1
#define SEGMENT_EXPLOSION_SOOT_EXTERIOR_CENTRE_MIDPOINT 0.25
#define SEGMENT_EXPLOSION_SOOT_SURFACE_SHARE 0.5

#define SEGMENT_EXPLOSION_GLOW_COLD_TEMPERATURE 500.0
#define SEGMENT_EXPLOSION_GLOW_HOT_TEMPERATURE 4500.0
#define SEGMENT_EXPLOSION_GLOW_REFERENCE_TEMPERATURE 3000.0
#define SEGMENT_EXPLOSION_LIMB_FRACTION 0.1
#define SEGMENT_EXPLOSION_LIMB_TEMPERATURE 500.0

float GetExplosionTemperatureHeat(float temperatureK)
{
    return max((temperatureK - SEGMENT_EXPLOSION_GLOW_COLD_TEMPERATURE) /
        (SEGMENT_EXPLOSION_GLOW_HOT_TEMPERATURE - SEGMENT_EXPLOSION_GLOW_COLD_TEMPERATURE), 0.0);
}

float GetExplosionLookHeat(float heat)
{
    vec4 look = segmentParams.explosionLookGlow;
    return (look.y != 1.0 ? pow(heat, look.y) : heat) * look.z;
}

vec3 GetExplosionGlow(float temperatureK)
{
    vec4 look = segmentParams.explosionLookGlow;
    float referenceHeat = GetExplosionLookHeat(
        GetExplosionTemperatureHeat(SEGMENT_EXPLOSION_GLOW_REFERENCE_TEMPERATURE));
    vec3 glow = GetExplosionHeatColor(GetExplosionLookHeat(GetExplosionTemperatureHeat(temperatureK))) /
        (referenceHeat * referenceHeat);
    if (look.w != 1.0)
        glow = max(mix(vec3(dot(glow, vec3(0.2126, 0.7152, 0.0722))), glow, look.w), 0.0);
    return glow * look.x;
}

int GetFireLightCount()
{
    return min(segmentParams.fireLightCount, SEGMENT_MAX_FIRE_LIGHTS);
}

vec3 GetFireLight(int fireIndex, float distanceSquared)
{
    float radius = segmentParams.fireLightSpheres[fireIndex].w;
    return segmentParams.fireLightGlows[fireIndex].rgb *
        (segmentParams.explosionLookSoot.z / (1.0 + distanceSquared / max(radius * radius, 1.0)));
}

vec3 GetTrailFireLight(vec3 position, float trailBulkDensity)
{
    float pathDensity = trailBulkDensity * SEGMENT_TRAIL_FIRE_LIGHT_PATH_COVERAGE;
    vec3 light = vec3(0.0);
    for (int i = 0; i < GetFireLightCount(); i++)
    {
        vec4 sphere = segmentParams.fireLightSpheres[i];
        vec3 toFire = sphere.xyz - position;
        float distanceSquared = dot(toFire, toFire);
        float gasToSurface = max(sqrt(distanceSquared) - sphere.w, 0.0);
        light += GetFireLight(i, distanceSquared) * BeerAbsorptionMultipleScattering(pathDensity * gasToSurface);
    }
    return light * segmentParams.explosionLookSoot.w;
}

// Hill vortex advection follows Hill, 1894, and Turner, 1957.
float SampleExplosionVolumeNoise(vec3 position, int segmentBaseIndex, int entryIndex,
    inout float noiseSampleCount, out float fineNoise)
{
    vec4 ball = explosionShapes[entryIndex].ball;
    vec4 shape = explosionShapes[entryIndex].shape;
    vec4 motion = explosionShapes[entryIndex].motion;
    vec4 material = explosionShapes[entryIndex].material;
    vec4 carry = explosionShapes[entryIndex].carry;
    vec3 fromMidpoint = position - ball.xyz;
    float inverseBallRadius = 1.0 / max(ball.w, 1e-3);
    vec3 flowOffset = fromMidpoint * (inverseBallRadius / max(shape.z, 1e-3) * material.y);
    if (motion.x != 0.0)
        flowOffset += HillVortexVelocity(fromMidpoint * inverseBallRadius,
            explosionShapes[entryIndex].rollAxis.xyz) * motion.x;
    vec3 flowOffsetCcf = (segmentParams.cceToCcf * vec4(flowOffset, 0.0)).xyz;
    uint seed = GetExplosionNoiseSeed(carry);
    vec3 seedOffset = SegmentFastHash(uvec3(seed, seed * 3u + 1u, seed * 7u + 5u));
    float noiseScale = max(GetSegmentNoiseScaleOverride(segments[segmentBaseIndex + int(motion.z)]), 1e-6);
    float flowLoopPeriods = max(GetExplosionFlowLoopPeriods(material, SEGMENT_NOISE_FLOW_PERIODS_PER_LOOP), 1e-3);
    return SampleInterpolatedNoise(position - carry.xyz, noiseScale, flowOffsetCcf, GetExplosionFlowTravel(material),
        seedOffset, flowLoopPeriods, noiseSampleCount, SEGMENT_EXPLOSION_SOOT_DETAIL_FREQUENCY,
        fineNoise, max(explosionShapes[entryIndex].erosion.z, 0.0), 0.0, GetViewNoiseMipSharpening(), true);
}

float SampleExplosionNoise(vec3 position, int segmentBaseIndex, ExplosionProfileSample explosion,
    inout float noiseSampleCount, out float fineNoise)
{
    int volumeCount = explosion.secondNoiseShare > 0.0 ? 2 : 1;
    float noise = 0.0; fineNoise = 0.0;
    [[dont_unroll]]
    for (int volume = 0; volume < volumeCount; volume++)
    {
        float share = volume == 0 ? 1.0 - explosion.secondNoiseShare : explosion.secondNoiseShare;
        int entryIndex = int(volume == 0 ? explosion.noiseEntries & 0xFFFFu : explosion.noiseEntries >> 16u);
        float volumeFineNoise;
        float volumeNoise = SampleExplosionVolumeNoise(position, segmentBaseIndex, entryIndex,
            noiseSampleCount, volumeFineNoise);
        noise += share * volumeNoise;
        fineNoise += share * volumeFineNoise;
    }
    if (volumeCount > 1)
    {
        float contrast = inversesqrt((1.0 - explosion.secondNoiseShare) * (1.0 - explosion.secondNoiseShare) +
            explosion.secondNoiseShare * explosion.secondNoiseShare);
        noise = SEGMENT_EXPLOSION_SHADOW_NOISE_MEAN + (noise - SEGMENT_EXPLOSION_SHADOW_NOISE_MEAN) * contrast;
        fineNoise = SEGMENT_EXPLOSION_SHADOW_NOISE_MEAN + (fineNoise - SEGMENT_EXPLOSION_SHADOW_NOISE_MEAN) * contrast;
    }
    return noise;
}

float FireLightTransmittance(float dimensionalProfile, float erodedValue, vec3 erosionTerms, float reach,
    float reachShareOfFireDistance)
{
    float nearCoverage = erodedValue * erosionTerms.y;
    float farCoverage = (dimensionalProfile + (1.0 - dimensionalProfile) * reachShareOfFireDistance - erosionTerms.z) *
        erosionTerms.y;
    float fullOpticalDepth = reach * erosionTerms.x;
    const vec4 nodeShares = vec4(0.004820781, 0.108906256, 0.448887299, 0.865957093);
    const vec4 nodeWeights = vec4(0.024152203, 0.215214082, 0.436931073, 0.323702642);
    float transmittance = 0.0;
    for (int i = 0; i < 4; i++)
    {
        float coverage = clamp(mix(nearCoverage, farCoverage, nodeShares[i]), 0.0, 1.0);
        transmittance += nodeWeights[i] *
            BeerAbsorptionMultipleScattering(nodeShares[i] * fullOpticalDepth * coverage);
    }
    return transmittance;
}

float AddExplosionGas(vec3 position, vec3 planetPosition, int segmentBaseIndex, ExplosionProfileSample explosion,
    float trailProfile, float trailDensity, float weightedSegmentRadius, bool cameraSample, float fireLightWeight,
    inout float dimensionalProfile, inout float noiseProfile, inout vec3 previousPosition, inout vec3 color,
    inout vec3 emission, inout float noiseSampleCount, out float smokeFraction)
{
    smokeFraction = 0.0;
    float flash = unpackHalf2x16(packHalf2x16(vec2(explosion.shading.w, 0.0))).x;
    vec4 explosionControls = vec4(unpackHalf2x16(explosion.controlsPacked.x),
        unpackHalf2x16(explosion.controlsPacked.y));
    float fineNoise = 0.5;
    float noiseSample = SampleExplosionNoise(position, segmentBaseIndex, explosion, noiseSampleCount, fineNoise);
    float erosionNoise = mix(mix(noiseSample, fineNoise, explosionControls.w), 1.0, flash);
    float erosionDepth = explosionControls.x;
    vec2 gasErosionProfiles = unpackHalf2x16(explosion.gasErosionProfiles);
    vec2 gasDensities = unpackHalf2x16(explosion.gasDensities);
    vec2 gasGlows = unpackHalf2x16(explosion.gasGlows);
    float thinErodedValue;
    float denseCoverage = ApplyErosion(erosionNoise, gasErosionProfiles.x, erosionDepth, explosion.edgeSharpness,
        noiseProfile);
    float thinCoverage = ApplyErosion(erosionNoise, gasErosionProfiles.y, erosionDepth, explosion.edgeSharpness,
        thinErodedValue);
    float denseGas = gasDensities.x * denseCoverage;
    float thinGas = gasDensities.y * thinCoverage;
    float gas = denseGas + thinGas;
    float inverseGas = 1.0 / max(gas, 1e-12);
    noiseProfile = gas > 0.0 ? (denseGas * noiseProfile + thinGas * thinErodedValue) * inverseGas :
        max(noiseProfile, thinErodedValue);
    float explosionErosionProfile = gas > 0.0 ?
        (denseGas * gasErosionProfiles.x + thinGas * gasErosionProfiles.y) * inverseGas :
        max(gasErosionProfiles.x, gasErosionProfiles.y);
    float density = (denseGas * denseCoverage + thinGas * thinCoverage) * inverseGas;
    float fullCoverageDensity = gas / max(density, 1e-6);
    float emissionIntensity = gas > 0.0 ? (denseGas * gasGlows.x + thinGas * gasGlows.y) * inverseGas : gasGlows.x;
    if (!cameraSample || density <= 0.0)
    {
        dimensionalProfile = trailProfile;
        return trailDensity;
    }

    ResolveCombustion(explosion, position, planetPosition, segmentBaseIndex);
    vec2 coreness = unpackHalf2x16(explosion.corenessPacked);
    vec4 combustionState = vec4(unpackHalf2x16(explosion.combustionPacked.x),
        unpackHalf2x16(explosion.combustionPacked.y));
    vec4 shading = vec4(unpackHalf2x16(explosion.shadingPacked.x), unpackHalf2x16(explosion.shadingPacked.y));

    float silhouetteHeat = smoothstep(0.0, combustionState.w, coreness.x);
    float limb = smoothstep(0.0, SEGMENT_EXPLOSION_LIMB_FRACTION, coreness.x);
    float rimTemperature = mix(SEGMENT_EXPLOSION_LIMB_TEMPERATURE, combustionState.y, limb);
    float skinThickness = SEGMENT_EXPLOSION_SKIN_DEPTH * combustionState.w * smoothstep(0.25, 0.75, fineNoise);
    float depthHeat = smoothstep(0.0, max(skinThickness, 1e-4), noiseProfile);
    float temperature = mix(rimTemperature, combustionState.x, silhouetteHeat * depthHeat);
    temperature *= 1.0 + shading.x * (2.0 * noiseSample - 1.0);
    temperature *= 1.0 + SEGMENT_EXPLOSION_FLAME_DETAIL * (2.0 * fineNoise - 1.0);
    float coverage = density;
    temperature *= 1.0 + shading.y * (1.0 - coverage) * limb * depthHeat;

    float sootThreshold = combustionState.z + SEGMENT_EXPLOSION_SOOT_CORE_HOLD * depthHeat *
        clamp(emissionIntensity * (1.0 / SEGMENT_EXPLOSION_SOOT_HOLD_FULL_EMISSION), 0.0, 1.0);
    float surfaceDepth = explosionErosionProfile - 0.5 * explosionControls.x;
    float exteriorKey = mix(SEGMENT_EXPLOSION_SOOT_EXTERIOR_CENTRE_MIDPOINT - coreness.y,
        SEGMENT_EXPLOSION_SOOT_EXTERIOR_MIDPOINT - surfaceDepth, SEGMENT_EXPLOSION_SOOT_SURFACE_SHARE);
    float sootNoise = 1.0 - (noiseSample + (fineNoise - 0.5) * SEGMENT_EXPLOSION_SOOT_DETAIL_AMPLITUDE) +
        explosionControls.z * exteriorKey;
    float soot = smoothstep(sootThreshold - SEGMENT_EXPLOSION_SOOT_SOFTNESS,
        sootThreshold + SEGMENT_EXPLOSION_SOOT_SOFTNESS, sootNoise);
    float sootTemperature = combustionState.y * segmentParams.explosionLookSoot.x;
    float emissionTemperature = mix(temperature, sootTemperature, soot);
    vec3 explosionEmission = emissionIntensity * GetExplosionGlow(emissionTemperature);
    float sootBoost = soot * shading.z;
    float explosionDensity = density * (1.0 + sootBoost) * fullCoverageDensity;
    vec3 explosionColor = unpackUnorm4x8(explosion.colorPacked).rgb *
        (1.0 - segmentParams.explosionLookSoot.y * clamp(sootBoost, 0.0, 1.0));

    if (fireLightWeight > 0.0 && segmentParams.fireLightCount > 0)
    {
        vec3 fireLight = vec3(0.0);
        float nearestNormalizedDistanceSquared = 1e38; float nearestFireDistance = 0.0;
        for (int i = 0; i < GetFireLightCount(); i++)
        {
            vec4 sphere = segmentParams.fireLightSpheres[i];
            vec3 toFire = sphere.xyz - position;
            float distanceSquared = dot(toFire, toFire);
            fireLight += GetFireLight(i, distanceSquared);
            float normalizedDistanceSquared = distanceSquared / max(sphere.w * sphere.w, 1.0);
            if (normalizedDistanceSquared < nearestNormalizedDistanceSquared)
            {
                nearestNormalizedDistanceSquared = normalizedDistanceSquared;
                nearestFireDistance = sqrt(distanceSquared);
            }
        }
        float fireReach = min(nearestFireDistance, SEGMENT_EXPLOSION_FIRE_LIGHT_REACH * weightedSegmentRadius);
        float fireTransmittance = fireReach > 1e-3 ? FireLightTransmittance(explosionErosionProfile, noiseProfile,
            vec3(fullCoverageDensity, 1.0 / (1.0 - explosion.edgeSharpness),
                erosionDepth * (1.0 - SEGMENT_EXPLOSION_SHADOW_NOISE_MEAN) * (1.0 - shading.w)),
            fireReach, fireReach / nearestFireDistance) : 1.0;
        explosionEmission += fireLight * (fireLightWeight * fireTransmittance) * explosionColor;
    }

    float totalDensity = trailDensity + explosionDensity;
    smokeFraction = trailDensity > 0.0 ? explosionDensity / totalDensity : 1.0;
    color = mix(color, explosionColor, smokeFraction);
    previousPosition = mix(previousPosition, explosion.previousPosition, smokeFraction);
    emission = mix(emission, explosionEmission, smokeFraction);
    dimensionalProfile = mix(trailProfile, explosion.profile, smokeFraction);
    return totalDensity;
}

float GetExplosionFireLightWeight(float transmittance)
{
    return smoothstep(SEGMENT_EXPLOSION_DETAIL_TRANSMITTANCE_END, SEGMENT_EXPLOSION_DETAIL_TRANSMITTANCE_START,
        transmittance);
}

bool IsExplosionGasSample(float stepSizeScale)
{
    return explosionsSpecialization > 0 && stepSizeScale < SEGMENT_EXPLOSION_GAS_STEP_SIZE_SCALE_LIMIT;
}

float GetExplosionEmptyStepGrowth(float density, float dimensionalProfile, float noiseProfile, float stepSizeScale)
{
    if (explosionsSpecialization > 0 && density <= 0.0 && dimensionalProfile <= 0.0 && noiseProfile < 0.0 &&
        stepSizeScale < 1.0)
    {
        return clamp(-noiseProfile / (SEGMENT_EXPLOSION_ERODED_VALUE_PER_TRAIL_STEP * stepSizeScale), 1.0,
            min(SEGMENT_EXPLOSION_EMPTY_STEP_GROWTH, 1.0 / stepSizeScale));
    }

    return 1.0;
}

#endif
