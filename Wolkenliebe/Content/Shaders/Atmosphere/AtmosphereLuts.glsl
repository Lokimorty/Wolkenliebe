#ifndef ATMOSPHERE_LUTS_GLSL_INCLUDED
#define ATMOSPHERE_LUTS_GLSL_INCLUDED

#define LUT_RAYMARCHING_ITERATIONS 50

#include "../Common/Shared.glsl"

vec2 GetUVfromCoords(vec2 coords, vec2 dimensions)
{
    coords *= dimensions - vec2(1.0);
    return (coords + vec2(0.5)) / dimensions;
}

// Bruneton, Precomputed Atmospheric Scattering.
void TransmittanceLutUVToPhysicalParams(vec2 coords, float planetRadius, float topRadius,
                                        out float altitude, out float cosZenith)
{
    float maxHeight = sqrt(topRadius * topRadius - planetRadius * planetRadius);

    float radialDistance = maxHeight * coords.y;

    altitude = sqrt(radialDistance * radialDistance + planetRadius * planetRadius);

    float minDistance = topRadius - altitude;
    float maxDistance = radialDistance + maxHeight;

    float rayDistance = minDistance + coords.x * (maxDistance - minDistance);

    cosZenith = rayDistance == 0.0 ? 1.0 : (maxHeight * maxHeight - radialDistance * radialDistance
                                        - rayDistance * rayDistance) / (2.0 * altitude * rayDistance);

    cosZenith = clamp(cosZenith, -1.0, 1.0);
}

vec2 GetTransmittanceLutUV(float planetRadius, float topRadius, float altitude, float cosZenith, vec2 lutDimensions)
{
    float maxHeight = sqrt(topRadius * topRadius - planetRadius * planetRadius);
    float radialDistance = sqrt(max(0.0, altitude * altitude - planetRadius * planetRadius));

    float discriminant = altitude * altitude * (cosZenith * cosZenith - 1.0) + topRadius * topRadius;
    float rayDistance = max(0.0, (-altitude * cosZenith + sqrt(discriminant)));

    float minDistance = topRadius - altitude;
    float maxDistance = radialDistance + maxHeight;

    vec2 coords = vec2((rayDistance - minDistance) / (maxDistance - minDistance), radialDistance / maxHeight);

    return GetUVfromCoords(coords, lutDimensions);
}

vec3 ApplyPlanetSoftShadow(vec3 transmittance, float planetRadius, float altitude, float cosZenith)
{
    float sinHorizonAngle = planetRadius / altitude;
    float cosHorizonAngle = -sqrt(max(1.0 - sinHorizonAngle * sinHorizonAngle, 0.0));

    float sunAngularRadius = 0.01;
    float planetSoftShadow = smoothstep(-sinHorizonAngle * sunAngularRadius, sinHorizonAngle * sunAngularRadius, cosZenith - cosHorizonAngle);

    return transmittance * planetSoftShadow;
}

vec3 GetTransmittanceFromLut(float planetRadius, float bottomRadius, float topRadius, float altitude, float cosZenith, sampler2DArray transmittanceLut, float lutLayer, vec2 lutDimensions)
{
    vec2 transmittanceLutUV = GetTransmittanceLutUV(bottomRadius, topRadius, altitude, cosZenith, lutDimensions);
    vec3 transmittance = textureLod(transmittanceLut, vec3(transmittanceLutUV, lutLayer), 0.0).rgb;
    return ApplyPlanetSoftShadow(transmittance, planetRadius, altitude, cosZenith);
}

vec3 GetTransmittanceFromLut(float planetRadius, float bottomRadius, float topRadius, float altitude, float cosZenith, texture2DArray transmittanceLut, sampler lutSampler, float lutLayer)
{
    vec2 lutDimensions = vec2(textureSize(sampler2DArray(transmittanceLut, lutSampler), 0).xy);
    vec2 transmittanceLutUV = GetTransmittanceLutUV(bottomRadius, topRadius, altitude, cosZenith, lutDimensions);
    vec3 transmittance = textureLod(sampler2DArray(transmittanceLut, lutSampler), vec3(transmittanceLutUV, lutLayer), 0.0).rgb;
    return ApplyPlanetSoftShadow(transmittance, planetRadius, altitude, cosZenith);
}

float GetMaxVisibleVerticalAngleScale(float viewHeight, float topRadius, float horizonToNadirAngle)
{
    float scaleMappedRange = 1.0;

    if (viewHeight > topRadius)
    {
        float atmosphereTopToNadirAngle = asin(topRadius / viewHeight);
        float maxAngle = abs(atmosphereTopToNadirAngle - horizonToNadirAngle);
        scaleMappedRange = maxAngle / (PI * 0.5);
    }

    return scaleMappedRange;
}

vec3 GetViewDirFromAngles(vec3 lightVector, vec3 zenithVector, float viewZenithCosAngle, float lightViewAngle)
{
    vec3 tangent, bitangent;

    vec3 upVector = abs(zenithVector.z) < 0.999 ? vec3(0, 0, 1) : vec3(1, 0, 0);
    tangent = normalize(cross(zenithVector, upVector));
    bitangent = cross(zenithVector, tangent);

    vec3 lightProjection = lightVector - dot(lightVector, zenithVector) * zenithVector;
    float projectionLength = length(lightProjection);

    if (projectionLength > 1e-6)
    {
        tangent = normalize(lightProjection);
        bitangent = cross(zenithVector, tangent);
    }

    float cosTheta = viewZenithCosAngle;
    float sinTheta = sqrt(max(1.0 - cosTheta * cosTheta, 0.0));

    float cosPhi = cos(lightViewAngle);
    float sinPhi = sin(lightViewAngle);

    vec3 zenithComponent     = cosTheta * zenithVector;
    vec3 horizontalComponent = sinTheta * (cosPhi * tangent - sinPhi * bitangent);

    return zenithComponent + horizontalComponent;
}

// Hillaire, A Scalable and Production Ready Sky and Atmosphere Rendering Technique.
vec2 GetAtmosphereLutCoordsFromPhysicalParams(vec3 viewDir, vec3 planetPosition, vec3 sunPosition, float planetRadius,
                                  float topRadius)
{
    vec2 coords = vec2(0.0);

    vec3 zenithVector = -normalize(planetPosition);
    vec3 lightVector = normalize(sunPosition - planetPosition);

    float viewZenithCosAngle = dot(viewDir, zenithVector);
    float viewHeight = length(planetPosition);

    vec3 sidewaysVector = normalize(cross(zenithVector, viewDir));
    vec3 towardsLightVector = normalize(cross(sidewaysVector, zenithVector));

    vec2 projectedLightVector = vec2(dot(lightVector, towardsLightVector), dot(lightVector, sidewaysVector));
    projectedLightVector = normalize(projectedLightVector);

    float angle = atan(projectedLightVector.y, projectedLightVector.x);
    coords.x = angle / PI * 0.5 + 0.5;

    float horizonToNadirAngle = viewHeight > planetRadius ? asin(planetRadius / viewHeight) : 0.5 * PI;
    float horizonToZenithAngle = PI - horizonToNadirAngle;

    float viewToHorizonAngle = horizonToZenithAngle - acos(viewZenithCosAngle);

    bool lookingUp = viewZenithCosAngle >= cos(horizonToZenithAngle);

    float mappedRange = lookingUp ? horizonToZenithAngle : horizonToNadirAngle;

    if (lookingUp)
        mappedRange *= GetMaxVisibleVerticalAngleScale(viewHeight, topRadius, horizonToNadirAngle);

    coords.y = viewToHorizonAngle / mappedRange;

    coords.y = sqrt(abs(coords.y));

    coords.y = lookingUp ? 0.5 - 0.5 * coords.y : 0.5 + 0.5 * coords.y;

    return coords;
}

vec2 GetAtmosphereLutUVFromPhysicalParams(vec3 viewDir, vec3 planetPosition, vec3 sunPosition, float planetRadius,
                                  float topRadius, vec2 lutDimensions)
{
    return GetUVfromCoords(GetAtmosphereLutCoordsFromPhysicalParams(viewDir, planetPosition, sunPosition, planetRadius,
        topRadius), lutDimensions);
}

void GetPhysicalParamsFromAtmosphereLutCoords(vec2 coords, float viewHeight, float planetRadius, float topRadius,
    out float viewZenithCosAngle, out float lightViewAngle)
{
    lightViewAngle = (coords.x * 2.0 - 1.0) * PI;

    float horizonToNadirAngle = viewHeight > planetRadius ? asin(planetRadius / viewHeight) : 0.5 * PI;
    float horizonToZenithAngle = PI - horizonToNadirAngle;

    bool lookingUp = coords.y < 0.5f;
    float mappedRange = lookingUp ? horizonToZenithAngle : horizonToNadirAngle;

    if (lookingUp)
        mappedRange *= GetMaxVisibleVerticalAngleScale(viewHeight, topRadius, horizonToNadirAngle);

    float coord = lookingUp ? 1.0 - 2.0 * coords.y : coords.y * 2.0 - 1.0;
    coord *= coord;

    float viewToHorizonAngle = coord * mappedRange;
    float viewZenithAngle = lookingUp ? horizonToZenithAngle - viewToHorizonAngle : horizonToZenithAngle + viewToHorizonAngle;
    viewZenithCosAngle = cos(viewZenithAngle);
}

void GetSkyColorFromLuts(vec3 worldViewDir, vec3 planetPosition, vec3 sunPosition, float planetRadius,
    float topRadius, sampler2D skyColorRGBTransmittanceRLut, sampler2D skyColorTransmittanceGBLut,
    out vec3 inscatter, out vec3 transmittance)
{
    vec2 skyLutDimensions = textureSize(skyColorRGBTransmittanceRLut, 0);

    vec2 skyLutUV = GetAtmosphereLutUVFromPhysicalParams(worldViewDir, planetPosition, sunPosition, planetRadius,
                                                    topRadius, skyLutDimensions);

    vec4 lut0 = textureLod(skyColorRGBTransmittanceRLut, skyLutUV, 0.0);
    vec2 lut1 = textureLod(skyColorTransmittanceGBLut, skyLutUV, 0.0).rg;

    inscatter = lut0.rgb;
    transmittance = vec3(lut0.a, lut1);
}

void GetSkyColorFromLuts(vec3 worldViewDir, vec3 planetPosition, vec3 sunPosition, float planetRadius,
    float topRadius, texture2D skyColorRGBTransmittanceRLut, texture2D skyColorTransmittanceGBLut, sampler lutSampler,
    out vec3 inscatter, out vec3 transmittance)
{
    vec2 skyLutDimensions = vec2(textureSize(sampler2D(skyColorRGBTransmittanceRLut, lutSampler), 0));

    vec2 skyLutUV = GetAtmosphereLutUVFromPhysicalParams(worldViewDir, planetPosition, sunPosition, planetRadius,
                                                    topRadius, skyLutDimensions);

    vec4 lut0 = textureLod(sampler2D(skyColorRGBTransmittanceRLut, lutSampler), skyLutUV, 0.0);
    vec2 lut1 = textureLod(sampler2D(skyColorTransmittanceGBLut, lutSampler), skyLutUV, 0.0).rg;

    inscatter = lut0.rgb;
    transmittance = vec3(lut0.a, lut1);
}

float GetPrefilteredSkyLutSlice(float roughness, int roughnessLevels)
{
    return clamp(roughness, 0.0, 1.0) * float(roughnessLevels) - 1.0;
}

float GetPrefilteredSkyBrightness(vec3 radiance)
{
    return radiance.r + radiance.g + radiance.b;
}

vec3 SamplePrefilteredSkyLutAboveHorizon(vec3 worldViewDir, float slice, vec3 planetPosition, vec3 sunPosition,
    float planetRadius, float topRadius, sampler3D prefilteredSkyLut)
{
    vec3 lutDimensions = vec3(textureSize(prefilteredSkyLut, 0));

    vec2 lutUV = GetAtmosphereLutUVFromPhysicalParams(worldViewDir, planetPosition, sunPosition, planetRadius,
                                                 topRadius, lutDimensions.xy);

    vec4 filtered = textureLod(prefilteredSkyLut, vec3(lutUV, (slice + 0.5) / lutDimensions.z), 0.0);

    return filtered.rgb * (filtered.a / max(GetPrefilteredSkyBrightness(filtered.rgb), 1e-6));
}

void SampleAerialPerspectiveBicubic(sampler3D lutA, sampler3D lutB, vec3 lutDimensions, vec3 texCoords, vec2 yClamp,
    out vec3 inscatter, out vec3 transmittance)
{
    vec2 texSize = lutDimensions.xy;
    vec2 invTexSize = 1.0 / texSize;

    texCoords.xy = texCoords.xy * texSize - 0.5;

    vec2 fxy = fract(texCoords.xy);
    texCoords.xy -= fxy;

    vec4 xcubic = Cubic(fxy.x);
    vec4 ycubic = Cubic(fxy.y);

    vec4 c = texCoords.xxyy + vec2 (-0.5, +1.5).xyxy;

    vec4 s = vec4(xcubic.xz + xcubic.yw, ycubic.xz + ycubic.yw);
    vec4 offset = c + vec4 (xcubic.yw, ycubic.yw) / s;

    offset *= invTexSize.xxyy;

    offset.zw = clamp(offset.zw, yClamp.xx, yClamp.yy);

    vec4 sampleA0 = textureLod(lutA, vec3(offset.xz, texCoords.z), 0);
    vec4 sampleA1 = textureLod(lutA, vec3(offset.yz, texCoords.z), 0);
    vec4 sampleA2 = textureLod(lutA, vec3(offset.xw, texCoords.z), 0);
    vec4 sampleA3 = textureLod(lutA, vec3(offset.yw, texCoords.z), 0);

    vec2 sampleB0 = textureLod(lutB, vec3(offset.xz, texCoords.z), 0).rg;
    vec2 sampleB1 = textureLod(lutB, vec3(offset.yz, texCoords.z), 0).rg;
    vec2 sampleB2 = textureLod(lutB, vec3(offset.xw, texCoords.z), 0).rg;
    vec2 sampleB3 = textureLod(lutB, vec3(offset.yw, texCoords.z), 0).rg;

    float sx = s.x / (s.x + s.y);
    float sy = s.z / (s.z + s.w);

    vec4 sampleA = mix(mix(sampleA3, sampleA2, sx), mix(sampleA1, sampleA0, sx), sy);
    vec2 sampleB = mix(mix(sampleB3, sampleB2, sx), mix(sampleB1, sampleB0, sx), sy);

    inscatter = sampleA.rgb;
    transmittance = vec3(sampleA.w, sampleB.rg);

    if (any(isnan(inscatter)))
        inscatter = vec3(0.0);

    if (any(isnan(transmittance)))
        transmittance = vec3(1.0);
}

void GetAerialPerspectiveColorFromLuts(vec3 worldViewDir, float inAtmosphereDistanceToTarget,
    vec3 planetPosition, vec3 sunPosition, float planetRadius, float topRadius,
    vec2 planetIntersections, vec2 atmosphereIntersections, float startDistance, sampler2D aerialRangeLut,
    sampler3D aerialPerspectiveColorRGBTransmittanceRLut, sampler3D aerialPerspectiveTransmittanceGBLut,
    out vec3 inscatter, out vec3 transmittance)
{
    vec3 aerialPerspectiveLutDimensions = textureSize(aerialPerspectiveColorRGBTransmittanceRLut, 0);

    float lutRange = planetIntersections.x <= 0.0 ? atmosphereIntersections.y - max(atmosphereIntersections.x, 0.0):
                                    min(atmosphereIntersections.y, planetIntersections.x) - startDistance;

    float viewHeight = length(planetPosition);

    vec2 aerialPerspectiveLutUV = GetAtmosphereLutUVFromPhysicalParams(worldViewDir, planetPosition,
        sunPosition, planetRadius, topRadius, aerialPerspectiveLutDimensions.xy);

    float yTexelSize = 1.0 / aerialPerspectiveLutDimensions.y;

    bool horizonDiscontinuity = abs(aerialPerspectiveLutUV.y - 0.5) < yTexelSize;
    vec2 yClamp = aerialPerspectiveLutUV.y < 0.5 ? vec2(0.0, 0.5 - 0.5 * yTexelSize) : vec2(0.5 + 0.5 * yTexelSize, 1.0);

    bool lowHeight = viewHeight - planetRadius < 10.0;

    if (horizonDiscontinuity || lowHeight)
    {
        if (horizonDiscontinuity)
        {
            aerialPerspectiveLutUV.y = aerialPerspectiveLutUV.y < 0.5 ? 0.5 - yTexelSize : 0.5 + yTexelSize;
        }

        lutRange = textureLod(aerialRangeLut, aerialPerspectiveLutUV, 0.0).r;
    }

    float zComponent = inAtmosphereDistanceToTarget / lutRange;

    if (viewHeight < topRadius)
    {
        zComponent = sqrt(zComponent);
    }

    float zTexelSize = 1.0 / aerialPerspectiveLutDimensions.z;

    float zUV = zComponent - 0.5 * zTexelSize;

    SampleAerialPerspectiveBicubic(aerialPerspectiveColorRGBTransmittanceRLut, aerialPerspectiveTransmittanceGBLut,
        aerialPerspectiveLutDimensions, vec3(aerialPerspectiveLutUV, zUV), yClamp, inscatter, transmittance);

    if (zComponent < zTexelSize)
    {
        inscatter = mix(vec3(0.0), inscatter, zComponent / zTexelSize);
        transmittance = mix(vec3(1.0), transmittance, zComponent / zTexelSize);
    }
}

void GetAerialPerspectiveForObjectInAtmosphere(
    vec3 worldPosition,
    vec3 worldViewDir,
    vec3 planetPosition,
    vec3 sunPosition,
    float topRadius,
    float bottomRadius,
    float planetRadius,
    vec3 sunColor,
    sampler2D aerialRangeLut,
    sampler3D aerialPerspectiveColorRGBTransmittanceRLut,
    sampler3D aerialPerspectiveTransmittanceGBLut,
    sampler2DArray transmittanceLut,
    float lutLayer,
    out vec3 inscatter,
    out vec3 eyeToObjectTransmittance,
    out vec3 sunToObjectTransmittance
)
{
    vec2 atmosphereIntersections = RaySphereIntersection(planetPosition, topRadius, vec3(0.0), worldViewDir);
    vec2 planetIntersections = RaySphereIntersection(planetPosition, bottomRadius, vec3(0.0), worldViewDir);

    float startDistance = max(atmosphereIntersections.x, 0.0f);
    float inAtmosphereDistance = length(worldPosition) - startDistance;

    inscatter = vec3(0.0); eyeToObjectTransmittance = vec3(1.0); sunToObjectTransmittance = vec3(1.0);

    GetAerialPerspectiveColorFromLuts(worldViewDir, inAtmosphereDistance, planetPosition, sunPosition,
    bottomRadius, topRadius, planetIntersections, atmosphereIntersections, startDistance,
        aerialRangeLut, aerialPerspectiveColorRGBTransmittanceRLut, aerialPerspectiveTransmittanceGBLut,
        inscatter, eyeToObjectTransmittance);

    inscatter *= sunColor;

    vec3 cloudZenithDirection = normalize(worldPosition - planetPosition);
    float targetDistanceFromPlanetCenter = length(worldPosition - planetPosition);
    vec3 directionToSun = normalize(sunPosition - planetPosition);

    vec2 transmittanceLutDimensions = textureSize(transmittanceLut, 0).xy;

    sunToObjectTransmittance = GetTransmittanceFromLut(planetRadius, bottomRadius, topRadius, targetDistanceFromPlanetCenter,
        dot(cloudZenithDirection, directionToSun), transmittanceLut, lutLayer, transmittanceLutDimensions);
}

void GetPhysicalParametersFromMultiScatteringLutCoords(vec2 coords, float planetRadius, float topRadius,
                                                       out float distanceToPlanetCenter, out float sunCosZenith)
{
    float altitude = coords.y * (topRadius - planetRadius);
    distanceToPlanetCenter = planetRadius + max(altitude, 1f);
    sunCosZenith = coords.x * 2.0 - 1.0;
}

vec2 GetMultiScatteringLutCoordsFromPhysicalParameters(float sunCosZenith, float seaLevelAltitude,
                                                       float planetRadius, float topRadius)
{
    return vec2(sunCosZenith * 0.5 + 0.5, seaLevelAltitude / (topRadius - planetRadius));
}

vec2 GetAmbientLutCoords(vec3 worldPosition, vec3 planetPosition, vec3 directionToSun, float bottomRadius, float topRadius)
{
    vec3 planetRelativePosition = worldPosition - planetPosition;
    float distanceFromPlanet = length(planetRelativePosition);
    float seaLevelAltitude = distanceFromPlanet - bottomRadius;
    seaLevelAltitude = max(seaLevelAltitude, 0.0);

    vec3 zenithDirection = planetRelativePosition / distanceFromPlanet;
    float sunCosZenith = dot(zenithDirection, directionToSun);

    return GetMultiScatteringLutCoordsFromPhysicalParameters(sunCosZenith, seaLevelAltitude, bottomRadius, topRadius);
}

vec3 GetAmbient(vec3 worldPosition, vec3 planetPosition, vec3 directionToSun, float bottomRadius, float topRadius,
    sampler2DArray ambientLut, float lutLayer)
{
    vec2 multipleScatteringLutCoords = GetAmbientLutCoords(worldPosition, planetPosition, directionToSun, bottomRadius, topRadius);
    return textureLod(ambientLut, vec3(multipleScatteringLutCoords, lutLayer), 0.0).rgb;
}

vec3 GetAmbient(vec3 worldPosition, vec3 planetPosition, vec3 directionToSun, float bottomRadius, float topRadius,
    texture2DArray ambientLut, sampler lutSampler, float lutLayer)
{
    vec2 multipleScatteringLutCoords = GetAmbientLutCoords(worldPosition, planetPosition, directionToSun, bottomRadius, topRadius);
    return textureLod(sampler2DArray(ambientLut, lutSampler), vec3(multipleScatteringLutCoords, lutLayer), 0.0).rgb;
}

#endif
