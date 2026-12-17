#ifndef TEXTURE_GLSL
#define TEXTURE_GLSL

#ifndef SET_TEXTURE
#error "SET_TEXTURE is not defined: declare the set index this pipeline binds the bindless texture library at before including any header that samples through it."
#endif

#include "Extensions.glsl"

layout (set = SET_TEXTURE, binding = 0) uniform texture2D      globalTextures[];
layout (set = SET_TEXTURE, binding = 0) uniform texture2DArray globalTextureArrays[];
layout (set = SET_TEXTURE, binding = 0) uniform texture2DMS    globalTexturesMS[];
layout (set = SET_TEXTURE, binding = 0) uniform textureCube    globalTextureCubes[];
layout (set = SET_TEXTURE, binding = 0) uniform texture3D      globalTextures3D[];
layout (set = SET_TEXTURE, binding = 1) uniform sampler        samplers[];

#define TEXTURE_SAMPLER(texID, samplerID)       sampler2D(globalTextures[texID], samplers[samplerID])
#define TEXTURE_ARRAY_SAMPLER(texID, samplerID) sampler2DArray(globalTextureArrays[texID], samplers[samplerID])
#define TEXTURE_CUBE_SAMPLER(texID, samplerID)  samplerCube(globalTextureCubes[texID], samplers[samplerID])
#define TEXTURE_3D_SAMPLER(texID, samplerID)    sampler3D(globalTextures3D[texID], samplers[samplerID])
#define SHADOW_ARRAY_SAMPLER(texID, samplerID)  sampler2DArrayShadow(globalTextureArrays[texID], samplers[samplerID])
#define SHADOW_SAMPLER(texID, samplerID)        sampler2DShadow(globalTextures[texID], samplers[samplerID])

#define SAMPLE_TEXTURE(texID, samplerID, uv)            texture(TEXTURE_SAMPLER(texID, samplerID), uv)
#define SAMPLE_ARRAY_TEXTURE(texID, samplerID, uvLayer) texture(TEXTURE_ARRAY_SAMPLER(texID, samplerID), uvLayer)
#define GATHER_TEXTURE(texID, samplerID, uv, comp)      textureGather(TEXTURE_SAMPLER(texID, samplerID), uv, comp)

#define BRDF_SAMPLER                TEXTURE_SAMPLER(globalConstants.brdfHandle, globalConstants.clampSamplerHandle)
#define STARS_PREFILTERED_SAMPLER   TEXTURE_CUBE_SAMPLER(globalConstants.starsPrefilteredHandle, globalConstants.repeatSamplerHandle)
#define THIN_FILM_LUT_SAMPLER       TEXTURE_SAMPLER(globalConstants.thinFilmLutHandle, globalConstants.clampSamplerHandle)
#define TEMPERATURE_LUT_SAMPLER     TEXTURE_SAMPLER(globalConstants.temperatureLutHandle, globalConstants.clampSamplerHandle)
#define SKY_LUT_R_SAMPLER           TEXTURE_SAMPLER(global.lighting.skyLutHandle, global.lighting.skyLutSamplerHandle)
#define SKY_LUT_GB_SAMPLER          TEXTURE_SAMPLER(global.lighting.skyLutGbHandle, global.lighting.skyLutSamplerHandle)
#define PREFILTERED_SKY_LUT_SAMPLER TEXTURE_3D_SAMPLER(global.lighting.prefilteredSkyLutHandle, global.lighting.skyLutSamplerHandle)
#define REFLECTION_PROBE_SPECULAR_SAMPLER   TEXTURE_CUBE_SAMPLER(global.lighting.reflectionProbeSpecularHandle, globalConstants.clampSamplerHandle)
#define REFLECTION_PROBE_IRRADIANCE_SAMPLER TEXTURE_CUBE_SAMPLER(global.lighting.reflectionProbeIrradianceHandle, globalConstants.clampSamplerHandle)
#define TRANSMITTANCE_LUT_SAMPLER   TEXTURE_ARRAY_SAMPLER(global.lighting.transmittanceLutHandle, globalConstants.clampSamplerHandle)
#define AMBIENT_LUT_SAMPLER         TEXTURE_ARRAY_SAMPLER(global.lighting.ambientLutHandle, globalConstants.clampSamplerHandle)
#define CLOUD_SHADOW_VOLUME_SAMPLER TEXTURE_3D_SAMPLER(global.lighting.cloudShadowVolumeHandle, globalConstants.clampSamplerHandle)

#define GLOBAL_CLAMP_SAMPLER        samplers[globalConstants.clampSamplerHandle]
#define THIN_FILM_LUT_TEXTURE       globalTextures[globalConstants.thinFilmLutHandle]
#define FROST_DIFFUSE_TEXTURE       globalTextures[globalConstants.frostDiffuseHandle]
#define FROST_PBR_TEXTURE           globalTextures[globalConstants.frostPbrHandle]
#define FROST_NORMAL_TEXTURE        globalTextures[globalConstants.frostNormalHandle]
#define SKY_LUT_R_TEXTURE           globalTextures[global.lighting.skyLutHandle]
#define SKY_LUT_GB_TEXTURE          globalTextures[global.lighting.skyLutGbHandle]
#define SKY_LUT_SAMPLER             samplers[global.lighting.skyLutSamplerHandle]
#define TRANSMITTANCE_LUT_TEXTURE   globalTextureArrays[global.lighting.transmittanceLutHandle]
#define AMBIENT_LUT_TEXTURE         globalTextureArrays[global.lighting.ambientLutHandle]
#define CLOUD_SHADOW_VOLUME_TEXTURE globalTextures3D[global.lighting.cloudShadowVolumeHandle]
#define CLOUD_LIGHTING_AVERAGE_TEXTURE    globalTextures3D[global.lighting.cloudLightingAverageHandle]
#define CLOUD_LIGHT_DIRECTION_TEXTURE     globalTextures3D[global.lighting.cloudLightDirectionHandle]
#define CLOUD_OCCLUSION_DIRECTION_TEXTURE globalTextures3D[global.lighting.cloudOcclusionDirectionHandle]

#endif
