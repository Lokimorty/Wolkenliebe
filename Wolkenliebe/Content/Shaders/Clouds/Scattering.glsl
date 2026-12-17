#ifndef NEURAL_CLOUDS_SCATTERING
#define NEURAL_CLOUDS_SCATTERING

#include "NeuralCloudCommon.glsl"
#include "NeuralCloudAmbient.glsl"
#include "Inference.glsl"

float OverlyingDepth(vec3 point, vec3 planet, vec3 sun, float outer)
{
    vec3 top = point + sun * RaySphereIntersection(planet, outer, point, sun).y;
    float climb = 400.0 / max(dot(sun, normalize(top - planet)), 0.2);
    return max(SliceDepth(top + sun * climb, planet), 0.0);
}

float WaterColumn(vec3 point, vec3 planet, float above)
{
    return NEURAL_CLOUD_WATER_DENSITY * max(SliceDepth(point, planet) - above, 0.0);
}

float WaterDepth(vec3 point, vec3 planet, float above)
{
    return log(1.0 + WaterColumn(point, planet, above));
}

vec3 LevelDirection(vec3 up, vec3 sun)
{
    vec3 axis = sun - dot(sun, up) * up;
    if (dot(axis, axis) > 1e-6)
        return normalize(axis);
    vec3 pole = abs(up.z) > 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 0.0, 1.0);
    return normalize(cross(up, pole));
}

float VerticalMass(Stencil s, float height)
{
    if (height < 0.0 || height > 1.0)
        return 0.0;
    return max(0.0, s.coverage + GetVerticalProfile(height, s.classification).x - 1.0);
}

vec2 TileDirection(vec3 direction)
{
    DetailMapFrame frame = uboCloudLayerDynamicData.detailMapFrame;
    vec3 offset = mat3(uboCloudLayerDynamicData.worldToCloud) * direction;
    return vec2(dot(frame.tangent.xyz, offset), dot(frame.bitangent.xyz, offset));
}

vec2 Profile(Column column, float height)
{
    if (height <= 0.0 || height >= 1.0)
        return vec2(0.0);
    vec2 vertical = GetVerticalProfile(height, column.kind);
    return vec2(column.coverage + vertical.x - 1.0, vertical.y);
}

float LocalMass(Stencil s, vec2 shift)
{
    return Profile(WaterColumnAt(s.weather, shift), s.height).x;
}

float WaterInPatch(Tile tile, vec2 profile, vec2 medium, vec3 offset, float radius)
{
    if (profile.x <= 0.0 || profile.y <= 0.0)
        return 0.0;

    float peak = NEURAL_CLOUD_WATER_DENSITY * medium.x * profile.y;
    float spread = 0.13 * radius / (radius + 93.0);
    float width = max(1e-5, 1.0 - medium.y);
    if (profile.x - CLOUD_EROSION_MAX_DEPTH >= 1.001 * (width + spread))
        return peak;

    float scale = uboCloudLayer.minInvNoiseScale;
    float footprint = radius * scale * float(textureSize(noiseTexture, 0).x);
    float mip = log2(max(1.0, footprint));
    vec3 shift = mat3(uboCloudLayerDynamicData.worldToCloud) * offset * scale;
    float noise = ConeNoise(tile, noiseTexture, shift, mip);
    float margin = profile.x - CLOUD_EROSION_MAX_DEPTH * (1.0 - noise);
    vec2 edges = vec2(margin, margin - width);
    vec2 rising = clamp(edges + spread, vec2(0.0), vec2(2.0 * spread));
    vec2 area = rising * rising / (4.0 * spread) + max(vec2(0.0), edges - spread);
    return peak * clamp((area.x - area.y) / width, 0.0, 1.0);
}

float Interception(float center, float water)
{
    float depth = 0.2368416 * (62.0 * center + 240.0 * water);
    return depth / (1.0 + depth);
}

float Reflected(Stencil s, float chance, float water, Column next, vec3 delta, float height,
    vec3 point, vec3 planet, vec3 sun, float above)
{
    if (chance <= 0.0)
        return 0.0;
    vec2 profile = Profile(next, height);
    float alongSun = WaterInPatch(s.tile, profile, WaterProperties(next.kind), delta + 232.0 * sun, 162.0);
    float beyond = WaterColumn(point + delta + 395.0 * sun, planet, above);
    float depth = 110.0 * water + 285.0 * alongSun + beyond;
    return chance / (1.0 + 0.1776312 * depth);
}

float AmbientMass(vec3 point, vec3 planet)
{
    vec3 uv = GetShadowVolumeUV(point, planet, uboShadowVolume.bottomVolumeRadius,
        uboShadowVolume.topVolumeRadius, uboShadowVolume.volumeOrigin.xyz, mat3(uboShadowVolume.worldToVolume));
    return SHADOW_VOLUME_DENSITY_STORAGE_SCALE * textureLod(ambientVolume, uv, 0.0).r;
}

Light WaterLight(vec3 point, vec3 planet, vec3 view, vec3 sun, float inner, float outer,
    float incoming, float above, float veil, float reach, Stencil s, vec2 properties, float phase, float density, float aerial)
{
    float thickness = outer - inner;
    vec3 up = normalize(point - planet);
    vec3 along = LevelDirection(up, sun);
    vec3 side = cross(up, along);
    float handedness = dot(view, side);

    WaterInputs p;
    p.viewSun = dot(view, sun);
    p.sunUp = dot(sun, up);
    p.viewUp = dot(view, up);
    p.viewSunSquared = p.viewSun * p.viewSun;
    p.projectedSun = p.viewSun - p.viewUp * p.sunUp;
    p.viewUpSquared = p.viewUp * p.viewUp;
    p.viewSideSquared = handedness * handedness;
    p.viewAlong = dot(view, along);
    p.height = s.height;
    p.profile = s.shape;
    p.coverage = s.coverage;
    p.kind = s.classification;
    p.through = incoming;
    p.upperMass = VerticalMass(s, s.height + 0.15);
    p.lowerMass = VerticalMass(s, s.height - 0.15);

    p.veilDepth = log(1.0 + above);
    p.ambientDepth = log(1.0 + NEURAL_CLOUD_WATER_DENSITY * max(0.0, AmbientMass(point, planet)));
    p.sunDepth = WaterDepth(point, planet, above);
    float columnAhead = WaterColumn(point + sun * (21.0 / 85.0 * reach), planet, above);
    p.beyondThree = log(1.0 + columnAhead);
    float highColumn = WaterColumn(point + up * (0.15 * thickness), planet, above);
    p.upperDepth = log(1.0 + highColumn);
    float lowColumn = WaterColumn(point - up * (0.15 * thickness), planet, above);
    p.lowerDepth = log(1.0 + lowColumn);
    float unit = reach / 85.0;
    vec3 place = fract(phase * vec3(55.0, 69.0, 1.0));
    float nearAt = unit * place.x;
    float midAt = unit * (1.0 + 4.0 * place.y);
    float first = LocalSegment(s, properties, sun, nearAt, unit, up, thickness);
    float second = LocalSegment(s, properties, sun, midAt, 4.0 * unit, up, thickness);
    float optical = first + second;

    p.localOne = log(1.0 + first);
    p.localTwo = log(1.0 + optical);
    p.firstAt = place.x;
    p.secondAt = place.y;

    p.capMass = VerticalMass(s, s.height + 0.05);
    p.baseMass = VerticalMass(s, s.height - 0.05);

    p.localDensity = log(1.0 + NEURAL_CLOUD_WATER_DENSITY * 64.0 * density);
    p.centerGradient = s.gradient;

    float aboveMass = AmbientMass(point + 380.0 * up, planet);
    float belowMass = AmbientMass(point - 380.0 * up, planet);
    p.sphere380MassRise = 0.5 * (aboveMass - belowMass);

    vec2 longitudinal = TileDirection(along);
    vec2 stepForward = 172.0 * longitudinal;
    float center = WaterInPatch(s.tile, vec2(s.shape, s.gradient), properties, vec3(0.0), 76.0);
    Column front = WaterColumnAt(s.weather, stepForward);
    Column back = WaterColumnAt(s.weather, -stepForward);
    float sunward = WaterInPatch(s.tile, Profile(front, s.height), WaterProperties(front.kind), 172.0 * along, 119.0);
    float leeward = WaterInPatch(s.tile, Profile(back, s.height), WaterProperties(back.kind), -172.0 * along, 119.0);
    p.patchFront = Interception(center, sunward);
    p.patchBack = Interception(center, leeward);

    float sunMass = AmbientMass(point + 380.0 * along, planet);
    float leeMass = AmbientMass(point - 380.0 * along, planet);
    p.sphere380MassFront = 0.5 * (sunMass - leeMass);

    float width = uboCloudLayer.raymarchingStepSize + length(point) * uboCloudLayer.raymarchingStepSizeIncreaseFactor;
    float descent = -p.viewUp * min(width, uboCloudLayer.raymarchingMaxStepSize);
    float weight = max(aerial, smoothstep(140.0, 235.0, descent));
    Light canopy;
    if (weight > 0.0)
    {
        canopy = ScatterCanopy(p, veil);
        if (weight == 1.0)
            return canopy;
    }

    mat3 rotation = mat3(uboShadowVolume.worldToVolume);
    vec3 origin = rotation * (point - uboShadowVolume.volumeOrigin.xyz);
    vec3 axis = rotation * along;
    vec3 tangent = rotation * side;
    float radialSquared = dot(point - planet, point - planet);
    vec4 columns = RingColumns(origin, axis, tangent, radialSquared, 0.15 * thickness, above);
    float frontColumn = columns.x;
    p.frontDepth = log(1.0 + frontColumn);
    float rearColumn = columns.y;
    p.leeDepth = log(1.0 + rearColumn);
    float rightColumn = columns.z;
    float sideRight = log(1.0 + rightColumn);
    float leftColumn = columns.w;
    float sideLeft = log(1.0 + leftColumn);
    p.sideDepth = 0.5 * (sideRight + sideLeft);

    p.thirdAt = place.z;
    float farAt = unit * (5.0 + 16.0 * place.z);
    optical += Segment(point, planet, sun, farAt, 16.0 * unit, inner, outer);
    p.localThree = log(1.0 + optical);

    p.lipMass = VerticalMass(s, s.height + 0.025);
    p.rootMass = VerticalMass(s, s.height - 0.025);

    vec3 positive = vec3(frontColumn, rightColumn, highColumn);
    vec3 negative = vec3(rearColumn, leftColumn, lowColumn);
    positive = 1.0 / (1.0 + 0.1776312 * positive);
    negative = 1.0 / (1.0 + 0.1776312 * negative);
    vec3 gradient = 0.5 * (positive - negative);
    p.diffuseMean = dot(positive + negative, vec3(1.0 / 6.0));
    p.diffuseSun = dot(gradient.xz, vec2(dot(sun, along), p.sunUp));
    p.viewIrradiance = dot(gradient, vec3(p.viewAlong, handedness, p.viewUp));

    vec3 forwardMass = vec3(
        sunMass,
        AmbientMass(point + 380.0 * side, planet),
        aboveMass);
    vec3 reverseMass = vec3(
        leeMass,
        AmbientMass(point - 380.0 * side, planet),
        belowMass);
    vec3 surrounding = 0.5 * (forwardMass + reverseMass);
    vec3 imbalance = 0.5 * (forwardMass - reverseMass);
    p.sphere380MassMean = dot(vec3(1.0 / 3.0), surrounding);
    p.sphere380MassSide = surrounding.y;

    vec3 bearing = vec3(p.viewAlong, handedness, p.viewUp);
    vec2 light = vec2(dot(sun, along), p.sunUp);
    p.sphere380MassEye = dot(bearing, imbalance);
    p.exitDepth = WaterDepth(point + sun * reach, planet, above);
    vec2 horizon = HorizonColumns(origin, axis, radialSquared, 0.45 * thickness, above);
    p.sunwardDepth = log(1.0 + horizon.x);
    p.leewardDepth = log(1.0 + horizon.y);

    vec2 transverse = TileDirection(side);
    float span = 0.05 * thickness;
    float right = LocalMass(s, transverse * span);
    float left = LocalMass(s, -transverse * span);
    p.forwardShape = LocalMass(s, longitudinal * span);
    p.rearShape = LocalMass(s, -longitudinal * span);
    p.sideShape = 0.5 * (right + left);
    float slope = 0.5 * (p.forwardShape - p.rearShape);
    float rise = 0.5 * (p.capMass - p.baseMass);
    p.crownSun = dot(vec2(slope, rise), light);

    vec3 axesA = vec3(p.patchFront, 0.0, 0.0);
    vec3 axesB = vec3(p.patchBack, 0.0, 0.0);
    vec2 lightOffset = TileDirection(sun - up * p.sunUp) * 232.0;
    float lightHeight = s.height + 232.0 * p.sunUp / thickness;
    float toward = Reflected(s, p.patchFront, sunward,
        WaterColumnAt(s.weather, stepForward + lightOffset), 172.0 * along,
        lightHeight, point, planet, sun, above);
    vec3 lightA = vec3(toward, 0.0, 0.0);
    float away = Reflected(s, p.patchBack, leeward, WaterColumnAt(s.weather, lightOffset - stepForward),
        -172.0 * along, lightHeight, point, planet, sun, above);
    vec3 lightB = vec3(away, 0.0, 0.0);
    Column column = Column(s.coverage, s.classification);
    Column litColumn = WaterColumnAt(s.weather, lightOffset);
    for (int k = 0; k < 2; ++k)
    {
        float offset = k == 0 ? 172.0 : -172.0;
        vec2 shift = offset * transverse;
        Column lateral = WaterColumnAt(s.weather, shift);
        float h = offset / thickness;
        float local = WaterInPatch(s.tile, Profile(lateral, s.height), WaterProperties(lateral.kind), offset * side, 119.0);
        float pole = WaterInPatch(s.tile, Profile(column, s.height + h), properties, offset * up, 119.0);
        vec2 chance = vec2(Interception(center, local), Interception(center, pole));
        vec2 reflected = vec2(
            Reflected(s, chance.x, local, WaterColumnAt(s.weather, shift + lightOffset),
                offset * side, lightHeight, point, planet, sun, above),
            Reflected(s, chance.y, pole, litColumn, offset * up, lightHeight + h, point, planet, sun, above));
        if (k == 0)
        {
            axesA.yz = chance;
            lightA.yz = reflected;
        }
        if (k == 1)
        {
            axesB.yz = chance;
            lightB.yz = reflected;
        }
    }
    p.patchCenter = center;

    vec3 axesMean = 0.5 * (axesA + axesB);
    vec3 axesSlope = 0.5 * (axesA - axesB);
    p.patchTop = axesA.z;
    p.patchBase = axesB.z;
    p.patchSide = axesMean.y;
    p.patchSlope = axesSlope.y * handedness;
    p.patchView = dot(axesSlope, bearing);
    p.patchSun = dot(axesSlope.xz, light);
    p.patchCross = dot(axesMean.xz, light * bearing.xz);

    vec3 lightMean = 0.5 * (lightA + lightB);
    vec3 lightSlope = 0.5 * (lightA - lightB);
    p.bounceFront = lightA.x;
    p.bounceBack = lightB.x;
    p.bounceTop = lightA.z;
    p.bounceBase = lightB.z;
    p.bounceSide = lightMean.y;
    p.bounceSlope = lightSlope.y * handedness;
    p.bounceView = dot(lightSlope, bearing);
    p.bounceSun = dot(lightSlope.xz, light);
    p.bounceCross = dot(lightMean.xz, light * bearing.xz);

    p.nearWater = log(1.0 + Segment(point, planet, sun, 88.0, 64.0, inner, outer));

    Light interior = ScatterWater(p, veil);
    if (weight == 0.0)
        return interior;

    return Light(mix(interior.bounce, canopy.bounce, weight),
        mix(interior.sky, canopy.sky, weight),
        mix(interior.transmission, canopy.transmission, weight));
}

Light UpperLight(vec3 point, vec3 planet, vec3 view, vec3 sun, float inner, float outer,
    vec2 beam, float veil, Stencil s, float incoming)
{
    vec3 up = normalize(point - planet);
    UpperInputs p;
    p.sunUp = dot(sun, up);
    p.viewSun = dot(view, sun);
    p.viewUp = dot(view, up);
    p.viewSunSquared = p.viewSun * p.viewSun;
    p.viewUpSquared = p.viewUp * p.viewUp;
    p.projectedSun = p.viewSun - p.sunUp * p.viewUp;
    p.height = s.height;
    p.profile = s.shape;
    p.upperMass = VerticalMass(s, p.height + 0.15);
    p.lowerMass = VerticalMass(s, p.height - 0.15);
    p.beamDepth = log(1.0 + beam.x);
    p.beyondBeam = log(1.0 + beam.y);
    p.withinBeam = log(1.0 + max(0.0, beam.x - beam.y));
    int first, second;
    float fraction;
    GetCloudTypeWeights(s.classification, uboCloudLayer.cloudTypesCount, first, second, fraction);
    vec3 medium = mix(uboCloudLayer.cloudTypesData[first].xyz, uboCloudLayer.cloudTypesData[second].xyz, fraction);
    p.aspect = log(1.0 + medium.y * (outer - inner));
    p.through = incoming;
    float thickness = outer - inner;
    vec3 along = LevelDirection(up, sun);
    p.sunwardShape = CloudMass(point + along * (0.15 * thickness), planet, inner, outer);
    p.leewardShape = CloudMass(point - along * (0.15 * thickness), planet, inner, outer);
    p.nearSlope = p.sunwardShape - p.leewardShape;
    p.wideSlope = CloudMass(point + along * (0.45 * thickness), planet, inner, outer)
        - CloudMass(point - along * (0.45 * thickness), planet, inner, outer);
    p.ambientDepth = log(1.0 + max(0.0, NeuralCloudAmbientDepth(point, planet)));
    p.sunDepth = log(1.0 + max(0.0, UpperDepth(point, planet)));
    p.sunwardDepth = log(1.0 + max(0.0, UpperDepth(point + along * (0.45 * thickness), planet)));
    p.leewardDepth = log(1.0 + max(0.0, UpperDepth(point - along * (0.45 * thickness), planet)));
    p.leeDepth = log(1.0 + max(0.0, UpperDepth(point - along * (0.15 * thickness), planet)));
    p.upperDepth = log(1.0 + max(0.0, UpperDepth(point + up * (0.15 * thickness), planet)));
    p.lowerDepth = log(1.0 + max(0.0, UpperDepth(point - up * (0.15 * thickness), planet)));
    return ScatterUpper(p, veil);
}

#endif
