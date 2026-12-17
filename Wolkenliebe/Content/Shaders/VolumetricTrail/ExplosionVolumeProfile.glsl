#ifndef EXPLOSION_VOLUME_PROFILE_GLSL_INCLUDED
#define EXPLOSION_VOLUME_PROFILE_GLSL_INCLUDED

#define SEGMENT_EXPLOSION_SMOKE_STEP_SIZE_SCALE 0.5
#define SEGMENT_EXPLOSION_SMOKE_STEP_FULL_GLOW_EMISSION 1.0
#define SEGMENT_EXPLOSION_GROUND_FEATHER_RADII 0.05
#define SEGMENT_EXPLOSION_PROFILE_REACH_RADII 0.3
#define SEGMENT_EXPLOSION_BALL_BASE_HEAT 0.35
#define SEGMENT_EXPLOSION_BALL_FULL_HEAT_HEIGHT 0.2
#define SEGMENT_EXPLOSION_CREASE_COOLING 0.2
#define SEGMENT_EXPLOSION_CORE_HOLLOW_START 0.4
#define SEGMENT_EXPLOSION_GLOW_WEIGHT_FLOOR 1e-3
#define SEGMENT_EXPLOSION_NOISE_BLEND_FLOOR 0.3
#define SEGMENT_EXPLOSION_GAS_MERGE_RATIO_START 0.35
#define SEGMENT_EXPLOSION_GAS_MERGE_RATIO_END 0.75
#define SEGMENT_EXPLOSION_GAS_SPLIT_VARIANCE_START 1e-4
#define SEGMENT_EXPLOSION_GAS_SPLIT_VARIANCE_END 1e-3
#define SEGMENT_EXPLOSION_GAS_MAX_GLOW 64.0

// Hill's spherical vortex, 1894. Thermal circulation follows Scorer and Turner, 1957.
vec3 HillVortexVelocity(vec3 q, vec3 axis)
{
    float zeta = dot(q, axis);
    vec3 lateral = q - zeta * axis;
    float rhoSquared = dot(lateral, lateral);
    float sphereFade = 1.0 - smoothstep(1.0, 1.4, rhoSquared + zeta * zeta);
    return (lateral * zeta + axis * (1.0 - 2.0 * rhoSquared - zeta * zeta)) * sphereFade;
}

int GetExplosionShapeBaseIndex(int segmentBaseIndex)
{
    return (segmentBaseIndex / SEGMENT_FRAME_BLOCK_SIZE) * explosionCapacitySpecialization;
}

bool SampleExplosionRecord(vec3 position, int segmentBaseIndex, int globalSegmentIndex, int entryIndex,
    out float profile, out float erosionProfile, out float weight, out float recordRadius,
    out vec3 previousBase, out float previousFlowShare, out float lifetimeFade, out float normalizedDistanceSquared)
{
    Segment segment = segments[segmentBaseIndex + globalSegmentIndex];
    vec3 segmentVector = segment.end.xyz - segment.start.xyz;
    vec3 positionFromStart = position - segment.start.xyz;
    float segmentLengthSquared = dot(segmentVector, segmentVector);
    float segmentFraction = segmentLengthSquared > 1e-8 ?
        clamp(dot(positionFromStart, segmentVector) / segmentLengthSquared, 0.0, 1.0) : 0.0;
    vec3 radialOffset = positionFromStart - segmentFraction * segmentVector;
    recordRadius = mix(segment.start.w, segment.end.w, segmentFraction);
    float inverseRadius = 1.0 / recordRadius;
    lifetimeFade = mix(segment.properties.y, segment.properties.w, segmentFraction);

    vec4 ball = explosionShapes[entryIndex].ball;
    vec4 shape = explosionShapes[entryIndex].shape;
    vec3 fromMidpoint = position - ball.xyz;
    float inverseBallRadius = 1.0 / max(ball.w, 1e-3);
    vec3 profileRadialOffset = radialOffset;
    float profileInverseRadius = inverseRadius;
    bool isLobe = (segment.colors.w & SEGMENT_FLAG_EXPLOSION_LOBE) != 0u;
    if (!isLobe)
    {
        vec4 rollAxis = explosionShapes[entryIndex].rollAxis;
        float rollTravel = explosionShapes[entryIndex].motion.x;
        if (rollTravel != 0.0 && shape.w != 0.0)
        {
            vec3 profileShift = -HillVortexVelocity(fromMidpoint * inverseBallRadius, rollAxis.xyz) *
                (rollTravel * shape.w);
            float profileReach = SEGMENT_EXPLOSION_PROFILE_REACH_RADII * ball.w;
            float shiftLength = length(profileShift);
            if (shiftLength > profileReach)
                profileShift *= profileReach / shiftLength;
            profileRadialOffset += profileShift;
        }
        profileInverseRadius = inverseRadius * max(shape.z, 1e-3);
    }
    normalizedDistanceSquared = dot(profileRadialOffset, profileRadialOffset) * profileInverseRadius *
        profileInverseRadius;

    vec4 ground = explosionShapes[entryIndex].ground;
    if (ground.w < EXPLOSION_SHAPE_NO_GROUND)
    {
        float heightAboveGround = dot(fromMidpoint, ground.xyz) * inverseBallRadius + ground.w;
        float belowGround = clamp(-heightAboveGround / SEGMENT_EXPLOSION_GROUND_FEATHER_RADII, 0.0, 1.0);
        normalizedDistanceSquared = max(normalizedDistanceSquared, belowGround * 1.001);
    }

    profile = 0.0; erosionProfile = 0.0; weight = 0.0; previousBase = position; previousFlowShare = 0.0;
    if (normalizedDistanceSquared >= 1.0 || lifetimeFade <= 0.0)
        return false;

    float radialCloseness = 1.0 - length(fromMidpoint) * inverseBallRadius;
    profile = (1.0 - sqrt(normalizedDistanceSquared)) *
        (1.0 - shape.x * smoothstep(SEGMENT_EXPLOSION_CORE_HOLLOW_START, 1.0, radialCloseness));
    erosionProfile = isLobe ? profile * (recordRadius * inverseBallRadius) : profile;
    weight = profile * max(explosionShapes[entryIndex].material.x, 0.0) * lifetimeFade;

    SegmentMotion motion = segmentMotions[segmentBaseIndex + globalSegmentIndex];
    vec3 axisPoint = segment.start.xyz + segmentFraction * segmentVector;
    vec3 previousAxisPoint = mix(motion.previousStart.xyz, motion.previousEnd.xyz, segmentFraction);
    vec3 previousAxisOffset = (previousAxisPoint - axisPoint) *
        smoothstep(0.0, SEGMENT_MOTION_NEAR_FADE_DISTANCE, length(position));
    float previousRadius = mix(segment.properties.x, segment.properties.z, segmentFraction);
    float expansionShare = clamp(normalizedDistanceSquared, 0.0, 1.0);
    previousBase = position + previousAxisOffset +
        expansionShare * radialOffset * (previousRadius * inverseRadius - 1.0);
    previousFlowShare = 1.0 - expansionShare;
    return true;
}

struct ExplosionProfileSample
{
    vec3 lobes;
    vec3 fractions;
    float roll;
    float inverseWeight;
    float profile;
    float edgeSharpness;
    vec3 previousPosition;
    uint gasErosionProfiles;
    uint gasDensities;
    uint gasGlows;
    // Each half-word identifies one contributing volume.
    uint noiseEntries;
    float secondNoiseShare;

    vec3 color;
    vec2 coreness;
    vec4 combustionState;
    vec4 shading;
    // Erosion depth, noise mip, exterior soot, detail erosion.
    vec4 controls;
    uint colorPacked;
    uint corenessPacked;
    uvec2 combustionPacked;
    uvec2 shadingPacked;
    uvec2 controlsPacked;
};

ExplosionProfileSample GetEmptyExplosionProfileSample(vec3 position)
{
    ExplosionProfileSample explosion;
    explosion.lobes = vec3(0.0);
    explosion.fractions = vec3(0.0);
    explosion.roll = 0.0;
    explosion.inverseWeight = 0.0;
    explosion.profile = 0.0;
    explosion.edgeSharpness = 0.0;
    explosion.previousPosition = position;
    explosion.gasErosionProfiles = 0u;
    explosion.gasDensities = 0u;
    explosion.gasGlows = 0u;
    explosion.noiseEntries = 0u;
    explosion.secondNoiseShare = 0.0;
    explosion.color = vec3(0.0);
    explosion.coreness = vec2(0.0);
    explosion.combustionState = vec4(0.0);
    explosion.shading = vec4(0.0);
    explosion.controls = vec4(0.0);
    explosion.colorPacked = 0u;
    explosion.corenessPacked = 0u;
    explosion.combustionPacked = uvec2(0u);
    explosion.shadingPacked = uvec2(0u);
    explosion.controlsPacked = uvec2(0u);
    return explosion;
}

float GetExplosionDepthCloseness(int entryIndex, float strongestWeight)
{
    return clamp(strongestWeight / max(max(explosionShapes[entryIndex].material.x, 0.0) *
        explosionShapes[entryIndex].motion.w, 1e-6), 0.0, 1.0);
}

void ResolveExplosionVolume(vec3 position, vec3 planetPosition, int segmentBaseIndex, int entryIndex,
    float share, float depthCloseness, vec4 partnerBall, float partnerCoupling, float lobeShare,
    inout ExplosionProfileSample explosion, inout vec3 flowDelta, inout float glowWeight)
{
    vec4 ball = explosionShapes[entryIndex].ball;
    vec4 entryShading = explosionShapes[entryIndex].shading;
    vec3 fromMidpoint = position - ball.xyz;
    float inverseBallRadius = 1.0 / max(ball.w, 1e-3);

    vec3 upDirection = normalize(ball.xyz - planetPosition);
    float heatScale = mix(SEGMENT_EXPLOSION_BALL_BASE_HEAT, 1.0, smoothstep(-1.0,
        SEGMENT_EXPLOSION_BALL_FULL_HEAT_HEIGHT, dot(fromMidpoint, upDirection) * inverseBallRadius));
    vec3 viewDirection = position * inversesqrt(max(dot(position, position), 1e-8));
    float centreAlongRay = dot(ball.xyz, viewDirection);
    float impactDistanceSquared = max(dot(ball.xyz, ball.xyz) - centreAlongRay * centreAlongRay, 0.0);
    float partnerProfile = clamp(1.0 - length(viewDirection * centreAlongRay - partnerBall.xyz) /
        max(partnerBall.w, 1e-3), 0.0, 1.0);
    float silhouetteCoreness = clamp(1.0 - sqrt(impactDistanceSquared) * inverseBallRadius +
        partnerCoupling * partnerProfile, 0.0, 1.0) * heatScale;
    vec4 motion = explosionShapes[entryIndex].motion;
    explosion.coreness += share * vec2(silhouetteCoreness * mix(1.0 - SEGMENT_EXPLOSION_CREASE_COOLING, 1.0, lobeShare),
        depthCloseness * heatScale);

    if (motion.x != 0.0)
    {
        vec3 rollVelocity = HillVortexVelocity(fromMidpoint * inverseBallRadius, explosionShapes[entryIndex].rollAxis.xyz);
        flowDelta += share * rollVelocity * (motion.x - motion.y);
    }

    uvec4 recordColors = segments[segmentBaseIndex + int(motion.z)].colors;
    float emissionIntensity = max(unpackHalf2x16(recordColors.z).x, 0.0);
    explosion.color += share * unpackRGBA(recordColors.x).rgb;
    float volumeGlowWeight = share * (emissionIntensity + SEGMENT_EXPLOSION_GLOW_WEIGHT_FLOOR);
    explosion.combustionState += GetExplosionCombustionState(explosionShapes[entryIndex].combustion) * volumeGlowWeight;
    glowWeight += volumeGlowWeight;

    explosion.shading.xyz += share * vec3(entryShading.z, entryShading.xy);
}

void ExplosionBoundary(inout ExplosionProfileSample explosion, int base, int index, float share)
{
    vec4 motion = explosionShapes[index].motion;
    uint flags = segments[base + int(motion.z)].colors.w;
    explosion.edgeSharpness += share * float((flags >> 8u) & 0xFFu) * (1.0 / 255.0);
    explosion.controls += share * GetExplosionControls(explosionShapes[index].erosion, explosionShapes[index].shape.y);
    explosion.shading.w += share * explosionShapes[index].shading.w;
}

void ResolveCombustion(inout ExplosionProfileSample explosion, vec3 position,
    vec3 planetPosition, int segmentBaseIndex)
{
    int entryA = int(explosion.noiseEntries & 0xffffu);
    int entryB = int(explosion.noiseEntries >> 16u);
    float weightA = explosion.lobes.x;
    float weightB = explosion.lobes.y;
    float lobeShare = explosion.lobes.z;
    float shareA = explosion.fractions.x;
    float shareB = explosion.fractions.y;
    float shareSum = explosion.fractions.z;
    vec3 flowDelta = vec3(0.0);
    float glowWeight = 0.0;
    float closenessA = GetExplosionDepthCloseness(entryA, weightA);
    float closenessB = 0.0; float coupling = 0.0;
    vec4 ballA = explosionShapes[entryA].ball; vec4 ballB = ballA;
    if (shareB > 0.0)
    {
        closenessB = GetExplosionDepthCloseness(entryB, weightB);
        ballB = explosionShapes[entryB].ball;
        coupling = shareB / shareA;
    }
    ResolveExplosionVolume(position, planetPosition, segmentBaseIndex, entryA, shareA / shareSum,
        min(closenessA + coupling * closenessB, 1.0), ballB, coupling, lobeShare, explosion, flowDelta,
        glowWeight);
    if (shareB > 0.0)
    {
        ResolveExplosionVolume(position, planetPosition, segmentBaseIndex, entryB, shareB / shareSum,
            min(closenessB + closenessA, 1.0), ballA, 1.0, lobeShare, explosion, flowDelta,
            glowWeight);
    }
    explosion.combustionState /= glowWeight;
    explosion.colorPacked = packUnorm4x8(vec4(explosion.color, 0.0));
    explosion.corenessPacked = packHalf2x16(explosion.coreness);
    explosion.combustionPacked = uvec2(packHalf2x16(explosion.combustionState.xy),
        packHalf2x16(explosion.combustionState.zw));
    explosion.shadingPacked = uvec2(packHalf2x16(explosion.shading.xy), packHalf2x16(explosion.shading.zw));
    explosion.previousPosition = (explosion.previousPosition - flowDelta * explosion.roll) *
        explosion.inverseWeight;
}

float SampleExplosionProfile(vec3 position, int segmentBaseIndex, ivec2 voxelInfo, int trailCount,
    int segmentCount, inout TrailProfileAccumulator accumulator, inout float segmentSampleCount,
    inout ExplosionProfileSample explosion)
{
    float explosionProfile = 0.0; float explosionErosionWeight = 0.0; float explosionWeight = 0.0;
    float explosionDensityMoment = 0.0; float explosionDensitySquaredMoment = 0.0;
    float explosionGlowMoment = 0.0; float explosionGlowDensityMoment = 0.0;
    float lobeWeight = 0.0;
    vec3 accumulatedExplosionPreviousBase = vec3(0.0); float accumulatedPreviousFlowShare = 0.0;
    int entryA = -1; float weightA = 0.0;
    int entryB = -1; float weightB = 0.0;
    float thirdWeight = 0.0;
    int shapeBaseIndex = GetExplosionShapeBaseIndex(segmentBaseIndex);
    for (int localSegmentIndex = trailCount; localSegmentIndex < segmentCount; localSegmentIndex++)
    {
        int globalSegmentIndex = voxelSegmentIds[voxelInfo.y + localSegmentIndex];
        segmentSampleCount += 1.0;
        vec4 quickStart = segments[segmentBaseIndex + globalSegmentIndex].start;
        vec4 quickEnd = segments[segmentBaseIndex + globalSegmentIndex].end;
        vec3 quickAxis = quickEnd.xyz - quickStart.xyz;
        vec3 quickFromStart = position - quickStart.xyz;
        float quickLengthSquared = dot(quickAxis, quickAxis);
        float quickFraction = quickLengthSquared > 1e-8 ?
            clamp(dot(quickFromStart, quickAxis) / quickLengthSquared, 0.0, 1.0) : 0.0;
        vec3 quickRadial = quickFromStart - quickFraction * quickAxis;
        float quickRadius = mix(quickStart.w, quickEnd.w, quickFraction);
        float quickDistanceSquared = dot(quickRadial, quickRadial);
        accumulator.nearestBoundDistance = min(accumulator.nearestBoundDistance,
            sqrt(quickDistanceSquared) - max(quickStart.w, quickEnd.w));
        if (quickDistanceSquared >= quickRadius * quickRadius)
        {
            vec4 quickProperties = segments[segmentBaseIndex + globalSegmentIndex].properties;
            float quickNormalizedDistanceSquared = quickDistanceSquared / (quickRadius * quickRadius);
            if (mix(quickProperties.y, quickProperties.w, quickFraction) > 0.0 &&
                quickNormalizedDistanceSquared < accumulator.nearestFallbackNormalizedDistanceSquared)
            {
                accumulator.nearestFallbackNormalizedDistanceSquared = quickNormalizedDistanceSquared;
                accumulator.nearestFallbackRadius = quickRadius;
            }
            continue;
        }

        uvec4 recordColors = segments[segmentBaseIndex + globalSegmentIndex].colors;
        if ((recordColors.w & SEGMENT_FLAG_EXPLOSION_VOLUME) == 0u)
            continue;
        int entryIndex = shapeBaseIndex + GetSegmentShapeIndex(recordColors.z);
        float recordProfile; float recordErosionProfile; float recordWeight; float recordRadius; vec3 previousBase;
        float previousFlowShare; float lifetimeFade; float normalizedDistanceSquared;
        if (!SampleExplosionRecord(position, segmentBaseIndex, globalSegmentIndex, entryIndex,
            recordProfile, recordErosionProfile, recordWeight, recordRadius, previousBase, previousFlowShare,
            lifetimeFade, normalizedDistanceSquared))
        {
            if (lifetimeFade > 0.0 &&
                normalizedDistanceSquared < accumulator.nearestFallbackNormalizedDistanceSquared)
            {
                accumulator.nearestFallbackNormalizedDistanceSquared = normalizedDistanceSquared;
                accumulator.nearestFallbackRadius = recordRadius;
            }
            continue;
        }

        float recordDensity = max(explosionShapes[entryIndex].material.x, 0.0) * lifetimeFade;
        float recordGlow = max(unpackHalf2x16(recordColors.z).x, 0.0);
        accumulator.accumulatedSegmentRadius += recordRadius * recordWeight;
        accumulator.accumulatedVertexDensityMultiplier += recordWeight;
        accumulator.accumulatedStepSizeScale += mix(
            max(SEGMENT_EXPLOSION_SMOKE_STEP_SIZE_SCALE, explosionStepSizeSpecialization),
            explosionStepSizeSpecialization, smoothstep(0.0, SEGMENT_EXPLOSION_SMOKE_STEP_FULL_GLOW_EMISSION,
            recordGlow)) * recordWeight;
        vec4 ball = explosionShapes[entryIndex].ball;
        NeuralTrailAccumulateBall((position - ball.xyz) / max(ball.w, 1e-3), ball.w, recordWeight);

        if (segmentCount == 1)
        {
            if (recordWeight <= 0.0)
                return 0.0;

            float lobe = (recordColors.w & SEGMENT_FLAG_EXPLOSION_LOBE) != 0u ? 1.0 : 0.0;
            explosion.profile = min(1.0, recordProfile);
            explosion.gasErosionProfiles = packHalf2x16(vec2(min(1.0, recordErosionProfile)));
            explosion.gasDensities = packHalf2x16(vec2(recordDensity, 0.0));
            explosion.gasGlows = packHalf2x16(vec2(recordGlow));
            explosion.noiseEntries = uint(entryIndex);
            explosion.lobes = vec3(recordWeight, 0.0, lobe);
            explosion.fractions = vec3(1.0, 0.0, 1.0);
            explosion.previousPosition = previousBase;
            explosion.roll = previousFlowShare;
            explosion.inverseWeight = 1.0;
            ExplosionBoundary(explosion, segmentBaseIndex, entryIndex, 1.0);
            explosion.controlsPacked = uvec2(packHalf2x16(explosion.controls.xy), packHalf2x16(explosion.controls.zw));
            return recordWeight;
        }

        explosionProfile += recordProfile;
        explosionErosionWeight += recordErosionProfile * recordDensity;
        explosionWeight += recordWeight;
        explosionDensityMoment += recordWeight * recordDensity;
        explosionDensitySquaredMoment += recordWeight * recordDensity * recordDensity;
        explosionGlowMoment += recordWeight * recordGlow;
        explosionGlowDensityMoment += recordWeight * recordDensity * recordGlow;
        if ((recordColors.w & SEGMENT_FLAG_EXPLOSION_LOBE) != 0u)
            lobeWeight += recordWeight;
        accumulatedExplosionPreviousBase += previousBase * recordWeight;
        accumulatedPreviousFlowShare += previousFlowShare * recordWeight;
        bool inA = entryIndex == entryA;
        bool inB = entryIndex == entryB;
        float candidate = max(recordWeight, inA ? weightA : (inB ? weightB : 0.0));
        bool takesA = !inA && candidate > weightA;
        bool entersB = !inA && !inB && candidate > weightB;
        thirdWeight = max(thirdWeight, inA || inB ? 0.0 : (entersB ? weightB : candidate));
        bool replacesB = takesA || inB || entersB;
        entryB = takesA ? entryA : (replacesB ? entryIndex : entryB);
        weightB = takesA ? weightA : (replacesB ? candidate : weightB);
        entryA = takesA || inA ? entryIndex : entryA;
        weightA = takesA || inA ? candidate : weightA;
    }

    if (explosionWeight > 0.0)
    {
        float inverseExplosionWeight = 1.0 / explosionWeight;
        float lobeShare = lobeWeight * inverseExplosionWeight;
        float shareA = weightA - thirdWeight;
        float shareB = weightB - thirdWeight;
        float shareSum = shareA + shareB;
        if (shareSum <= 1e-4 * weightA)
        {
            shareA = 1.0; shareB = 0.0; shareSum = 1.0;
        }
        float inverseProfile = 1.0 / explosionProfile;
        float meanDensity = explosionWeight * inverseProfile;
        float densityVariance = max(explosionDensityMoment * inverseProfile - meanDensity * meanDensity, 0.0);
        float split = smoothstep(SEGMENT_EXPLOSION_GAS_SPLIT_VARIANCE_START, SEGMENT_EXPLOSION_GAS_SPLIT_VARIANCE_END,
            densityVariance / max(meanDensity * meanDensity, 1e-12));
        if (split == 0.0)
        {
            float erosion = explosionProfile * (explosionErosionWeight / explosionWeight);
            explosion.profile = min(explosionProfile, 1.0);
            explosion.gasErosionProfiles = packHalf2x16(vec2(min(erosion, 1.0)));
            explosion.gasDensities = packHalf2x16(vec2(meanDensity, 0.0));
            explosion.gasGlows = packHalf2x16(vec2(explosionGlowMoment / explosionWeight));
        }
        else
        {
            float linear = (meanDensity * explosionDensityMoment * inverseProfile -
                explosionDensitySquaredMoment * inverseProfile) / max(densityVariance, 1e-12);
            float constant = -explosionDensityMoment * inverseProfile - linear * meanDensity;
            float rootSpread = sqrt(max(linear * linear - 4.0 * constant, 0.0));
            float denseDensity = max(0.5 * (rootSpread - linear), meanDensity);
            float thinDensity = clamp(-0.5 * (rootSpread + linear), 0.0, meanDensity);
            float densityGap = max(denseDensity - thinDensity, 1e-6);
            float denseProfile = clamp(explosionProfile * (meanDensity - thinDensity) / densityGap, 0.0, explosionProfile);
            float thinProfile = explosionProfile - denseProfile;
            float similarity = mix(1.0, smoothstep(SEGMENT_EXPLOSION_GAS_MERGE_RATIO_START,
                SEGMENT_EXPLOSION_GAS_MERGE_RATIO_END, thinDensity / max(denseDensity, 1e-6)), split);
            float denseShape = denseProfile + similarity * thinProfile;
            float thinShape = thinProfile + similarity * denseProfile;
            float erosionPerProfile = explosionErosionWeight / explosionWeight;
            vec2 gasDensities = vec2(denseDensity * denseProfile / max(denseShape, 1e-6),
                thinDensity * thinProfile / max(thinShape, 1e-6));
            explosion.profile = min((denseDensity * denseProfile * denseShape + thinDensity * thinProfile * thinShape) /
                explosionWeight, 1.0);
            explosion.gasErosionProfiles = packHalf2x16(min(vec2(denseShape, thinShape) * erosionPerProfile, 1.0));
            explosion.gasDensities = packHalf2x16(gasDensities);
            float meanGlow = explosionGlowMoment / explosionWeight;
            float denseGlow = (explosionGlowDensityMoment - thinDensity * explosionGlowMoment) /
                max(denseDensity * denseProfile * densityGap, 1e-9);
            float thinGlow = (denseDensity * explosionGlowMoment - explosionGlowDensityMoment) /
                max(thinDensity * thinProfile * densityGap, 1e-9);
            explosion.gasGlows = packHalf2x16(mix(vec2(meanGlow), clamp(vec2(denseGlow, thinGlow), 0.0,
                SEGMENT_EXPLOSION_GAS_MAX_GLOW), split));
        }
        explosion.lobes = vec3(weightA, weightB, lobeShare);
        explosion.fractions = vec3(shareA, shareB, shareSum);
        explosion.previousPosition = accumulatedExplosionPreviousBase;
        explosion.roll = accumulatedPreviousFlowShare;
        explosion.inverseWeight = inverseExplosionWeight;

        ExplosionBoundary(explosion, segmentBaseIndex, entryA, shareA / shareSum);
        if (shareB > 0.0)
            ExplosionBoundary(explosion, segmentBaseIndex, entryB, shareB / shareSum);
        explosion.noiseEntries = uint(entryA) | (uint(max(entryB, 0)) << 16u);
        explosion.secondNoiseShare = clamp((max(shareB, 0.0) / shareSum - SEGMENT_EXPLOSION_NOISE_BLEND_FLOOR) /
            (0.5 - SEGMENT_EXPLOSION_NOISE_BLEND_FLOOR), 0.0, 1.0) * 0.5;
        explosion.controlsPacked = uvec2(packHalf2x16(explosion.controls.xy), packHalf2x16(explosion.controls.zw));
    }

    return explosionWeight;
}

#endif
