#ifndef RESAMPLING_DATA_GLSL_INCLUDED
#define RESAMPLING_DATA_GLSL_INCLUDED

layout(set = 3, binding = 0) uniform ResamplingData
{
    mat4 currentVolumeToWorld;
    mat4 worldToPreviousVolume;

    vec4 currentVolumeOrigin;
    vec4 previousVolumeOrigin;

    float currentBottomVolumeRadius;
    float currentTopVolumeRadius;

    float previousBottomVolumeRadius;
    float previousTopVolumeRadius;
} uboResamplingData;

#endif
