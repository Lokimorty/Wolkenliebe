#ifndef NEURAL_CLOUD_AMBIENT_GLSL_INCLUDED
#define NEURAL_CLOUD_AMBIENT_GLSL_INCLUDED

float NeuralCloudAmbientDepth(vec3 position, vec3 planetPosition)
{
    return SampleShadowVolumeDensity(position, planetPosition, ambientVolume,
        uboShadowVolume.bottomVolumeRadius, uboShadowVolume.topVolumeRadius,
        uboShadowVolume.volumeOrigin.xyz, mat3(uboShadowVolume.worldToVolume));
}

#endif
