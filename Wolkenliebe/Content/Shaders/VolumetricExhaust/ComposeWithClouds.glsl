// Tom Duff, Deep Compositing Using Lie Algebras, 2017.

#ifndef COMPOSE_WITH_CLOUDS_GLSL_INCLUDED
#define COMPOSE_WITH_CLOUDS_GLSL_INCLUDED

vec4 LogOperator(vec3 color, float transmittance)
{
    float p = log(transmittance);
    float opacity = 1.0 - transmittance;
    vec3 q = opacity < 1e-5 ? color : -color * p / opacity;
    return vec4(q, p);
}

void ExpOperator(vec4 algebra, out vec3 color, out float transmittance)
{
    transmittance = exp(algebra.w);
    color = abs(algebra.w) < 1e-5 ? algebra.rgb : algebra.rgb * (transmittance - 1.0) / algebra.w;
}

void OverOperator(vec4 algebra, inout vec3 color, inout float transmittance)
{
    vec3 piececolor; float pieceTransmittance;
    ExpOperator(algebra, piececolor, pieceTransmittance);
    color += transmittance * piececolor;
    transmittance *= pieceTransmittance;
}

vec3 CompositeHomogeneousIntervals(vec3 colorA, float transmittanceA, float startA, float endA,
    vec3 colorB, float transmittanceB, float startB, float endB)
{
    vec4 algebraA = LogOperator(colorA, transmittanceA);
    vec4 algebraB = LogOperator(colorB, transmittanceB);
    vec4 perMetreA = algebraA / (endA - startA);
    vec4 perMetreB = algebraB / (endB - startB);

    vec3 color = vec3(0.0);
    float transmittance = 1.0;
    float overlapStart = max(startA, startB);
    float overlapEnd = min(endA, endB);

    if (overlapEnd > overlapStart)
    {
        OverOperator(startA < startB ? perMetreA * (overlapStart - startA) : perMetreB * (overlapStart - startB),
            color, transmittance);
        OverOperator((perMetreA + perMetreB) * (overlapEnd - overlapStart), color, transmittance);
        OverOperator(endA > endB ? perMetreA * (endA - overlapEnd) : perMetreB * (endB - overlapEnd),
            color, transmittance);
    }
    else if (endB <= startA)
    {
        OverOperator(algebraB, color, transmittance);
        OverOperator(algebraA, color, transmittance);
    }
    else
    {
        OverOperator(algebraA, color, transmittance);
        OverOperator(algebraB, color, transmittance);
    }

    return color;
}

void ComposeExhaustWithVolumetrics(vec4 cloudColorAndTransmittance, float cloudDistance, float cloudAverageDensity,
    float exhaustStart, float exhaustEnd, float exhaustTransmittance, inout vec3 exhaustInscatter)
{
    if (cloudColorAndTransmittance.a == 1.0)
        return;

    float cloudTransmittance = max(cloudColorAndTransmittance.a, 1e-5);
    float cloudOpacity = 1.0 - cloudTransmittance;

    float opticalDepth = -log(cloudTransmittance);

    float minThickness = 1.0;
    float maxThickness = 2000.0;
    float cloudDensity = clamp(cloudAverageDensity, opticalDepth / maxThickness, opticalDepth / minThickness);
    float cloudThickness = opticalDepth / cloudDensity;

    float averageDistanceIntoCloud = (1.0 - (1.0 + opticalDepth) * cloudTransmittance) / (cloudDensity * cloudOpacity);
    float cloudStart = cloudDistance - averageDistanceIntoCloud;
    float cloudEnd = cloudStart + cloudThickness;
    exhaustEnd = max(exhaustEnd, exhaustStart + 1e-2);

    vec3 color = CompositeHomogeneousIntervals(cloudColorAndTransmittance.rgb, cloudTransmittance, cloudStart, cloudEnd,
        exhaustInscatter, max(exhaustTransmittance, 1e-5), exhaustStart, exhaustEnd);

    exhaustInscatter = color - cloudColorAndTransmittance.rgb * exhaustTransmittance;
}

#endif
