#ifndef VOLUMETRIC_TRAIL_PROFILE_SAMPLING_GLSL_INCLUDED
#define VOLUMETRIC_TRAIL_PROFILE_SAMPLING_GLSL_INCLUDED

#define SEGMENT_PROFILE_REFERENCE_RADIUS 80.0
#define SEGMENT_END_DENSITY_MULTIPLIER 0.1
#define SEGMENT_END_NOISE_SCALE 0.01
#define SEGMENT_MOTION_NEAR_FADE_DISTANCE 60.0

struct TrailProfileSample
{
    float dimensionalProfile;
    float noiseScale;
    float densityMultiplier;
    float weightedSegmentRadius;
    float closestSurfaceRadius;
    float surfaceDistance;
    vec3 previousPosition;
    vec3 color;
    float vertexDensityMultiplier;
    float emissionIntensity;
    float stepSizeScale;
};

struct TrailProfileAccumulator
{
    float dimensionalProfile;
    float totalProfileWeight;
    float totalDensityWeight;
    float accumulatedTrailNoiseScale;
    float accumulatedSegmentRadius;
    vec3 accumulatedPreviousPosition;
    vec3 accumulatedColor;
    float accumulatedVertexDensityMultiplier;
    float accumulatedEmissionIntensity;
    float accumulatedStepSizeScale;
    float nearestFallbackNormalizedDistanceSquared;
    float nearestFallbackRadius;
    float closestSurfaceDistance;
    float closestSurfaceRadius;
    float nearestBoundDistance;
};

void InitializeTrailProfileAccumulator(out TrailProfileAccumulator accumulator)
{
    accumulator.dimensionalProfile = 0.0;
    accumulator.totalProfileWeight = 0.0;
    accumulator.totalDensityWeight = 0.0;
    accumulator.accumulatedTrailNoiseScale = 0.0;
    accumulator.accumulatedSegmentRadius = 0.0;
    accumulator.accumulatedPreviousPosition = vec3(0.0);
    accumulator.accumulatedColor = vec3(0.0);
    accumulator.accumulatedVertexDensityMultiplier = 0.0;
    accumulator.accumulatedEmissionIntensity = 0.0;
    accumulator.accumulatedStepSizeScale = 0.0;
    accumulator.nearestFallbackNormalizedDistanceSquared = 1e38;
    accumulator.nearestFallbackRadius = 0.0;
    accumulator.closestSurfaceDistance = 1e38;
    accumulator.closestSurfaceRadius = 0.0;
    accumulator.nearestBoundDistance = 1e38;
}

TrailProfileSample GetEmptyTrailProfileSample(vec3 position)
{
    TrailProfileSample profileSample;
    profileSample.dimensionalProfile = 0.0;
    profileSample.noiseScale = 0.0;
    profileSample.densityMultiplier = 0.0;
    profileSample.weightedSegmentRadius = 0.0;
    profileSample.closestSurfaceRadius = 0.0;
    profileSample.surfaceDistance = 0.0;
    profileSample.previousPosition = position;
    profileSample.color = vec3(0.0);
    profileSample.vertexDensityMultiplier = 1.0;
    profileSample.emissionIntensity = 0.0;
    profileSample.stepSizeScale = 1.0;
    return profileSample;
}

vec3 GetPreviousSegmentSamplePosition(vec3 position, vec3 radialOffset, float inverseRadius, float previousRadius)
{
    return position + radialOffset * (previousRadius * inverseRadius - 1.0);
}

float GetRadiusNoiseScale(float inverseRadius)
{
    float radiusRatio = SEGMENT_PROFILE_REFERENCE_RADIUS * inverseRadius;
    return SEGMENT_END_NOISE_SCALE * radiusRatio;
}

float GetRadiusDensityMultiplier(float inverseRadius)
{
    float radiusRatio = SEGMENT_PROFILE_REFERENCE_RADIUS * inverseRadius;
    return SEGMENT_END_DENSITY_MULTIPLIER * radiusRatio;
}

struct SegmentAxisSample
{
    float fraction;
    vec3 radialOffset;
    float radius;
};

SegmentAxisSample GetSegmentAxisSample(vec3 position, vec4 segmentStart, vec4 segmentEnd)
{
    vec3 segmentVector = segmentEnd.xyz - segmentStart.xyz;
    vec3 positionFromStart = position - segmentStart.xyz;
    float segmentLengthSquared = dot(segmentVector, segmentVector);

    SegmentAxisSample axisSample;
    axisSample.fraction = segmentLengthSquared > 1e-8 ?
        clamp(dot(positionFromStart, segmentVector) / segmentLengthSquared, 0.0, 1.0) : 0.0;
    axisSample.radialOffset = positionFromStart - axisSample.fraction * segmentVector;
    axisSample.radius = mix(segmentStart.w, segmentEnd.w, axisSample.fraction);
    return axisSample;
}

SegmentAxisSample GetSegmentAxisSample(vec3 position, Segment segment)
{
    return GetSegmentAxisSample(position, segment.start, segment.end);
}

bool AccumulateSegmentCapsule(SegmentAxisSample axisSample, float profileRadius, float largestEndRadius,
    float lifetimeFade, inout TrailProfileAccumulator accumulator, out float normalizedDistance)
{
    float inverseProfileRadius = 1.0 / profileRadius;
    float normalizedDistanceSquared = dot(axisSample.radialOffset, axisSample.radialOffset) * inverseProfileRadius *
        inverseProfileRadius;
    normalizedDistance = sqrt(normalizedDistanceSquared);

    accumulator.nearestBoundDistance = min(accumulator.nearestBoundDistance,
        normalizedDistance * profileRadius - largestEndRadius);

    if (lifetimeFade <= 0.0)
        return false;

    float surfaceDistance = abs(normalizedDistance * profileRadius - axisSample.radius);
    if (surfaceDistance < accumulator.closestSurfaceDistance)
    {
        accumulator.closestSurfaceDistance = surfaceDistance;
        accumulator.closestSurfaceRadius = axisSample.radius;
    }

    if (normalizedDistanceSquared >= 1.0)
    {
        if (normalizedDistanceSquared < accumulator.nearestFallbackNormalizedDistanceSquared)
        {
            accumulator.nearestFallbackNormalizedDistanceSquared = normalizedDistanceSquared;
            accumulator.nearestFallbackRadius = axisSample.radius;
        }
        return false;
    }

    return true;
}

float AccumulateSegmentInterior(vec3 position, Segment segment, SegmentMotion motion, SegmentAxisSample axisSample,
    float normalizedDistance, float lifetimeFade, float densityScale, inout TrailProfileAccumulator accumulator)
{
    float segmentFraction = axisSample.fraction;
    vec3 radialOffset = axisSample.radialOffset;
    float segmentRadius = axisSample.radius;

    vec3 axisPoint = position - radialOffset;
    vec3 previousAxisPoint = mix(motion.previousStart.xyz, motion.previousEnd.xyz, segmentFraction);
    vec3 previousAxisOffset = (previousAxisPoint - axisPoint) *
        smoothstep(0.0, SEGMENT_MOTION_NEAR_FADE_DISTANCE, length(position));

    vec2 endpointHeat = GetSegmentEndpointHeat(segment);
    float emissionIntensity = mix(endpointHeat.x, endpointHeat.y, segmentFraction) * segmentParams.trailEmissionIntensity;

    float inverseRadius = 1.0 / segmentRadius;
    float previousRadius = mix(segment.properties.x, segment.properties.z, segmentFraction);
    vec4 startColorDensity = unpackRGBA(segment.colors.x);
    vec4 endColorDensity = unpackRGBA(segment.colors.y);
    vec3 color = mix(startColorDensity.rgb, endColorDensity.rgb, segmentFraction);
    float vertexDensityMultiplier = mix(startColorDensity.a * startColorDensity.a,
        endColorDensity.a * endColorDensity.a, segmentFraction);

    float segmentProfile = 1.0 - normalizedDistance;
    segmentProfile *= lifetimeFade;
    float segmentDensityMultiplier = GetRadiusDensityMultiplier(inverseRadius) * vertexDensityMultiplier;
    float segmentWeight = segmentProfile * segmentDensityMultiplier * densityScale;

    accumulator.dimensionalProfile = max(segmentProfile, accumulator.dimensionalProfile);
    accumulator.totalProfileWeight += segmentProfile;
    accumulator.accumulatedSegmentRadius += segmentRadius * segmentWeight;
    accumulator.totalDensityWeight += segmentWeight;

    vec3 segmentPreviousPosition = GetPreviousSegmentSamplePosition(
        position, radialOffset, inverseRadius, previousRadius) + previousAxisOffset;
    accumulator.accumulatedPreviousPosition += segmentPreviousPosition * segmentWeight;
    accumulator.accumulatedColor += color * segmentWeight;
    accumulator.accumulatedVertexDensityMultiplier += vertexDensityMultiplier * segmentWeight;
    accumulator.accumulatedEmissionIntensity += emissionIntensity * segmentWeight;
    accumulator.accumulatedStepSizeScale += segmentWeight;
    accumulator.accumulatedTrailNoiseScale += GetRadiusNoiseScale(inverseRadius) * segmentWeight;
    return segmentWeight;
}

void AccumulateSegment(vec3 position, Segment segment, SegmentMotion motion, SegmentAxisSample axisSample,
    float profileRadius, float densityScale, inout TrailProfileAccumulator accumulator)
{
    float lifetimeFade = mix(segment.properties.y, segment.properties.w, axisSample.fraction);
    float normalizedDistance;
    if (AccumulateSegmentCapsule(axisSample, profileRadius, max(segment.start.w, segment.end.w), lifetimeFade,
        accumulator, normalizedDistance))
    {
        AccumulateSegmentInterior(position, segment, motion, axisSample, normalizedDistance, lifetimeFade,
            densityScale, accumulator);
    }
}

TrailProfileSample FinishTrailProfile(vec3 position, TrailProfileAccumulator accumulator)
{
    TrailProfileSample profileSample = GetEmptyTrailProfileSample(position);
    profileSample.dimensionalProfile = accumulator.dimensionalProfile;
    profileSample.closestSurfaceRadius = accumulator.closestSurfaceRadius;
    profileSample.weightedSegmentRadius = accumulator.nearestFallbackRadius;
    profileSample.surfaceDistance = max(accumulator.nearestBoundDistance, 0.0);

    if (accumulator.totalDensityWeight > 0.0)
    {
        float inverseTotalDensityWeight = 1.0 / accumulator.totalDensityWeight;
        profileSample.weightedSegmentRadius = accumulator.accumulatedSegmentRadius * inverseTotalDensityWeight;
        profileSample.previousPosition = accumulator.accumulatedPreviousPosition * inverseTotalDensityWeight;
        profileSample.color = accumulator.accumulatedColor * inverseTotalDensityWeight;
        profileSample.vertexDensityMultiplier = accumulator.accumulatedVertexDensityMultiplier * inverseTotalDensityWeight;
        profileSample.emissionIntensity = accumulator.accumulatedEmissionIntensity * inverseTotalDensityWeight;
        profileSample.stepSizeScale = accumulator.accumulatedStepSizeScale * inverseTotalDensityWeight;
        profileSample.noiseScale = accumulator.accumulatedTrailNoiseScale / accumulator.totalDensityWeight;
    }

    if (accumulator.totalProfileWeight > 0.0)
        profileSample.densityMultiplier = accumulator.totalDensityWeight / accumulator.totalProfileWeight;

    return profileSample;
}

#endif
