#ifndef HASH_FUNCTIONS_INCLUDED

#define HASH_FUNCTIONS_INCLUDED

#define UINT_MAX 4294967295.0
#define INV_UINT_MAX 1.0 / 4294967295.0

// https://www.reedbeta.com/blog/hash-functions-for-gpu-rendering/
uint PcgHash(uint inState)
{
    inState = inState * 747796405u + 2891336453u;
    uint word = ((inState >> ((inState >> 28u) + 4u)) ^ inState) * 277803737u;
    return (word >> 22u) ^ word;
}

uint hash_u32(uint x)
{
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    x ^= x >> 16;
    return x;
}

const uvec3 CELL_HASH_K = uvec3(0x8da6b343u, 0xd8163841u, 0xcb1ab31fu);
const uint CELL_HASH_OFFSET = 0x9e3779b9u;

uint CellHashSeed(ivec3 cell)
{
    uvec3 axis = uvec3(cell) * CELL_HASH_K;
    return axis.x + axis.y + axis.z + CELL_HASH_OFFSET;
}

vec3 CellJitter3(uint seed)
{
    uint h = hash_u32(seed);
    return vec3(uvec3(h, h >> 11u, h >> 22u) & uvec3(0x7ffu, 0x7ffu, 0x3ffu)) * vec3(1.0 / 2048.0, 1.0 / 2048.0, 1.0 / 1024.0);
}

float hash_float(uint x)
{
    return float(hash_u32(x)) / float(0xffffffffu);
}

vec4 hash4_simple(ivec2 p)
{
    uint seed = uint(p.x) * 73856093u ^ uint(p.y) * 19349663u;

    return vec4(
        hash_float(seed + 0u),
        hash_float(seed + 1u),
        hash_float(seed + 2u),
        hash_float(seed + 3u)
    );
}

#endif
