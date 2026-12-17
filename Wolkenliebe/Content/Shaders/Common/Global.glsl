#ifndef GLOBALS
#define GLOBALS

#include "Extensions.glsl"

#ifndef SET_GLOBAL
#define SET_GLOBAL 0
#endif

// UboLightingData.MAX_FORWARD_LIGHTS
#define MAX_FORWARD_LIGHTS 16
// VolumetricTrailShadowCascades.MAX_SHADOW_CASCADES
#define MAX_TRAIL_SHADOW_CASCADES 8

struct Camera
{
    mat4 viewProjection;
    mat4 view;
    mat4 projection;
    mat4 inverseViewProjection;
    mat4 inverseView;
    mat4 inverseProjection;
    vec4 cameraPosition;
    float nearPlane;
    float farPlane;
    float aspectRatio;
    int screenWidth;
    int screenHeight;
    float pbrExposure;
    float time;
    float simSpeed;
    int frame;
    int sdfResolution;
    float deltaTime;
    int pad0;
    mat4 galacticPlane;
    vec4 starObserver;
};

struct GlobalLighting
{
    vec4 sunPosition;
    vec4 sunColor;
    vec4 planetPosition;
    vec4 planetColor;
    vec4 occlusionColor;
    vec3 nearestCelestialColor;
    float planetRadius;
    float atmosphereHeight;
    float sunRadius;
    int atmosphereLutLayer;
    int cloudShadowVolumeHandle;
    mat4 egoToCloudShadowVolume;
    vec4 cloudShadowVolumeOrigin;
    float cloudShadowBottomRadius;
    float cloudShadowTopRadius;
    int skyLutHandle;
    int skyLutGbHandle;
    vec4 forwardLightPositionRange[MAX_FORWARD_LIGHTS];
    vec4 forwardLightColorSpotOffset[MAX_FORWARD_LIGHTS];
    vec4 forwardLightDirectionSpotScale[MAX_FORWARD_LIGHTS];
    int forwardLightCount;
    int hasLightPrePass;
    int skyLutSamplerHandle;
    int transmittanceLutHandle;
    int ambientLutHandle;
    int specularAntiAliasing;
    int prefilteredSkyLutHandle;
    int cloudLightingAverageHandle;
    int cloudLightDirectionHandle;
    int cloudOcclusionDirectionHandle;
    float cloudLightingFade;
    int cloudShadowScreenHandle;
    int cloudShadowScreenDepthHandle;
    int shadowPrePassHandle;
    int lpPad5;
    int lpPad6;
    int trailShadowCascadeCount;
    int trailShadowMomentsHandleA;
    int trailShadowMomentsHandleB;
    float trailShadowMomentBias;
    vec4 trailShadowLightRight;
    vec4 trailShadowLightUp;
    vec4 trailShadowLightDirection;
    vec4 trailShadowCascadeCenters[MAX_TRAIL_SHADOW_CASCADES];
    vec4 trailShadowCascadeDepthRanges[MAX_TRAIL_SHADOW_CASCADES];
    int offscreenColorHandle;
    int offscreenDepthHandle;
    int gbufferAlbedoHandle;
    int gbufferNormalHandle;
    int gbufferPbrHandle;
    int lpPad7;
    int lpPad8;
    int lpPad9;
    int reflectionProbeSpecularHandle;
    int reflectionProbeIrradianceHandle;
    float reflectionProbeMaxMip;
    float reflectionProbeIntensity;
};

struct Celestial
{
    vec4 bodies[24];
    int  bodyCount;
    int  pad0;
    int  pad1;
    int  pad2;
};

struct Digit9
{
    int value;
    float d0;
    float d1;
    float d2;
    float d3;
    float d4;
    float d5;
    float d6;
    float d7;
    float d8;

    float pad0, pad1;
};

struct Digit5
{
    int value;
    float d0;
    float d1;
    float d2;
    float d3;
    float d4;

    float pad0, pad1, pad2;
};

struct Digit4
{
    int value;
    float direction;
    float d0;
    float d1;
    float d2;
    float d3;

    float pad0, pad1;
};

struct Digit3
{
    int value;
    float direction;
    float d0;
    float d1;
    float d2;

    float pad0, pad1, pad2;
};

struct Vessel
{
    mat4 localRotation;
    vec4 velocityMarker;  // The w component marks valid screen directions.
    vec4 normalMarker;
    vec4 radialMarker;
    vec4 targetMarker;
    vec4 burnMarker;
    vec4 thrustMarker;
    Digit9 altitudeAsl;
    Digit3 pitch;
    Digit3 yaw;
    Digit3 roll;
    Digit4 pitchVel;
    Digit4 yawVel;
    Digit4 rollVel;
};

layout(set = SET_GLOBAL, binding = 0) uniform Global
{
    Camera camera;
    GlobalLighting lighting;
    Celestial celestial;
    Vessel vessel;
} global;

layout(set = SET_GLOBAL, binding = 1, std140) uniform GlobalConstants
{
    int brdfHandle;
    int starsPrefilteredHandle;
    int thinFilmLutHandle;
    int temperatureLutHandle;
    int frostDiffuseHandle;
    int frostPbrHandle;
    int frostNormalHandle;
    int clampSamplerHandle;
    int repeatSamplerHandle;
    int pointClampSamplerHandle;
    int gtPad0;
    int gtPad1;
} globalConstants;

#endif
