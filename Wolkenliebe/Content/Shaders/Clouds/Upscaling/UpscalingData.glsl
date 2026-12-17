#ifndef UPSCALING_BINDING_SET
    #define UPSCALING_BINDING_SET 4
#endif

#ifndef UPSCALING_DATA_BLOCK_NAME
    #define UPSCALING_DATA_BLOCK_NAME CloudUpscaling
#endif

#ifndef UPSCALING_DATA_INSTANCE_NAME
    #define UPSCALING_DATA_INSTANCE_NAME uboCloudUpscaling
#endif

layout (set = UPSCALING_BINDING_SET, binding = 0)  uniform sampler2D temporalNoiseSampler;

layout (set = UPSCALING_BINDING_SET, binding = 1) uniform sampler2D rayPlacementIndexSampler;

layout(set = UPSCALING_BINDING_SET, binding = 2) uniform UPSCALING_DATA_BLOCK_NAME
{
    mat4 fallbackTemporalReprojectionMatrix;
    vec2 screenResolution;
    vec2 invScreenResolution;
    vec2 paddedScreenResolution;
    vec2 invPaddedScreenResolution;
    vec2 upscalingMultipliers;
    vec2 upscalingPixelIndices;
    vec4 ditheringNoiseDimensionsAndCycleNumber;
    vec4 planetPosition;
    float reduceFlickeringDistance;
    float minCloudRadius;
    float maxCloudRadius;
    float planetRadius;
    float topAtmosphereRadius;
    int volumetricTrailsRendered;
} UPSCALING_DATA_INSTANCE_NAME;

ivec2 GetLowResolutionDimensions()
{
    return ivec2(UPSCALING_DATA_INSTANCE_NAME.paddedScreenResolution / UPSCALING_DATA_INSTANCE_NAME.upscalingMultipliers + 0.5);
}
