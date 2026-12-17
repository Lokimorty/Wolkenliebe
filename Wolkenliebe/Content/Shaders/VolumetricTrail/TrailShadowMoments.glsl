#ifndef TRAIL_SHADOW_MOMENTS_GLSL_INCLUDED
#define TRAIL_SHADOW_MOMENTS_GLSL_INCLUDED

// Moment shadow mapping by Peters and Klein, 2015. Overestimation by Muenstermann et al., 2018.
// Optical-depth-weighted moments over [-1, 1].

// The bias stabilizes the half-precision Hankel matrix.
const vec4 SHADOW_MOMENT_BIAS_VECTOR = vec4(0.0, 0.375, 0.0, 0.375);

float ClampShadowAbsorbance(float absorbance)
{
    return isnan(absorbance) ? 0.0 : clamp(absorbance, 0.0, 1.0);
}

float ComputeShadowAbsorbanceFraction(vec4 moments, float depth, float momentBias, float overestimation)
{
    vec4 b = mix(moments, SHADOW_MOMENT_BIAS_VECTOR, momentBias);

    float inverseD11 = 1.0 / (-b.x * b.x + b.y);
    float l21D11 = -b.x * b.y + b.z;
    float l21 = l21D11 * inverseD11;
    float d22 = -l21D11 * l21 + (-b.y * b.y + b.w);

    vec3 c = vec3(1.0, depth, depth * depth);
    c.y -= b.x;
    c.z -= b.y + l21 * c.y;
    c.y *= inverseD11;
    c.z /= d22;
    c.y -= l21 * c.z;
    c.x -= dot(c.yz, b.xy);

    float p = c.y / c.z;
    float q = c.x / c.z;
    float rootOffset = sqrt(0.25 * p * p - q);
    float z0 = depth;
    float z1 = -0.5 * p - rootOffset;
    float z2 = -0.5 * p + rootOffset;

    float f0 = overestimation;
    float f1 = z1 <= z0 ? 1.0 : 0.0;
    float f2 = z2 <= z0 ? 1.0 : 0.0;

    float f01 = (f1 - f0) / (z1 - z0);
    float f12 = (f2 - f1) / (z2 - z1);
    float f012 = (f12 - f01) / (z2 - z0);
    vec3 polynomial;
    polynomial.x = -f012 * z1 + f01;
    polynomial.y = f012;
    polynomial.z = polynomial.y;
    polynomial.y = polynomial.y * -z0 + polynomial.x;
    polynomial.x = polynomial.x * -z0 + f0;

    return ClampShadowAbsorbance(dot(polynomial, vec3(1.0, b.x, b.y)));
}

#define SHADOW_CASCADE_MAX_OPTICAL_DEPTH 7.0
#define SHADOW_CASCADE_MIN_ABSORPTION 1e-4
#define SHADOW_CASCADE_MOMENT_OVERESTIMATION 0.25
#define SHADOW_CASCADE_BLUR_RADIUS 1

float GetShadowMomentDepth(float distanceFromSunEnd, float depthLength)
{
    return clamp(2.0 * distanceFromSunEnd / depthLength - 1.0, -1.0, 1.0);
}

bool IsAcrossShadowCascade(vec3 lightSpacePosition, vec4 center, vec2 depthRange, float resolution)
{
    float filterHalfWidth = center.w * (1.0 - 1.0 / resolution);
    return depthRange.y > depthRange.x && lightSpacePosition.z >= -center.w &&
        all(lessThanEqual(abs(lightSpacePosition.xy), vec2(filterHalfWidth)));
}

vec3 GetShadowCascadeCoordinates(vec3 lightSpacePosition, vec4 center, int cascade)
{
    return vec3(lightSpacePosition.xy / center.w * 0.5 + 0.5, float(cascade));
}

vec2 GetShadowMomentDepthRemap(vec2 depthRange, vec2 previousDepthRange, float centreShift)
{
    float depthLength = depthRange.y - depthRange.x;
    float previousDepthLength = previousDepthRange.y - previousDepthRange.x;
    return vec2(previousDepthLength / depthLength,
        (2.0 * (depthRange.y - previousDepthRange.y + centreShift) + previousDepthLength) / depthLength - 1.0);
}

void RemapWeightedPowerMoments(vec2 remap, float absorption, inout vec4 moments)
{
    float weighted[5] = float[5](absorption, moments.x, moments.y, moments.z, moments.w);
    float scalePowers[5];
    float offsetPowers[5];
    scalePowers[0] = 1.0;
    offsetPowers[0] = 1.0;
    for (int k = 1; k <= 4; k++)
    {
        scalePowers[k] = scalePowers[k - 1] * remap.x;
        offsetPowers[k] = offsetPowers[k - 1] * remap.y;
    }

    for (int k = 4; k > 0; k--)
    {
        float moment = 0.0;
        float binomial = 1.0;
        for (int j = 0; j <= k; j++)
        {
            moment += binomial * scalePowers[j] * offsetPowers[k - j] * weighted[j];
            binomial *= float(k - j) / float(j + 1);
        }

        weighted[k] = clamp(moment, -absorption, absorption);
    }

    moments = vec4(weighted[1], weighted[2], weighted[3], weighted[4]);
}

// Peters and Klein's 16-bit moment transform uses depths in [0, 1].
const mat4 SHADOW_MOMENT_QUANTIZATION = mat4(
    -2.07224649, 13.7948857237, 0.105877704, 9.7924062118,
    32.23703778, -59.4683975703, -1.9077466311, -33.7652110555,
    -68.571074599, 82.0359750338, 9.3496555107, 47.9456096605,
    39.3703274134, -35.364903257, -6.6543490743, -23.9728048165);
const mat4 SHADOW_MOMENT_DEQUANTIZATION = mat4(
    0.2227744146, 0.1549679261, 0.1451988946, 0.163127443,
    0.0771972861, 0.1394629426, 0.2120202157, 0.2591432266,
    0.7926986636, 0.7963415838, 0.7258694464, 0.6539092497,
    0.0319417555, -0.1722823173, -0.2758014811, -0.3376131734);
const vec4 SHADOW_MOMENT_QUANTIZATION_OFFSET = vec4(0.035955884801, 0.0, 0.0, 0.0);

vec4 EncodeShadowMoments(vec4 weightedMoments, float transmittance)
{
    float absorption = 1.0 - transmittance;
    RemapWeightedPowerMoments(vec2(0.5), absorption, weightedMoments);
    return SHADOW_MOMENT_QUANTIZATION * weightedMoments + absorption * SHADOW_MOMENT_QUANTIZATION_OFFSET;
}

void AccumulateShadowMoments(float stepOpticalDepth, float depth, inout vec4 momentSums, inout float opticalDepth)
{
    float depthSquared = depth * depth;
    momentSums += stepOpticalDepth * vec4(depth, depthSquared, depthSquared * depth, depthSquared * depthSquared);
    opticalDepth += stepOpticalDepth;
}

void AccumulateSpreadShadowMoments(float stepOpticalDepth, float depth0, float depth1, inout vec4 momentSums,
    inout float opticalDepth)
{
    float spread = depth1 - depth0;
    if (abs(spread) < 1e-4)
    {
        AccumulateShadowMoments(stepOpticalDepth, 0.5 * (depth0 + depth1), momentSums, opticalDepth);
        return;
    }

    float moments[4];
    float power0 = depth0;
    float power1 = depth1;
    for (int k = 1; k <= 4; k++)
    {
        power0 *= depth0;
        power1 *= depth1;
        moments[k - 1] = (power1 - power0) / (float(k + 1) * spread);
    }
    momentSums += stepOpticalDepth * vec4(moments[0], moments[1], moments[2], moments[3]);
    opticalDepth += stepOpticalDepth;
}

void EncodeShadowMomentSums(float opticalDepth, vec4 momentSums, out vec4 storedMoments, out float transmittance)
{
    transmittance = exp(-opticalDepth);
    float momentWeight = opticalDepth > 0.0 ? (1.0 - transmittance) / opticalDepth : 0.0;
    storedMoments = EncodeShadowMoments(momentSums * momentWeight, transmittance);
}

vec4 DecodeShadowMoments(vec4 storedMoments, float transmittance, vec2 remap)
{
    float absorption = 1.0 - transmittance;
    vec4 moments = SHADOW_MOMENT_DEQUANTIZATION * (storedMoments - absorption * SHADOW_MOMENT_QUANTIZATION_OFFSET);
    RemapWeightedPowerMoments(vec2(2.0 * remap.x, remap.y - remap.x), absorption, moments);
    return moments;
}

void RemapShadowMoments(vec2 remap, float transmittance, inout vec4 storedMoments)
{
    storedMoments = EncodeShadowMoments(DecodeShadowMoments(storedMoments, transmittance, remap), transmittance);
}

float GetShadowBlurWeight(int offset, float sigma)
{
    float clampedSigma = max(sigma, 1e-3);
    return exp(-float(offset * offset) / (2.0 * clampedSigma * clampedSigma));
}

float ReconstructShadowCascadeOpticalDepth(vec4 storedMoments, float transmittance, float lightSpaceDepth,
    vec2 depthRange, float momentBias)
{
    float absorption = 1.0 - transmittance;
    if (lightSpaceDepth >= depthRange.y || absorption < SHADOW_CASCADE_MIN_ABSORPTION)
        return 0.0;

    float totalOpticalDepth = -log(max(transmittance, exp(-SHADOW_CASCADE_MAX_OPTICAL_DEPTH)));
    if (lightSpaceDepth <= depthRange.x)
        return totalOpticalDepth;

    float depth = GetShadowMomentDepth(depthRange.y - lightSpaceDepth, depthRange.y - depthRange.x);
    vec4 weightedMoments = DecodeShadowMoments(storedMoments, transmittance, vec2(1.0, 0.0));
    return totalOpticalDepth * ComputeShadowAbsorbanceFraction(weightedMoments / absorption, depth, momentBias,
        SHADOW_CASCADE_MOMENT_OVERESTIMATION);
}

#endif
