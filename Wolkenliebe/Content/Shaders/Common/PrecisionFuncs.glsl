#ifndef PRECISION_FUNCS_GLSL_INCLUDED
#define PRECISION_FUNCS_GLSL_INCLUDED

// Precise intermediates prevent the optimizer from cancelling the low part.
vec2 TwoSum(float a, float b)
{
    precise float sum = a + b;
    precise float bTerm = sum - a;
    precise float lo = (a - (sum - bTerm)) + (b - bTerm);
    return vec2(sum, lo);
}

vec2 TwoProduct(float a, float b)
{
    precise float product = a * b;
    precise float lo = fma(a, b, -product);
    return vec2(product, lo);
}

float TanSmallAngle(float angle)
{
    if (abs(angle) > 0.01)
        return tan(angle);

    float angleSq = angle * angle;
    return angle * (1.0 + angleSq * (1.0 / 3.0 + angleSq * (2.0 / 15.0)));
}

vec2 DotSplit(vec3 v, vec3 axis)
{
    vec2 x = TwoProduct(v.x, axis.x);
    vec2 y = TwoProduct(v.y, axis.y);
    vec2 z = TwoProduct(v.z, axis.z);

    vec2 xy = TwoSum(x.x, y.x);
    vec2 sum = TwoSum(xy.x, z.x);

    return vec2(sum.x, sum.y + xy.y + x.y + y.y + z.y);
}

float ComputeSquaredLengthResidual(vec3 direction)
{
    float squareX = direction.x * direction.x;
    float squareY = direction.y * direction.y;
    float squareZ = direction.z * direction.z;
    float squareResidualX = fma(direction.x, direction.x, -squareX);
    float squareResidualY = fma(direction.y, direction.y, -squareY);
    float squareResidualZ = fma(direction.z, direction.z, -squareZ);

    float sumXY = squareX + squareY;
    float carryY = sumXY - squareX;
    float sumResidualXY = (squareX - (sumXY - carryY)) + (squareY - carryY);

    float sumXYZ = sumXY + squareZ;
    float carryZ = sumXYZ - sumXY;
    float sumResidualZ = (sumXY - (sumXYZ - carryZ)) + (squareZ - carryZ);

    float squaredLengthResidual = (sumXYZ - 1.0) + (sumResidualXY + sumResidualZ + squareResidualX + squareResidualY + squareResidualZ);

    return squaredLengthResidual;
}

float ApplySquaredLengthResidual(float impreciseScaledValue, float squaredLengthResidual, float scale)
{
    return impreciseScaledValue - 0.5 * squaredLengthResidual * scale;
}

struct AnchoredDirection
{
    vec3 anchorHi;
    vec3 anchorLo;
    vec3 delta;  // anchorHi + anchorLo + delta has unit length.
    vec3 direction;
};

vec3 CollapseAnchoredDir(vec3 anchorHi, vec3 anchorLo, vec3 delta)
{
    return anchorHi + (anchorLo + delta);
}

vec3 AnchoredRenormalize(vec3 anchor, vec3 offset)
{
    float m = 2.0 * dot(anchor, offset) + dot(offset, offset);
    float k = -0.5 * m + 0.375 * m * m;
    return offset + (anchor + offset) * k;
}

AnchoredDirection MakeAnchoredDirection(vec3 anchorHi, vec3 anchorLo, vec3 delta)
{
    AnchoredDirection result;
    result.anchorHi = anchorHi;
    result.anchorLo = anchorLo;
    result.delta = delta;
    result.direction = CollapseAnchoredDir(anchorHi, anchorLo, delta);

    return result;
}

AnchoredDirection MakeAnchoredDirectionNormalized(vec3 anchorHi, vec3 anchorLo, vec3 delta)
{
    return MakeAnchoredDirection(anchorHi, anchorLo, AnchoredRenormalize(anchorHi, delta));
}

vec3 AnchoredProbeDifference(vec3 anchor, vec3 deltaA, vec3 deltaB, float heightA, float heightB, float radius)
{
    return anchor * (heightA - heightB)
         + (deltaA - deltaB) * radius
         + (deltaA * heightA - deltaB * heightB);
}

AnchoredDirection MakeAnchoredSurfacePosition(in AnchoredDirection dir, float radius, float height)
{
    vec2 x = TwoProduct(dir.anchorHi.x, radius);
    vec2 y = TwoProduct(dir.anchorHi.y, radius);
    vec2 z = TwoProduct(dir.anchorHi.z, radius);

    vec3 anchorHi = vec3(x.x, y.x, z.x);
    vec3 anchorLo = vec3(x.y, y.y, z.y) + dir.anchorLo * radius;
    vec3 delta = (dir.anchorHi + dir.anchorLo) * height + dir.delta * (radius + height);

    return MakeAnchoredDirection(anchorHi, anchorLo, delta);
}

vec3 ReduceScaledFraction(in AnchoredDirection value, float scale)
{
    precise vec3 productHi = value.anchorHi * scale;
    precise vec3 residual = fma(value.anchorHi, vec3(scale), -productHi);

    vec3 fraction = (productHi - floor(productHi)) + (residual + (value.anchorLo + value.delta) * scale);

    return fraction - floor(fraction);
}

// Power-of-two faces keep the UV to texel conversion exact.
struct CubemapAnchor
{
    vec3 direction;
    vec2 uvHi;
    vec2 uvLo;
    vec2 uvDelta;
    int face;
};

vec2 CubemapUvDelta(vec3 anchor, vec3 delta, int face)
{
    float q, dq;
    vec2 p, dp;

    if (face == 0)      { q =  anchor.x; dq =  delta.x; p = vec2(-anchor.z, -anchor.y); dp = vec2(-delta.z, -delta.y); }
    else if (face == 1) { q = -anchor.x; dq = -delta.x; p = vec2( anchor.z, -anchor.y); dp = vec2( delta.z, -delta.y); }
    else if (face == 2) { q =  anchor.y; dq =  delta.y; p = vec2( anchor.x,  anchor.z); dp = vec2( delta.x,  delta.z); }
    else if (face == 3) { q = -anchor.y; dq = -delta.y; p = vec2( anchor.x, -anchor.z); dp = vec2( delta.x, -delta.z); }
    else if (face == 4) { q =  anchor.z; dq =  delta.z; p = vec2( anchor.x, -anchor.y); dp = vec2( delta.x, -delta.y); }
    else                { q = -anchor.z; dq = -delta.z; p = vec2(-anchor.x, -anchor.y); dp = vec2(-delta.x, -delta.y); }

    return 0.5f * (dp - (p / q) * dq) / (q + dq);
}

CubemapAnchor MakeCubemapAnchor(AnchoredDirection dir, vec2 uvHi, vec2 uvLo, int face)
{
    CubemapAnchor result;
    result.direction = dir.direction;
    result.uvHi = uvHi;
    result.uvLo = uvLo;
    result.face = face;
    result.uvDelta = CubemapUvDelta(dir.anchorHi, dir.delta, face);

    return result;
}

void AnchoredTexelCoord(CubemapAnchor a, float faceSize, out vec2 topLeft, out vec2 frac)
{
    vec2 scaledHi = a.uvHi * faceSize;
    vec2 scaledLo = a.uvLo * faceSize;

    vec2 shifted = scaledHi - 0.5f;
    vec2 integral = floor(shifted);
    vec2 fraction = (shifted - integral) + scaledLo;

    vec2 weight = fraction + a.uvDelta * faceSize;
    vec2 carry = floor(weight);

    topLeft = integral + carry;
    frac = weight - carry;
}

bool CubemapAnchorIsUsable(CubemapAnchor a)
{
    vec2 uv = a.uvHi + a.uvDelta;
    return all(greaterThanEqual(uv, vec2(0.0f))) && all(lessThanEqual(uv, vec2(1.0f)));
}

void ReduceNoiseDomain(in AnchoredDirection dir, float frequency, out ivec3 cell, out vec3 frac)
{
    precise vec3 productHi = dir.anchorHi * frequency;
    precise vec3 residual = fma(dir.anchorHi, vec3(frequency), -productHi);

    vec3 integral = floor(productHi);
    vec3 fraction = (productHi - integral) + (residual + (dir.anchorLo + dir.delta) * frequency);

    vec3 carry = floor(fraction);
    cell = ivec3(integral) + ivec3(carry);
    frac = fraction - carry;
}

void ReduceProjectedDomain(in AnchoredDirection dir, vec3 axis, float frequency, float period, float offset, out float frac)
{
    vec2 anchor = DotSplit(dir.anchorHi, axis);

    vec2 scaled = TwoProduct(anchor.x, frequency);
    float projectionHi = scaled.x;
    float projectionLo = scaled.y + anchor.y * frequency + dot(dir.anchorLo + dir.delta, axis) * frequency;

    vec2 renormalized = TwoSum(projectionHi, projectionLo);
    projectionHi = renormalized.x;
    projectionLo = renormalized.y;

    float sign = (projectionHi < 0.0) ? -1.0 : 1.0;
    projectionHi *= sign;
    projectionLo *= sign;

    float invPeriod = 1.0 / period;
    vec2 scaledPeriod = TwoProduct(projectionHi, invPeriod);

    float integral = floor(scaledPeriod.x);
    float fraction = (scaledPeriod.x - integral) + (scaledPeriod.y + (projectionLo + offset) * invPeriod);

    frac = fraction - floor(fraction);
}

#endif
