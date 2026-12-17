#ifndef VOLUMETRIC_UPSCALING_COMMON_GLSL_INCLUDED
#define VOLUMETRIC_UPSCALING_COMMON_GLSL_INCLUDED

// Trail colors already include highlight rolloff.
#ifndef NEURAL_CLOUD_LINEAR_HISTORY
#define NEURAL_CLOUD_LINEAR_HISTORY 1
#endif

bool UseLinearCloudHistory(int volumetricTrailsRendered)
{
    return NEURAL_CLOUD_LINEAR_HISTORY != 0 && volumetricTrailsRendered < 1;
}

#ifndef VOLUMETRIC_DISTANCE_STORAGE_SCALE_FACTOR
#define VOLUMETRIC_DISTANCE_STORAGE_SCALE_FACTOR 1000
#endif

#ifndef VOLUMETRIC_HALF_MIN
#define VOLUMETRIC_HALF_MIN -65504.0
#endif

#ifndef VOLUMETRIC_HALF_TEXEL_OFFSET
#define VOLUMETRIC_HALF_TEXEL_OFFSET vec2(0.5f)
#endif

// The viewport occupies the upper left of the shared texture.
vec2 GetSharedLowResolutionUV(vec2 lowResolutionUV, vec2 lowResolution, vec2 sharedResolution)
{
    vec2 texelPosition = clamp(lowResolutionUV * lowResolution, vec2(0.5), lowResolution - vec2(0.5));
    return texelPosition / sharedResolution;
}

vec2 GetPixelOffsetFromBlockCenter(vec2 pixelIndices, vec2 upscalingMultipliers)
{
    vec2 centerCoords = (upscalingMultipliers - vec2(1.0)) * 0.5;
    return pixelIndices - centerCoords;
}

void GetFullResolutionCoords(vec2 lowResolutionUV, vec2 upscalingPixelIndices, vec2 upscalingMultipliers,
    vec2 paddedResolution, vec2 fullResolution, vec2 invFullResolution,
    out uvec2 fullResolutionPixelCoords, out vec2 fullResolutionUV)
{
    vec2 upscalingPixelOffset = GetPixelOffsetFromBlockCenter(upscalingPixelIndices, upscalingMultipliers);
    uvec2 paddedPixelCoords = uvec2(lowResolutionUV * paddedResolution + upscalingPixelOffset);
    fullResolutionPixelCoords = min(paddedPixelCoords, uvec2(fullResolution) - uvec2(1));
    fullResolutionUV = (fullResolutionPixelCoords + VOLUMETRIC_HALF_TEXEL_OFFSET) * invFullResolution;
}

uvec2 ModSafe(uvec2 a, uvec2 b)
{
    return a - (b * (a / b));
}

float GetTemporalNoise(uvec2 pixelCoords, uint noiseSlice, uvec3 noiseTextureDimensions, sampler2D temporalNoise)
{
    uvec2 noiseCoords = uvec2(ModSafe(pixelCoords, noiseTextureDimensions.xy));
    noiseCoords.y += (noiseSlice % noiseTextureDimensions.z) * noiseTextureDimensions.y;
    return texelFetch(temporalNoise, ivec2(noiseCoords), 0).r;
}

vec2 GetMotionVectors(vec3 currentPosition, vec3 previousPosition, mat4 currentVP, mat4 previousVP)
{
    vec4 previousFrameClipPos = previousVP * vec4(previousPosition, 1.0);
    vec4 currentFrameClipPos = currentVP * vec4(currentPosition, 1.0);
    if (previousFrameClipPos.w <= 0.0 || currentFrameClipPos.w <= 0.0)
        return vec2(2.0);

    vec2 current = currentFrameClipPos.xy / currentFrameClipPos.w;
    vec2 previous = previousFrameClipPos.xy / previousFrameClipPos.w;
    return clamp(0.5 * (current - previous), vec2(-2.0), vec2(2.0));
}

vec2 GetMotionVectors(vec3 position, mat4 currentVP, mat4 previousVP)
{
    return GetMotionVectors(position, position, currentVP, previousVP);
}

float ReadVolumetricDistanceFromHalf(float distance)
{
    return distance * float(VOLUMETRIC_DISTANCE_STORAGE_SCALE_FACTOR);
}

float StoreVolumetricDistanceInHalf(float distance)
{
    return distance / float(VOLUMETRIC_DISTANCE_STORAGE_SCALE_FACTOR);
}

bool HasVolumetricTrailInColumn(sampler2D volumetricTrailMask, vec2 screenUV)
{
    ivec2 columnResolution = textureSize(volumetricTrailMask, 0);
    ivec2 columnCoords = ivec2(clamp(screenUV * vec2(columnResolution), vec2(0.0), vec2(columnResolution - ivec2(1))));
    return texelFetch(volumetricTrailMask, columnCoords, 0).r > 0.5;
}

uint DecodeRayPlacementIndex(float encodedIndex)
{
    return uint(encodedIndex * 255.0 + 0.5);
}

float EncodeRayPlacementIndex(uint flatIndex)
{
    return float(flatIndex) / 255.0;
}

ivec2 GridCell(uint index, int width)
{
    int row = int((float(index) + 0.5) / float(width));
    return ivec2(int(index) - row * width, row);
}

vec2 GetRayPlacementPixelIndices(sampler2D rayPlacementIndexTexture, ivec2 lowResBlockCoords, vec2 upscalingMultipliers)
{
    uint flatIndex = DecodeRayPlacementIndex(texelFetch(rayPlacementIndexTexture, lowResBlockCoords, 0).r);
    return vec2(GridCell(flatIndex, int(upscalingMultipliers.x)));
}

#endif
