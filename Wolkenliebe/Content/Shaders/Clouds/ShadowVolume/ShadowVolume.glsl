#ifndef SHADOW_VOLUME_GLSL_INCLUDED
#define SHADOW_VOLUME_GLSL_INCLUDED

#include "../../Common/RayIntersections.glsl"

#define SHADOW_VOLUME_DENSITY_STORAGE_SCALE 100.0

#define DENSITY_VOLUME_STORAGE_SCALE 0.001

#define SHADOW_VOLUME_NOISE_MIP_LEVEL 3.0

// Cubic tap grouping follows https://vec3.ca/bicubic-filtering-in-fewer-taps
void GetTricubicSmoothTaps(vec3 uv, vec3 textureSize, out vec3 p0, out vec3 p1, out vec3 lerpFactors)
{
    vec3 inverseTextureSize = 1.0 / textureSize;
    vec3 position = uv * textureSize - 0.5;

    vec3 f = fract(position);
    vec3 centerPosition = position - f;

    vec3 fc = 1.0 - f;

    vec3 w0 = 1.0 / 6.0 * fc * fc * fc;
    vec3 w1 = 2.0 / 3.0 - 0.5 * f * f * (2.0 - f);
    vec3 w3 = 1.0 / 6.0 * f * f * f;
    vec3 w2 = 1.0 - w0 - w1 - w3;

    vec3 s0 = w0 + w1;
    vec3 s1 = w2 + w3;

    p0 = centerPosition - 0.5 + w1 / s0;
    p1 = centerPosition + 1.5 + w3 / s1;

    p0 *= inverseTextureSize;
    p1 *= inverseTextureSize;

    lerpFactors = s0;
}

vec4 BlendTricubicSmoothTaps(vec4 tex000, vec4 tex001, vec4 tex010, vec4 tex011,
    vec4 tex100, vec4 tex101, vec4 tex110, vec4 tex111, vec3 lerpFactors)
{
    float lerpX = lerpFactors.x;
    float lerpY = lerpFactors.y;
    float lerpZ = lerpFactors.z;

    return mix(mix(mix(tex111, tex110, lerpX), mix(tex101, tex100, lerpX), lerpY),
               mix(mix(tex011, tex010, lerpX), mix(tex001, tex000, lerpX), lerpY), lerpZ);
}

float SampleTricubicSmooth(sampler3D tex, vec3 uv, vec3 textureSize)
{
    vec3 p0, p1, lerpFactors;
    GetTricubicSmoothTaps(uv, textureSize, p0, p1, lerpFactors);

    vec4 tex000 = textureLod(tex, p0, 0.0);
    vec4 tex001 = textureLod(tex, vec3(p1.x, p0.y, p0.z), 0.0);
    vec4 tex010 = textureLod(tex, vec3(p0.x, p1.y, p0.z), 0.0);
    vec4 tex011 = textureLod(tex, vec3(p1.x, p1.y, p0.z), 0.0);

    vec4 tex100 = textureLod(tex, vec3(p0.x, p0.y, p1.z), 0.0);
    vec4 tex101 = textureLod(tex, vec3(p1.x, p0.y, p1.z), 0.0);
    vec4 tex110 = textureLod(tex, vec3(p0.x, p1.y, p1.z), 0.0);
    vec4 tex111 = textureLod(tex, p1, 0.0);

    return BlendTricubicSmoothTaps(tex000, tex001, tex010, tex011, tex100, tex101, tex110, tex111, lerpFactors).r;
}

vec4 SampleTricubicSmoothTaps(texture3D tex, sampler s, vec3 p0, vec3 p1, vec3 lerpFactors)
{
    vec4 tex000 = textureLod(sampler3D(tex, s), p0, 0.0);
    vec4 tex001 = textureLod(sampler3D(tex, s), vec3(p1.x, p0.y, p0.z), 0.0);
    vec4 tex010 = textureLod(sampler3D(tex, s), vec3(p0.x, p1.y, p0.z), 0.0);
    vec4 tex011 = textureLod(sampler3D(tex, s), vec3(p1.x, p1.y, p0.z), 0.0);

    vec4 tex100 = textureLod(sampler3D(tex, s), vec3(p0.x, p0.y, p1.z), 0.0);
    vec4 tex101 = textureLod(sampler3D(tex, s), vec3(p1.x, p0.y, p1.z), 0.0);
    vec4 tex110 = textureLod(sampler3D(tex, s), vec3(p0.x, p1.y, p1.z), 0.0);
    vec4 tex111 = textureLod(sampler3D(tex, s), p1, 0.0);

    return BlendTricubicSmoothTaps(tex000, tex001, tex010, tex011, tex100, tex101, tex110, tex111, lerpFactors);
}

float SampleTricubicSmooth(texture3D tex, sampler s, vec3 uv, vec3 textureSize)
{
    vec3 p0, p1, lerpFactors;
    GetTricubicSmoothTaps(uv, textureSize, p0, p1, lerpFactors);

    return SampleTricubicSmoothTaps(tex, s, p0, p1, lerpFactors).r;
}

// Dual paraboloid projection follows Jason Zink, Dual Paraboloid Mapping in the Vertex Shader.
vec3 GetDirectionFromParaboloidCoords(vec2 paraboloidCoords)
{
    vec3 paraboloidNormal = -normalize(vec3(paraboloidCoords.x, paraboloidCoords.y, 1.0));

    return reflect(vec3(0, 0, -1), paraboloidNormal);
}

bool GetShadowVolumeTexelPosition(ivec3 volumeCoords, ivec3 volumeSize, mat3 volumeToWorld, vec3 volumeOrigin,
    vec3 planetPosition, float bottomVolumeRadius, float topVolumeRadius, out vec3 worldPosition)
{
    vec3 paraboloidUV = (vec3(volumeCoords) + vec3(0.5)) / vec3(volumeSize);

    vec2 horizontalParaboloidCoords = paraboloidUV.xy * 2.0 - vec2(1.0);

    if (dot(horizontalParaboloidCoords, horizontalParaboloidCoords) > 1.0)
        return false;

    vec3 directionFromParaboloidCenter = volumeToWorld * GetDirectionFromParaboloidCoords(horizontalParaboloidCoords);

    float sliceRadius = mix(bottomVolumeRadius, topVolumeRadius, paraboloidUV.z);
    float sliceDistance = RaySphereIntersection(planetPosition, sliceRadius, volumeOrigin, directionFromParaboloidCenter).y;

    worldPosition = volumeOrigin + sliceDistance * directionFromParaboloidCenter;
    return true;
}

vec3 GetShadowVolumeUV(vec3 position, vec3 planetPosition,
    float shadowVolumeMinRadius, float shadowVolumeMaxRadius, vec3 shadowVolumeOrigin, mat3 worldToShadowVolume)
{
    vec3 sphereVect = position - planetPosition;
    float sphereVectLength = length(sphereVect);
    float heightFraction = (sphereVectLength - shadowVolumeMinRadius) / (shadowVolumeMaxRadius - shadowVolumeMinRadius);

    vec3 worldSpaceParaboloidDirection = normalize(position - shadowVolumeOrigin);

    vec3 paraboloidRayDirection = worldToShadowVolume * worldSpaceParaboloidDirection;

    vec2 paraboloidCoords;
    paraboloidCoords.x = paraboloidRayDirection.x / (paraboloidRayDirection.z + 1);
    paraboloidCoords.y = paraboloidRayDirection.y / (paraboloidRayDirection.z + 1);

    return vec3(paraboloidCoords * 0.5 + vec2(0.5), heightFraction);
}

vec3 GetShadowVolumeUVInShell(vec3 position, vec3 planetPosition,
    float shadowVolumeMinRadius, float shadowVolumeMaxRadius, vec3 shadowVolumeOrigin, mat3 worldToShadowVolume)
{
    vec3 sphereVect = position - planetPosition;
    float sphereVectLength = length(sphereVect);
    float shellRadius = clamp(sphereVectLength, shadowVolumeMinRadius, shadowVolumeMaxRadius);

    return GetShadowVolumeUV(planetPosition + sphereVect * (shellRadius / sphereVectLength), planetPosition,
        shadowVolumeMinRadius, shadowVolumeMaxRadius, shadowVolumeOrigin, worldToShadowVolume);
}

float GetCloudLightingBottomRadius(float planetRadius, float shadowVolumeMinRadius)
{
    return min(planetRadius, shadowVolumeMinRadius);
}

float SampleShadowVolumeDensity(vec3 position, vec3 planetPosition, sampler3D shadowVolume,
    float shadowVolumeMinRadius, float shadowVolumeMaxRadius, vec3 shadowVolumeOrigin, mat3 worldToShadowVolume)
{
    vec3 paraboloidUV = GetShadowVolumeUV(position, planetPosition, shadowVolumeMinRadius, shadowVolumeMaxRadius,
        shadowVolumeOrigin, worldToShadowVolume);

    vec3 texSize = textureSize(shadowVolume, 0);
    return SampleTricubicSmooth(shadowVolume, paraboloidUV, texSize) * SHADOW_VOLUME_DENSITY_STORAGE_SCALE;
}

float SampleShadowVolumeDensity(vec3 position, vec3 planetPosition, texture3D shadowVolume, sampler s,
    float shadowVolumeMinRadius, float shadowVolumeMaxRadius, vec3 shadowVolumeOrigin, mat3 worldToShadowVolume)
{
    vec3 paraboloidUV = GetShadowVolumeUV(position, planetPosition, shadowVolumeMinRadius, shadowVolumeMaxRadius,
        shadowVolumeOrigin, worldToShadowVolume);

    vec3 texSize = textureSize(sampler3D(shadowVolume, s), 0);
    return SampleTricubicSmooth(shadowVolume, s, paraboloidUV, texSize) * SHADOW_VOLUME_DENSITY_STORAGE_SCALE;
}

bool GetShadowVolumeSamplePosition(vec3 position, vec3 planetPosition, vec3 sampleDirection,
    float bottomVolumeRadius, float topVolumeRadius, out vec3 samplePosition)
{
    samplePosition = position;

    float distanceFromPlanetCenter = length(position - planetPosition);
    if (distanceFromPlanetCenter <= topVolumeRadius && distanceFromPlanetCenter >= bottomVolumeRadius)
    {
        return true;
    }

    float intersectRadius = distanceFromPlanetCenter > topVolumeRadius ? topVolumeRadius : bottomVolumeRadius;
    vec2 shadowVolumeIntersections = RaySphereIntersection(planetPosition, intersectRadius, position, sampleDirection);
    float shadowVolumeIntersect = shadowVolumeIntersections.x > 0.0 ?
        shadowVolumeIntersections.x : shadowVolumeIntersections.y;

    if (shadowVolumeIntersect <= 0.0)
        return false;

    samplePosition += shadowVolumeIntersect * sampleDirection;
    return true;
}

#endif
