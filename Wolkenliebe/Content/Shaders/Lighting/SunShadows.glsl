#ifndef SUN_SHADOWS_GLSL
#define SUN_SHADOWS_GLSL

#include "../Common/TextureSet.glsl"
#include "ShadowCommon.glsl"
#include "Poisson.glsl"

struct ShadowUBO
{
    mat4 viewProj;
    mat4 view;

    float bias;
    float slopeBias;
    float normalBias;
    int textureHandle;

    int samplerHandle;
    float texelSize;
    float orthoWidth;
    int filterType;  // 0 disables filtering, 1 selects PCF, 2 selects PCSS.

    vec4  clipPlanes;  // Near, far, (near - far) / (near * far), 1 / near.
};

#define SHADOW_FILTER_HARD 0
#define SHADOW_FILTER_PCF 1
#define SHADOW_FILTER_PCSS 2

float sampleShadowMap(ShadowUBO shadowUbo, vec2 uv, float depth, float bias)
{
    return texture(SHADOW_SAMPLER(shadowUbo.textureHandle, shadowUbo.samplerHandle), vec3(uv, depth-bias));
}

float sampleShadowMap(ShadowUBO shadowUbo, vec2 uv)
{
    return SAMPLE_TEXTURE(shadowUbo.textureHandle, shadowUbo.samplerHandle, uv).r;
}

vec2 CalculateReceiverPlane(vec3 inShadowCoord)
{
    #ifdef FRAGMENT_SHADER
    vec3 dx = dFdx(inShadowCoord);
    vec3 dy = dFdy(inShadowCoord);
    mat2 J = mat2(dx.x, dy.x, dx.y, dy.y);
    float det = J[0][0]*J[1][1] - J[0][1]*J[1][0];

    if (abs(det) < 1e-6)
        return vec2(0.0);

    mat2 invJ = mat2(J[1][1], -J[0][1],
    -J[1][0], J[0][0]) / det;

    return invJ * vec2(dx.z, dy.z);
    #endif
    return vec2(0.0);
}

const float SUN_ANGULAR_DIAMETER = 0.00930093;
float sampleShadowPCSS(ShadowUBO shadowUbo, vec4 shadowCoord, float bias, float grazingStretch) {
    float texelSize = shadowUbo.texelSize;
    float orthoSize = max(shadowUbo.orthoWidth, EPSILON);
    float clipRange = shadowUbo.clipPlanes.y - shadowUbo.clipPlanes.x;
    float shadowMapSize = 1.0 / texelSize;

    float texelWorld = orthoSize * texelSize;

    float minSearch = texelSize * 2.0 * grazingStretch;
    float maxSearch = texelSize * 16.0 * grazingStretch;

    float receiverDepth = shadowCoord.z;
    float depthFactor   = smoothstep(0.1, 0.9, receiverDepth);

    mat2 R;
    float depthCompare = saturate(shadowCoord.z - bias);
    #ifdef FRAGMENT_SHADER
        R = PoissonRotation(gl_FragCoord.xy);
        vec3 shadowPosDX = dFdxFine(shadowCoord.xyz);
        vec3 shadowPosDY = dFdyFine(shadowCoord.xyz);
        vec2 receiverPlaneDepthBias = ComputeReceiverPlaneBias(shadowPosDX, shadowPosDY);
        float fractionalSamplingError = dot(vec2(texelSize), abs(receiverPlaneDepthBias));
        depthCompare -= min(fractionalSamplingError, 0.01);
    #else
        R = PoissonRotation(shadowCoord.xy);
    #endif

    float searchRadius  = mix(minSearch, maxSearch, depthFactor);

    float avgBlockerDepth = 0.0;
    float numBlockers = 0;
    for (int i = 0; i < POISSON_COUNT; i++) {
        vec2 offset = (R * POISSON_KERNEL[i]) * searchRadius;
        vec2 uvSample = shadowCoord.xy + offset;

        float comp = depthCompare;
        #ifdef FRAGMENT_SHADER
        comp += dot(offset, receiverPlaneDepthBias);
        #endif

        float sampledDepth = sampleShadowMap(shadowUbo, uvSample);

        float isBlocker = 1.0 - step(comp, sampledDepth);
        avgBlockerDepth += sampledDepth * isBlocker;
        numBlockers += isBlocker;
    }
    if (numBlockers < 0.5)
        return 1.0;

    avgBlockerDepth /= float(numBlockers);

    float separationDepth = max(0.0, avgBlockerDepth - receiverDepth);

    float separationWorld = separationDepth * clipRange;
    float penumbraWorld   = separationWorld * SUN_ANGULAR_DIAMETER;
    float filterRadius    = penumbraWorld / orthoSize;

    filterRadius = clamp(filterRadius, texelSize * grazingStretch, maxSearch);
    filterRadius = floor((filterRadius + texelSize * 0.5) / texelSize) * texelSize;

    float smoothWidth = clamp(filterRadius * 0.85, texelSize, texelSize * 4.0);
    #ifdef FRAGMENT_SHADER
        float pcssGradientMag = length(receiverPlaneDepthBias) * texelSize;
        smoothWidth = max(smoothWidth, pcssGradientMag * 0.5);
    #endif
    float denom = max(1.0 - avgBlockerDepth, EPSILON);
    float penumbraRatio = saturate((avgBlockerDepth - receiverDepth) / denom);

    const int MAX_SAMPLES = POISSON_COUNT;
    const int MIN_SAMPLES = 8;
    float maxFilter = texelSize * 16;
    float radiusNorm = saturate(filterRadius / maxFilter);
    int adaptiveCount = int(mix(float(MIN_SAMPLES), float(MAX_SAMPLES), radiusNorm));

    float shadowFactor = 0.0;
    float validSamples = 0.0;
    for (int i = 0; i < adaptiveCount; i++) {
        vec2 offset = (R * POISSON_KERNEL[i]) * filterRadius;
        vec2 uvSample = shadowCoord.xy +offset;

        float comp = depthCompare;
        #ifdef FRAGMENT_SHADER
        comp += dot(offset, receiverPlaneDepthBias);
        #endif

        float sampledDepth = sampleShadowMap(shadowUbo, uvSample);

        float filtered = smoothstep(comp - smoothWidth, comp + smoothWidth, sampledDepth);

        float x = 2.0 * filtered - 1.0;
        float s = sign(x);
        x = 1.0 - s * x;
        x = x * x * x;
        x = s - x * s;
        float hardenedKernel = 0.5 * x + 0.5;
        filtered = mix(hardenedKernel, filtered, penumbraRatio);

        shadowFactor += filtered;
        validSamples += 1.0;
    }
    if(validSamples < 0.5)
        return 1.0;

    return shadowFactor / validSamples;
}

float sampleShadowPCF(ShadowUBO shadowUbo, vec3 shadowCoord, float bias, float grazingStretch){
    float texelSize = shadowUbo.texelSize;
    float shadowMapSize = 1.0 / texelSize;

    float filterScale = texelSize * grazingStretch;

    float zBias = bias;
    vec2 dz_dUV = CalculateReceiverPlane(shadowCoord);

    float gradientMag = length(dz_dUV) * texelSize;
    float smoothWidth = max(texelSize * 1.5, gradientMag * 0.5);

    float shadow = 0.0;
    float validSamples = 0.0;
    for (int i = 0; i < PCF_SAMPLE_COUNT; i++) {
        vec2 uvSample = shadowCoord.xy + PCF_KERNEL[i] * filterScale;

        #ifdef FRAGMENT_SHADER
            zBias = bias;
            zBias += CalculateReceiverPlaneDepthBias(dz_dUV, uvSample, texelSize, shadowMapSize, shadowUbo.slopeBias);
        #endif

        float d = sampleShadowMap(shadowUbo, uvSample);
        float z = shadowCoord.z - zBias;

        shadow += smoothstep(z - smoothWidth, z + smoothWidth, d);
        validSamples += 1.0;
    }

    return (validSamples > 0.5) ? shadow / float(validSamples) : 1.0;
}

float sdBox( in vec2 p, in vec2 b )
{
    vec2 d = abs(p)-b;
    return length(max(d,0.0)) + min(max(d.x,d.y),0.0);
}

// https://iquilezles.org/articles/sphereshadow/
float sphSoftShadow( vec3 ro, vec3 rd, vec4 sph, float k )
{
    vec3 oc = ro - sph.xyz;
    float b = dot( oc, rd );
    float c = dot( oc, oc ) - sph.w*sph.w;
    float h = b*b - c;

    #if 0
    float d = sqrt( max(0.0,sph.w*sph.w-h)) - sph.w;
    float t = -b - sqrt( max(h,0.0) );
    return (t<0.0) ? 1.0 : smoothstep(0.0, 1.0, 2.5*k*d/t );
    #else
    return (b>0.0) ? step(-0.0001,c) : smoothstep( 0.0, 1.0, h*k/b );
    #endif
}

bool isSunShadowMapMissing(ShadowUBO shadowUbo)
{
    return shadowUbo.textureHandle < 0;
}

float getSunShadow(ShadowUBO shadowUbo, vec3 worldPos, vec3 worldNormal)
{
    if (isSunShadowMapMissing(shadowUbo))
        return 1.0;

    vec4 shadowCoord = GetShadowCoord(shadowUbo.viewProj, worldPos);
    vec3 shadowNormal = GetShadowNormal(shadowUbo.viewProj, worldNormal);
    float NDotL = dot(-normalize(shadowNormal), vec3(0.0, 0.0, 1.0));
    float bias = ComputeDepthBias(NDotL, shadowUbo.bias, shadowUbo.slopeBias, shadowUbo.texelSize);
    return sampleShadowMap(shadowUbo, shadowCoord.xy, shadowCoord.z, bias);
}

float getSunShadowFiltered(ShadowUBO shadowUbo, vec3 worldPos, vec3 worldNormal, int filterType)
{
    if (isSunShadowMapMissing(shadowUbo))
        return 1.0;

    vec3 toLight = normalize(global.lighting.sunPosition.xyz - worldPos);
    vec3 shadingNormal = normalize(worldNormal);
    float geoNDotL = dot(shadingNormal, toLight);

    float texelSizeWorld = shadowUbo.orthoWidth * shadowUbo.texelSize;

    float angleFactor = saturate(1.0 - geoNDotL);
    float normalOffsetScale = shadowUbo.normalBias * angleFactor * angleFactor;
    const float MAX_NORMAL_OFFSET_TEXELS = 2.0;
    normalOffsetScale = min(normalOffsetScale, MAX_NORMAL_OFFSET_TEXELS);
    vec3 offsetPos = worldPos + shadingNormal * (normalOffsetScale * texelSizeWorld);

    vec4 rawShadowPos = shadowUbo.viewProj * vec4(offsetPos, 1);
    vec4 shadowCoord = rawShadowPos;
    float invW = 1.0 / max(shadowCoord.w, EPSILON);
    shadowCoord.xyz *= invW;
    shadowCoord.xy = shadowCoord.xy * 0.5 + 0.5;

    float edgeSdf = sdBox(rawShadowPos.xy, vec2(1.0, 1.0)) * 5.0;
    float edgeFade = clamp(-edgeSdf, 0.0, 1.0);

    if (edgeFade < 0.001)
        return 1.0;

    vec3 shadowNormal = GetShadowNormal(shadowUbo.viewProj, shadingNormal);
    float shadowNDotL = abs(dot(normalize(shadowNormal), vec3(0.0, 0.0, 1.0)));
    float bias = ComputeDepthBias(shadowNDotL, shadowUbo.bias, shadowUbo.slopeBias, shadowUbo.texelSize);

    float absNDotL = max(abs(geoNDotL), 0.05);

    float grazingStretch = clamp(1.0 / absNDotL, 1.0, 4.0);

    float shadowFactor = 1.0;
    switch(filterType)
    {
        case 1:
        shadowFactor = sampleShadowPCF(shadowUbo, shadowCoord.xyz, bias, grazingStretch);
        break;
        case 2:
        shadowFactor = sampleShadowPCSS(shadowUbo, shadowCoord, bias, grazingStretch);
        break;
        default:
        shadowFactor = sampleShadowMap(shadowUbo, shadowCoord.xy, shadowCoord.z, bias);
        break;
    }

    return mix(1.0, shadowFactor, edgeFade);
}

float getSunShadowFiltered(ShadowUBO shadowUbo, vec3 worldPos, vec3 worldNormal)
{
    return getSunShadowFiltered(shadowUbo, worldPos, worldNormal, shadowUbo.filterType);
}

#endif
