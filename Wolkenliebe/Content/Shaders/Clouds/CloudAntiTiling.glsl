#ifndef CLOUD_ANTITILING_GLSL_INCLUDED
#define CLOUD_ANTITILING_GLSL_INCLUDED

#define ANTI_TILING_SCALE_FACTOR 2.93

// The shadow pass uses a clamp sampler.
#ifdef NEURAL_CLOUD_NOISE_CLAMPS
    #define NeuralCloudNoisePlace(uvw) fract(uvw)
#else
    #define NeuralCloudNoisePlace(uvw) (uvw)
#endif

// Inigo Quilez, MIT license. https://www.shadertoy.com/view/XlXcW4
vec3 FastHash(uvec3 x)
{
    uint k = 1103515245U;

    x = ((x >> 8U) ^ x.yzx) * k;
    x = ((x >> 8U) ^ x.yzx) * k;
    x = ((x >> 8U) ^ x.yzx) * k;

    return vec3(x) * (1.0 / float(0xffffffffU));
}

// Engelhardt and Dachsbacher, Octahedron Environment Maps, 2008.
vec2 UnitVectorToOctahedralUV(vec3 unitVector)
{
    unitVector /= dot(vec3(1.0), abs(unitVector));

    unitVector.xy = unitVector.xy * 0.5 + 0.5;

    return unitVector.xy;
}

// Deliot and Heitz, Procedural Stochastic Textures by Tiling and Blending, 2018.
void TriangleGrid(vec2 uv, out vec3 vertexWeights, out ivec2 vertex1, out ivec2 vertex2, out ivec2 vertex3)
{
    ivec2 gridCellIndex = ivec2(uv);

    vec3 barycentricCoords = vec3(uv - gridCellIndex, 0);

    barycentricCoords.z = 1.0 - barycentricCoords.x - barycentricCoords.y;

    if (barycentricCoords.z > 0.0)
    {
        vertexWeights.x = barycentricCoords.z;
        vertexWeights.y = barycentricCoords.y;
        vertexWeights.z = barycentricCoords.x;

        vertex1 = gridCellIndex;
        vertex2 = gridCellIndex + ivec2(0, 1);
        vertex3 = gridCellIndex + ivec2(1, 0);
    }
    else
    {
        vertexWeights.x = -barycentricCoords.z;
        vertexWeights.y = 1.0 - barycentricCoords.y;
        vertexWeights.z = 1.0 - barycentricCoords.x;

        vertex1 = gridCellIndex + ivec2(1, 1);
        vertex2 = gridCellIndex + ivec2(1, 0);
        vertex3 = gridCellIndex + ivec2(0, 1);
    }

    float threshold = 0.15;
    vertexWeights = max(vertexWeights - vec3(threshold), vec3(0.0));

    float total = vertexWeights.x + vertexWeights.y + vertexWeights.z;

    vertexWeights /= total;
}

float SampleVolumeTextureWithAntiTiling(sampler3D volumeSampler, vec3 planetRelativePosition,
    vec3 uvw, float mipLevel, float noiseScale, float layerRadius)
{
    vec2 octahedronUV = UnitVectorToOctahedralUV(normalize(planetRelativePosition));

    float tilingFactor = floor(ANTI_TILING_SCALE_FACTOR * layerRadius * noiseScale);

    vec3 vertexWeights; ivec2 vertex0, vertex1, vertex2;
    TriangleGrid(octahedronUV * tilingFactor, vertexWeights, vertex0, vertex1, vertex2);

    float result = 0.0;
    if (vertexWeights.x != 0.0)
    {
        vec3 uv = uvw + FastHash(uvec3(vertex0, vertex0.y));
        result += textureLod(volumeSampler, NeuralCloudNoisePlace(uv), mipLevel).r * vertexWeights.x;
    }
    if (vertexWeights.y != 0.0)
    {
        vec3 uv = uvw + FastHash(uvec3(vertex1, vertex1.y));
        result += textureLod(volumeSampler, NeuralCloudNoisePlace(uv), mipLevel).r * vertexWeights.y;
    }
    if (vertexWeights.z != 0.0)
    {
        vec3 uv = uvw + FastHash(uvec3(vertex2, vertex2.y));
        result += textureLod(volumeSampler, NeuralCloudNoisePlace(uv), mipLevel).r * vertexWeights.z;
    }
    return result;
}

float SampleVolumeTextureWithAntiTilingAndFlowMap(sampler3D volumeSampler, vec3 planetRelativePosition,
    vec3 uvw, float mipLevel, float noiseScale, float layerRadius, vec3 flowValue, float flowMapPhase)
{
    vec2 octahedronUV = UnitVectorToOctahedralUV(normalize(planetRelativePosition));

    float tilingFactor = floor(ANTI_TILING_SCALE_FACTOR * layerRadius * noiseScale);

    vec3 vertexWeights; ivec2 vertex0, vertex1, vertex2;
    TriangleGrid(octahedronUV * tilingFactor, vertexWeights, vertex0, vertex1, vertex2);

    ivec2 vertices[3] = ivec2[3](vertex0, vertex1, vertex2);
    float result = 0.0;

    for (int i = 0; i < 3; i++)
    {
        if (vertexWeights[i] == 0.0) continue;
        vec3 hash = FastHash(uvec3(vertices[i], vertices[i].y));

        float flowMapPhase0 = fract(flowMapPhase + hash.x);
        float flowMapPhase1 = fract(flowMapPhase0 + 0.5);

        vec3 flowMapOffset0 = flowValue * flowMapPhase0;
        vec3 flowMapOffset1 = flowValue * flowMapPhase1;

        float flowMapLerp01 = abs((flowMapPhase0 - 0.5) * 2.0);

        vec3 uv = uvw + hash;
        float noise = mix(textureLod(volumeSampler, NeuralCloudNoisePlace(uv + flowMapOffset0), mipLevel).r,
                        textureLod(volumeSampler, NeuralCloudNoisePlace(uv + flowMapOffset1), mipLevel).r, flowMapLerp01);

        result += noise * vertexWeights[i];
    }

    return result;
}

#endif
