#ifndef SCREEN_SPACE_CLOUD_SHADOWS_UPSCALING_GLSL_INCLUDED
#define SCREEN_SPACE_CLOUD_SHADOWS_UPSCALING_GLSL_INCLUDED

#include "../Common/Global.glsl"
#include "../Common/TextureSet.glsl"
#include "../VolumetricExhaust/Upscaling/NearestDepthUpscaling.glsl"

bool HasScreenCloudShadows()
{
    return global.lighting.cloudShadowScreenHandle >= 0;
}

float SampleScreenCloudShadows(vec4 fragCoord)
{
    vec2 lowResolutionDimensions = vec2(textureSize(
        sampler2D(globalTextures[global.lighting.cloudShadowScreenDepthHandle],
                  samplers[globalConstants.pointClampSamplerHandle]), 0));
    vec2 uv = fragCoord.xy / vec2(global.camera.screenWidth, global.camera.screenHeight);

    vec2 nearestDepthUV = FindNearestDepthUV(uv, fragCoord.z,
        globalTextures[global.lighting.cloudShadowScreenDepthHandle], samplers[globalConstants.pointClampSamplerHandle],
        lowResolutionDimensions);

    return textureLod(sampler2D(globalTextures[global.lighting.cloudShadowScreenHandle],
        samplers[globalConstants.clampSamplerHandle]), nearestDepthUV, 0.0).r;
}

float GetScreenCloudShadows(vec4 fragCoord)
{
    return HasScreenCloudShadows() ? SampleScreenCloudShadows(fragCoord) : 1.0;
}

#endif
