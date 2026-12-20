#define UPSCALING_NEIGHBORHOOD_SIZE 3

#define UPSCALING_NEIGHBOURHOOD_DEPTH_THRESHOLD 0.1

#define VELOCITY_DISOCCLUSION_POWER 100

#define FLICKERING_REDUCTION_MAX_POWER 0.9

// HALF_MIN marks a transparent pixel with no velocity.
#define TRANSPARENT_PIXEL_MOTION_THRESHOLD -1000.0

// Restrict the extra march to nearby objects in flight. Half the camera's
// altitude keeps the ground out of range as the vehicle comes in to land.
bool KeepCloudBackground(float distance)
{
    float radius = length(uboCloudUpscaling.planetPosition.xyz);
    float reach = 0.5 * (radius - uboCloudUpscaling.planetRadius);
    return distance < reach && radius + reach > uboCloudUpscaling.minCloudRadius
        && radius < uboCloudUpscaling.topAtmosphereRadius;
}

#include "VolumetricUpscalingCommon.glsl"

#define HALF_MIN VOLUMETRIC_HALF_MIN
#define HALF_TEXEL_OFFSET VOLUMETRIC_HALF_TEXEL_OFFSET
#define DIVISION_EPSILON 1e-15

#include "../CloudFunctions.glsl"

uvec2 CloudTileShift(uint frame)
{
    return uvec2(frame & 3u, (frame >> 2u) & 3u);
}

// History crosses the pixels every frame it moves, and each crossing wears detail off it. This
// six-point Lagrange curve wears off a third of what a four-point one does and never amplifies.
// The two middle texels of each axis come from one bilinear fetch and the four outer ones lie on a
// cross through it, after the five-tap filter of Jorge Jimenez, Filmic SMAA, SIGGRAPH 2016.
vec4 SampleHistory(sampler2D tex, vec2 position, vec2 invTextureDimensions)
{
    vec2 corner = floor(position - vec2(0.5)) + vec2(0.5);
    vec2 f = position - corner;
    vec2 a = f + 2.0;
    vec2 b = f + 1.0;
    vec2 c = f - 1.0;
    vec2 d = f - 2.0;
    vec2 e = f - 3.0;
    const float steps[4] = float[4](-2.0, -1.0, 2.0, 3.0);
    vec2 outer[4] = vec2[4](b * f * c * d * e / -120.0, a * f * c * d * e / 24.0,
        a * b * f * c * e / -24.0, a * b * f * c * d / 120.0);
    vec2 first = a * b * c * d * e / -12.0;
    vec2 second = a * b * f * d * e / 12.0;
    vec2 pair = first + second;
    float central = pair.x + pair.y - 1.0;
    vec2 t = vec2(second.x / pair.x, (second.y + (pair.x - 1.0) * f.y) / central);
    vec2 middle = (corner + t) * invTextureDimensions;
    float y = position.y * invTextureDimensions.y;
    vec4 color = textureLod(tex, middle, 0.0) * central;
    for (int i = 0; i < 4; ++i)
    {
        vec2 arm = (corner + steps[i]) * invTextureDimensions;
        color += textureLod(tex, vec2(middle.x, arm.y), 0.0) * outer[i].y
            + textureLod(tex, vec2(arm.x, y), 0.0) * outer[i].x;
    }
    return color;
}

struct ColorClamp
{
    vec4 maxColor;
    vec4 minColor;
};

struct MotionVectors
{
    vec2 vector;
    float weight;
    float distanceSquared;
};

ColorClamp CreateColorClamp()
{
    ColorClamp colorClamp;
    colorClamp.maxColor = vec4(0.0, 0.0, 0.0, 0.0);
    colorClamp.minColor = vec4(vec3(1e10), 1.0);
    return colorClamp;
}

void UpdateColorClamp(inout ColorClamp colorClamp, vec4 color)
{
    colorClamp.maxColor = max(colorClamp.maxColor, color);
    colorClamp.minColor = min(colorClamp.minColor, color);
}

MotionVectors CreateMotionVectors()
{
    MotionVectors motionVectors;
    motionVectors.vector = vec2(HALF_MIN);
    motionVectors.weight = -1.0;
    motionVectors.distanceSquared = 1e10;
    return motionVectors;
}

struct ColorMoments
{
    vec4 firstOrderMoments;
    vec4 secondOrderMoments;
};

ColorMoments CreateColorMoments()
{
    ColorMoments colorMoments;
    colorMoments.firstOrderMoments = vec4(0.0);
    colorMoments.secondOrderMoments = vec4(0.0);
    return colorMoments;
}

void UpdateColorMoments(inout ColorMoments colorMoments, vec4 color)
{
    colorMoments.firstOrderMoments  += color;
    colorMoments.secondOrderMoments += color * color;
}

struct NeighborhoodData
{
    vec2 motionVectors;
    float closestDistance;
    float farthestDistance;
    bool depthDiscontinuity;
    vec2 nearestDepthLowResUV;
    ColorClamp colorClamp;
    vec4 colorMean;
    vec4 colorStandardDeviation;
    float noise;
    bool complete;
    float detail;
    bool trail;
};

#ifdef UPSCALING_NEIGHBOURHOOD_GATHER
// R8 stores six bits of sample weight and two flags for motion and light encoding.
const uint STILL_MEAN = 64u;
const uint LINEAR_LIGHT = 128u;

// Negative density, including negative zero, marks a trail.
bool ContainsTrail(sampler2D density, vec2 uv)
{
    return any(lessThan(floatBitsToInt(textureGather(density, uv)), ivec4(0)));
}

// At 2x upscaling, an 8x8 group spans four blocks per axis plus a one-block border.
#define SHARED_NEIGHBOUR_BLOCKS_PER_AXIS 6
#define SHARED_NEIGHBOUR_BLOCK_COUNT (SHARED_NEIGHBOUR_BLOCKS_PER_AXIS * SHARED_NEIGHBOUR_BLOCKS_PER_AXIS)
// The second half stores measured light minus its prediction at the same ray.
const int RESIDUAL_OFFSET = SHARED_NEIGHBOUR_BLOCK_COUNT;
shared vec4 cloudSignal[2 * SHARED_NEIGHBOUR_BLOCK_COUNT];

vec4 SampleColor(int index)
{
    return cloudSignal[index];
}

shared vec2 sharedNeighbourMotionVectors[SHARED_NEIGHBOUR_BLOCK_COUNT];
shared float sharedNeighbourSceneDepth[SHARED_NEIGHBOUR_BLOCK_COUNT];
// Weighted distance, weighted density, opacity, raw distance.
shared vec4 sharedLayer[SHARED_NEIGHBOUR_BLOCK_COUNT];
shared float sharedForeground[SHARED_NEIGHBOUR_BLOCK_COUNT];

// The low two bytes hold local pixel coordinates. Flags occupy the upper bits.
const uint MISSING_HISTORY = 1u << 16u;
const uint TRAIL_HIT = 1u << 17u;
const uint VALID_MOTION = 1u << 18u;
const uint THROUGH_SURFACE = 1u << 19u;
const uint CLOUD_AND_TRAIL = 1u << 20u;
shared uint sharedSite[SHARED_NEIGHBOUR_BLOCK_COUNT];

ivec2 SitePixel(int index)
{
    uint site = sharedSite[index];
    return ivec2(site & 255u, (site >> 8u) & 255u);
}

bool HasMotion(int index)
{
    return (sharedSite[index] & VALID_MOTION) != 0u;
}

void GetSharedNeighbourRegion(uvec2 workgroupPixelOrigin, uvec2 workgroupSize, vec2 upscalingMultipliers,
                              out ivec2 firstBlock, out ivec2 blockCount)
{
    vec2 first = vec2(workgroupPixelOrigin) + 0.5;
    vec2 last = vec2(workgroupPixelOrigin + workgroupSize) - 0.5;
    firstBlock = ivec2(first / upscalingMultipliers) - 1;
    ivec2 lastBlock = ivec2(last / upscalingMultipliers) + 1;
    blockCount = lastBlock - firstBlock + 1;
}

void LoadSharedNeighbour(uint threadIndex, ivec2 firstBlock, ivec2 blockCount, ivec2 lowResolution,
                         vec2 multipliers, ivec2 screenResolution, sampler2D lowResolutionCloudColor,
                         sampler2D lowResolutionCloudMotionVectors, sampler2D lowResolutionCloudDistance,
                         sampler2D sceneDepthBuffer, sampler2D rayPlacementIndexTexture,
                         sampler2D previousColor, sampler2D previousInfo, sampler2D previousDensity, sampler2D newDensity,
                         vec2 invResolution, bool linearHistory, bool cut, bool paused)
{
    if (threadIndex >= uint(blockCount.x * blockCount.y))
        return;

    ivec2 offset = GridCell(threadIndex, blockCount.x);
    ivec2 blockCoords = clamp(firstBlock + offset, ivec2(0), lowResolution - 1);
    vec2 placement = GetRayPlacementPixelIndices(rayPlacementIndexTexture, blockCoords, multipliers);
    ivec2 pixel = min(blockCoords * ivec2(multipliers) + ivec2(placement), screenResolution - 1);

    vec4 color = texelFetch(lowResolutionCloudColor, blockCoords, 0);
    vec2 motionVectors = paused ? vec2(0.0) : texelFetch(lowResolutionCloudMotionVectors, blockCoords, 0).rg;
    bool validMotionVectors = all(greaterThan(motionVectors, vec2(TRANSPARENT_PIXEL_MOTION_THRESHOLD)));

    float stored = texelFetch(lowResolutionCloudDistance, blockCoords, 0).r;
    float distance = ReadVolumetricDistanceFromHalf(abs(stored));
    bool valid = false;
    vec4 previous = vec4(0.0);
    if (paused)
    {
        uint flags = uint(round(texelFetch(previousInfo, pixel, 0).r * 255.0));
        previous = texelFetch(previousColor, pixel, 0);
        valid = (flags & 63u) > 0u && ((flags & LINEAR_LIGHT) != 0u) == linearHistory
            && !any(isnan(previous)) && !any(isinf(previous));
    }
    if (!cut && !paused)
    {
        vec2 center = (vec2(pixel) + HALF_TEXEL_OFFSET) * invResolution;
        vec2 velocity = motionVectors;
        if (!validMotionVectors)
        {
            vec3 direction = getWorldDirection(center, global.camera.inverseProjection, global.camera.inverseView);
            velocity = GetMotionVectors(direction * max(distance, CLOUD_REFERENCE_DEPTH),
                global.camera.viewProjection, uboCloudUpscaling.fallbackTemporalReprojectionMatrix);
        }

        vec2 uv = center - velocity;
        vec2 lookup = clamp(uv, vec2(0.0), vec2(1.0));
        uvec4 flags = uvec4(round(textureGather(previousInfo, lookup) * 255.0));
        uvec4 encoding = uvec4(linearHistory ? LINEAR_LIGHT : 0u);
        previous = textureLod(previousColor, lookup, 0.0);
        valid = uv == lookup && all(greaterThan(flags & 63u, uvec4(0u)))
            && (flags & LINEAR_LIGHT) == encoding && !any(isnan(previous)) && !any(isinf(previous));
        if (valid && !linearHistory && stored >= 0.0 && ContainsTrail(previousDensity, lookup))
            valid = false;
    }
    cloudSignal[threadIndex] = color;
    cloudSignal[threadIndex + RESIDUAL_OFFSET] = valid ? color - previous : vec4(0.0);

    // A flame can emit light even when half precision rounds transmittance to one.
    sharedNeighbourMotionVectors[threadIndex] = motionVectors;
    // With a trail, negative density marks a cloud contribution. Without a trail it
    // holds transmittance up to an opaque surface. Color still covers the whole ray.
    float density = texelFetch(newDensity, blockCoords, 0).r;
    bool trail = stored < 0.0;
    bool tagged = floatBitsToInt(density) < 0;
    sharedForeground[threadIndex] = -density;
    // Exhaust compositing needs a density even for the hidden cloud. Estimate
    // its extinction over the distance to the center of scattering.
    density = tagged && !trail ? (1.0 - color.a) / max(distance, 1.0) : abs(density);
    sharedLayer[threadIndex] = vec4((1.0 - color.a) * vec3(distance, density, 1.0), distance);

    uvec2 local = uvec2(pixel - firstBlock * ivec2(multipliers));
    sharedSite[threadIndex] = local.x | (local.y << 8u)
        | (valid ? 0u : MISSING_HISTORY)
        | (trail ? TRAIL_HIT : 0u)
        | (tagged ? (trail ? CLOUD_AND_TRAIL : THROUGH_SURFACE) : 0u)
        | (validMotionVectors ? VALID_MOTION : 0u);
    sharedNeighbourSceneDepth[threadIndex] = texelFetch(sceneDepthBuffer, pixel, 0).r;
}

NeighborhoodData GetNeighborhoodData(float currentDepth, vec2 lowResolutionNewPixelUV, ivec2 targetPixel,
                                    vec2 invLowResolution, ivec2 lowResBlockCoords, ivec2 sharedFirstBlock,
                                    ivec2 sharedBlockCount)
{
    currentDepth = max(currentDepth, DIVISION_EPSILON);
    NeighborhoodData result;
    result.noise = 0.0;
    result.complete = false;
    result.detail = 0.0;
    result.trail = false;
    result.depthDiscontinuity = false;
    result.nearestDepthLowResUV = lowResolutionNewPixelUV;
    float nearestDepthDistanceSquared = 1e10;
    int neighboursMatchingDepth = 0;

    ColorClamp matchingDepthClamp = CreateColorClamp();
    MotionVectors matchingDepthMotionVectors = CreateMotionVectors();
    ColorMoments matchingDepthColorMoments = CreateColorMoments();
    float matchingDepthClosestDistance = 1e9;
    float matchingDepthFarthestDistance = -1e9;

    ColorClamp neighborhoodClamp = CreateColorClamp();
    MotionVectors neighborhoodMotionVectors = CreateMotionVectors();
    ColorMoments neighborhoodColorMoments = CreateColorMoments();
    float closestDistance = 1e9;
    float farthestDistance = -1e9;

    int offset = (UPSCALING_NEIGHBORHOOD_SIZE - 1) / 2;

    uint deferredNeighbours = 0u;

    for (int pass = 0; pass < 2; pass++)
    {
        if (pass == 1 && (deferredNeighbours == 0u || neighboursMatchingDepth == 0))
            break;

        float minTransmittance = matchingDepthClamp.minColor.a;
        float maxTransmittance = matchingDepthClamp.maxColor.a;

        for (int u = -offset; u <= offset; u++)
        {
            for (int v = -offset; v <= offset; v++)
            {
                uint neighbourBit = 1u << uint((v + offset) * UPSCALING_NEIGHBORHOOD_SIZE + (u + offset));
                if (pass == 1 && (deferredNeighbours & neighbourBit) == 0u)
                    continue;

                ivec2 regionCoords = lowResBlockCoords + ivec2(u, v) - sharedFirstBlock;
                int neighbourIndex = regionCoords.x + regionCoords.y * sharedBlockCount.x;

                vec2 neighbourLowResUV = lowResolutionNewPixelUV + vec2(u, v) * invLowResolution;

                vec2 pixelOffset = vec2(SitePixel(neighbourIndex) - targetPixel);
                float distanceSquared = dot(pixelOffset, pixelOffset);

                vec4 neighbourColor = SampleColor(neighbourIndex);
                vec2 neighbourMotionVectors = sharedNeighbourMotionVectors[neighbourIndex];
                float neighbourCloudDistance = sharedLayer[neighbourIndex].w;
                float neighbourSceneDepth = sharedNeighbourSceneDepth[neighbourIndex];
                bool validMotionVectors = HasMotion(neighbourIndex);
                float motionVectorsWeight = 1.0 - neighbourColor.a;

                if (pass == 0)
                {
                    UpdateColorClamp(neighborhoodClamp, neighbourColor);
                    UpdateColorMoments(neighborhoodColorMoments, neighbourColor);

                    bool isHeaviest = motionVectorsWeight > neighborhoodMotionVectors.weight;
                    bool isClosest  = motionVectorsWeight == neighborhoodMotionVectors.weight && distanceSquared < neighborhoodMotionVectors.distanceSquared;

                    if (validMotionVectors && (isHeaviest || isClosest))
                    {
                        neighborhoodMotionVectors.vector = neighbourMotionVectors;
                        neighborhoodMotionVectors.weight = motionVectorsWeight;
                        neighborhoodMotionVectors.distanceSquared = distanceSquared;
                    }

                    closestDistance = min(closestDistance, neighbourCloudDistance);
                    farthestDistance = max(farthestDistance, neighbourCloudDistance);
                }

                neighbourSceneDepth = max(neighbourSceneDepth, DIVISION_EPSILON);
                float differenceRatio = abs(neighbourSceneDepth - currentDepth) / currentDepth;

                bool similarDepths = differenceRatio < UPSCALING_NEIGHBOURHOOD_DEPTH_THRESHOLD;
                bool similarTransmittance = neighbourColor.a >= minTransmittance && neighbourColor.a <= maxTransmittance;
                bool trusted = pass == 0 ? similarDepths : similarTransmittance;

                if (trusted)
                {
                    neighboursMatchingDepth++;
                    result.trail = result.trail || (sharedSite[neighbourIndex] & TRAIL_HIT) != 0u;

                    UpdateColorClamp(matchingDepthClamp, neighbourColor);
                    UpdateColorMoments(matchingDepthColorMoments, neighbourColor);

                    if (distanceSquared < nearestDepthDistanceSquared)
                    {
                        result.nearestDepthLowResUV = neighbourLowResUV;
                        nearestDepthDistanceSquared = distanceSquared;
                    }

                    if (validMotionVectors && (motionVectorsWeight > matchingDepthMotionVectors.weight
                        || (motionVectorsWeight == matchingDepthMotionVectors.weight && distanceSquared < matchingDepthMotionVectors.distanceSquared)))
                    {
                        matchingDepthMotionVectors.vector = neighbourMotionVectors;
                        matchingDepthMotionVectors.weight = motionVectorsWeight;
                        matchingDepthMotionVectors.distanceSquared = distanceSquared;
                    }

                    matchingDepthClosestDistance = min(matchingDepthClosestDistance, neighbourCloudDistance);
                    matchingDepthFarthestDistance = max(matchingDepthFarthestDistance, neighbourCloudDistance);
                }
                else if (pass == 0)
                {
                    deferredNeighbours |= neighbourBit;
                }
                else
                {
                    result.depthDiscontinuity = true;
                }
            }
        }
    }

    if (neighboursMatchingDepth > 0)
    {
        result.colorClamp = matchingDepthClamp;
        result.motionVectors = matchingDepthMotionVectors.vector;
        result.closestDistance = matchingDepthClosestDistance;
        result.farthestDistance = matchingDepthFarthestDistance;
        result.colorMean = matchingDepthColorMoments.firstOrderMoments / neighboursMatchingDepth;
        result.colorStandardDeviation = sqrt(max(vec4(0.0), matchingDepthColorMoments.secondOrderMoments / neighboursMatchingDepth - result.colorMean * result.colorMean));
        return result;
    }

    result.depthDiscontinuity = true;
    result.colorClamp = neighborhoodClamp;
    result.motionVectors = neighborhoodMotionVectors.vector;
    result.closestDistance = closestDistance;
    result.farthestDistance = farthestDistance;
    result.colorMean = neighborhoodColorMoments.firstOrderMoments / (UPSCALING_NEIGHBORHOOD_SIZE * UPSCALING_NEIGHBORHOOD_SIZE);
    result.colorStandardDeviation = sqrt(max(vec4(0.0), neighborhoodColorMoments.secondOrderMoments / (UPSCALING_NEIGHBORHOOD_SIZE * UPSCALING_NEIGHBORHOOD_SIZE) - result.colorMean * result.colorMean));
    return result;
}

#define NEURAL_BLOCKS_PER_AXIS (SHARED_NEIGHBOUR_BLOCKS_PER_AXIS - 2)
#define NEURAL_BLOCK_COUNT (NEURAL_BLOCKS_PER_AXIS * NEURAL_BLOCKS_PER_AXIS)
shared vec4 neuralBlockMaxColor[NEURAL_BLOCK_COUNT];
shared vec4 neuralBlockMinColor[NEURAL_BLOCK_COUNT];
shared vec2 neuralBlockSignal[NEURAL_BLOCK_COUNT];
shared uint neuralBlockFlags[NEURAL_BLOCK_COUNT];
shared vec4 neuralBlockMean[NEURAL_BLOCK_COUNT];
shared vec4 neuralBlockDeviation[NEURAL_BLOCK_COUNT];
shared vec2 neuralBlockMotionVectors[NEURAL_BLOCK_COUNT];
shared vec2 neuralBlockDistances[NEURAL_BLOCK_COUNT];
shared vec2 neuralBlockDepths[NEURAL_BLOCK_COUNT];

void GatherBlockNeighbourhood(uint threadIndex, ivec2 sharedBlockCount, bool paused)
{
    ivec2 blocks = sharedBlockCount - 2;
    if (threadIndex >= uint(blocks.x * blocks.y))
        return;

    ivec2 inRegion = GridCell(threadIndex, blocks.x) + 1;
    ivec2 targetPixel = SitePixel(inRegion.x + inRegion.y * sharedBlockCount.x);

    ColorClamp colorClamp = CreateColorClamp();
    MotionVectors motionVectors = CreateMotionVectors();
    ColorMoments colorMoments = CreateColorMoments();
    float closestDistance = 1e9;
    float farthestDistance = -1e9;
    vec3 prior = vec3(0.0);
    uint flags = 0u;
    float leastDepth = 1e30;
    float greatestDepth = 0.0;

    int offset = (UPSCALING_NEIGHBORHOOD_SIZE - 1) / 2;
    for (int u = -offset; u <= offset; u++)
    {
        for (int v = -offset; v <= offset; v++)
        {
            ivec2 regionCoords = inRegion + ivec2(u, v);
            int neighbourIndex = regionCoords.x + regionCoords.y * sharedBlockCount.x;

            vec2 pixelOffset = vec2(SitePixel(neighbourIndex) - targetPixel);
            float distanceSquared = dot(pixelOffset, pixelOffset);

            vec4 neighbourColor = SampleColor(neighbourIndex);
            float neighbourCloudDistance = sharedLayer[neighbourIndex].w;
            float motionVectorsWeight = 1.0 - neighbourColor.a;

            float previous = neighbourColor.g - cloudSignal[neighbourIndex + RESIDUAL_OFFSET].g;
            prior += vec3(previous, previous * previous, previous * neighbourColor.g);
            flags |= sharedSite[neighbourIndex];
            UpdateColorClamp(colorClamp, neighbourColor);
            UpdateColorMoments(colorMoments, neighbourColor);

            if (!paused && HasMotion(neighbourIndex) && (motionVectorsWeight > motionVectors.weight
                || (motionVectorsWeight == motionVectors.weight && distanceSquared < motionVectors.distanceSquared)))
            {
                motionVectors.vector = sharedNeighbourMotionVectors[neighbourIndex];
                motionVectors.weight = motionVectorsWeight;
                motionVectors.distanceSquared = distanceSquared;
            }

            closestDistance = min(closestDistance, neighbourCloudDistance);
            farthestDistance = max(farthestDistance, neighbourCloudDistance);

            float neighbourSceneDepth = max(sharedNeighbourSceneDepth[neighbourIndex], DIVISION_EPSILON);
            leastDepth = min(leastDepth, neighbourSceneDepth);
            greatestDepth = max(greatestDepth, neighbourSceneDepth);
        }
    }

    neuralBlockMaxColor[threadIndex] = colorClamp.maxColor;
    neuralBlockMinColor[threadIndex] = colorClamp.minColor;
    const int count = UPSCALING_NEIGHBORHOOD_SIZE * UPSCALING_NEIGHBORHOOD_SIZE;
    vec4 mean = colorMoments.firstOrderMoments / count;
    neuralBlockMean[threadIndex] = mean;
    neuralBlockDeviation[threadIndex] = sqrt(max(vec4(0.0), colorMoments.secondOrderMoments / count - mean * mean));

    float variance = max(0.0, colorMoments.secondOrderMoments.g - count * mean.g * mean.g);
    float power = max(0.0, prior.y - prior.x * prior.x / count);
    float covariance = max(0.0, prior.z - mean.g * prior.x);
    float agreement = covariance * covariance / max(1e-12, variance * power);
    float residual = max(0.0, variance + power - 2.0 * covariance);
    float noise = residual / max(residual + 4.0 * power, 1e-6);
    noise *= 1.0 - smoothstep(0.12, 0.46, power / max(variance, 1e-7));
    float edge = smoothstep(0.2, 0.8, agreement);
    float contrast = power / max(0.0001, prior.x * prior.x / count);
    float detail = edge * smoothstep(0.0025, 0.04, contrast);
    neuralBlockSignal[threadIndex] = vec2(noise, detail);
    neuralBlockFlags[threadIndex] = flags;
    neuralBlockMotionVectors[threadIndex] = motionVectors.vector;
    neuralBlockDistances[threadIndex] = vec2(closestDistance, farthestDistance);
    neuralBlockDepths[threadIndex] = vec2(leastDepth, greatestDepth);
}

bool BackgroundHorizon(vec3 nearest, bool trail)
{
    vec3 planet = uboCloudUpscaling.planetPosition.xyz;
    float radius = uboCloudUpscaling.planetRadius;
    float camera2 = dot(planet, planet);
    float range2 = dot(nearest, nearest);

    // A ray from inside the layer leaves it before hitting distant ground
    // below the cloud base. The same terrain must not cut a plume in front of it.
    float base = uboCloudUpscaling.minCloudRadius;
    float top = uboCloudUpscaling.maxCloudRadius;
    vec3 ground = nearest - planet;
    if (range2 > CLOUD_REFERENCE_DEPTH * CLOUD_REFERENCE_DEPTH && (trail || camera2 >= base * base)
        && camera2 <= top * top && dot(ground, ground) < base * base)
        return true;

    float horizon2 = camera2 - radius * radius;
    vec2 slope = vec2(global.camera.inverseProjection[0].x, global.camera.inverseProjection[1].y);
    vec2 block = uboCloudUpscaling.invScreenResolution * uboCloudUpscaling.upscalingMultipliers;
    float span = 4.0 * radius * length(block * slope);
    float range = sqrt(range2);
    float tolerance = 2.0 * span * range;

    float miss = horizon2 + range2 - 2.0 * dot(planet, nearest);
    if (horizon2 <= span * span || abs(miss) > tolerance)
        return false;

    const float threshold = UPSCALING_NEIGHBOURHOOD_DEPTH_THRESHOLD;
    float tangent = sqrt(horizon2);
    if (range * (1.0 + threshold) >= tangent)
    {
        float gap = range - tangent;
        return gap * gap <= tolerance;
    }
    return threshold * (horizon2 / (1.0 + threshold) - range2) <= tolerance;
}

bool GetBlockNeighborhoodData(float currentDepth, vec2 lowResolutionNewPixelUV, int block,
                              vec2 uv, mat4 inverseViewProjection, out NeighborhoodData result)
{
    currentDepth = max(currentDepth, DIVISION_EPSILON);
    uint flags = neuralBlockFlags[block];
    vec2 depths = neuralBlockDepths[block];
    // An outline cannot split the background when the rays on both sides reached it.
    if ((flags & THROUGH_SURFACE) == 0u && max(abs(depths.x - currentDepth), abs(depths.y - currentDepth))
        >= currentDepth * UPSCALING_NEIGHBOURHOOD_DEPTH_THRESHOLD)
    {
        vec3 terrain = getWorldPosition(uv, max(depths.y, currentDepth), inverseViewProjection);
        float clearance = 2.0 * neuralBlockDistances[block].y;
        bool trail = (flags & TRAIL_HIT) != 0u;
        bool hidden = !trail && neuralBlockMaxColor[block].a <= 0.02
            && dot(terrain, terrain) > clearance * clearance;
        if (!hidden && !BackgroundHorizon(terrain, trail))
            return false;
    }

    result.depthDiscontinuity = false;
    result.nearestDepthLowResUV = lowResolutionNewPixelUV;
    result.colorClamp.maxColor = neuralBlockMaxColor[block];
    result.colorClamp.minColor = neuralBlockMinColor[block];
    result.motionVectors = neuralBlockMotionVectors[block];
    result.closestDistance = neuralBlockDistances[block].x;
    result.farthestDistance = neuralBlockDistances[block].y;
    result.noise = neuralBlockSignal[block].x;
    result.complete = (flags & MISSING_HISTORY) == 0u;
    result.detail = neuralBlockSignal[block].y;
    result.trail = (flags & TRAIL_HIT) != 0u;
    result.colorMean = neuralBlockMean[block];
    result.colorStandardDeviation = neuralBlockDeviation[block];
    return true;
}
#endif

vec4 RectifyPreviousFrameColor(vec4 previous, NeighborhoodData rays, float velocityChange,
                                bool distant, float correction)
{
    float deviation = mix(1.5, 0.75, velocityChange);
    vec4 spread = deviation * rays.colorStandardDeviation;
    vec4 lower = max(rays.colorMean - spread, rays.colorClamp.minColor);
    vec4 upper = min(rays.colorMean + spread, rays.colorClamp.maxColor);
    vec4 limited = clamp(previous, lower, upper);
    if (distant)
        correction *= 1.0 - FLICKERING_REDUCTION_MAX_POWER * (1.0 - velocityChange);
    return mix(previous, limited, correction);
}

bool IsOnScreen(vec2 center, vec2 resolution)
{
    return all(greaterThanEqual(center, vec2(0.0))) && all(lessThanEqual(center, resolution));
}
