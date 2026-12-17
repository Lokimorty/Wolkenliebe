#ifndef NEAREST_DEPTH_UPSCALING_GLSL_INCLUDED
#define NEAREST_DEPTH_UPSCALING_GLSL_INCLUDED

#define MAX_BILINEAR_DEPTH_DIFFERENCE_RATIO 0.05

vec2 FindNearestDepthUV(vec2 uv, float fullResolutionRawDepth, sampler2D lowResolutionDepthTexture,
    vec2 lowResDimensions)
{
    float smallestDepthDifference = 1.0;
    vec2 nearestDepthUV = uv;
    bool bilinearInterpolation = true;

    vec2 invLowResDimensions  = vec2(1.0) / lowResDimensions;

    vec2 topLeftPixelCoords = floor(uv * lowResDimensions - vec2(0.5));

    for (float u = 0.0; u <= 1.0; ++u)
    {
        for (float v = 0.0; v <= 1.0; ++v)
        {
            vec2 currentUV = (topLeftPixelCoords + vec2(u, v) + vec2(0.5)) * invLowResDimensions;

            float currentDepth = textureLod(lowResolutionDepthTexture, currentUV, 0.0).r;

            float depthDifference = abs(currentDepth - fullResolutionRawDepth);
            if (depthDifference < smallestDepthDifference)
            {
                smallestDepthDifference = depthDifference;
                nearestDepthUV = currentUV;
            }

            if (depthDifference > MAX_BILINEAR_DEPTH_DIFFERENCE_RATIO * fullResolutionRawDepth
                || depthDifference > MAX_BILINEAR_DEPTH_DIFFERENCE_RATIO * currentDepth)
            {
                bilinearInterpolation = false;
            }
        }
    }

    return bilinearInterpolation ? uv : nearestDepthUV;
}

vec2 FindNearestDepthUV(vec2 uv, float fullResolutionRawDepth, sampler2D lowResolutionDepthTexture,
    vec2 lowResDimensions, sampler2D lowResolutionTransparencyDepthTexture)
{
    float smallestDepthDifference = 1.0;
    vec2 nearestDepthUV = uv;
    bool bilinearInterpolation = true;

    vec2 invLowResDimensions  = vec2(1.0) / lowResDimensions;

    vec2 topLeftPixelCoords = floor(uv * lowResDimensions - vec2(0.5));

    for (float u = 0.0; u <= 1.0; ++u)
    {
        for (float v = 0.0; v <= 1.0; ++v)
        {
            vec2 currentUV = (topLeftPixelCoords + vec2(u, v) + vec2(0.5)) * invLowResDimensions;

            float currentDepth = textureLod(lowResolutionDepthTexture, currentUV, 0.0).r;

            float currentTransparencyDepth = textureLod(lowResolutionTransparencyDepthTexture, currentUV, 0.0).r;

            float depthDifference = abs(currentDepth - fullResolutionRawDepth);
            if (depthDifference < smallestDepthDifference)
            {
                smallestDepthDifference = depthDifference;
                nearestDepthUV = currentUV;
            }

            bool depthDiscontinuity = depthDifference > MAX_BILINEAR_DEPTH_DIFFERENCE_RATIO * currentDepth
                                        || depthDifference > MAX_BILINEAR_DEPTH_DIFFERENCE_RATIO * fullResolutionRawDepth;

            bool transparencyNearTerrain = currentTransparencyDepth < (1.0 + MAX_BILINEAR_DEPTH_DIFFERENCE_RATIO) * fullResolutionRawDepth && currentTransparencyDepth > 0.0;
            bool backgroundEdge = currentTransparencyDepth == 0.0 && fullResolutionRawDepth == 0.0 && currentDepth > 0.0;

            if (depthDiscontinuity && transparencyNearTerrain || backgroundEdge)
            {
                bilinearInterpolation = false;
            }
        }
    }

    return bilinearInterpolation ? uv : nearestDepthUV;
}

vec2 FindNearestDepthUV(vec2 uv, float fullResolutionRawDepth, texture2D lowResolutionDepthTexture,
    sampler lowResolutionDepthSampler, vec2 lowResDimensions)
{
    float smallestDepthDifference = 1.0;
    vec2 nearestDepthUV = uv;
    bool bilinearInterpolation = true;

    vec2 invLowResDimensions  = vec2(1.0) / lowResDimensions;

    vec2 topLeftPixelCoords = floor(uv * lowResDimensions - vec2(0.5));

    for (float u = 0.0; u <= 1.0; ++u)
    {
        for (float v = 0.0; v <= 1.0; ++v)
        {
            vec2 currentUV = (topLeftPixelCoords + vec2(u, v) + vec2(0.5)) * invLowResDimensions;

            float currentDepth = textureLod(sampler2D(lowResolutionDepthTexture, lowResolutionDepthSampler),
                                            currentUV, 0.0).r;

            float depthDifference = abs(currentDepth - fullResolutionRawDepth);
            if (depthDifference < smallestDepthDifference)
            {
                smallestDepthDifference = depthDifference;
                nearestDepthUV = currentUV;
            }

            if (depthDifference > MAX_BILINEAR_DEPTH_DIFFERENCE_RATIO * fullResolutionRawDepth
                || depthDifference > MAX_BILINEAR_DEPTH_DIFFERENCE_RATIO * currentDepth)
            {
                bilinearInterpolation = false;
            }
        }
    }

    return bilinearInterpolation ? uv : nearestDepthUV;
}

#endif
