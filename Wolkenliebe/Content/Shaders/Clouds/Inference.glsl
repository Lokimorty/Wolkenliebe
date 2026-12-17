#ifndef NEURAL_CLOUDS_INFERENCE
#define NEURAL_CLOUDS_INFERENCE

// Bounce is radiance per unit irradiance. Sky and transmission are probabilities.
struct Light
{
    float bounce;
    float sky;
    float transmission;
};

vec4 NormalizeInputs(vec4 inputs, vec4 low, vec4 high, vec4 mean, vec4 gain)
{
    return (clamp(inputs, low, high) - mean) * gain;
}

vec4 HardSwish(vec4 x)
{
    return x * clamp(x * (1.0 / 6.0) + 0.5, 0.0, 1.0);
}

vec3 Positive(vec3 x)
{
    return max(x, vec3(0.0)) + log(1.0 + exp(-abs(x)));
}

vec2 Logistic(vec2 x)
{
    return 1.0 / (1.0 + exp(-x));
}

vec3 Logistic(vec3 x)
{
    return 1.0 / (1.0 + exp(-x));
}

#include "Weights.glsl"
#endif
