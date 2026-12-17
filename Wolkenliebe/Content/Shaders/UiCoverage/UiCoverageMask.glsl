layout(set = UI_COVERAGE_MASK_SET, binding = 0) uniform sampler2D uiCoverageTileMask;

const int UI_COVERAGE_TILE_SHIFT = 3;

bool IsUiTileCovered(ivec2 tileCoord)
{
    if (any(greaterThanEqual(uvec2(tileCoord), uvec2(textureSize(uiCoverageTileMask, 0)))))
        return false;
    return texelFetch(uiCoverageTileMask, tileCoord, 0).r > 0.5;
}

bool IsUiTileCoveredFullRes(ivec2 fullResCoord)
{
    return IsUiTileCovered(fullResCoord >> UI_COVERAGE_TILE_SHIFT);
}

bool IsUiRangeCovered(ivec2 fullResMin, ivec2 fullResMax)
{
    ivec2 tileDims = textureSize(uiCoverageTileMask, 0);
    ivec2 t0 = clamp(fullResMin >> UI_COVERAGE_TILE_SHIFT, ivec2(0), tileDims - 1);
    ivec2 t1 = clamp(fullResMax >> UI_COVERAGE_TILE_SHIFT, ivec2(0), tileDims - 1);
    for (int ty = t0.y; ty <= t1.y; ++ty)
    {
        for (int tx = t0.x; tx <= t1.x; ++tx)
        {
            if (texelFetch(uiCoverageTileMask, ivec2(tx, ty), 0).r < 0.5)
                return false;
        }
    }
    return true;
}
