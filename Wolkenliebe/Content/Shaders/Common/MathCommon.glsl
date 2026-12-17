#ifndef MATH_COMMON_GLSL_INCLUDED
#define MATH_COMMON_GLSL_INCLUDED

#include "PrecisionFuncs.glsl"

const float PI = 3.1415926535897932384626433832795f;
const float HALF_PI = 1.5707963267948966192313216916398f;
const float TAU = 6.283185307179586476925286766559f;
const float PHI = 1.6180339887498948482045868343656f;
const float GOLDEN_ANGLE = 2.3999632297286533222315555066335f;
const float GOLDEN_RATIO_FRACTIONAL_PART = 0.6180339887498948482045868343656f;
const float EPSILON = 1e-6;

const float piDivision = 1.0f / PI;
const float twoPiDivision = 1.0f / TAU;
const float colourDivision = 1.0f / 255.0f;

const float METERS_TO_AU = 1.0 / 149597870700.0;

#define saturate(x) clamp(x, 0.0f, 1.0f)
#define BIT(x) (1 << (x))

float logWithBase(float base, float x)
{
    return log(x) / log(base);
}

// https://thebookofshaders.com/10/
float rand(float seed)
{
    return fract(sin(seed) * 43758.5453123);
}
float rand(vec2 seed)
{
    return fract(sin(dot(seed, vec2(12.9898, 78.233))) * 43758.5453123);
}

// https://advances.realtimerendering.com/s2014/index.html#_NEXT_GENERATION_POST
float interleavedGradientNoise(vec2 inCoord)
{
    const vec3 magic = vec3(0.06711056, 0.00583715, 52.9829189);
    return fract(magic.z * fract(dot(inCoord, magic.xy)));
}

// Native tanh can produce NaNs on AMD GPUs.
float TanhSafe(float x)
{
    return 2.0 / (1.0 + exp(-2.0 * x)) - 1.0;
}

// Copyright (c) 2014 Michal Drobot, MIT license.
// https://github.com/michaldrobot/ShaderFastLibs/blob/master/ShaderFastMathLib.h
float fastAtan(float x)
{
    return x * (-0.1784 * x - 0.0663 * x * x + 1.0301);
}

float fastAtan2(float y, float x)
{
    float t = abs(x);
    float opposite = abs(y);
    float adjacent = max(t, opposite);
    opposite = min(t, opposite);

    t = fastAtan(opposite / adjacent);

    t = abs(y) > abs(x) ? HALF_PI - t: t;
    t = x < 0.0 ? PI - t : t;
    t = y < 0.0 ? -t : t;
    return t;
}

#endif
