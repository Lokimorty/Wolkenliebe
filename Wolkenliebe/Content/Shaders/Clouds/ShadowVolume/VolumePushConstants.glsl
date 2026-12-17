#ifndef VOLUME_PUSH_CONSTANTS_GLSL_INCLUDED
#define VOLUME_PUSH_CONSTANTS_GLSL_INCLUDED

layout(push_constant) uniform VolumePushConsts
{
    mat4 volumeToWorld;
    vec4 volumeOrigin;

    float bottomShadowVolumeRadius;
    float topShadowVolumeRadius;
    float firstPass;
    int sliceToUpdate;
    float cloudAmbientLightBlendWeight;
} volumePushConsts;

#endif
