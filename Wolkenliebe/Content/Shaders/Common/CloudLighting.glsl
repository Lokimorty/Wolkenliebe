#ifndef CLOUD_LIGHTING_GLSL_INCLUDED
#define CLOUD_LIGHTING_GLSL_INCLUDED

#include "Global.glsl"
#include "TextureSet.glsl"
#include "Shared.glsl"
#include "../Clouds/ShadowVolume/ShadowVolume.glsl"
#include "SphericalHarmonics.glsl"

float atmosDistFactor(vec3 worldPos)
{
    float planetRadius = global.lighting.planetRadius;
    float atmosphereHeight = global.lighting.atmosphereHeight;
    if (atmosphereHeight <= 0.0)
        return 1.0;

    float atmosBeginFalloff = planetRadius + atmosphereHeight / 6.0;
    float atmosEndFalloff = atmosBeginFalloff + atmosphereHeight / 3.0;

    float range = max(atmosEndFalloff - atmosBeginFalloff, 0.000000001);
    vec3 planetPos = global.lighting.planetPosition.xyz;
    float planetDist = length(planetPos - worldPos);
    return clamp((planetDist - atmosBeginFalloff) / range, 0.0, 1.0);
}

float SkyVisibility(vec3 dir, vec3 zenith)
{
    return 0.5 + 0.5 * saturate(dot(dir, zenith));
}

float GetCloudSkyVisibility(vec4 skyOcclusion, vec3 dir, vec3 zenith)
{
    vec3 raisedDir = dir - min(dot(dir, zenith), 0.0) * zenith;

    float occlusion = EvaluateShL1CosineAverage(skyOcclusion, mat3(global.lighting.egoToCloudShadowVolume) * raisedDir);

    return 1.0 - saturate(occlusion / SkyVisibility(dir, zenith));
}

void ApplyCloudLighting(vec3 worldPos, vec3 N, vec3 R, vec3 cloudLightScale, inout vec3 skyDiffuse, inout vec3 skySpecular)
{
    float weight = global.lighting.cloudLightingFade * (1.0 - atmosDistFactor(worldPos));

    if (weight <= 0.0)
        return;

    mat3 egoToVolume = mat3(global.lighting.egoToCloudShadowVolume);

    float lightingBottomRadius = GetCloudLightingBottomRadius(global.lighting.planetRadius,
        global.lighting.cloudShadowBottomRadius);

    vec3 volumeUV = GetShadowVolumeUVInShell(worldPos, global.lighting.planetPosition.xyz,
        lightingBottomRadius, global.lighting.cloudShadowTopRadius,
        global.lighting.cloudShadowVolumeOrigin.xyz, egoToVolume);

    vec3 volumeSize = vec3(textureSize(sampler3D(CLOUD_LIGHTING_AVERAGE_TEXTURE, GLOBAL_CLAMP_SAMPLER), 0));
    vec3 p0, p1, lerpFactors;
    GetTricubicSmoothTaps(volumeUV, volumeSize, p0, p1, lerpFactors);

    vec4 lightingAverage = SampleTricubicSmoothTaps(CLOUD_LIGHTING_AVERAGE_TEXTURE, GLOBAL_CLAMP_SAMPLER, p0, p1, lerpFactors);

    vec3 brightnessDirection = SampleTricubicSmoothTaps(CLOUD_LIGHT_DIRECTION_TEXTURE, GLOBAL_CLAMP_SAMPLER, p0, p1, lerpFactors).xyz;
    vec3 occlusionDirection = SampleTricubicSmoothTaps(CLOUD_OCCLUSION_DIRECTION_TEXTURE, GLOBAL_CLAMP_SAMPLER, p0, p1, lerpFactors).xyz;

    float constantBrightness = GetShBrightness(lightingAverage.rgb);
    vec4 brightnessBands = vec4(constantBrightness, brightnessDirection);
    vec3 cloudLightPerBrightness = lightingAverage.rgb * cloudLightScale * (weight / max(constantBrightness, 1e-6));

    float diffuseBrightness = max(EvaluateShL1CosineAverage(brightnessBands, egoToVolume * N), 0.0);
    float specularBrightness = max(EvaluateShL1(brightnessBands, egoToVolume * R), 0.0);

    vec3 zenith = normalize(worldPos - global.lighting.planetPosition.xyz);
    vec4 skyOcclusion = vec4(lightingAverage.a, occlusionDirection);

    float diffuseVisibility = mix(1.0, GetCloudSkyVisibility(skyOcclusion, N, zenith), weight);
    float specularVisibility = mix(1.0, GetCloudSkyVisibility(skyOcclusion, R, zenith), weight);

    skyDiffuse = skyDiffuse * diffuseVisibility + cloudLightPerBrightness * diffuseBrightness;
    skySpecular = skySpecular * specularVisibility + cloudLightPerBrightness * specularBrightness;
}

#endif
