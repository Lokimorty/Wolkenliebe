#ifndef ATMOSPHERE_DATA_GLSL_INCLUDED
#define ATMOSPHERE_DATA_GLSL_INCLUDED

struct AtmosphereData
{
    vec4 rayleighCoefficientsAndScaleHeight;
    vec4 mieCoefficientsAndScaleHeight;
    vec4 miePhaseFunctionAsymmetry;
    vec4 ozoneCoefficientsAndAltitude;

    float mieAbsorptionMultiplier;
    float ozoneExtent;
    float topRadius;
    float bottomRadius;
};

#endif
