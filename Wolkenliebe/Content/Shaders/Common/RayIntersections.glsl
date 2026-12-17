#ifndef RAY_INTERSECTIONS_GLSL_INCLUDED
#define RAY_INTERSECTIONS_GLSL_INCLUDED

vec2 RaySphereIntersection(vec3 sphereCenter, float sphereRadius, vec3 rayOrigin, vec3 rayDir)
{
    vec3 rayToSphere = sphereCenter - rayOrigin;

    float b = dot(rayDir, rayToSphere);
    vec3 remedyTerm = rayToSphere - b * rayDir;
    float discriminant = sphereRadius * sphereRadius - dot(remedyTerm, remedyTerm);

    if (discriminant < 0.0f)
    {
        return vec2(-1.0f);
    }

    float squareRoot = sqrt(discriminant);

    if (squareRoot == 0.0)
        return vec2(b);
    float q = b < 0.0 ? b - squareRoot : b + squareRoot;
    float lengthSquared = dot(rayToSphere, rayToSphere);
    float c = lengthSquared - sphereRadius * sphereRadius;

    vec2 roots = vec2(q, c / q);

    return vec2(min(roots.x, roots.y), max(roots.x, roots.y));
}

// Inigo Quilez, MIT license. https://iquilezles.org/articles/intersectors/
vec2 RayInfiniteCylinderIntersection(vec3 rayOrigin, vec3 rayDirection, vec3 cylinderBase,
    vec3 cylinderAxis, float cylinderRadius)
{
    vec3  originToBase = rayOrigin - cylinderBase;
    float axisDotDirection = dot(cylinderAxis, rayDirection);
    float axisDotOrigin = dot(cylinderAxis, originToBase);

    float quadraticA = dot(rayDirection, rayDirection) - axisDotDirection * axisDotDirection;
    float quadraticB = dot(originToBase, rayDirection) - axisDotOrigin * axisDotDirection;
    float quadraticC = dot(originToBase, originToBase) - axisDotOrigin * axisDotOrigin - cylinderRadius * cylinderRadius;

    float discriminant = quadraticB * quadraticB - quadraticA * quadraticC;
    if(discriminant < 0.0)
        return vec2(-1.0);

    discriminant = sqrt(discriminant);
    return vec2(-quadraticB - discriminant, -quadraticB + discriminant) / quadraticA;
}

float RayPlaneIntersection(vec3 rayOrigin, vec3 rayDirection, vec3 planeOrigin, vec3 planeNormal)
{
    float denominator = dot(planeNormal, rayDirection);

    if (abs(denominator) > 1e-10)
    {
        return dot(planeOrigin - rayOrigin, planeNormal) / denominator;
    }

    return -1.0;
}

float DistanceToline(vec3 point, vec3 axis, vec3 pointOnLine)
{
    vec3 lineToPoint = point - pointOnLine;
    return length(lineToPoint - dot(lineToPoint, axis) * axis);
}

float DistanceToPlane(vec3 point, vec3 normal, vec3 pointOnPlane)
{
    vec3 planeToPoint = point - pointOnPlane;
    return abs(dot(planeToPoint, normal));
}

vec2 RayCappedCylinderIntersection(vec3 rayOrigin, vec3 rayDirection, vec3 center, float height, vec3 axis,
    float radius, vec3 topPlanePoint, vec3 bottomPlanePoint)
{
    float topPlaneIntersect    = RayPlaneIntersection(rayOrigin, rayDirection, topPlanePoint, axis);
    float bottomPlaneIntersect = RayPlaneIntersection(rayOrigin, rayDirection, bottomPlanePoint, axis);

    vec2 capIntersects = vec2(bottomPlaneIntersect, topPlaneIntersect);
    capIntersects = topPlaneIntersect > bottomPlaneIntersect ? capIntersects : capIntersects.yx;

    if (capIntersects.y > 0.0)
    {
        vec3 capEntryPoint = rayOrigin + rayDirection * capIntersects.x;
        vec3 capExitPoint  = rayOrigin + rayDirection * capIntersects.y;

        capIntersects.x = capIntersects.x > 0.0 && DistanceToline(capEntryPoint, axis, center) <= radius ? capIntersects.x : -1.0;
        capIntersects.y = DistanceToline(capExitPoint, axis, center) <= radius ? capIntersects.y : -1.0;

        if (capIntersects.x > -1.0 && capIntersects.y > -1.0)
        return capIntersects;
    }

    vec2 cylinderIntersects = RayInfiniteCylinderIntersection(rayOrigin, rayDirection, center, axis, radius);
    cylinderIntersects = cylinderIntersects.y > cylinderIntersects.x ? cylinderIntersects : cylinderIntersects.yx;

    if (cylinderIntersects.y > -1.0)
    {
        vec3 cylinderEntryPoint = rayOrigin + rayDirection * cylinderIntersects.x;
        vec3 cylinderExitPoint  = rayOrigin + rayDirection * cylinderIntersects.y;

        cylinderIntersects.x = cylinderIntersects.x > -1.0 && DistanceToPlane(cylinderEntryPoint, axis, center) <= 0.5 * height ? cylinderIntersects.x : -1.0;
        cylinderIntersects.y = DistanceToPlane(cylinderExitPoint, axis, center) <= 0.5 * height ? cylinderIntersects.y : -1.0;
    }

    vec2 result;
    result.x = capIntersects.x > -1.0 && cylinderIntersects.x > -1.0 ? min(capIntersects.x, cylinderIntersects.x) : max(capIntersects.x, cylinderIntersects.x);
    result.y = capIntersects.y > -1.0 && cylinderIntersects.y > -1.0 ? min(capIntersects.y, cylinderIntersects.y) : max(capIntersects.y, cylinderIntersects.y);

    return result;
}

// Capped cone intersection by Inigo Quilez, MIT license.
vec2 RayCappedConeIntersection(vec3 rayOrigin, vec3 rayDir, vec3 coneStartPoint, vec3 coneEndPoint,
    float startRadius, float endRadius)
{
    vec3 coneAxis = coneEndPoint - coneStartPoint;
    float coneHeight = length(coneAxis);
    vec3 axisDirection = coneAxis / coneHeight;
    float radiusChange = endRadius - startRadius;
    float radiusSlope = radiusChange / coneHeight;

    vec3 originToBase = rayOrigin - coneStartPoint;
    float originProjection = dot(originToBase, axisDirection);
    float directionProjection = dot(rayDir, axisDirection);

    vec2 intersectionDistances = vec2(1e20, -1e20);

    float bottomIntersectionDistance = -originProjection / directionProjection;
    vec3 bottomIntersectionPoint = rayOrigin + bottomIntersectionDistance * rayDir;

    if (dot(bottomIntersectionPoint - coneStartPoint, bottomIntersectionPoint - coneStartPoint) <= startRadius * startRadius)
    {
        intersectionDistances.x = min(intersectionDistances.x, bottomIntersectionDistance);
        intersectionDistances.y = max(intersectionDistances.y, bottomIntersectionDistance);
    }

    float topIntersectionDistance = (coneHeight - originProjection) / directionProjection;
    vec3 topIntersectionPoint = rayOrigin + topIntersectionDistance * rayDir;
    if (dot(topIntersectionPoint - coneEndPoint, topIntersectionPoint - coneEndPoint) <= endRadius * endRadius)
    {
        intersectionDistances.x = min(intersectionDistances.x, topIntersectionDistance);
        intersectionDistances.y = max(intersectionDistances.y, topIntersectionDistance);
    }

    vec3 coneVertex = coneStartPoint - axisDirection * (startRadius / radiusSlope);
    vec3 vertexToRayOrigin = rayOrigin - coneVertex;

    float distanceAlongAxis = dot(vertexToRayOrigin, axisDirection);
    vec3 radialOriginOffset = vertexToRayOrigin - distanceAlongAxis * axisDirection;

    float rayDirAlongAxis = directionProjection;
    vec3 radialDirOffset = rayDir - rayDirAlongAxis * axisDirection;

    float slopeSquared = radiusSlope * radiusSlope;
    float a = dot(radialDirOffset, radialDirOffset) - slopeSquared * (rayDirAlongAxis * rayDirAlongAxis);
    float b = 2.0 * (dot(radialDirOffset, radialOriginOffset) - slopeSquared * (rayDirAlongAxis * distanceAlongAxis));
    float c = dot(radialOriginOffset, radialOriginOffset) - slopeSquared * (distanceAlongAxis * distanceAlongAxis);

    float discriminant = b * b - 4.0 * a * c;
    if (discriminant >= 0.0)
    {
        discriminant = sqrt(discriminant);
        float divisor = 1.0 / (2.0 * a);

        float t0 = (-b - discriminant) * divisor;
        float t1 = (-b + discriminant) * divisor;

        float y0 = originProjection + t0 * directionProjection;
        if (y0 >= 0.0 && y0 <= coneHeight)
        {
            intersectionDistances.x = min(intersectionDistances.x, t0);
            intersectionDistances.y = max(intersectionDistances.y, t0);
        }

        float y1 = originProjection + t1 * directionProjection;
        if (y1 >= 0.0 && y1 <= coneHeight)
        {
            intersectionDistances.x = min(intersectionDistances.x, t1);
            intersectionDistances.y = max(intersectionDistances.y, t1);
        }
    }

    if (intersectionDistances.y < intersectionDistances.x)
    {
        return -1.0.xx;
    }

    return intersectionDistances;
}

#endif
