struct Column
{
    float coverage;
    float kind;
};

Column WaterColumnAt(Weather weather, vec2 shift)
{
    vec2 uv = weather.uv + shift * uboCloudLayer.invDetailTextureScale;
    vec4 tiles = textureLod(sampler2D(globalTextures[uboCloudLayer.detailMapTextureId],
        samplers[uboCloudLayer.linearRepeatSamplerId]), uv, 0.0);
    vec2 detail = mix(tiles.rg, tiles.ba, weather.selector);
    const float erosion = DETAIL_MAP_EROSION_MAX_DEPTH;
    float margin = weather.coverage + erosion * (detail.x - 1.0);
    float coverage = clamp(margin / (1.0 - erosion), 0.0, detail.x);
    return Column(coverage, detail.y);
}

vec2 WaterProperties(float kind)
{
    int a, b;
    float blend;
    GetCloudTypeWeights(kind, uboCloudLayer.cloudTypesCount, a, b, blend);
    return mix(uboCloudLayer.cloudTypesData[a].xz, uboCloudLayer.cloudTypesData[b].xz, blend);
}

void SampleField(vec3 point, vec3 planet, float inner, float outer, bool water, vec2 weather,
    out vec3 color, out Stencil s, out vec2 properties)
{
    s.point = (uboCloudLayerDynamicData.worldToCloud * vec4(point, 1.0)).xyz;
    vec2 uv = calculateSphericalUV(s.point);
    s.height = GetHeightFraction(point, planet, inner, outer);
    color = GetLocalColor(uv, normalize(s.point));
    if (!water)
    {
        s.coverage = GetCoverageAndCloudType(s.point, inner, s.classification);
        s.shape = s.coverage + GetVerticalProfile(s.height, s.classification).x - 1.0;
        return;
    }

    vec2 grid = GetTilingGridUV(s.point, inner, uboCloudLayerDynamicData.detailMapFrame,
        uboCloudLayer.invDetailTextureScale);
    s.weather = Weather(grid, weather.x, weather.y);
    Column center = WaterColumnAt(s.weather, vec2(0.0));
    s.classification = center.kind;
    s.coverage = center.coverage;
    vec2 vertical = GetVerticalProfile(s.height, center.kind);
    s.shape = center.coverage + vertical.x - 1.0;
    s.gradient = vertical.y;
    properties = WaterProperties(center.kind);
    s.tile = LocateTile(s.point, uboCloudLayer.minInvNoiseScale, inner);
}
