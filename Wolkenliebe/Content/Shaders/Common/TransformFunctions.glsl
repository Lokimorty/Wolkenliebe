#ifndef TRANSFORM_FUNCTIONS_GLSL_INCLUDED

#define TRANSFORM_FUNCTIONS_GLSL_INCLUDED

mat4 GetTranslationMatrix(vec3 pos)
{
    return transpose(mat4(
        vec4(1, 0, 0, pos.x),
        vec4(0, 1, 0, pos.y),
        vec4(0, 0, 1, pos.z),
        vec4(0, 0, 0, 1)
    ));
}

mat4 GetRotationMatrix(vec3 anglesDeg)
{
    anglesDeg = radians(anglesDeg);

    float cx = cos(anglesDeg.x);
    float sx = sin(anglesDeg.x);
    float cy = cos(anglesDeg.y);
    float sy = sin(anglesDeg.y);
    float cz = cos(anglesDeg.z);
    float sz = sin(anglesDeg.z);

    mat4 rotationX = transpose(mat4(
        vec4(1, 0, 0, 0),
        vec4(0, cx, -sx, 0),
        vec4(0, sx, cx, 0),
        vec4(0, 0, 0, 1)
    ));

    mat4 rotationY = transpose(mat4(
        vec4(cy, 0, sy, 0),
        vec4(0, 1, 0, 0),
        vec4(-sy, 0, cy, 0),
        vec4(0, 0, 0, 1)
    ));

    mat4 rotationZ = transpose(mat4(
        vec4(cz, -sz, 0, 0),
        vec4(sz, cz, 0, 0),
        vec4(0, 0, 1, 0),
        vec4(0, 0, 0, 1)
    ));

    return rotationY * rotationX * rotationZ;
}

mat4 GetScaleMatrix(vec3 scale)
{
    return transpose(mat4(
        vec4(scale.x, 0, 0, 0),
        vec4(0, scale.y, 0, 0),
        vec4(0, 0, scale.z, 0),
        vec4(0, 0, 0, 1)
    ));
}

// https://math.stackexchange.com/questions/180418/calculate-rotation-matrix-to-align-vector-a-to-vector-b-in-3d
mat4 FromToRotationMatrix(vec3 a, vec3 b)
{
    vec3 v = cross(a, b);
    float c = dot(a, b);

    mat3 V = mat3(
        0, v.z, -v.y,
        -v.z, 0, v.x,
        v.y, -v.x, 0
    );

    mat3 I = mat3(1.0);
    mat3 VPlusI = I + V;
    mat3 VSquared = V * V;
    float lastPart = (1.0 / (1.0 + c));
    mat3 halfMat = VSquared * lastPart;
    mat3 full3 = VPlusI + halfMat;

    mat4 full = mat4(1.0);
    full[0].xyz = full3[0];
    full[1].xyz = full3[1];
    full[2].xyz = full3[2];
    full[3] = vec4(0, 0, 0, 1);

    return (full);
}

#endif
