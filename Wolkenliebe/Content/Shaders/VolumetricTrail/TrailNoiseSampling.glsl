#ifndef TRAIL_NOISE_SAMPLING_GLSL_INCLUDED
#define TRAIL_NOISE_SAMPLING_GLSL_INCLUDED

#define SEGMENT_NOISE_ANTI_TILING_SCALE_FACTOR 1.3
#define SEGMENT_NOISE_ANTI_TILING_PERIOD 128
// VolumetricTrailRenderer.NOISE_TEXTURE_DIMENSION
#define SEGMENT_NOISE_TEXTURE_DIMENSION 128
#define SEGMENT_NOISE_FLOW_PERIODS_PER_LOOP 0.35
#define SEGMENT_EXPLOSION_SHADOW_NOISE_MEAN 0.5

float SplitPrecisionFraction(vec4 splitValue, float scale)
{
    return fract(dot(fract(splitValue * scale), vec4(1.0)));
}

vec3 GetPeriodicAntiTilingCoordinate(vec3 positionCce, float noiseScale)
{
    float antiTilingScale = noiseScale * SEGMENT_NOISE_ANTI_TILING_SCALE_FACTOR;
    float period = float(SEGMENT_NOISE_ANTI_TILING_PERIOD);
    vec3 localCoordinate = antiTilingScale * (segmentParams.cceToCcf * vec4(positionCce, 0.0)).xyz;

    antiTilingScale /= period;

    vec3 cameraPeriodFraction = vec3(
        SplitPrecisionFraction(segmentParams.precisionSplitCameraPositionX, antiTilingScale),
        SplitPrecisionFraction(segmentParams.precisionSplitCameraPositionY, antiTilingScale),
        SplitPrecisionFraction(segmentParams.precisionSplitCameraPositionZ, antiTilingScale));

    return period * fract(localCoordinate / period + cameraPeriodFraction);
}

vec3 SegmentFastHash(uvec3 x)
{
    uint k = 1103515245U;

    x = ((x >> 8U) ^ x.yzx) * k;
    x = ((x >> 8U) ^ x.yzx) * k;
    x = ((x >> 8U) ^ x.yzx) * k;

    return vec3(x) * (1.0 / float(0xffffffffU));
}

ivec3 WrapAntiTilingVertex(ivec3 vertex)
{
    return vertex & ivec3(SEGMENT_NOISE_ANTI_TILING_PERIOD - 1);
}

ivec4 WrapAntiTilingVertex(ivec4 vertex)
{
    return vertex & ivec4(SEGMENT_NOISE_ANTI_TILING_PERIOD - 1);
}

// Simplex tiling follows Deliot and Heitz, Procedural Stochastic Textures by Tiling and Blending, 2018.
void TetrahedralGrid(vec3 uvw, out vec4 vertexWeights, out ivec3 vertex0, out ivec3 vertex1,
    out ivec3 vertex2, out ivec3 vertex3)
{
    ivec3 gridCellIndex = ivec3(floor(uvw));
    vec3 localPosition = uvw - vec3(gridCellIndex);
    vec3 sortedCoords;
    ivec3 firstOffset; ivec3 secondOffset;

    if (localPosition.x >= localPosition.y)
    {
        if (localPosition.y >= localPosition.z)
        {
            sortedCoords = localPosition.xyz;
            firstOffset = ivec3(1, 0, 0); secondOffset = ivec3(1, 1, 0);
        }
        else if (localPosition.x >= localPosition.z)
        {
            sortedCoords = localPosition.xzy;
            firstOffset = ivec3(1, 0, 0); secondOffset = ivec3(1, 0, 1);
        }
        else
        {
            sortedCoords = localPosition.zxy;
            firstOffset = ivec3(0, 0, 1); secondOffset = ivec3(1, 0, 1);
        }
    }
    else
    {
        if (localPosition.x >= localPosition.z)
        {
            sortedCoords = localPosition.yxz;
            firstOffset = ivec3(0, 1, 0); secondOffset = ivec3(1, 1, 0);
        }
        else if (localPosition.y >= localPosition.z)
        {
            sortedCoords = localPosition.yzx;
            firstOffset = ivec3(0, 1, 0); secondOffset = ivec3(0, 1, 1);
        }
        else
        {
            sortedCoords = localPosition.zyx;
            firstOffset = ivec3(0, 0, 1); secondOffset = ivec3(0, 1, 1);
        }
    }

    vertexWeights = vec4(1.0 - sortedCoords.x, sortedCoords.x - sortedCoords.y,
        sortedCoords.y - sortedCoords.z, sortedCoords.z);

    float threshold = 0.25;
    vertexWeights = max(vertexWeights - vec4(threshold), vec4(0.0));

    vertexWeights /= dot(vertexWeights, vec4(1.0));

    vertex0 = gridCellIndex;
    vertex1 = gridCellIndex + firstOffset;
    vertex2 = gridCellIndex + secondOffset;
    vertex3 = gridCellIndex + ivec3(1);
}

float SampleDetailOctave(sampler3D volumeSampler, vec3 uv, float detailFrequency, float detailMipLevel)
{
    return textureLod(volumeSampler, uv * detailFrequency, detailMipLevel).r;
}

float GetDetailOctaveMipLevel(float mipLevel, float detailFrequency)
{
    return mipLevel + log2(max(detailFrequency, 1.0));
}

#define SEGMENT_EXPLOSION_NOISE_LOD_OFFSET 0.5
#define SEGMENT_EXPLOSION_NOISE_OCTAVE_BLEND_WIDTH 0.5

void AccumulateNoiseCopy(sampler3D volumeSampler, vec3 uv, float mipLevel, float detailFrequency, float detailMipLevel,
    bool packedDetail, float weight, inout float result, inout float detail)
{
    if (packedDetail)
    {
        vec2 noiseAndDetail = textureLod(explosionNoiseTexture, uv,
            max(mipLevel - SEGMENT_EXPLOSION_NOISE_LOD_OFFSET, 0.0)).rg;
        result += noiseAndDetail.x * weight;
        if (detailFrequency > 0.0)
            detail += noiseAndDetail.y * weight;
        return;
    }
    result += textureLod(volumeSampler, uv, mipLevel).r * weight;
    if (detailFrequency > 0.0)
        detail += SampleDetailOctave(volumeSampler, uv, detailFrequency, detailMipLevel) * weight;
}

float SampleVolumeTextureWithAntiTiling(sampler3D volumeSampler, vec3 uvw, vec3 antiTilingCoordinate, float mipLevel,
    float detailFrequency, out float detail, bool packedDetail)
{
    detail = 0.0;
    vec4 vertexWeights; ivec3 vertex0; ivec3 vertex1; ivec3 vertex2; ivec3 vertex3;
    TetrahedralGrid(antiTilingCoordinate, vertexWeights, vertex0, vertex1, vertex2, vertex3);

    ivec3 vertices[4] = ivec3[4](vertex0, vertex1, vertex2, vertex3);
    float result = 0.0;
    float detailMipLevel = GetDetailOctaveMipLevel(mipLevel, detailFrequency);

    [[unroll]]
    for (int i = 0; i < 4; i++)
    {
        if (vertexWeights[i] <= 0.0)
            continue;
        vec3 uv = uvw + SegmentFastHash(uvec3(WrapAntiTilingVertex(vertices[i])));
        AccumulateNoiseCopy(volumeSampler, uv, mipLevel, detailFrequency, detailMipLevel, packedDetail,
            vertexWeights[i], result, detail);
    }

    return result;
}

void PentachoronGrid(vec4 uvwt, out vec4 lowVertexWeights, out float highVertexWeight,
    out ivec4 vertex0, out ivec4 vertex1, out ivec4 vertex2, out ivec4 vertex3, out ivec4 vertex4)
{
    ivec4 gridCellIndex = ivec4(floor(uvwt));
    vec4 localPosition = uvwt - vec4(gridCellIndex);

    ivec4 rank = ivec4(
        int(localPosition.x > localPosition.y) + int(localPosition.x > localPosition.z) + int(localPosition.x > localPosition.w),
        int(localPosition.y >= localPosition.x) + int(localPosition.y > localPosition.z) + int(localPosition.y > localPosition.w),
        int(localPosition.z >= localPosition.x) + int(localPosition.z >= localPosition.y) + int(localPosition.z > localPosition.w),
        int(localPosition.w >= localPosition.x) + int(localPosition.w >= localPosition.y) + int(localPosition.w >= localPosition.z));

    vertex0 = gridCellIndex;
    vertex1 = gridCellIndex + ivec4(greaterThanEqual(rank, ivec4(3)));
    vertex2 = gridCellIndex + ivec4(greaterThanEqual(rank, ivec4(2)));
    vertex3 = gridCellIndex + ivec4(greaterThanEqual(rank, ivec4(1)));
    vertex4 = gridCellIndex + ivec4(1);

    vec2 firstPair = vec2(max(localPosition.x, localPosition.y), min(localPosition.x, localPosition.y));
    vec2 secondPair = vec2(max(localPosition.z, localPosition.w), min(localPosition.z, localPosition.w));
    float sorted0 = max(firstPair.x, secondPair.x);
    float sorted3 = min(firstPair.y, secondPair.y);
    float middleHigh = min(firstPair.x, secondPair.x);
    float middleLow = max(firstPair.y, secondPair.y);
    float sorted1 = max(middleHigh, middleLow);
    float sorted2 = min(middleHigh, middleLow);

    lowVertexWeights = vec4(1.0 - sorted0, sorted0 - sorted1, sorted1 - sorted2, sorted2 - sorted3);
    highVertexWeight = sorted3;

    float threshold = 0.18;
    lowVertexWeights = max(lowVertexWeights - vec4(threshold), vec4(0.0));
    highVertexWeight = max(highVertexWeight - threshold, 0.0);

    float total = dot(lowVertexWeights, vec4(1.0)) + highVertexWeight;
    lowVertexWeights /= total;
    highVertexWeight /= total;
}

// Flow advection follows Max and Becker, 1995, and Neyret, 2003.
float SampleVolumeTextureWithAntiTilingAndFlow(sampler3D volumeSampler, vec3 uvw, vec3 antiTilingCoordinate,
    vec3 flowOffset, float flowTravel, float periodsPerLoop, float mipLevel, float detailFrequency, out float detail,
    bool packedDetail)
{
    detail = 0.0;
    float flowAxis = flowTravel / periodsPerLoop;
    vec3 flowPerAxis = flowOffset / flowAxis;

    vec4 lowVertexWeights; float highVertexWeight;
    ivec4 vertex0; ivec4 vertex1; ivec4 vertex2; ivec4 vertex3; ivec4 vertex4;
    PentachoronGrid(vec4(antiTilingCoordinate, flowAxis), lowVertexWeights, highVertexWeight,
        vertex0, vertex1, vertex2, vertex3, vertex4);

    ivec4 vertices[5] = ivec4[5](vertex0, vertex1, vertex2, vertex3, vertex4);
    float vertexWeights[5] = float[5](lowVertexWeights.x, lowVertexWeights.y, lowVertexWeights.z,
        lowVertexWeights.w, highVertexWeight);
    float result = 0.0;
    float detailMipLevel = GetDetailOctaveMipLevel(mipLevel, detailFrequency);

    [[unroll]]
    for (int i = 0; i < 5; i++)
    {
        if (vertexWeights[i] <= 0.0)
            continue;
        ivec4 vertex = WrapAntiTilingVertex(vertices[i]);
        vec3 uv = uvw - flowPerAxis * (flowAxis - float(vertices[i].w)) +
            SegmentFastHash(uvec3(vertex.xyz) + uvec3(uint(vertex.w) * 2654435761u));
        AccumulateNoiseCopy(volumeSampler, uv, mipLevel, detailFrequency, detailMipLevel, packedDetail,
            vertexWeights[i], result, detail);
    }

    return result;
}

float SampleSingleNoiseScale(vec3 position, float scale, vec3 flowOffsetCcf, float flowTravel, vec3 seedOffset,
    float periodsPerLoop, float detailFrequency, out float detail, float mipLevel, bool packedDetail)
{
    vec3 noiseCoordinate = GetNoiseCoord(position, scale, segmentParams) + seedOffset;
    vec3 flowOffset = flowOffsetCcf * scale;

    if (noiseAntiTilingSpecialization > 0)
    {
        vec3 antiTilingCoordinate = GetPeriodicAntiTilingCoordinate(position, scale);
        float flowTravelPeriods = flowTravel * scale;
        if (explosionsSpecialization == 0 || flowTravelPeriods < 1e-6)
            return SampleVolumeTextureWithAntiTiling(noiseTexture, noiseCoordinate, antiTilingCoordinate, mipLevel,
                detailFrequency, detail, packedDetail);

        return SampleVolumeTextureWithAntiTilingAndFlow(noiseTexture, noiseCoordinate, antiTilingCoordinate,
            flowOffset, flowTravelPeriods, periodsPerLoop, mipLevel, detailFrequency, detail, packedDetail);
    }

    float noise = 0.0; detail = 0.0;
    AccumulateNoiseCopy(noiseTexture, noiseCoordinate - flowOffset, mipLevel, detailFrequency,
        GetDetailOctaveMipLevel(mipLevel, detailFrequency), packedDetail, 1.0, noise, detail);
    return noise;
}

float GetNoiseMipLevel(float footprint, float scale, float sharpening)
{
    float texelFootprint = footprint * scale * float(SEGMENT_NOISE_TEXTURE_DIMENSION) * sharpening;
    return max(floor(log2(texelFootprint)), 0.0);
}

float SampleInterpolatedNoise(vec3 position, float noiseScale, vec3 flowOffsetCcf, float flowTravel, vec3 seedOffset,
    float periodsPerLoop, inout float noiseSampleCount, float detailFrequency, out float detail, float mipLevel,
    float stepLength, float noiseMipSharpening, bool packedDetail)
{
    noiseSampleCount += 1.0;
    float logNoiseScale = log2(noiseScale);
    float lowerNoiseScale = exp2(floor(logNoiseScale));
    float upperNoiseScale = lowerNoiseScale * 2.0;
    float blend = fract(logNoiseScale);

    if (explosionsSpecialization > 0)
    {
        float upperShare = packedDetail ? smoothstep(0.5 - 0.5 * SEGMENT_EXPLOSION_NOISE_OCTAVE_BLEND_WIDTH,
            0.5 + 0.5 * SEGMENT_EXPLOSION_NOISE_OCTAVE_BLEND_WIDTH, blend) : blend;
        int firstScale = upperShare >= 1.0 ? 1 : 0;
        int lastScale = upperShare <= 0.0 ? 0 : 1;
        float noise = 0.0; detail = 0.0;
        [[dont_unroll]]
        for (int scaleIndex = firstScale; scaleIndex <= lastScale; scaleIndex++)
        {
            float scale = scaleIndex == 0 ? lowerNoiseScale : upperNoiseScale;
            float scaleShare = scaleIndex == 0 ? 1.0 - upperShare : upperShare;
            float scaleDetail;
            float scaleNoise = SampleSingleNoiseScale(position, scale, flowOffsetCcf, flowTravel, seedOffset,
                periodsPerLoop, detailFrequency, scaleDetail,
                stepLength > 0.0 ? GetNoiseMipLevel(stepLength, scale, noiseMipSharpening) : mipLevel, packedDetail);
            noise += scaleNoise * scaleShare;
            detail += scaleDetail * scaleShare;
        }
        if (packedDetail)
        {
            float contrast = sqrt((1.0 - blend) * (1.0 - blend) + blend * blend) /
                sqrt((1.0 - upperShare) * (1.0 - upperShare) + upperShare * upperShare);
            noise = SEGMENT_EXPLOSION_SHADOW_NOISE_MEAN + (noise - SEGMENT_EXPLOSION_SHADOW_NOISE_MEAN) * contrast;
            detail = SEGMENT_EXPLOSION_SHADOW_NOISE_MEAN + (detail - SEGMENT_EXPLOSION_SHADOW_NOISE_MEAN) * contrast;
        }
        return noise;
    }

    float lowerMipLevel = stepLength > 0.0 ? GetNoiseMipLevel(stepLength, lowerNoiseScale, noiseMipSharpening) :
        mipLevel;
    float upperMipLevel = stepLength > 0.0 ? GetNoiseMipLevel(stepLength, upperNoiseScale, noiseMipSharpening) :
        mipLevel;
    float lowerDetail; float upperDetail;
    float lower = SampleSingleNoiseScale(position, lowerNoiseScale, flowOffsetCcf, flowTravel, seedOffset, periodsPerLoop,
        detailFrequency, lowerDetail, lowerMipLevel, packedDetail);
    float upper = SampleSingleNoiseScale(position, upperNoiseScale, flowOffsetCcf, flowTravel, seedOffset, periodsPerLoop,
        detailFrequency, upperDetail, upperMipLevel, packedDetail);
    detail = mix(lowerDetail, upperDetail, blend);
    return mix(lower, upper, blend);
}

#endif
