#ifndef VOLUMETRIC_TRAIL_ACCELERATION_STRUCTURE_GLSL_INCLUDED
#define VOLUMETRIC_TRAIL_ACCELERATION_STRUCTURE_GLSL_INCLUDED

#include "../Common/Global.glsl"

#define MAX_SEGMENT_COUNT 32768
#define MAX_SHADOW_SEGMENT_COUNT (2 * MAX_SEGMENT_COUNT)
#define SEGMENT_FRAME_BLOCK_SIZE (MAX_SEGMENT_COUNT + MAX_SHADOW_SEGMENT_COUNT)
#define COARSE_REFERENCE_SEGMENT_BITS 15u
#define COARSE_REFERENCE_SEGMENT_MASK ((1u << COARSE_REFERENCE_SEGMENT_BITS) - 1u)
#define VOLUME_CACHE_BUILD_GROUP_SIZE 4
#define VOLUME_CACHE_LARGE_RESOLUTION 16
#define VOLUME_CACHE_SMALL_RESOLUTION 8
#define VOLUME_CACHE_TINY_RESOLUTION 4
#define SEGMENT_MAX_FIRE_LIGHTS 8
#define MAX_SHADOW_CASCADES 8
// Eight cascade slots per 32-bit word.
#define SHADOW_CASCADE_UPDATE_SLOT_BITS 4

// Endpoints store camera-relative xyz and radius. Properties pair previous radius and fade.
// colors.xy pack RGBA8 with square-root density in alpha.
// colors.z packs two heat values for trails or half emission and a shape index for explosions.
// colors.w packs flags, edge sharpness and noise scale in 8, 8 and 16 bits.
struct Segment
{
    vec4 start;
    vec4 end;
    vec4 properties;
    uvec4 colors;
};

struct SegmentMotion
{
    vec4 previousStart;
    vec4 previousEnd;
};

#define EXPLOSION_SHAPE_NO_GROUND 1.0e5

struct ExplosionShape
{
    // Ground normal and center height in radii.
    vec4 ground;
    // Core hollow, detail erosion, radius ratio, profile advection.
    vec4 shape;
    // Roll travel in meters for both frames, parent index, fade.
    vec4 motion;
    vec4 rollAxis;
    // Camera-relative center and unscaled radius.
    vec4 ball;
    // Core and rim temperatures in kelvin, soot threshold, rim width.
    vec4 combustion;
    // Displacement in meters and integer seed.
    vec4 carry;
    // Gap emission, soot density boost, flame variation, flash solidity.
    vec4 shading;
    // Erosion depth, unused, noise mip, exterior soot.
    vec4 erosion;
    // Density, radial expansion in meters, noise lifetime in periods, accumulated flow.
    vec4 material;
};

int GetSegmentShapeIndex(uint packedEmissionAndShapeIndex)
{
    return int(packedEmissionAndShapeIndex >> 16u);
}

float GetExplosionFlowLoopPeriods(vec4 material, float defaultPeriods)
{
    return material.z > 1e-4 ? material.z : defaultPeriods;
}

float GetExplosionFlowTravel(vec4 material)
{
    return max(material.w, 0.0);
}

#define SEGMENT_FLAG_EXPLOSION_VOLUME 1u
#define SEGMENT_FLAG_EXPLOSION_LOBE 8u

bool IsExplosionVolumeSegment(Segment segment)
{
    return (segment.colors.w & SEGMENT_FLAG_EXPLOSION_VOLUME) != 0u;
}

vec4 GetExplosionCombustionState(vec4 combustion)
{
    return vec4(max(combustion.x, 0.0), max(combustion.y, 0.0), combustion.z, clamp(combustion.w, 1e-3, 1.0));
}

uint GetExplosionNoiseSeed(vec4 carry)
{
    return uint(max(carry.w, 0.0));
}

vec4 GetExplosionControls(vec4 erosion, float detailErosion)
{
    return vec4(clamp(erosion.x, 0.0, 1.0), max(erosion.z, 0.0), max(erosion.w, 0.0), clamp(detailErosion, 0.0, 1.0));
}

vec2 GetSegmentEndpointHeat(Segment segment)
{
    return unpackHalf2x16(segment.colors.z);
}

float GetSegmentNoiseScaleOverride(Segment segment)
{
    return unpackHalf2x16(segment.colors.w).y;
}

int PackCoarseSegmentReference(uint coarseCellIndex, uint segmentIndex)
{
    return int((coarseCellIndex << COARSE_REFERENCE_SEGMENT_BITS) | segmentIndex);
}

int GetCoarseReferenceSegmentIndex(int reference)
{
    return int(uint(reference) & COARSE_REFERENCE_SEGMENT_MASK);
}

uint GetCoarseReferenceCellIndex(int reference)
{
    return uint(reference) >> COARSE_REFERENCE_SEGMENT_BITS;
}

struct SegmentParams
{
    mat4 cceToCcf;
    vec4 precisionSplitCameraPositionX;
    vec4 precisionSplitCameraPositionY;
    vec4 precisionSplitCameraPositionZ;

    ivec4 coarseGridDimensions;
    ivec4 voxelGridDimensions;

    int segmentCount;
    float voxelDepthFirstSliceThickness;
    float voxelDepthGrowthFactor;
    int maxVoxelSegmentReferences;
    int maxCoarseSegmentReferences;

    int selfShadowStepCount;
    float inverseSelfShadowStepCount;
    float maxDistance;
    float minStepSize;
    float stepSizeDistanceScale;

    float erosionMaxDepth;
    float erosionEdgeSharpness;

    float lightBrightness;
    float skyAmbientBrightness;

    int volumeCacheMinimumSegmentCount;
    float volumeCacheDistancePriorityBias;
    ivec4 volumeCacheLargeSlotDimensions;
    ivec4 volumeCacheSmallSlotDimensions;
    ivec4 volumeCacheTinySlotDimensions;
    int volumeCacheSelectionBlockCount;
    int volumeCachePreferFarCells;
    int volumeCacheFallbackSegmentSampleCount;
    float trailEmissionIntensity;
    int volumeCacheFrontCellBoost;
    float volumeCacheFrontCellPriorityScale;
    int volumeCacheFrontCellBoostDepth;
    int volumeCacheFrontCellBoostFalloff;
    int volumeCacheSkipUnreachedCells;
    int volumeCacheReachMarginSlices;
    int volumeCachePadding0;
    int volumeCachePadding1;
    vec4 explosionLookGlow;
    vec4 explosionLookSoot;
    vec4 fireLightSpheres[SEGMENT_MAX_FIRE_LIGHTS];
    vec4 fireLightGlows[SEGMENT_MAX_FIRE_LIGHTS];
    int fireLightCount;
    int fireLightPadding0;
    int fireLightPadding1;
    int fireLightPadding2;

    int shadowCascadeCount;
    int shadowCascadeResolution;
    float shadowErosionNoiseBlur;
    float shadowMomentBias;
    float shadowBlurSigma;
    int shadowCascadeUpdateList;
    int shadowCascadeUpdateCount;
    int shadowCascadePadding;
    vec4 shadowLightRight;
    vec4 shadowLightUp;
    vec4 shadowLightDirection;
    vec4 shadowCascadeCenters[MAX_SHADOW_CASCADES];
    vec4 shadowCascadeDepthRanges[MAX_SHADOW_CASCADES];
    vec4 shadowCascadePreviousCenters[MAX_SHADOW_CASCADES];
    vec4 shadowCascadePreviousDepthRanges[MAX_SHADOW_CASCADES];
    ivec4 shadowCascadeSegmentRanges[MAX_SHADOW_CASCADES];
};

// Empty cells store a negative skip count. Occupied cells pack segment and explosion counts.
#define VOXEL_SEGMENT_COUNT_MASK 0xFFFF
#define VOXEL_EXPLOSION_COUNT_SHIFT 16
#define VOXEL_MAX_EXPLOSION_COUNT 0x7FFF

int PackVoxelSegmentCounts(int segmentCount, int explosionCount)
{
    return segmentCount | (min(explosionCount, min(segmentCount, VOXEL_MAX_EXPLOSION_COUNT)) <<
        VOXEL_EXPLOSION_COUNT_SHIFT);
}

int GetVoxelSegmentCount(ivec2 voxelInfo)
{
    return voxelInfo.x < 0 ? voxelInfo.x : voxelInfo.x & VOXEL_SEGMENT_COUNT_MASK;
}

int GetVoxelExplosionCount(ivec2 voxelInfo)
{
    return voxelInfo.x < 0 ? 0 : voxelInfo.x >> VOXEL_EXPLOSION_COUNT_SHIFT;
}

ivec3 GetCoarseGridCoordinates(uint cellIndex, ivec3 dimensions)
{
    int index = int(cellIndex);
    return ivec3(index % dimensions.x, (index / dimensions.x) % dimensions.y, index / (dimensions.x * dimensions.y));
}

#ifndef SEGMENT_DATA_NO_PUSH_CONSTANT
layout(push_constant) uniform SegmentPushConstants
{
    int resourceFrameIndex;
    int volumeCacheSelectionPass;
    int shadowCascade;
} segmentPushConstants;
#endif

int GetVolumeCacheResolution(SegmentParams paramsData, int volumeCacheIndex)
{
    int largeCapacity = paramsData.volumeCacheLargeSlotDimensions.w;
    if (volumeCacheIndex < largeCapacity)
        return VOLUME_CACHE_LARGE_RESOLUTION;
    return volumeCacheIndex < largeCapacity + paramsData.volumeCacheSmallSlotDimensions.w ? VOLUME_CACHE_SMALL_RESOLUTION :
        VOLUME_CACHE_TINY_RESOLUTION;
}

ivec3 GetVolumeCacheAtlasOrigin(SegmentParams paramsData, int volumeCacheIndex)
{
    ivec4 largeSlots = paramsData.volumeCacheLargeSlotDimensions;
    if (volumeCacheIndex < largeSlots.w)
        return GetCoarseGridCoordinates(uint(volumeCacheIndex), largeSlots.xyz) * VOLUME_CACHE_LARGE_RESOLUTION;

    ivec4 smallSlots = paramsData.volumeCacheSmallSlotDimensions;
    int smallBase = largeSlots.z * VOLUME_CACHE_LARGE_RESOLUTION;
    int smallIndex = volumeCacheIndex - largeSlots.w;
    if (smallIndex < smallSlots.w)
    {
        return ivec3(0, 0, smallBase) +
            GetCoarseGridCoordinates(uint(smallIndex), smallSlots.xyz) * VOLUME_CACHE_SMALL_RESOLUTION;
    }

    ivec3 tinySlotCoordinates = GetCoarseGridCoordinates(uint(smallIndex - smallSlots.w),
        paramsData.volumeCacheTinySlotDimensions.xyz);
    return ivec3(0, 0, smallBase + smallSlots.z * VOLUME_CACHE_SMALL_RESOLUTION) + tinySlotCoordinates * VOLUME_CACHE_TINY_RESOLUTION;
}

#ifndef SEGMENT_DATA_CUSTOM_RESOURCE_FRAME_INDEX
int GetSegmentBufferBaseIndex()
{
    return segmentPushConstants.resourceFrameIndex * SEGMENT_FRAME_BLOCK_SIZE;
}
#endif

vec3 GetNoiseCoord(vec3 positionCce, float noiseScale, SegmentParams paramsData)
{
    vec3 cameraRelativePositionCcf = noiseScale * (paramsData.cceToCcf * vec4(positionCce, 0.0)).xyz;

    // Split coordinates preserve the noise phase at planetary distances.
    cameraRelativePositionCcf += vec3(dot(fract(paramsData.precisionSplitCameraPositionX * noiseScale), vec4(1.0)),
                                        dot(fract(paramsData.precisionSplitCameraPositionY * noiseScale), vec4(1.0)),
                                        dot(fract(paramsData.precisionSplitCameraPositionZ * noiseScale), vec4(1.0)));

    return cameraRelativePositionCcf;
}

float SegmentVoxelNearDistance()
{
    return max(global.camera.nearPlane, 1e-4);
}

float GetVoxelSliceCoordinate(SegmentParams paramsData, float viewDepth)
{
    float resolution = float(paramsData.voxelGridDimensions.z);
    float nearDepth = SegmentVoxelNearDistance();

    viewDepth = max(viewDepth - nearDepth, 0.0);

    float firstSliceThickness = max(paramsData.voxelDepthFirstSliceThickness, 1e-4);
    float growthFactor = max(paramsData.voxelDepthGrowthFactor, 1e-4);

    float slice = log2(viewDepth * (growthFactor - 1.0) / firstSliceThickness + 1.0) / log2(growthFactor);

    return clamp(slice, 0.0, resolution);
}

int GetVoxelSlice(SegmentParams paramsData, float viewDepth)
{
    return clamp(int(floor(GetVoxelSliceCoordinate(paramsData, viewDepth) + 1e-4)),
        0, paramsData.voxelGridDimensions.z - 1);
}

int GetVoxelSliceInDepthRange(SegmentParams paramsData, float viewDepth)
{
    if (viewDepth < SegmentVoxelNearDistance() || viewDepth >= paramsData.maxDistance)
        return -1;

    return GetVoxelSlice(paramsData, viewDepth);
}

ivec2 GetVoxelColumnCoordinates(SegmentParams paramsData, vec2 uv)
{
    ivec2 columnResolution = paramsData.voxelGridDimensions.xy;
    return ivec2(clamp(uv * vec2(columnResolution), vec2(0.0), vec2(columnResolution - ivec2(1))));
}

ivec3 GetVoxelCoordinates(SegmentParams paramsData, vec3 position, out bool isOnScreen)
{
    isOnScreen = false;
    vec3 viewPosition = (global.camera.view * vec4(position, 1.0)).xyz;
    int voxelSlice = GetVoxelSliceInDepthRange(paramsData, -viewPosition.z);
    if (voxelSlice < 0)
        return ivec3(-1);

    vec4 clipPosition = global.camera.projection * vec4(viewPosition, 1.0);
    vec2 uv = clipPosition.xy / max(clipPosition.w, 1e-6) * 0.5 + 0.5;
    isOnScreen = all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)));

    return ivec3(GetVoxelColumnCoordinates(paramsData, uv), voxelSlice);
}

int GetVoxelIndex(ivec3 voxel, ivec3 resolution)
{
    return voxel.x + voxel.y * resolution.x + voxel.z * resolution.x * resolution.y;
}

float GetSliceViewDepth(SegmentParams paramsData, float slice)
{
    float resolution = float(paramsData.voxelGridDimensions.z);
    slice = clamp(slice, 0.0, resolution);
    float nearDepth = SegmentVoxelNearDistance();
    float farDepth = max(paramsData.maxDistance, nearDepth + 1e-4);

    float growthFactor = paramsData.voxelDepthGrowthFactor;
    float viewDepth = paramsData.voxelDepthFirstSliceThickness * (pow(growthFactor, slice) - 1.0) / (growthFactor - 1.0);
    return min(nearDepth + viewDepth, farDepth);
}

vec3 GetVoxelSamplePosition(SegmentParams paramsData, ivec3 voxelCoordinates, vec3 localCoordinates)
{
    vec2 uv = (vec2(voxelCoordinates.xy) + localCoordinates.xy) / vec2(paramsData.voxelGridDimensions.xy);
    vec2 ndc = uv * 2.0 - 1.0;
    float viewDepth = GetSliceViewDepth(paramsData, float(voxelCoordinates.z) + localCoordinates.z);
    vec3 viewPosition = vec3(
        ndc.x * viewDepth / global.camera.projection[0][0],
        ndc.y * viewDepth / global.camera.projection[1][1],
        -viewDepth);
    return (global.camera.inverseView * vec4(viewPosition, 1.0)).xyz;
}

vec3 GetVoxelLocalCoordinates(SegmentParams paramsData, vec3 position, ivec3 voxelCoordinates)
{
    vec3 viewPosition = (global.camera.view * vec4(position, 1.0)).xyz;
    float viewDepth = -viewPosition.z;
    vec4 clipPosition = global.camera.projection * vec4(viewPosition, 1.0);
    vec2 uv = clipPosition.xy / clipPosition.w * 0.5 + 0.5;
    vec2 localXy = uv * vec2(paramsData.voxelGridDimensions.xy) - vec2(voxelCoordinates.xy);
    float localZ = GetVoxelSliceCoordinate(paramsData, viewDepth) - float(voxelCoordinates.z);
    return clamp(vec3(localXy, localZ), vec3(0.0), vec3(1.0));
}

vec3 GetShadowLightSpacePosition(SegmentParams paramsData, vec3 position, int cascade)
{
    vec3 offset = position - paramsData.shadowCascadeCenters[cascade].xyz;
    return vec3(dot(offset, paramsData.shadowLightRight.xyz), dot(offset, paramsData.shadowLightUp.xyz),
        dot(offset, paramsData.shadowLightDirection.xyz));
}

int GetUpdatedShadowCascade(SegmentParams paramsData, int updateSlot)
{
    return (paramsData.shadowCascadeUpdateList >> (SHADOW_CASCADE_UPDATE_SLOT_BITS * updateSlot)) &
        ((1 << SHADOW_CASCADE_UPDATE_SLOT_BITS) - 1);
}

float GetEmptyCellSkipDistance(SegmentParams paramsData, int slice, int voxelCount, float rayDistance,
    float viewDepthPerRayUnit)
{
    int targetSlice = min(paramsData.voxelGridDimensions.z, slice - voxelCount);
    return GetSliceViewDepth(paramsData, float(targetSlice)) / viewDepthPerRayUnit - rayDistance;
}

#endif
