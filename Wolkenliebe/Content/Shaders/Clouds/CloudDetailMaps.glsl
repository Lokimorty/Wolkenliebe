#ifndef CLOUD_DETAIL_MAPS_GLSL_INCLUDED
#define CLOUD_DETAIL_MAPS_GLSL_INCLUDED

#define DETAIL_MAP_EROSION_MAX_DEPTH 0.6

vec2 GetTilingGridUV(vec3 planetRelativePosition, float cloudRadius, DetailMapFrame detailMapFrame, float invScale)
{
    vec3 frameRelativePosition = planetRelativePosition - detailMapFrame.origin.xyz;

    vec2 projectedPosition = vec2(dot(frameRelativePosition, detailMapFrame.tangent.xyz),
                                  dot(frameRelativePosition, detailMapFrame.bitangent.xyz));

    float sinTheta = length(cross(detailMapFrame.normal.xyz, normalize(planetRelativePosition)));
    float arcAngle = asin(clamp(sinTheta, 0.0, 1.0));

    float arcLength = cloudRadius * arcAngle;
    projectedPosition = normalize(projectedPosition) * arcLength;

    projectedPosition *= invScale;
    projectedPosition += detailMapFrame.UVOffset.xy;

    return projectedPosition;
}

#endif
