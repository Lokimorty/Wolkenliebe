#ifndef SHARED_GLSL_INCLUDED
#define SHARED_GLSL_INCLUDED

#include "RayIntersections.glsl"
#include "SamplingFunctions.glsl"
#include "TransformFunctions.glsl"
#include "MathCommon.glsl"

#define MAIN_COLOR_FORMAT r11f_g11f_b10f

#define THREAD_SYNC_BARRIER barrier()
#define BUFFER_MEMORY_BARRIER memoryBarrierBuffer()

bool timeSwitchOn(float time)
{
    return int(time) % 2 == 0;
}

vec4 unpackABGR(uint value)
{
    uint ff = 0xFF;

    float r = (value & ff) * colourDivision;
    float g = ((value >> 8) & ff) * colourDivision;
    float b = ((value >> 16) & ff) * colourDivision;
    float a = ((value >> 24) & ff) * colourDivision;

    return vec4(r, g, b, a);
}

vec4 unpackRGBA(uint value)
{
    uint ff = 0xFF;

    float r = ((value >> 24) & ff) * colourDivision;
    float g = ((value >> 16) & ff) * colourDivision;
    float b = ((value >>  8) & ff) * colourDivision;
    float a = ((value >>  0) & ff) * colourDivision;

    return vec4(r, g, b, a);
}

vec3 unpackRGB(uint value)
{
    uint ff = 0xFF;

    float r = ((value >> 16u) & ff) * colourDivision;
    float g = ((value >>  8u) & ff) * colourDivision;
    float b = ((value >>  0u) & ff) * colourDivision;

    return vec3(r, g, b);
}

float linearizeNonReverseDepth(float depth, float near, float far)
{
    return (2.0f * near) / (far + near - depth * (far - near));
}

vec3 getWorldDirection(vec2 uv, mat4 inverseProjection, mat4 inverseView)
{
    vec4 ndcPos = vec4(uv * 2.0f - 1.0f, 0.0f, 1.0f);
    vec4 viewPos = inverseProjection * ndcPos;
    vec3 viewDir = normalize(viewPos.xyz / viewPos.w);
    return normalize(mat3(inverseView) * viewDir);
}

vec3 getWorldPosition(vec2 uv, float depth, mat4 inverseProjection, mat4 inverseView)
{
    vec4 ndcPos = vec4(uv * 2.0f - 1.0f, depth, 1.0f);

    vec4 viewPos = inverseProjection * ndcPos;
    viewPos /= viewPos.w;

    vec3 worldPos = (inverseView * viewPos).xyz;
    return worldPos;
}

vec3 getWorldPosition(vec2 uv, float depth, mat4 inverseViewProjection)
{
    vec4 worldPos = inverseViewProjection * vec4(uv * 2.0f - 1.0f, depth, 1.0f);
    return worldPos.xyz / worldPos.w;
}

vec3 getNormalFromMap(vec4 normalMap)
{
    vec3 tangentNormal = normalMap.xyz;
    tangentNormal.xy = tangentNormal.xy * 2.0f - 1.0f;
    tangentNormal.z = sqrt(1.0f - saturate(dot(tangentNormal.xy, tangentNormal.xy)));
    return normalize(tangentNormal);
}
vec3 getNormalFromMap(vec4 normalMap, float intensity)
{
    vec3 tangentNormal = normalMap.xyz;
    tangentNormal.xy = tangentNormal.xy * 2.0f - 1.0f;
    tangentNormal.xy *= intensity;
    tangentNormal.z = sqrt(1.0f - saturate(dot(tangentNormal.xy, tangentNormal.xy)));
    return normalize(tangentNormal);
}
vec3 getNormalFromMap(vec3 normalMap, vec2 uv, vec3 pos, vec3 normal, float intensity,
                      vec3 Q1, vec3 Q2, vec2 st1, vec2 st2)
{
    vec3 tangentNormal = normalMap;
    tangentNormal.xy *= intensity;
    tangentNormal.z = sqrt(1.0 - clamp(dot(tangentNormal.xy, tangentNormal.xy), 0.0, 1.0));

    vec3 N = normalize(normal);
    vec3 T = normalize(Q1 * st2.g - Q2 * st1.g);
    vec3 B = -normalize(cross(N, T));
    mat3 TBN = mat3(T, B, N);
    vec3 res = TBN * tangentNormal;
    return normalize(res);
}

vec2 calculateSphericalUV(vec3 position)
{
    float latitude = asin(position.z / length(position)) * piDivision;
    float longitude = -atan(position.y, position.x) * twoPiDivision;
    return vec2(0.5f) - vec2(longitude, latitude);
}

vec3 calculatePositionFromSphericalUV(vec2 uv)
{
    float longitude = (0.5f - uv.x) * (2.0f * PI);
    float latitude = (0.5f - uv.y) * PI;

    float x = cos(latitude) * cos(-longitude);
    float y = cos(latitude) * sin(-longitude);
    float z = sin(latitude);

    return vec3(x, y, z);
}

struct Ray
{
    vec3 origin;
    vec3 direction;
};

Ray getPixelRay(vec2 fragCoord, float screenWidth, float screenHeight, mat4x4 inverse)
{
    vec4 viewport = vec4(0.0f, 0.0f, screenWidth, screenHeight);

    vec4 near = vec4
    (
        2.0f * ((fragCoord.x - viewport[0]) / viewport[2] - 0.5f),
        2.0f * ((fragCoord.y - viewport[1]) / viewport[3] - 0.5f),
        0.0f,
        1.0f
    );
    near = inverse * near;
    vec4 far = near + inverse[2];
    near.xyz /= near.w;
    far.xyz /= far.w;
    return Ray(near.xyz, normalize(far.xyz - near.xyz));
}

vec3 adjustContrast(vec3 color, float contrast)
{
    return mix(vec3(0.5f), color, contrast);
}

vec3 linearToSrgb(vec3 linearValue)
{
    return mix(1.055f * pow(linearValue, vec3(1.0f / 2.4f)) - 0.055f, 12.92f * linearValue, step(linearValue, vec3(0.0031308f)));
}
vec3 srgbToLinear(vec3 sRGBValue)
{
    return mix(pow((sRGBValue + 0.055f) / 1.055f, vec3(2.4f)), sRGBValue / 12.92, step(sRGBValue, vec3(0.04045f)));
}

vec3 linearToGamma(vec3 linearValue)
{
    return pow(linearValue, vec3(1.0f / 2.2f));
}
vec3 gammaToLinear(vec3 sRGBValue)
{
    return pow(sRGBValue, vec3(2.2f));
}

vec3 packSignedToUnsigned(vec3 v)
{
    return (vec3(1.0f) + v) / vec3(2.0f);
}
vec3 unpackUnsignedToSigned(vec3 v)
{
    return (v * vec3(2.0f)) - vec3(1.0f);
}

#endif
