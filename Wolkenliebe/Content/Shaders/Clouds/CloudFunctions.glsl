#ifndef CLOUD_FUNCTIONS_GLSL_INCLUDED
#define CLOUD_FUNCTIONS_GLSL_INCLUDED

#include "../Common/Global.glsl"
#include "../Common/TextureSet.glsl"
#include "../Common/Shared.glsl"
#include "ScatteringFunctions.glsl"
#include "CloudData.glsl"
#include "CloudAntiTiling.glsl"
#include "CloudDetailMaps.glsl"
#include "../Atmosphere/AtmosphereFunctions.glsl"
#include "ShadowVolume/ShadowVolume.glsl"

#define CLOUD_EARLY_EXIT_TRANSMITTANCE_THRESHOLD 1.0 / 255.0
#define CLOUD_EROSION_MAX_DEPTH 0.65
#define CLOUD_LAYER_BOTTOM_MARGIN 1e-6

float GetHeightFraction(vec3 position, vec3 planetPosition, float innerCloudRadius, float outerCloudRadius)
{
    float altitude = length(position - planetPosition);
    return (altitude - innerCloudRadius) / (outerCloudRadius - innerCloudRadius);
}

float SampleVolumeTexture(sampler3D volumeSampler, vec3 planetRelativePosition, vec3 uvw, float mipLevel,
    float noiseScale, float layerRadius, vec3 flowValue, float flowMapPhase)
{
    if (volumetricFlowMapSpecialization > 0)
    {
        return SampleVolumeTextureWithAntiTilingAndFlowMap(volumeSampler, planetRelativePosition, uvw, mipLevel,
                noiseScale, layerRadius, flowValue, flowMapPhase);
    }
    else
    {
        return SampleVolumeTextureWithAntiTiling(volumeSampler, planetRelativePosition, uvw, mipLevel, noiseScale, layerRadius);
    }
}

float SampleInterpolatedCloudTypeNoise(sampler3D noiseSampler, vec3 cloudSpacePosition, float cloudRadius,
    int currentCloudTypeIndex, int nextCloudTypeIndex, float cloudTypeInterpolationFraction,
    vec2 interpolatedMipLevels, vec3 flowValue)
{
    if (singleNoiseScaleSpecialization > 0)
    {
        float scale = uboCloudLayer.minInvNoiseScale;
        vec3 uvw = cloudSpacePosition * scale + uboCloudLayerDynamicData.cloudTypesNoiseOffset[0].xyz;
        return SampleVolumeTexture(noiseSampler, cloudSpacePosition, uvw, floor(interpolatedMipLevels.x), scale, cloudRadius,
            flowValue * scale, uboCloudLayerDynamicData.volumetricFlowMapPhase);
    }

    float currentNoiseScale = uboCloudLayer.cloudTypesData[currentCloudTypeIndex].y;
    float nextNoiseScale = uboCloudLayer.cloudTypesData[nextCloudTypeIndex].y;
    vec3 currentNoiseOffset = uboCloudLayerDynamicData.cloudTypesNoiseOffset[currentCloudTypeIndex].xyz;
    vec3 nextNoiseOffset = uboCloudLayerDynamicData.cloudTypesNoiseOffset[nextCloudTypeIndex].xyz;
    vec2 minMaxInvNoiseScales = vec2(uboCloudLayer.minInvNoiseScale, uboCloudLayer.maxInvNoiseScale);

    float currentMipLevel = floor(mix(interpolatedMipLevels.x, interpolatedMipLevels.y,
            (currentNoiseScale - minMaxInvNoiseScales.x) / (minMaxInvNoiseScales.y - minMaxInvNoiseScales.x)));
    float nextMipLevel = floor(mix(interpolatedMipLevels.x, interpolatedMipLevels.y,
            (nextNoiseScale - minMaxInvNoiseScales.x) / (minMaxInvNoiseScales.y - minMaxInvNoiseScales.x)));

    vec3 currentNoisePosition = cloudSpacePosition * currentNoiseScale + currentNoiseOffset;
    float noiseSample0 = SampleVolumeTexture(noiseSampler, cloudSpacePosition, currentNoisePosition, currentMipLevel,
        currentNoiseScale, cloudRadius, flowValue * currentNoiseScale, uboCloudLayerDynamicData.volumetricFlowMapPhase);

    vec3 nextNoisePosition = cloudSpacePosition * nextNoiseScale + nextNoiseOffset;
    float noiseSample1 = SampleVolumeTexture(noiseSampler, cloudSpacePosition, nextNoisePosition, nextMipLevel,
        nextNoiseScale, cloudRadius, flowValue * nextNoiseScale, uboCloudLayerDynamicData.volumetricFlowMapPhase);

    float noiseInterpolation = clamp(cloudTypeInterpolationFraction * 2.0 - 0.5, 0.0, 1.0);
    return mix(noiseSample0, noiseSample1, noiseInterpolation);
}

// Limit a light path to the same distance as the twilight beam.
float CloudLightRange(float thickness)
{
    return max(20480.0, 2.0 * thickness);
}

float HorizonWeight(float elevation)
{
    return 1.0 - smoothstep(0.06, 0.14, abs(elevation));
}

float SunsetWeight(float elevation)
{
    return smoothstep(-0.004, 0.0, elevation) * HorizonWeight(elevation);
}

bool EarthProfileGuard(float thickness)
{
    if (singleNoiseScaleSpecialization == 0 || volumetricFlowMapSpecialization != 0 ||
        detailTextureCubeMapSpecialization != 0 || uboCloudLayer.cloudTypesCount != 5 ||
        uboCloudLayer.lightRaymarchingSamples != 4 || abs(thickness - 6700.0) > 0.5 ||
        abs(uboCloudLayer.minInvNoiseScale * 2300.0 - 1.0) > 0.0001)
        return false;

    ivec2 size = textureSize(sampler2D(globalTextures[uboCloudLayer.cloudShapeLutTextureId],
        samplers[uboCloudLayer.linearClampSamplerId]), 0);
    return size == ivec2(128);
}

float MinimumDetail(float height)
{
    float low = min(1.7 * height -0.16, 1.12 * height -0.04);
    return min(low, min(0.74 * height +0.12, 0.67));
}

bool CirrusMaps()
{
    return volumetricTextureCubeMapSpecialization > 0 &&
        detailSelectorTextureCubeMapSpecialization > 0 &&
        detailTextureCubeMapSpecialization == 0 &&
        (volumetricTextureSingleChannelSpecialization > 0 || uboCloudLayer.volumetricTextureSingleChannel > 0) &&
        uboCloudLayer.cloudColorTextureId == uboCloudLayer.detailSelectorTextureId &&
        uboCloudLayer.cloudTypesCount == 1;
}

float CirrusCoverage(vec3 point, float radius, out float kind)
{
    kind = 0.0;
    float coverage = textureLod(samplerCube(globalTextureCubes[uboCloudLayer.cloudColorTextureId],
        samplers[uboCloudLayer.linearRepeatSamplerId]), normalize(point), 0.0).r;
    if (coverage < 0.01)
        return 0.0;

    vec2 uv = GetTilingGridUV(point, radius, uboCloudLayerDynamicData.detailMapFrame,
        uboCloudLayer.invDetailTextureScale);
    vec4 detail = textureLod(sampler2D(globalTextures[uboCloudLayer.detailMapTextureId],
        samplers[uboCloudLayer.linearRepeatSamplerId]), uv, 0.0);
    vec2 local = mix(detail.rg, detail.ba, coverage);
    kind = local.y;
    float erosion;
    float shape = ApplyErosion(local.x, coverage, DETAIL_MAP_EROSION_MAX_DEPTH, DETAIL_MAP_EROSION_MAX_DEPTH, erosion);
    return min(shape, local.x);
}

bool ClearCirrus(vec3 start, vec3 end)
{
    vec3 a = (uboCloudLayerDynamicData.worldToCloud * vec4(start, 1.0)).xyz;
    vec3 b = (uboCloudLayerDynamicData.worldToCloud * vec4(end, 1.0)).xyz;
    vec3 axis = abs(a);
    float major = max(max(axis.x, axis.y), axis.z);
    vec3 face = step(vec3(major), axis);
    float farMajor = dot(b, sign(a) * face);
    if (major <= 0.0 || farMajor <= 0.0 || dot(face, vec3(1.0)) != 1.0)
        return false;

    int size = textureSize(samplerCube(globalTextureCubes[uboCloudLayer.cloudColorTextureId],
        samplers[uboCloudLayer.linearRepeatSamplerId]), 0).x;
    float halfSize = 0.5 * float(size);
    vec3 pixels = (vec3(1.0) - face) * halfSize;
    vec3 first = (a / major) * pixels;
    vec3 last = (b / farMajor) * pixels;
    if ((size & 1) != 0 || any(greaterThan(max(abs(first), abs(last)), vec3(halfSize - 1.0))))
        return false;
    vec3 center = round(first);
    if (any(greaterThan(max(abs(first - center), abs(last - center)), vec3(0.45))))
        return false;

    vec4 texels = textureGather(samplerCube(globalTextureCubes[uboCloudLayer.cloudColorTextureId],
        samplers[uboCloudLayer.linearRepeatSamplerId]), normalize(a + b), 0);
    return all(lessThan(texels, vec4(0.009)));
}

float GetCoverageAndCloudType(vec3 cloudSpacePosition, float innerCloudRadius, out float cloudType, float minimumDetail, out vec2 weather)
{
    weather = vec2(0.0);
    if (CirrusMaps())
        return CirrusCoverage(cloudSpacePosition, innerCloudRadius, cloudType);

    vec2 detailMapUV = GetTilingGridUV(cloudSpacePosition, innerCloudRadius, uboCloudLayerDynamicData.detailMapFrame,
        uboCloudLayer.invDetailTextureScale);

    vec4 detailMaps;

    if (detailTextureCubeMapSpecialization > 0)
    {
        detailMaps = textureLod(samplerCube(globalTextureCubes[uboCloudLayer.detailMapTextureId],
            samplers[uboCloudLayer.linearRepeatSamplerId]), normalize(cloudSpacePosition), 0.0f).rgba;
    }
    else
    {
        detailMaps = textureLod(sampler2D(globalTextures[uboCloudLayer.detailMapTextureId],
            samplers[uboCloudLayer.linearRepeatSamplerId]), detailMapUV, 0.0f).rgba;
    }

    vec2 limits = detailMaps.ga + 0.1875 * detailMaps.rb;
    bool bounded = minimumDetail > -1.0;
    if (max(limits.x, limits.y) < minimumDetail || (bounded && max(detailMaps.r, detailMaps.b) < 0.0099))
    {
        cloudType = 0.0;
        return 0.0;
    }

    vec3 cloudDirection = normalize(cloudSpacePosition);
    vec4 globalMap;

    if (volumetricTextureCubeMapSpecialization > 0)
    {
        globalMap = textureLod(samplerCube(globalTextureCubes[uboCloudLayer.cloudColorTextureId],
            samplers[uboCloudLayer.linearRepeatSamplerId]), cloudDirection, 0.0f);
    }
    else
    {
        globalMap = textureLod(sampler2D(globalTextures[uboCloudLayer.cloudColorTextureId],
            samplers[uboCloudLayer.linearRepeatSamplerId]), calculateSphericalUV(cloudSpacePosition), 0.0f);
    }

    bool single = volumetricTextureSingleChannelSpecialization > 0 || uboCloudLayer.volumetricTextureSingleChannel > 0;
    float globalCoverage = single ? globalMap.r : globalMap.a;

    if (bounded)
    {
        const float e = DETAIL_MAP_EROSION_MAX_DEPTH;
        vec2 raw = (globalCoverage + e * (detailMaps.rb - 1.0)) / (1.0 - e);
        vec2 upper = detailMaps.ga + 0.1875 * raw;
        if (globalCoverage < 0.01 || max(raw.x, raw.y) < 0.0099 || max(upper.x, upper.y) + 0.0001 < minimumDetail)
        {
            cloudType = 0.0;
            return 0.0;
        }
    }

    float detailMapToSample;
    if (detailSelectorTextureCubeMapSpecialization == volumetricTextureCubeMapSpecialization
        && uboCloudLayer.detailSelectorTextureId == uboCloudLayer.cloudColorTextureId)
        detailMapToSample = globalMap.r;
    else if (detailSelectorTextureCubeMapSpecialization > 0)
    {
        detailMapToSample = textureLod(samplerCube(globalTextureCubes[uboCloudLayer.detailSelectorTextureId],
            samplers[uboCloudLayer.linearRepeatSamplerId]), cloudDirection, 0.0f).r;
    }
    else
    {
        detailMapToSample = textureLod(sampler2D(globalTextures[uboCloudLayer.detailSelectorTextureId],
            samplers[uboCloudLayer.linearRepeatSamplerId]), calculateSphericalUV(cloudSpacePosition), 0.0f).r;
    }

    weather = vec2(globalCoverage, detailMapToSample);
    vec2 interpolatedDetailMap = mix(detailMaps.rg, detailMaps.ba, detailMapToSample);
    float detailMapCoverage = interpolatedDetailMap.r;
    cloudType = globalCoverage < 0.01 ? 0.0 : interpolatedDetailMap.g;

    float unusedNoiseProfile;

    float erodedDetail = ApplyErosion(detailMapCoverage, globalCoverage, DETAIL_MAP_EROSION_MAX_DEPTH, DETAIL_MAP_EROSION_MAX_DEPTH, unusedNoiseProfile);
    erodedDetail = erodedDetail > detailMapCoverage ? detailMapCoverage : erodedDetail;

    return globalCoverage < 0.01 ? 0.0 : erodedDetail;
}

float GetCoverageAndCloudType(vec3 cloudSpacePosition, float innerCloudRadius, out float cloudType)
{
    vec2 weather;
    return GetCoverageAndCloudType(cloudSpacePosition, innerCloudRadius, cloudType, -1.0, weather);
}

vec2 GetVerticalProfile(float heightFraction, float cloudType)
{
    return textureLod(sampler2D(globalTextures[uboCloudLayer.cloudShapeLutTextureId],
        samplers[uboCloudLayer.linearClampSamplerId]), vec2(cloudType, heightFraction), 0.0f).rg;
}

void GetCloudTypeWeights(float rawCloudType, int cloudTypesCount, out int currentCloudTypeIndex,
    out int nextCloudTypeIndex, out float interpolationFraction)
{
    rawCloudType *= cloudTypesCount - 1;
    currentCloudTypeIndex = int(rawCloudType);
    nextCloudTypeIndex = min(currentCloudTypeIndex+1, cloudTypesCount - 1);
    interpolationFraction = rawCloudType - currentCloudTypeIndex;
}

vec3 GetLocalColor(vec2 sphericalUV, vec3 normalDirection)
{
    if (volumetricColorMapSpecialization < 1)
        return vec3(1.0);

    if (volumetricColorCubeMapSpecialization > 0)
    {
        return textureLod(samplerCube(globalTextureCubes[uboCloudLayer.volumetricColorMapTextureId],
            samplers[uboCloudLayer.linearRepeatSamplerId]), normalDirection, 0.0).rgb;
    }

    return gammaToLinear(textureLod(sampler2D(globalTextures[uboCloudLayer.volumetricColorMapTextureId],
        samplers[uboCloudLayer.linearRepeatSamplerId]), sphericalUV, 0.0).rgb);
}

vec3 GetFlowVector(vec2 sphericalUV, vec3 cloudSpacePosition)
{
    if (volumetricFlowMapSpecialization < 1)
        return vec3(0.0);

    vec3 flowValue = textureLod(sampler2D(globalTextures[uboCloudLayer.volumetricFlowMapTextureId],
        samplers[uboCloudLayer.linearRepeatSamplerId]), sphericalUV, 0.0f).xyz * 2.0 - vec3(1.0);

    flowValue.x = abs (flowValue.x) < 0.015 ? 0.0 : flowValue.x;
    flowValue.y = abs (flowValue.y) < 0.015 ? 0.0 : flowValue.y;
    flowValue.z = abs (flowValue.z) < 0.015 ? 0.0 : flowValue.z;

    flowValue.xyz *= uboCloudLayer.volumetricFlowMapDisplacement;

    vec3 cloudNormal = normalize(cloudSpacePosition);
    vec3 upVector = vec3(0.0, 0.0, -1.0);

    if (abs(dot(cloudNormal, upVector)) > 0.99999)
        upVector = vec3(0, 1, 0);

    vec3 bitangent = normalize(upVector - cloudNormal * dot(upVector, cloudNormal));
    vec3 tangent = normalize(cross(bitangent, cloudNormal));

    return flowValue.x * tangent + flowValue.y * bitangent;
}

float GetCloudDensity(vec3 position, vec3 planet, float inner, float outer,
    sampler3D noise, vec2 mip, bool guard, out vec2 weather)
{
    float height = GetHeightFraction(position, planet, inner, outer);
    if (guard && abs(height - 0.5) >= 0.5 - 0.5 / 128.0)
    {
        weather = vec2(0.0);
        return 0.0;
    }

    vec3 point = (uboCloudLayerDynamicData.worldToCloud * vec4(position, 1.0)).xyz;
    float minimum = guard ? MinimumDetail(height) : -1.0;
    float kind;
    float coverage = GetCoverageAndCloudType(point, inner, kind, minimum, weather);
    if ((guard || CirrusMaps()) && coverage <= 0.0)
        return 0.0;

    vec2 profile = GetVerticalProfile(height, kind);
    float shape = coverage + profile.r - 1.0;
    if (shape < 0.01)
        return 0.0;

    int a, b;
    float blend;
    GetCloudTypeWeights(kind, uboCloudLayer.cloudTypesCount, a, b, blend);
    vec2 properties = mix(uboCloudLayer.cloudTypesData[a].xz, uboCloudLayer.cloudTypesData[b].xz, blend);
    float density = properties.x;
    float sharpness = properties.y;
    if (sharpness < 1.0 && shape - CLOUD_EROSION_MAX_DEPTH >= 1.001 * (1.0 - sharpness))
        return density * profile.g;

    vec3 flow = GetFlowVector(calculateSphericalUV(point), point);
    float detail = SampleInterpolatedCloudTypeNoise(noise, point, inner, a, b, blend, mip, flow);
    float margin;
    float cloud = ApplyErosion(detail, shape, CLOUD_EROSION_MAX_DEPTH, sharpness, margin);
    return cloud * density * profile.g;
}

bool FindCloudLayerIntersections(vec3 rayOrigin, vec3 worldViewDir, vec3 planetPosition, float innerCloudRadius, float outerCloudRadius,
                             out vec2 firstIntersectDistanceAndLength, out vec2 secondIntersectDistanceAndLength)
{
    firstIntersectDistanceAndLength = vec2(-1.0, 0.0); secondIntersectDistanceAndLength = vec2(-1.0, 0.0);
    vec2 innerSphereIntersections = RaySphereIntersection(planetPosition, innerCloudRadius, rayOrigin, worldViewDir);
    vec2 outerSphereIntersections = RaySphereIntersection(planetPosition, outerCloudRadius, rayOrigin, worldViewDir);

    if (outerSphereIntersections.y < 0.0 && innerSphereIntersections.y < 0.0)
    {
        return false;
    }

    float distanceToPlanetCenter = length(rayOrigin - planetPosition);
    bool intersectsInnerSphere = innerSphereIntersections.x > 0.0;

    if (distanceToPlanetCenter > outerCloudRadius)
    {
        firstIntersectDistanceAndLength = vec2(outerSphereIntersections.x, outerSphereIntersections.y - outerSphereIntersections.x);

        if (intersectsInnerSphere)
        {
            firstIntersectDistanceAndLength.y = innerSphereIntersections.x - outerSphereIntersections.x;
            secondIntersectDistanceAndLength = vec2(innerSphereIntersections.y, outerSphereIntersections.y - innerSphereIntersections.y);
        }
    }
    else if (distanceToPlanetCenter > innerCloudRadius * (1.0 + CLOUD_LAYER_BOTTOM_MARGIN))
    {
        firstIntersectDistanceAndLength = vec2(0.0, outerSphereIntersections.y);

        if (intersectsInnerSphere)
        {
            firstIntersectDistanceAndLength.y = innerSphereIntersections.x;
            secondIntersectDistanceAndLength = vec2(innerSphereIntersections.y, outerSphereIntersections.y - innerSphereIntersections.y);
        }
    }
    else
    {
        float startDistance = max(innerSphereIntersections.y, 0.0);
        firstIntersectDistanceAndLength = vec2(startDistance, outerSphereIntersections.y - startDistance);
    }

    return true;
}

#define GROUND_COLOR_MIP_LEVEL 5.0

vec3 GetGroundColor(vec3 worldPos, vec3 planetPosition, vec3 lightDirection)
{
    vec3 terrainPosition = (uboCloudLayerDynamicData.worldToPlanet * vec4(worldPos, 1.0)).xyz;
    vec3 terrainCol = textureLod(samplerCube(globalTextureCubes[uboCloudLayer.terrainColorTextureId],
        samplers[uboCloudLayer.linearClampSamplerId]), normalize(terrainPosition), GROUND_COLOR_MIP_LEVEL).rgb;

    terrainCol *= 1.0 + saturate(dot(normalize(worldPos - planetPosition), lightDirection));

    return terrainCol;
}

#endif
