#ifndef SPHERICAL_HARMONICS_GLSL_INCLUDED
#define SPHERICAL_HARMONICS_GLSL_INCLUDED

// Ramamoorthi and Hanrahan, An Efficient Representation for Irradiance Environment Maps, 2001.
#define SH_CONSTANT_BASIS 0.282095
#define SH_LINEAR_BASIS 0.488603

// The constant term occupies x. The first-order terms occupy yzw.
vec4 GetShBasisL1(vec3 direction)
{
    return vec4(SH_CONSTANT_BASIS, SH_LINEAR_BASIS * direction);
}

float EvaluateShL1(vec4 coefficients, vec3 direction)
{
    return dot(coefficients, GetShBasisL1(direction));
}

float EvaluateShL1CosineAverage(vec4 coefficients, vec3 normal)
{
    return dot(coefficients, vec4(SH_CONSTANT_BASIS, (2.0 / 3.0) * SH_LINEAR_BASIS * normal));
}

float GetShBrightness(vec3 color)
{
    return color.r + color.g + color.b;
}

#endif
