#ifndef TRAIL_SHADOWS_GLSL_INCLUDED
#define TRAIL_SHADOWS_GLSL_INCLUDED

#include "../Common/Global.glsl"
#include "../Common/TextureSet.glsl"
#include "TrailShadowMoments.glsl"

float GetTrailShadowOpticalDepth(vec3 position)
{
    float resolution = global.lighting.trailShadowLightRight.w;
    for (int cascade = 0; cascade < global.lighting.trailShadowCascadeCount; cascade++)
    {
        vec4 center = global.lighting.trailShadowCascadeCenters[cascade];
        vec2 depthRange = global.lighting.trailShadowCascadeDepthRanges[cascade].xy;
        vec3 offset = position - center.xyz;
        vec3 lightSpacePosition = vec3(dot(offset, global.lighting.trailShadowLightRight.xyz),
            dot(offset, global.lighting.trailShadowLightUp.xyz),
            dot(offset, global.lighting.trailShadowLightDirection.xyz));
        if (!IsAcrossShadowCascade(lightSpacePosition, center, depthRange, resolution))
            continue;

        vec3 coordinates = GetShadowCascadeCoordinates(lightSpacePosition, center, cascade);
        vec4 moments = textureLod(TEXTURE_ARRAY_SAMPLER(global.lighting.trailShadowMomentsHandleA,
            globalConstants.clampSamplerHandle), coordinates, 0.0);
        float transmittance = textureLod(TEXTURE_ARRAY_SAMPLER(global.lighting.trailShadowMomentsHandleB,
            globalConstants.clampSamplerHandle), coordinates, 0.0).x;
        return ReconstructShadowCascadeOpticalDepth(moments, transmittance, lightSpacePosition.z, depthRange,
            global.lighting.trailShadowMomentBias);
    }

    return 0.0;
}

float GetTrailShadowTransmittance(vec3 position)
{
    return exp(-GetTrailShadowOpticalDepth(position));
}

#endif
