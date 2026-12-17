float DiffuseSky(Stencil s, vec3 point, vec3 planet, vec3 up, float viewUp, float entering, float density, bool water)
{
    float rise = VerticalMass(s, s.height + 0.15) - VerticalMass(s, s.height - 0.15);
    if (!water)
        return clamp(0.42504 + 0.38216 * s.height + 0.05574 * viewUp - 0.10857 * s.shape
            - 0.26085 * rise + 0.21838 * viewUp * s.shape + 0.03025 * entering, 0.0, 1.0);
    float gradient = 0.5 * (AmbientMass(point + 380.0 * up, planet) - AmbientMass(point - 380.0 * up, planet));
    float mass = log(1.0 + NEURAL_CLOUD_WATER_DENSITY * 64.0 * density);
    return clamp(0.62379 + 0.34545 * s.height - 0.38631 * s.shape - 0.22361 * rise
        + 0.11156 * viewUp * s.shape - 0.18346 * gradient + 0.05109 * mass, 0.0, 1.0);
}

float GrazingBeam(Stencil s, vec3 sun, float inner, float outer, float extent, float axial,
    float phase, bool water, float scattering)
{
    vec3 direction = mat3(uboCloudLayerDynamicData.worldToCloud) * sun;
    vec3 finish = s.point + extent * direction;
    float scale = uboCloudLayer.invDetailTextureScale;
    DetailMapFrame frame = uboCloudLayerDynamicData.detailMapFrame;
    vec2 startUV = water ? s.weather.uv : GetTilingGridUV(s.point, inner, frame, scale);
    vec2 endUV = GetTilingGridUV(finish, inner, frame, scale);
    vec2 origin = calculateSphericalUV(s.point);
    vec2 span = calculateSphericalUV(finish) - origin;
    // Shortest arc across the longitude seam.
    span.x -= round(span.x);

    float detail = smoothstep(0.0, extent, -axial - extent);
    float budget = mix(32.0, 72.0, smoothstep(0.06, 0.40, scattering));
    float samples = water ? mix(10.0, budget, detail) : mix(6.0, 14.0, detail);
    float multiplier = water ? NEURAL_CLOUD_WATER_DENSITY : 1.0;
    bool red = volumetricTextureSingleChannelSpecialization > 0 || uboCloudLayer.volumetricTextureSingleChannel > 0;
    float curvature = 1.0 / (inner * (outer - inner));
    float depth = 0.0;
    float previous = 0.0;
    int count = int(ceil(samples));
    for (int i = 1; i <= count; ++i)
    {
        float u = min(float(i) / samples, 1.0);
        float end = u * (0.10 + 0.90 * u);
        float t = mix(previous, end, phase);
        float width = extent * (end - previous);
        previous = end;
        float distance = extent * t;
        vec3 position = s.point + distance * direction;
        vec4 map = textureLod(samplerCube(globalTextureCubes[uboCloudLayer.cloudColorTextureId],
            samplers[uboCloudLayer.linearRepeatSamplerId]), position, 0.0);
        float coverage = red ? map.r : map.a;
        float kind = water ? textureLod(sampler2D(globalTextures[uboCloudLayer.detailSelectorTextureId],
            samplers[uboCloudLayer.linearRepeatSamplerId]), origin + t * span, 0.0).r : coverage;
        Weather weather = Weather(mix(startUV, endUV, t), coverage, kind);
        Column column = WaterColumnAt(weather, vec2(0.0));
        if (column.coverage < 0.01)
            continue;

        float height = s.height + distance * (axial + 0.5 * distance) * curvature;
        vec2 vertical = GetVerticalProfile(height, column.kind);
        float shape = column.coverage + vertical.x - 1.0;
        if (shape < 0.01)
            continue;
        vec2 medium = water ? WaterProperties(column.kind) : uboCloudLayer.cloudTypesData[0].xz;
        float fraction = 1.0;
        if (shape - CLOUD_EROSION_MAX_DEPTH < 1.0 - medium.y)
        {
            Tile tile = LocateTile(position, uboCloudLayer.minInvNoiseScale, inner);
            float noise = ConeNoise(tile, noiseTexture, vec3(0.0), 0.0);
            float erosion;
            fraction = ApplyErosion(noise, shape, CLOUD_EROSION_MAX_DEPTH, medium.y, erosion);
        }
        depth += width * multiplier * fraction * medium.x * vertical.y;
        if (depth > 6.25)
            return 0.0;
    }
    return exp(-depth);
}
