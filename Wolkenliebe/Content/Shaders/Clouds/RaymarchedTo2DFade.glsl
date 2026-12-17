void GetVolumetricsFadeout(vec3 planetPosition, float planetRadius, float startAltitude,
                          float endAltitude, out float volumetricLayerFade, out float twoDimensionalLayerFade)
{
    float camAltitude = length(planetPosition) - planetRadius;
    float transitionProgress = 1.0 - (camAltitude - startAltitude) / (endAltitude - startAltitude);

    twoDimensionalLayerFade = clamp(4.0 * (1.0 - transitionProgress), 0.0, 1.0);

    volumetricLayerFade = clamp(1.33 * transitionProgress, 0.0, 1.0);
}
