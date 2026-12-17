const float CLOUD_REFERENCE_DEPTH = 10000.0;

bool CloudCameraCut()
{
    mat4 current = global.camera.viewProjection;
    mat4 previous = uboCloudUpscaling.fallbackTemporalReprojectionMatrix;
    if (any(isnan(previous[3])) || any(isinf(previous[3])))
        return true;
    vec3 forward = vec3(current[0].w, current[1].w, current[2].w);
    vec4 axis = previous * vec4(forward, 0.0);
    if (max(abs(axis.x), abs(axis.y)) > 0.2 * axis.w)
        return true;
    vec3 now = vec3(current[0].y, current[1].y, current[2].y);
    vec3 old = vec3(previous[0].y, previous[1].y, previous[2].y);
    float currentScale = dot(now, now);
    float previousScale = dot(old, old);
    if (max(currentScale, previousScale) > 1.21 * min(currentScale, previousScale))
        return true;

    float altitude = length(uboCloudUpscaling.planetPosition.xyz) - uboCloudUpscaling.maxCloudRadius;
    float depth = max(CLOUD_REFERENCE_DEPTH, altitude);
    vec3 travel = abs(previous[3].xyw);
    return max(travel.x, travel.y) > 0.2 * depth || travel.z > 0.1 * depth;
}

bool SameCloudCamera()
{
    if (global.camera.simSpeed != 0.0)
        return false;
    mat4 change = global.camera.viewProjection - uboCloudUpscaling.fallbackTemporalReprojectionMatrix;
    vec4 axes = max(max(abs(change[0]), abs(change[1])), abs(change[2]));
    return all(lessThan(axes, vec4(1e-7))) && all(lessThan(abs(change[3]), vec4(0.0001)));
}

bool FixedCloudView(vec3 direction)
{
    if (global.camera.simSpeed != 0.0)
        return false;
    vec2 offset = GetMotionVectors(direction * CLOUD_REFERENCE_DEPTH, global.camera.viewProjection,
        uboCloudUpscaling.fallbackTemporalReprojectionMatrix) * uboCloudUpscaling.screenResolution;
    return dot(offset, offset) < 0.0001;
}
