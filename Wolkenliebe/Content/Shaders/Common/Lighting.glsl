#ifndef LIGHTING_GLSL_INCLUDED
#define LIGHTING_GLSL_INCLUDED

#include "Global.glsl"
#include "TextureSet.glsl"
#include "Shared.glsl"
#include "../Atmosphere/AtmosphereLuts.glsl"
#include "../Clouds/ShadowVolume/ShadowVolume.glsl"
#include "CloudLighting.glsl"
#include "../Clouds/ScreenSpaceCloudShadowsUpscaling.glsl"

const float MAX_STARS_REFLECTION_LOD = 10.0;
const float EMISSIVE_MULTIPLIER = 1.25;

float GetCloudShadowFromShadowVolume(vec3 worldPos)
{
    if (global.lighting.cloudShadowVolumeHandle < 0)
    {
        return 1.0;
    }

    vec3 planetPos = global.lighting.planetPosition.xyz;
    vec3 sunDir = normalize(global.lighting.sunPosition.xyz - worldPos);

    vec3 samplePos;
    if (!GetShadowVolumeSamplePosition(worldPos, planetPos, sunDir,
        global.lighting.cloudShadowBottomRadius, global.lighting.cloudShadowTopRadius, samplePos))
    {
        return 1.0;
    }

    float densityToLight = SampleShadowVolumeDensity(samplePos, planetPos, CLOUD_SHADOW_VOLUME_TEXTURE, GLOBAL_CLAMP_SAMPLER,
        global.lighting.cloudShadowBottomRadius, global.lighting.cloudShadowTopRadius,
        global.lighting.cloudShadowVolumeOrigin.xyz, mat3(global.lighting.egoToCloudShadowVolume));

    return exp(-densityToLight);
}

float getBlinnPhongLight(vec3 lightPos, vec3 worldPos, vec3 cameraPos, vec3 pixelNormal, float specularPower)
{
    vec3 lightDirection = normalize(lightPos - worldPos);
    vec3 viewDirection = normalize(cameraPos - worldPos);
    vec3 halfDirection = normalize(lightDirection + viewDirection);

    float diffuse = max(dot(pixelNormal, lightDirection), 0.0);
    float specular = pow(max(dot(pixelNormal, halfDirection), 0.0), 32.0f);

    return diffuse + (specular * specularPower);
}

float D_GGX(float dotNH, float roughness)
{
    float alpha = roughness * roughness;
    float alpha2 = alpha * alpha;
    float denom = dotNH * dotNH * (alpha2 - 1.0) + 1.0;
    return (alpha2)/(PI * denom*denom);
}

float G_SchlicksmithGGX(float dotNL, float dotNV, float roughness)
{
    float r = (roughness + 1.0);
    float k = (r*r) / 8.0;
    float GL = dotNL / (dotNL * (1.0 - k) + k);
    float GV = dotNV / (dotNV * (1.0 - k) + k);
    return GL * GV;
}

vec3 F_Schlick(float cosTheta, vec3 F0)
{
    return F0 + (1.0 - F0) * pow(1.0 - cosTheta, 5.0);
}

vec3 F_SchlickR(float cosTheta, vec3 F0, float roughness)
{
    return F0 + (max(vec3(1.0 - roughness), F0) - F0) * pow(1.0 - cosTheta, 5.0);
}

// Joey de Vries, https://learnopengl.com/PBR/Theory
// https://github.com/JoeyDeVries/LearnOpenGL/blob/master/src/6.pbr/2.2.1.ibl_specular/2.2.1.pbr.fs
vec3 getPBRLightingDirect(
    vec3 lightPos,
    vec3 lightColor,
    float lightAttenuation,
    vec3 worldPos,
    vec3 N,
    vec3 V,
    vec3 L,
    float dotNV,
    float dotNL,
    vec3 F0,
    vec3 albedo,
    float metallic,
    float roughness
)
{
    vec3 H = normalize(V + L);
    float dotNH = clamp(dot(N, H), 0.0, 1.0);
    float dotHV = clamp(dot(H, V), 0.0, 1.0);

    float D = D_GGX(dotNH, roughness);
    float G = G_SchlicksmithGGX(dotNL, dotNV, roughness);
    vec3 F = F_Schlick(dotHV, F0);
    vec3 spec = D * F * G / (4.0 * dotNL * dotNV + 0.001);
    vec3 kD = (vec3(1.0) - F) * (1.0 - metallic);

    vec3 radiance = lightColor * lightAttenuation;
    vec3 diffuse = kD * albedo / PI;
    return (diffuse + spec) * dotNL * radiance;
}

vec3 getPBRLightingDirect(vec3 lightPos, vec3 lightColor, float lightAttenuation, vec3 worldPos, vec3 N, vec3 V,
                          float dotNV, vec3 F0, vec3 albedo, float metallic, float roughness)
{
    vec3 L = normalize(lightPos - worldPos);
    float dotNL = clamp(dot(N, L), 0.0, 1.0);
    return getPBRLightingDirect(lightPos, lightColor, lightAttenuation, worldPos, N, V, L, dotNV, dotNL, F0, albedo, metallic, roughness);
}

vec3 getPBRLightingDirect(
    vec3 lightPos,
    vec3 lightColor,
    float lightAttenuation,
    vec3 camPos,
    vec3 worldPos,
    vec3 normal,
    vec3 albedo,
    float metallic,
    float roughness
)
{
    vec3 L = normalize(lightPos - worldPos);
    vec3 V = normalize(camPos - worldPos);
    vec3 N = normalize(normal);

    vec3 F0 = vec3(0.04);
    F0 = mix(F0, albedo, metallic);

    vec3 H = normalize(V + L);
    float dotNH = clamp(dot(N, H), 0.0, 1.0);
    float dotNV = clamp(dot(N, V), 0.0, 1.0);
    float dotNL = clamp(dot(N, L), 0.0, 1.0);
    float dotHV = clamp(dot(H, V), 0.0, 1.0);

    float D = D_GGX(dotNH, roughness);
    float G = G_SchlicksmithGGX(dotNL, dotNV, roughness);
    vec3 F = F_Schlick(dotHV, F0);
    vec3 spec = D * F * G / (4.0 * dotNL * dotNV + 0.001);
    vec3 kD = (vec3(1.0) - F) * (1.0 - metallic);

    vec3 radiance = lightColor * lightAttenuation;
    vec3 diffuse = kD * albedo / PI;
    return (diffuse + spec) * dotNL * radiance;
}

float CalcChi(float tanMeanSlope)
{
    return (1 / sqrt(1 + PI * tanMeanSlope * tanMeanSlope));
}

float CalcE1(float tanX, float tanMeanSlope)
{
    return exp(-2.0/PI * 1.0/tanMeanSlope * 1.0/tanX);
}

float CalcE2(float tanX, float tanMeanSlope)
{
    float cotRoughness = 1.0 / tanMeanSlope;
    float cot2Roughness = cotRoughness * cotRoughness;
    float cotX = 1.0 / tanX;
    float cot2X = cotX * cotX;

    return exp(-1.0/PI * cot2Roughness * cot2X);
}

float CalcMu0e_Case1(float chi, float cosI, float sinI, float E1_i, float E1_e, float E2_i, float E2_e, float psi, float cosPsi, float sin2HalfPsi, float tanMeanSlope)
{
    float numerator = cosPsi * E2_e + sin2HalfPsi * E2_i;
    float denominator = max(2 - E1_e - (psi / PI) * E1_i, EPSILON);
    return chi * (cosI + sinI * tanMeanSlope * (numerator / denominator));
}

float CalcMue_Case1(float chi, float cosE, float sinE, float E1_i, float E1_e, float E2_i, float E2_e, float psi, float sin2HalfPsi, float tanMeanSlope)
{
    float numerator = E2_e - sin2HalfPsi * E2_i;
    float denominator = max(2 - E1_e - (psi / PI) * E1_i, EPSILON);
    return chi * (cosE + sinE * tanMeanSlope * (numerator / denominator));
}

float CalcMu0e_Case2(float chi, float cosI, float sinI, float E1_i, float E1_e, float E2_i, float E2_e, float psi, float cosPsi, float sin2HalfPsi, float tanMeanSlope)
{
    float numerator = E2_i - sin2HalfPsi * E2_e;
    float denominator = max(2 - E1_i - (psi / PI) * E1_e, EPSILON);
    return chi * (cosI + sinI * tanMeanSlope * (numerator / denominator));
}

float CalcMue_Case2(float chi, float cosE, float sinE, float E1_i, float E1_e, float E2_i, float E2_e, float psi, float cosPsi, float sin2HalfPsi, float tanMeanSlope)
{
    float numerator = cosPsi * E2_i + sin2HalfPsi * E2_e;
    float denominator = max(2 - E1_i - (psi / PI) * E1_e, EPSILON);

    return chi * (cosE + sinE * tanMeanSlope * (numerator / denominator));
}

float CalcEtae(float chi, float cosE, float sinE, float E1_e, float E2_e, float tanMeanSlope)
{
    return chi * (cosE + sinE * tanMeanSlope * (E2_e / (2 - E1_e)));
}

float CalcEta0e(float chi, float cosI, float sinI, float E1_i, float E2_i, float tanMeanSlope)
{
    return chi * (cosI + sinI * tanMeanSlope * (E2_i / (2 - E1_i)));
}

float F_psi(float tanHalfPsi)
{
    return exp(-2.0 * tanHalfPsi);
}

float GetShadowingFactor_Case1(float chi, float F, float psi, float eta_e, float eta_0e,
    float mu, float mu_0, float mu_e, float mu_0e)
{
    return mu_e / eta_e * mu_0 / eta_0e * chi / (1 - F + F * chi * (mu_0 / eta_0e));
}

float GetShadowingFactor_Case2(float chi, float F, float psi, float eta_e, float eta_0e,
    float mu, float mu_0, float mu_e, float mu_0e)
{
    return mu_e / eta_e * mu_0 / eta_0e * chi / (1 - F + F * chi * (mu / eta_e));
}

float Calc_Albedo_Factor(float albedo)
{
    return sqrt(1 - albedo);
}

float H(float xOverPorosityCoeff, float albedoFactor)
{
    return (1 + 2 * xOverPorosityCoeff) / (1 + 2 * albedoFactor * xOverPorosityCoeff);
}

float Calc_Hs_Communition(float porosityCoeff, float fillingFactor, float particleSizeRatio)
{
    return 0.64951905283 * (porosityCoeff * fillingFactor) / log(particleSizeRatio);
}

// https://www.researchgate.net/publication/378971116_A_Microphysical_Thermal_Model_for_the_Lunar_Regolith_Investigating_the_Latitudinal_Dependence_of_Regolith_Properties/download
float Calc_PorosityCoeff(float fillingFactor)
{
    return 1.0 / (1.0 - 0.605 * pow(fillingFactor, 2.0/3.0));
}

float Calc_PorosityCoeffAcc(float fillingFactor)
{
    return -log(1 - 1.209 * pow(fillingFactor, 2.0/3.0)) / (1.209 * pow(fillingFactor, 2.0/3.0));
}

float GetShadowHidingOpposition(float tanHalfG, float hs)
{
    return 1.0 / (1.0 + 1.0/hs * tanHalfG);
}

float Calc_BackScatter(float tanHalfG, float hc, float porosityCoeff)
{
    float leftSide = 1.0/hc * tanHalfG;
    float rightSide = leftSide * leftSide;
    float combined = leftSide + rightSide;
    return 1.0 / (1 + (1.3 + porosityCoeff) * combined);
}

float CalculateFresnelReflectance(float nr, float ni)
{
    float numerator = (nr - 1) * (nr - 1) + ni * ni;
    float denominator = (nr + 1) * (nr + 1) + ni * ni;
    return numerator / denominator;
}

// https://agupubs.onlinelibrary.wiley.com/doi/full/10.1029/2021GL096876
float PhaseFunction(float cosG, float b, float c)
{
    float leftFracMult1 = (1 + c) / 2;
    float leftFracMult2 = (1 - b*b) / pow(1 - 2 * b * cosG + b * b, 1.5);

    float rightFracMult1 = (1 - c) / 2;
    float rightFracMult2 = (1 - b*b) / pow(1 + 2 * b * cosG + b * b, 1.5);

    return leftFracMult1 * leftFracMult2 + rightFracMult1 * rightFracMult2;
}

float GetBackScatterCoeff(float s0, float albedo, float phaseAtZeroPhase)
{
    return s0 / (albedo * phaseAtZeroPhase);
}

vec3 getPBRLightingPlanet(
    vec3 lightPos,
    vec3 lightColor,
    float lightAttenuation,
    vec3 camPos,
    vec3 worldPos,
    vec3 normal,
    vec3 albedo,
    float planetMeanAlbedo,
    float roughness,
    float metallic,
    float tanMeanSlopeRoughness,
    vec3 scattering,  // R selects the Hapke weight. G and B encode the phase parameters.
    vec4 surge  // R, G, B and A encode BC0, hc, BS0 and hs.
)
{
    float b_c0 = surge.r;
    float fillingFactor = 0.45;

    // The texture stores relative albedo normalized by the planetary mean.
    float albedo_w = planetMeanAlbedo;

    float b = scattering.g;
    float c = scattering.b * 2 - 1;
    float hc = surge.g;

    // Lunar surface roughness, https://www.researchgate.net/publication/263671624_Resolved_Hapke_Parameter_Maps_of_the_Moon
    float tanMeanRoughness = tanMeanSlopeRoughness;

    vec3 lightDir = normalize(lightPos - worldPos);
    vec3 viewDir = normalize(camPos - worldPos);
    vec3 N = normalize(normal);
    vec3 L = lightDir;
    vec3 V = viewDir;

    float rawDotNL = dot(N, L);
    if (rawDotNL <= 0.0)
        return vec3(0.0);

    float dotNL = clamp(rawDotNL, EPSILON, 1);
    float dotNV = clamp(dot(N, V), EPSILON, 1);
    float cosG = dot(L, V);

    float sinG = sqrt(max(0.0, 1.0 - cosG * cosG));
    float tanHalfG = sinG / (1 + cosG + EPSILON);

    float sinI = sqrt(max(0.0, 1.0 - dotNL * dotNL));
    float sinE = sqrt(max(0.0, 1.0 - dotNV * dotNV));
    float sinIE = sinI * sinE;

    float tanI = sinI / dotNL;
    float tanE = sinE / dotNV;

    float cosPsi;
    float sinPsi;
    float psi;

    if (sinIE > EPSILON)
    {
        cosPsi = clamp((cosG - dotNL * dotNV) / sinIE, -1.0, 1.0);
        sinPsi = sqrt(max(0.0, 1.0 - cosPsi * cosPsi));
        psi = atan(sinPsi, cosPsi);
    }
    else
    {
        cosPsi = 1.0;
        sinPsi = 0.0;
        psi = 0.0;
    }

    float sinHalfPsi = sqrt((1 - cosPsi) / 2);
    float sin2HalfPsi = sinHalfPsi * sinHalfPsi;
    float tanHalfPsi = (1 - cosPsi) / max(sinPsi, EPSILON);

    float mu_0e;
    float mu_e;
    float shadowingFactor;

    float chi = CalcChi(tanMeanRoughness);
    float E1i = CalcE1(tanI, tanMeanRoughness);
    float E1e = CalcE1(tanE, tanMeanRoughness);
    float E2i = CalcE2(tanI, tanMeanRoughness);
    float E2e = CalcE2(tanE, tanMeanRoughness);

    float eta_e = CalcEtae(chi, dotNV, sinE, E1e, E2e, tanMeanRoughness);
    float eta_0e = CalcEta0e(chi, dotNL, sinI, E1i, E2i, tanMeanRoughness);
    float F = F_psi(tanHalfPsi);

    if (dotNL > dotNV)
    {
        mu_0e = CalcMu0e_Case1(chi, dotNL, sinI, E1i, E1e, E2i, E2e, psi, cosPsi, sin2HalfPsi, tanMeanRoughness);
        mu_e = CalcMue_Case1(chi, dotNV, sinE, E1i, E1e, E2i, E2e, psi, sin2HalfPsi, tanMeanRoughness);
        shadowingFactor = GetShadowingFactor_Case1(chi, F, psi, eta_e, eta_0e, dotNV, dotNL, mu_e, mu_0e);
    }
    else
    {
        mu_0e = CalcMu0e_Case2(chi, dotNL, sinI, E1i, E1e, E2i, E2e, psi, cosPsi, sin2HalfPsi, tanMeanRoughness);
        mu_e = CalcMue_Case2(chi, dotNV, sinE, E1i, E1e, E2i, E2e, psi, cosPsi, sin2HalfPsi, tanMeanRoughness);
        shadowingFactor = GetShadowingFactor_Case2(chi, F, psi, eta_e, eta_0e, dotNV, dotNL, mu_e, mu_0e);
    }

    float porosityCoeff = Calc_PorosityCoeffAcc(fillingFactor);
    float singleScatteringTerm = porosityCoeff * albedo_w / (4.0 * PI) * (mu_0e / (mu_0e + mu_e));
    float phaseFunctionTerm = PhaseFunction(cosG, b, c);

    float hs = surge.a;
    float oppositionEffectTerm = GetShadowHidingOpposition(tanHalfG, hs);
    float oppositionEffectCoeff = surge.b;
    float oppositionEffect = 1 + oppositionEffectCoeff * oppositionEffectTerm;

    float albedoFactor = Calc_Albedo_Factor(albedo_w);

    float mu_0eOverPorosityCoeff = mu_0e / porosityCoeff;
    float mu_eOverPorosityCoeff = mu_e / porosityCoeff;
    float H_mu_0e = H(mu_0eOverPorosityCoeff, albedoFactor);
    float H_mu_e = H(mu_eOverPorosityCoeff, albedoFactor);

    float HTerm = H_mu_0e * H_mu_e - 1.0;

    float CBOE = 1 + b_c0 * Calc_BackScatter(tanHalfG, hc, porosityCoeff);

    float scatteringLambert = min(dotNL * albedo_w / (4.0 * PI), singleScatteringTerm * shadowingFactor);
    float scatteringHapke = singleScatteringTerm * shadowingFactor;
    float combinedScattering = mix(scatteringLambert, scatteringHapke, scattering.r);

    float diffuseReflectanceTerm = combinedScattering * ((phaseFunctionTerm * (oppositionEffect) + (HTerm)) * (CBOE));

    vec3 diffuseReflectance = albedo * diffuseReflectanceTerm;

    vec3 H = normalize(V + L);
    float dotNH = clamp(dot(N, H), 0.0, 1.0);
    float dotHV = clamp(dot(H, V), 0.0, 1.0);

    vec3 F0 = vec3(0.04);
    vec3 trueAlbedo = albedo * albedo_w;
    F0 = mix(F0, trueAlbedo, metallic);

    float D = D_GGX(dotNH, roughness);
    float G = G_SchlicksmithGGX(dotNL, dotNV, roughness);
    vec3 Fschlick = F_Schlick(dotHV, F0);
    vec3 spec = D * Fschlick * G / (4.0 * dotNL * dotNV + 0.001) * dotNL;
    spec *= 1 - scattering.r;

    vec3 radiance = lightColor * lightAttenuation;
    return vec3(diffuseReflectance + spec) * radiance;
}

const float SHARP_REFLECTION_CONE_DEGREES = 4.0;

// GGX sampling follows Walter et al., Microfacet Models for Refraction through Rough Surfaces, 2007.
float SharpReflectionWeight(float roughness)
{
    float alpha = roughness * roughness;
    float tanHalfCone = tan(radians(SHARP_REFLECTION_CONE_DEGREES) * 0.5);
    float tanHalfCone2 = tanHalfCone * tanHalfCone;
    return tanHalfCone2 / (alpha * alpha + tanHalfCone2);
}

void GetAmbientLutSurfaceLighting(vec3 worldPos, vec3 N, vec3 R, vec3 ambientLut, out vec3 diffuse, out vec3 specular)
{
    vec3 zenith = normalize(worldPos - global.lighting.planetPosition.xyz);
    diffuse = 2.0 * ambientLut * SkyVisibility(N, zenith);
    specular = 2.0 * ambientLut * SkyVisibility(R, zenith);
}

const float PREFILTERED_SKY_FULL_DISTANCE = 5000.0;
const float PREFILTERED_SKY_FADE_DISTANCE = 5000.0;

float PrefilteredSkyWeight(vec3 worldPos)
{
    if (global.lighting.prefilteredSkyLutHandle <= 0)
        return 0.0;

    return 1.0 - saturate((length(worldPos) - PREFILTERED_SKY_FULL_DISTANCE) / PREFILTERED_SKY_FADE_DISTANCE);
}

vec3 SamplePrefilteredSkyLut(vec3 dir, float slice)
{
    vec3 lutSize = vec3(textureSize(PREFILTERED_SKY_LUT_SAMPLER, 0));
    vec2 uv = GetAtmosphereLutUVFromPhysicalParams(dir, global.lighting.planetPosition.xyz,
        global.lighting.sunPosition.xyz, global.lighting.planetRadius,
        global.lighting.planetRadius + global.lighting.atmosphereHeight, lutSize.xy);
    return textureLod(PREFILTERED_SKY_LUT_SAMPLER, vec3(uv, (slice + 0.5) / lutSize.z), 0.0).rgb;
}

void GetPrefilteredSkyLighting(vec3 worldPos, vec3 N, vec3 R, float roughness, out vec3 diffuse, out vec3 specular)
{
    int roughnessLevels = textureSize(PREFILTERED_SKY_LUT_SAMPLER, 0).z;
    float level = GetPrefilteredSkyLutSlice(roughness, roughnessLevels);

    diffuse = SamplePrefilteredSkyLut(N, float(roughnessLevels - 1));
    specular = SamplePrefilteredSkyLut(R, max(level, 0.0));

    if (level < 0.0)
    {
        vec3 sharpInscatter, unusedTransmittance;
        GetSkyColorFromLuts(R, global.lighting.planetPosition.xyz, global.lighting.sunPosition.xyz,
            global.lighting.planetRadius, global.lighting.planetRadius + global.lighting.atmosphereHeight,
            SKY_LUT_R_TEXTURE, SKY_LUT_GB_TEXTURE, SKY_LUT_SAMPLER, sharpInscatter, unusedTransmittance);
        specular = mix(sharpInscatter, specular, level + 1.0);
    }

    vec3 scale = global.lighting.sunColor.rgb * (1.0 - atmosDistFactor(worldPos));
    diffuse *= scale;
    specular *= scale;
}

void GetPresampledSkyLighting(vec3 worldPos, vec3 normal, float roughness, vec3 ambientLut, float scale,
    out vec3 filteredDiffuse, out vec3 filteredSpecular)
{
    vec3 N = normalize(normal);
    vec3 R = reflect(normalize(worldPos), N);

    GetAmbientLutSurfaceLighting(worldPos, N, R, ambientLut, filteredDiffuse, filteredSpecular);

    float weight = PrefilteredSkyWeight(worldPos);

    if (weight > 0.0)
    {
        vec3 diffuse, specular;
        GetPrefilteredSkyLighting(worldPos, N, R, roughness, diffuse, specular);

        filteredDiffuse = mix(filteredDiffuse, diffuse * scale, weight);
        filteredSpecular = mix(filteredSpecular, specular * scale, weight);
    }

    ApplyCloudLighting(worldPos, N, R, global.lighting.sunColor.rgb * scale, filteredDiffuse, filteredSpecular);
}

bool ReflectionProbeAvailable()
{
    return global.lighting.reflectionProbeSpecularHandle > 0;
}

vec3 ReflectionProbeSpecular(vec3 R, float roughness)
{
    return textureLod(REFLECTION_PROBE_SPECULAR_SAMPLER, R, roughness * global.lighting.reflectionProbeMaxMip).rgb
        * global.lighting.reflectionProbeIntensity;
}

vec3 ReflectionProbeIrradiance(vec3 N)
{
    return textureLod(REFLECTION_PROBE_IRRADIANCE_SAMPLER, N, 0.0).rgb * global.lighting.reflectionProbeIntensity;
}

// Joey de Vries, https://learnopengl.com/PBR/IBL/Specular-IBL
// https://github.com/JoeyDeVries/LearnOpenGL/blob/master/src/6.pbr/2.2.1.ibl_specular/2.2.1.pbr.fs
vec3 getPBRLightingAmbient(
    vec3 worldPos,
    vec3 N,
    vec3 V,
    float dotNV,
    vec3 F0,
    vec3 albedo,
    float metallic,
    float roughness,
    float ao,
    uint starReflections,
    uint atmosphereReflections,
    float starsMultiplier,
    bool receivesReflectionProbe
)
{
    vec3 F = F_SchlickR(dotNV, F0, roughness);
    vec3 kS = F;

    vec3 kD = 1.0 - kS;
    kD *= 1.0 - metallic;

    if ((starReflections == 0u) && (atmosphereReflections == 0u))
    {
        return vec3(0.0);
    }

    float planetRadius = global.lighting.planetRadius;

    float planetRadiusSmall = global.lighting.planetRadius * 0.9;

    vec3 planetPos = global.lighting.planetPosition.xyz;
    vec2 planetIntersectInfoNSmall = RaySphereIntersection(
        planetPos,
        planetRadiusSmall,
        worldPos,
        N
    );
    bool intersectPlanetNSmall = planetIntersectInfoNSmall.y > 0.0;

    vec3 R = reflect(-V, N);
    vec2 planetIntersectInfoRSmall = RaySphereIntersection(
        planetPos,
        planetRadiusSmall,
        worldPos,
        R
    );
    bool intersectPlanetRSmall = planetIntersectInfoRSmall.y > 0.0;

    float atmosDistFactor = atmosDistFactor(worldPos);

    vec3 starsDiff = vec3(0.0);
    vec3 starsSpec = vec3(0.0);
    if (starReflections != 0u)
    {
        vec3 cubemapN = N;

        cubemapN.y *= -1.0;

        starsDiff = vec3(0.004);

        if (intersectPlanetNSmall && (atmosphereReflections != 0))
        {
            starsDiff *= atmosDistFactor;
        }

        vec3 cubemapR = reflect(-V, N);

        cubemapR.y *= -1.0;

        starsSpec = textureLod(STARS_PREFILTERED_SAMPLER, cubemapR, roughness * MAX_STARS_REFLECTION_LOD).rgb;

        if (intersectPlanetRSmall && (atmosphereReflections != 0))
        {
            starsSpec *= atmosDistFactor;
        }
    }

    vec3 transmittanceN = vec3(1.0);
    vec3 inscatterN = vec3(0.0);

    vec3 transmittanceR = vec3(1.0);
    vec3 inscatterR = vec3(0.0);
    vec3 ambientR = vec3(0.0);

    if (atmosphereReflections != 0u && atmosDistFactor < 1.0)
    {
        float atmosRadius = global.lighting.planetRadius + global.lighting.atmosphereHeight;

        vec3 skyAmbient = GetAmbient(worldPos, global.lighting.planetPosition.xyz, normalize(global.lighting.sunPosition.xyz - worldPos),
            global.lighting.planetRadius, atmosRadius, AMBIENT_LUT_TEXTURE, GLOBAL_CLAMP_SAMPLER,
            float(global.lighting.atmosphereLutLayer));

        float ambientBrightness = 1.0;

        skyAmbient *= ambientBrightness;
        skyAmbient *= global.lighting.sunColor.rgb;

        transmittanceN = mix(transmittanceN, vec3(1.0), atmosDistFactor);
        skyAmbient *= 1.0 - atmosDistFactor;

        GetAmbientLutSurfaceLighting(worldPos, N, R, skyAmbient, inscatterN, ambientR);

        vec2 atmosIntersectInfoR = RaySphereIntersection(
            global.lighting.planetPosition.xyz,
            atmosRadius,
            worldPos,
            R
        );
        bool intersectAtmosR = atmosIntersectInfoR.y > 0.0;

        float atmosStartDistanceR = max(atmosIntersectInfoR.x, 0.0);

        if (intersectAtmosR)
        {
            GetSkyColorFromLuts(R, global.lighting.planetPosition.xyz, global.lighting.sunPosition.xyz,
                global.lighting.planetRadius, atmosRadius, SKY_LUT_R_TEXTURE, SKY_LUT_GB_TEXTURE, SKY_LUT_SAMPLER,
                inscatterR, transmittanceR);
            inscatterR *= global.lighting.sunColor.rgb;

            transmittanceR = mix(transmittanceR, vec3(1.0), atmosDistFactor);
            inscatterR *= 1.0 - atmosDistFactor;
        }
    }

    inscatterR = mix(ambientR, inscatterR, SharpReflectionWeight(roughness));

    float prefilteredSkyWeight = PrefilteredSkyWeight(worldPos);
    if (atmosphereReflections != 0u && atmosDistFactor < 1.0 && prefilteredSkyWeight > 0.0)
    {
        vec3 prefilteredDiffuse, prefilteredSpecular;
        GetPrefilteredSkyLighting(worldPos, N, R, roughness, prefilteredDiffuse, prefilteredSpecular);
        inscatterN = mix(inscatterN, prefilteredDiffuse, prefilteredSkyWeight);
        inscatterR = mix(inscatterR, prefilteredSpecular, prefilteredSkyWeight);
    }

    vec3 skyDiffuse = starsDiff * starsMultiplier * transmittanceN + inscatterN;
    vec3 prefilteredColor = starsSpec * starsMultiplier * transmittanceR + inscatterR;

    if (atmosphereReflections != 0u)
    {
        ApplyCloudLighting(worldPos, N, R, global.lighting.sunColor.rgb, skyDiffuse, prefilteredColor);
    }

    vec3 diffuse = skyDiffuse * albedo;

    if (ReflectionProbeAvailable() && receivesReflectionProbe)
    {
        prefilteredColor = ReflectionProbeSpecular(R, roughness);
        if (global.lighting.reflectionProbeIrradianceHandle > 0)
            diffuse = ReflectionProbeIrradiance(N) * albedo;
    }

    vec3 specular = vec3(0.0);

    if (!all(equal(prefilteredColor, vec3(0.0))))
    {
        // Karis, Real Shading in Unreal Engine 4, SIGGRAPH 2013.
        vec2 brdf = texture(BRDF_SAMPLER, vec2(dotNV, roughness)).rg;
        specular = prefilteredColor * (F0 * brdf.r + brdf.g);
    }

    return (kD * diffuse + specular) * ao;
}

vec3 getPBRLightingAmbient(
    vec3 worldPos,
    vec3 N,
    vec3 V,
    float dotNV,
    vec3 F0,
    vec3 albedo,
    float metallic,
    float roughness,
    float ao,
    uint starReflections,
    uint atmosphereReflections,
    float starsMultiplier
)
{
    return getPBRLightingAmbient(worldPos, N, V, dotNV, F0, albedo, metallic, roughness, ao,
        starReflections, atmosphereReflections, starsMultiplier, false);
}

vec3 getPBRLightingAmbient(
    vec3 camPos,
    vec3 worldPos,
    vec3 normal,
    vec3 albedo,
    float metallic,
    float roughness,
    float ao,
    uint starReflections,
    uint atmosphereReflections,
    float starsMultiplier
)
{
    vec3 N = normalize(normal);
    vec3 V = normalize(camPos - worldPos);
    float dotNV = clamp(dot(N, V), 0.0, 1.0);

    vec3 F0 = vec3(0.04);
    F0 = mix(F0, albedo, metallic);

    return getPBRLightingAmbient(worldPos, N, V, dotNV, F0, albedo, metallic, roughness, ao,
        starReflections, atmosphereReflections, starsMultiplier);
}

vec3 getPBREnvironmentLightingPresampled(
    vec3 camPos,
    vec3 worldPos,
    vec3 normal,
    vec3 albedo,
    float metallic,
    float roughness,
    vec3 filteredDiffuseMap,
    vec3 filteredSpecularMap)
{
    vec3 N = normalize(normal);
    vec3 V = normalize(camPos - worldPos);
    float dotNV = clamp(dot(N, V), 0.0, 1.0);

    vec3 F0 = vec3(0.04);
    F0 = mix(F0, albedo, metallic);

    vec3 F = F_SchlickR(dotNV, F0, roughness);
    vec3 kS = F;

    vec3 kD = 1.0 - kS;
    kD *= 1.0 - metallic;

    vec3 diffuse = filteredDiffuseMap * albedo;

    vec3 specular = vec3(0.0);

    if (!all(equal(filteredSpecularMap, vec3(0.0))))
    {
        vec2 brdf = texture(BRDF_SAMPLER, vec2(dotNV, roughness)).rg;
        specular = filteredSpecularMap * (F0 * brdf.r + brdf.g);
    }

    return kD * diffuse + specular;
}

float invSquareAttenuationAU(vec3 worldPos, vec3 lightPos)
{
    float dist = length(worldPos - lightPos) * METERS_TO_AU;
    return 1.0 / max(dist * dist, 1.0);
}

#endif
