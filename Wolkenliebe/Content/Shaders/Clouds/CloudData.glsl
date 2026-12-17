#define MAX_LAYER_CLOUD_TYPES 8

#ifndef SET_CLOUD_DATA
#define SET_CLOUD_DATA 2
#endif

#include "../Common/TextureSet.glsl"

layout (constant_id = 0) const int twoDimensionalFlowMapSpecialization = 0;
layout (constant_id = 1) const int volumetricFlowMapSpecialization = 0;
layout (constant_id = 2) const int singleNoiseScaleSpecialization = 0;
layout (constant_id = 3) const int volumetricColorMapSpecialization = 0;
layout (constant_id = 4) const int matchGroundColorSpecialization = 0;
layout (constant_id = 5) const int twoDimensionalColorCubeMapSpecialization = 0;
layout (constant_id = 6) const int volumetricColorCubeMapSpecialization = 0;
layout (constant_id = 8) const int twoDimensionalNormalMapSpecialization = 0;
layout (constant_id = 11) const int volumetricTextureSingleChannelSpecialization = 0;
layout (constant_id = 12) const int twoDimensionalColorSingleChannelSpecialization = 0;
layout (constant_id = 13) const int volumetricTextureCubeMapSpecialization = 0;
layout (constant_id = 14) const int detailTextureCubeMapSpecialization = 0;
layout (constant_id = 15) const int twoDimensionalNormalMapCubeMapSpecialization = 0;
layout (constant_id = 16) const int detailSelectorTextureCubeMapSpecialization = 0;

layout(set = SET_CLOUD_DATA, binding = 0) uniform CloudLayer
{
    vec4 cloudTypesData[MAX_LAYER_CLOUD_TYPES];

    float bottomRadius;
    float topRadius;
    float raymarchingStepSize;
    float invDetailTextureScale;

    float raymarchingStepSizeIncreaseFactor;
    float raymarchingMaxStepSize;
    float lightRaymarchingDistance;
    int lightRaymarchingSamples;

    float transitionStartAltitude;
    float transitionEndAltitude;
    int cloudTypesCount;
    uint cloudColor;

    uint twoDimensionalCloudColor;
    float twoDimensionalCloudLambertian;
    float minInvNoiseScale;
    float maxInvNoiseScale;

    float volumetricFlowMapDisplacement;
    float twoDimensionalFlowMapDisplacement;
    int twoDimensionalColorMapAlphaOnly;
    int cloudColorTextureId;

    int twoDimensionalColorTextureId;
    int cloudShapeLutTextureId;
    int detailMapTextureId;
    int terrainColorTextureId;

    int volumetricFlowMapTextureId;
    int twoDimensionalFlowMapTextureId;
    int volumetricColorMapTextureId;
    int flowMapNoiseTextureId;

    int twoDimensionalNormalMapTextureId;
    int linearRepeatSamplerId;
    int linearClampSamplerId;
    int anisotropicRepeatSamplerId;

    int detailSelectorTextureId;
    int volumetricTextureSingleChannel;
    int twoDimensionalColorSingleChannel;
    int padding0;
} uboCloudLayer;

struct DetailMapFrame
{
    vec4 normal;
    vec4 tangent;
    vec4 bitangent;
    vec4 origin;
    vec4 UVOffset;
};

layout(set = SET_CLOUD_DATA, binding = 1) uniform CloudLayerDynamicData
{
    mat4 worldToCloud;
    mat4 temporalReprojectionMatrix;
    mat4 worldToPlanet;
    vec4 cloudTypesNoiseOffset[MAX_LAYER_CLOUD_TYPES];
    DetailMapFrame detailMapFrame;

    float volumetricFlowMapPhase;
    float twoDimensionalFlowMapPhase;
    float padding0;
    float padding1;
} uboCloudLayerDynamicData;
