#ifndef TRANSPARENCY_MSAA_COMPOSE_GLSL_INCLUDED
#define TRANSPARENCY_MSAA_COMPOSE_GLSL_INCLUDED

#define CompositeTransparencies(inscatter, transmittance, screenCoords,                 \
    msaaSpecialization, mainImageColor, transparencyColor, transparencyTransmittance)   \
{                                                                                       \
    if (msaaSpecialization == 0)                                                        \
    {                                                                                   \
        vec4 _inputColor = imageLoad(mainImageColor, ivec2(screenCoords));              \
        imageStore(mainImageColor, ivec2(screenCoords),                                 \
            vec4(_inputColor.rgb * transmittance + inscatter,                           \
                 _inputColor.a));                                                       \
    }                                                                                   \
    else                                                                                \
    {                                                                                   \
        vec4 _inputColor = imageLoad(transparencyColor, ivec2(screenCoords));           \
        vec3 _inputTransmittance =                                                      \
            imageLoad(transparencyTransmittance, ivec2(screenCoords)).rgb;              \
        imageStore(transparencyColor, ivec2(screenCoords),                              \
            vec4(_inputColor.rgb * transmittance + inscatter,                           \
                 _inputColor.a));                                                       \
        imageStore(transparencyTransmittance, ivec2(screenCoords),                      \
            vec4(_inputTransmittance * transmittance, 0.0));                            \
    }                                                                                   \
}

#endif
