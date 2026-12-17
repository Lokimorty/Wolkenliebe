#ifndef ATMOSPHERE_DATA_UBO_GLSL_INCLUDED
#define ATMOSPHERE_DATA_UBO_GLSL_INCLUDED

#include "AtmosphereData.glsl"

#ifndef ATMOSPHERE_DATA_SET
#define ATMOSPHERE_DATA_SET 2
#endif

layout(set = ATMOSPHERE_DATA_SET, binding = 0, std140) uniform AtmosphereDataUbo
{
    AtmosphereData atmosphereData;

    vec4 planetPositionAndPackedScreenStartCoords;

    int volumetricShadowsUseFlip;
    float volumetricShadowsOpacity;
    float distancePrecisionThreshold;
    float planetRadius;

    int distantPlanet;
    int atmosphereLutLayer;
    int useRingShadows;
    int ringTextureId;

    vec4 ringNormalAndInnerRadius;

    float ringOuterRadius;
    int ringSamplerId;
    float auroraPhase;
    int auroraFrameParity;

    vec4 auroraMagXAndOvalLatitude;
    vec4 auroraMagYAndOvalHalfWidth;
    vec4 auroraMagZAndBrightness;
    vec4 auroraDipoleCentreAndTopRadius;
    vec4 auroraGreenAndAfterClouds;
    vec4 auroraRedAndAirglow;
} atmosphereDataUbo;

uvec2 UnpackShortsFromFloat(float packedFloat)
{
    uint packedUint = floatBitsToUint(packedFloat);

    uint x = (packedUint << 16) >> 16;
    uint y = packedUint >> 16;

    return uvec2(x, y);
}

#endif
