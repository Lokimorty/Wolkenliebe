#include "Global.glsl"
#include "Shared.glsl"

const float RADIUS_FACTOR = 0.999;
const float SELF_SHADOW_RADIUS_FACTOR = 1.1;

float applyCelestialShadow(vec3 worldPosition, vec4 sunPosition, int i)
{
    vec3 bodyPos = global.celestial.bodies[i].xyz;
    float bodyRadius = global.celestial.bodies[i].w * RADIUS_FACTOR;

    vec3 toBody = bodyPos - worldPosition;
    float toBodyDistSq = dot(toBody, toBody);

    if (toBodyDistSq <= EPSILON)
        return 1.0;

    #ifdef CELESTIAL_SHADOWS_DISABLE_SELF_SHADOWING
        float minSelfShadow = SELF_SHADOW_RADIUS_FACTOR * bodyRadius;
        if (toBodyDistSq <= minSelfShadow * minSelfShadow)
            return 1.0;
    #endif

    vec3  toSun   = sunPosition.xyz - worldPosition;
    float toSunDistSq = dot(toSun, toSun);

    if(toBodyDistSq >= toSunDistSq)
        return 1.0;

    float toBodyDist = sqrt(toBodyDistSq);
    float toSunDist = sqrt(toSunDistSq);
    float invBodyDist = 1.0 / toBodyDist;
    float invSunDist = 1.0 / toSunDist;

    float thetaBody = asin(clamp(bodyRadius * invBodyDist, -1.0, 1.0));
    float thetaSun = asin(clamp(sunPosition.w * invSunDist , -1.0, 1.0));

    float sumR  = thetaBody + thetaSun;
    float diffR = abs(thetaBody - thetaSun);

    float thetaSep = acos(clamp(dot(toBody * invBodyDist, toSun * invSunDist), -1.0, 1.0));

    if (thetaSep >= sumR)
        return 1.0;

    if (thetaSep <= diffR)
        return 0.0;

    float t = clamp((thetaSep - diffR) / (sumR - diffR), 0.0, 1.0);
    return smoothstep(0.0, 1.0, t);
}

float applyCelestialShadowOld(vec3 worldPosition, vec3 sunPosition, int i)
{
    float shadowFactor = 1.0;
    vec3 bodyPos = global.celestial.bodies[i].xyz;
    float bodyRadius = global.celestial.bodies[i].w * RADIUS_FACTOR;

    vec3 fragToBody = bodyPos - worldPosition;
    vec3 bodyToSunVec = sunPosition - bodyPos;

    float dotVal = dot(bodyToSunVec, fragToBody);
    float fragToBodySq = dot(fragToBody, fragToBody);
    float bodyToSunSq = dot(bodyToSunVec, bodyToSunVec);

    if (dotVal < 0.0 || fragToBodySq > bodyToSunSq)
        return shadowFactor;

#ifdef CELESTIAL_SHADOWS_DISABLE_SELF_SHADOWING
    if (length(fragToBody) <= SELF_SHADOW_RADIUS_FACTOR *  bodyRadius)
        return shadowFactor;
#endif

    float fragToBodyDist = sqrt(fragToBodySq);
    float bodyToSunDist = sqrt(bodyToSunSq);

    vec3 toBody = fragToBody / fragToBodyDist;
    vec3 toSun = bodyToSunVec / bodyToSunDist;
    float sinAngle = length(cross(toSun, toBody));
    float angleToFragment = asin(clamp(sinAngle, 0.0, 1.0));

    float denom = max(fragToBodyDist - bodyRadius, EPSILON);
    float projectedShadowRadius = bodyRadius * (fragToBodyDist / denom);
    float shadowThreshold = atan(projectedShadowRadius / (fragToBodyDist + EPSILON));

    if (angleToFragment < shadowThreshold)
    {
        float blend = smoothstep(shadowThreshold * 0.8, shadowThreshold, angleToFragment);
        shadowFactor = blend * blend;
    }
    return shadowFactor;
}

float getCelestialShadow(vec3 worldPosition, vec4 sunPosition)
{
    float shadowFactor = 1.0;

    for (int i = 0; i < global.celestial.bodyCount; i++)
    {
        shadowFactor *= applyCelestialShadow(worldPosition, sunPosition, i);
        if (shadowFactor <= EPSILON)
            break;
    }

    return shadowFactor;
}

float getSelfCelestialShadow(vec3 worldPosition, vec4 sunPosition, vec3 inNormal, int myCelestialIndex)
{
    float shadowFactor = 1.0;
    if (myCelestialIndex < 0 || myCelestialIndex >= global.celestial.bodyCount)
        return getCelestialShadow(worldPosition, sunPosition);

    vec3 bodyPos    = global.celestial.bodies[myCelestialIndex].xyz;
    float bodyRadius = global.celestial.bodies[myCelestialIndex].w;

    vec3 fragToBody   = bodyPos - worldPosition;
    vec3 bodyToSunVec = sunPosition.xyz - bodyPos;

    float dotVal       = dot(bodyToSunVec, fragToBody);
    float fragToBodySq = dot(fragToBody, fragToBody);
    float bodyToSunSq  = dot(bodyToSunVec, bodyToSunVec);

    if (fragToBodySq < bodyToSunSq)
    {
        vec3 sunDir = normalize(sunPosition.xyz - bodyPos);
        float NdotL = dot(inNormal, sunDir)+ 0.2;

        float gradientThreshold = 0.2;
        float selfShadow = smoothstep(0.0, gradientThreshold, NdotL);
        shadowFactor *= selfShadow;
    }

    for (int i = 0; i < global.celestial.bodyCount; i++)
    {
        shadowFactor *= applyCelestialShadow(worldPosition, sunPosition, i);
        if (shadowFactor <= EPSILON)
            break;
    }

    return shadowFactor;
}

vec2 GetShadowVolumeIntersectionsForEclipseCaster(vec3 worldViewDir, vec3 receivingPlanetPosition, int casterIndex)
{
    float casterRadius = global.celestial.bodies[casterIndex].w;
    vec3 casterPosition = global.celestial.bodies[casterIndex].xyz;

    vec3 lightToCaster = casterPosition - global.lighting.sunPosition.xyz;
    vec3 casterToCurrentPlanet = receivingPlanetPosition - casterPosition;

    float dotVal = dot(lightToCaster, casterToCurrentPlanet);

    if (dotVal < 0.0 || length(casterToCurrentPlanet) < 1e-9)
        return vec2(-1.0);

    float distanceToCaster = length(lightToCaster);
    vec3 coneAxis = lightToCaster / distanceToCaster;

    float approximateConeBaseRadius = casterRadius * max(1.1, (distanceToCaster + length(casterToCurrentPlanet)) / distanceToCaster);
    return RayInfiniteCylinderIntersection(vec3(0.0), worldViewDir, casterPosition, coneAxis, approximateConeBaseRadius);
}
