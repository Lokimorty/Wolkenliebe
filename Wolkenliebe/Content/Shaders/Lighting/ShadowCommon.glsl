#ifndef SHADOW_COMMON_GLSL
#define SHADOW_COMMON_GLSL

#include "../Common/MathCommon.glsl"

#define SLOPE_BIAS_MAX_VALUE 5
#define MAX_Z_COORD 0.999999
#define MAX_NORMAL_BIAS_TEXELS 8.0

const int PCF_SAMPLE_COUNT = 9;
const vec2 PCF_KERNEL[] = vec2[](
    vec2(-1, -1), vec2(0, -1), vec2(1, -1),
    vec2(-1, 0), vec2(0, 0), vec2(1, 0),
    vec2(-1, 1), vec2(0, 1), vec2(1, 1)
);

vec2 VogelDiskOffset(int inIndex, int inCount, float inAngle) {
    float idxF = float(inIndex);
    float r = sqrt((idxF + 0.5) / float(inCount));
    float theta = idxF * GOLDEN_ANGLE + inAngle;
    float s = sin(theta);
    float c = cos(theta);
    return vec2(c, s) * r;
}

const vec2 VOGEL_DISK_8[8] = vec2[](
    vec2(+0.25000000f, +0.00000000f),
    vec2(-0.31929009f, +0.29249588f),
    vec2(+0.04887247f, -0.55687654f),
    vec2(+0.40244448f, +0.52491756f),
    vec2(-0.73853511f, -0.13063646f),
    vec2(+0.69960493f, -0.44503139f),
    vec2(-0.23400416f, +0.87048380f),
    vec2(-0.44627131f, -0.85926825f)
);

vec2 VogelDiskOffset8(int inIndex, vec2 inDiskRot)
{
    vec2 v = VOGEL_DISK_8[inIndex];
    return vec2(v.x * inDiskRot.x - v.y * inDiskRot.y,
                v.x * inDiskRot.y + v.y * inDiskRot.x);
}

float ComputeDepthBias(float inDotNL, float inConstBias, float inSlopeBias, float inTexelSize)
{
    float depthBias = inConstBias * inTexelSize;
    float denom = max(abs(inDotNL), EPSILON);
    float slopeBiasValue = sqrt(1.0 - saturate(inDotNL * inDotNL)) / denom;
    slopeBiasValue = min(slopeBiasValue, SLOPE_BIAS_MAX_VALUE);
    depthBias += inSlopeBias * slopeBiasValue * inTexelSize;

    return depthBias;
}

// https://github.com/TheRealMJP/Shadows/blob/338290a57e7c65d493783fd48f39a28321e84e81/Shadows/Mesh.hlsl#L102
vec2 ComputeReceiverPlaneBias(vec3 inTexDX, vec3 inTexDY)
{
    float det = (inTexDX.x * inTexDY.y) - (inTexDX.y * inTexDY.x);
    float absDet = abs(det);
    float invDet = sign(det) / max(absDet, 1e-8);
    float valid = step(1e-8, absDet);
    vec2 biasUV;
    biasUV.x = inTexDY.y * inTexDX.z - inTexDX.y * inTexDY.z;
    biasUV.y = inTexDX.x * inTexDY.z - inTexDY.x * inTexDX.z;
    biasUV *= invDet * valid;
    return biasUV;
}

float CalculateReceiverPlaneDepthBias(vec2 inReceiverPlane, vec2 inUv, float inTexelSize, float inTextureSize, float inScale)
{
    vec2 texelCenter = (floor(inUv * inTextureSize) + 0.5) * inTexelSize;
    float rpdb = dot(inUv - texelCenter, inReceiverPlane);
    rpdb = clamp(min(0.0, rpdb), -4.0 * inTexelSize, 0.0);
    return rpdb * inScale;
}

vec3 ApplyNormalBias(vec3 inWorldPos, vec3 inWorldNormal, float inNDotL, float inTexelWorldSize, float inNormalBiasScale)
{
    float sinTheta = sqrt(1.0 - saturate(inNDotL * inNDotL));
    float tanTheta = sinTheta / max(abs(inNDotL), EPSILON);
    tanTheta = min(tanTheta, SLOPE_BIAS_MAX_VALUE);
    float maxOffset = MAX_NORMAL_BIAS_TEXELS * inTexelWorldSize;
    float offset = min(inTexelWorldSize * inNormalBiasScale * tanTheta, maxOffset);
    return inWorldPos + inWorldNormal * offset;
}

bool IsShadowCoordInBounds(vec3 inShadowCoord)
{
    return inShadowCoord.x >= 0.0 && inShadowCoord.x <= 1.0 &&
           inShadowCoord.y >= 0.0 && inShadowCoord.y <= 1.0 &&
           inShadowCoord.z >= 0.0 && inShadowCoord.z <= 1.0;
}

float ShadowGetSampleRotation(vec2 inCoord)
{
    return interleavedGradientNoise(inCoord) * TAU;
}

vec4 GetShadowCoord(mat4 inViewProj, vec3 inWorldPos)
{
    vec4 raw = inViewProj * vec4(inWorldPos, 1);
    float invW = 1.0 / max(raw.w, EPSILON);
    raw.xyz *= invW;
    raw.xy = raw.xy * 0.5 + 0.5;
    return raw;
}

vec3 GetShadowNormal(mat4 inViewProj, vec3 inWorldNormal)
{
    return (inViewProj * vec4(inWorldNormal, 0)).xyz;
}

#endif
