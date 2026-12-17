#ifndef SAMPLING_FUNCTIONS_GLSL_INCLUDED
#define SAMPLING_FUNCTIONS_GLSL_INCLUDED

#include "PrecisionFuncs.glsl"
#include "../Planet/ProceduralModifiersLibrary/Utils/HashFunctions.glsl"

// https://iquilezles.org/articles/hwinterpolation/
vec4 textureAccurate(sampler2D sam, vec2 uv)
{
    ivec2 ires = textureSize(sam, 0);
    vec2  fres = vec2(ires);

    vec2 st = (fract(uv)-0.5/fres)*fres;
    ivec2 i = ivec2( floor( st ) );
    vec2  w = fract( st );

    vec4 a = texelFetch( sam, (i+ivec2(0,0)), 0);
    vec4 b = texelFetch( sam, (i+ivec2(1,0)), 0);
    vec4 c = texelFetch( sam, (i+ivec2(0,1)), 0);
    vec4 d = texelFetch( sam, (i+ivec2(1,1)), 0);
    return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
}

vec4 textureAccurateSplitLod(texture2D tex, sampler sam, vec2 uv, int lod)
{
    ivec2 ires = textureSize(sampler2D(tex, sam), lod);
    vec2  fres = vec2(ires);

    vec2 st = (fract(uv)-0.5/fres)*fres;
    ivec2 i = ivec2( floor( st ) ) % ires;
    vec2  w = fract( st );

    vec4 a = texelFetch( sampler2D(tex, sam), (i+ivec2(0,0)), lod);
    vec4 b = texelFetch( sampler2D(tex, sam), ivec2((i.x+1) % ires.x,i.y), lod);
    vec4 c = texelFetch( sampler2D(tex, sam), ivec2(i.x,i.y+1), lod);
    vec4 d = texelFetch( sampler2D(tex, sam), ivec2((i.x+1) % ires.x,i.y+1), lod);
    return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
}

vec4 textureAccurateSplit(texture2D tex, sampler sam, vec2 uv)
{
    return textureAccurateSplitLod(tex, sam, uv, 0);
}

vec4 textureNiceAccurate(sampler2D sam, vec2 uv)
{
    vec2 textureResolution = vec2(textureSize(sam, 0));
    uv = uv * textureResolution + 0.5f;
    vec2 iuv = floor(uv);
    vec2 fuv = fract(uv);
    uv = iuv + fuv * fuv * (3.0f - 2.0f * fuv);
    uv = (uv - 0.5f) / textureResolution;
    return textureAccurate(sam, uv);
}

vec4 textureNiceAccurateSplitLod(texture2D tex, sampler sam, vec2 uv, int lod)
{
    vec2 textureResolution = vec2(textureSize(sampler2D(tex, sam), lod));
    uv = uv * textureResolution + 0.5f;
    vec2 iuv = floor(uv);
    vec2 fuv = fract(uv);
    uv = iuv + fuv * fuv * (3.0f - 2.0f * fuv);
    uv = (uv - 0.5f) / textureResolution;
    return textureAccurateSplitLod(tex, sam, uv, lod);
}

vec4 textureNiceAccurateSplit(texture2D tex, sampler sam, vec2 uv)
{
    return textureNiceAccurateSplitLod(tex, sam, uv, 0);
}

vec4 textureNiceAccurateSplitTrilinear(texture2D tex, sampler sam, vec2 uv, float lod)
{
    int currentLod = int(lod);
    float fractionalPart = lod - currentLod;
    int nextLod = currentLod + 1;

    return mix(textureNiceAccurateSplitLod(tex, sam, uv, currentLod),
    textureNiceAccurateSplitLod(tex, sam, uv, nextLod), fractionalPart);
}

vec4 textureLodSplitTrilinear(texture2D tex, sampler sam, vec2 uv, float lod)
{
    int currentLod = int(lod);
    float fractionalPart = lod - currentLod;
    int nextLod = currentLod + 1;

    return mix(textureLod(sampler2D(tex, sam), uv, float(currentLod)),
    textureLod(sampler2D(tex, sam), uv, float(nextLod)), fractionalPart);
}

vec4 textureNice(sampler2D sam, vec2 uv)
{
    vec2 textureResolution = vec2(textureSize(sam, 0));
    uv = uv * textureResolution + 0.5f;
    vec2 iuv = floor(uv);
    vec2 fuv = fract(uv);
    uv = iuv + fuv * fuv * (3.0f - 2.0f * fuv);
    uv = (uv - 0.5f) / textureResolution;
    return textureLod(sam, uv, 0);
}

vec4 textureNiceSplit(texture2D tex, sampler sam, vec2 uv)
{
    vec2 textureResolution = vec2(textureSize(sampler2D(tex, sam), 0));
    uv = uv * textureResolution + 0.5f;
    vec2 iuv = floor(uv);
    vec2 fuv = fract(uv);
    uv = iuv + fuv * fuv * (3.0f - 2.0f * fuv);
    uv = (uv - 0.5f) / textureResolution;
    return textureLod(sampler2D(tex, sam), uv, 0);
}

vec4 Cubic(float v)
{
    vec4 n = vec4(1.0, 2.0, 3.0, 4.0) - v;
    vec4 s = (n * n * n) * (1.0 / 6.0);

    vec4 o;
    o.x = s.x;
    o.y = s.y - 4.0 * s.x;
    o.z = s.z - 4.0 * s.y + 6.0 * s.x;
    o.w = 1.0 - o.x - o.y - o.z;

    return o;
}

vec4 CatmullRomWeights(float t)
{
    float t2 = t * t;
    float t3 = t2 * t;
    return vec4(
    -0.5 * t3 + 1.0 * t2 - 0.5 * t,
    1.5 * t3 - 2.5 * t2 + 1.0,
    -1.5 * t3 + 2.0 * t2 + 0.5 * t,
    0.5 * t3 - 0.5 * t2
    );
}

vec4 TextureBicubicLod(sampler2D tex, vec2 texCoords, int lod)
{
    vec2 texSize = vec2(textureSize(tex, lod));
    vec2 invTexSize = 1.0 / texSize;

    texCoords = texCoords * texSize - 0.5;

    vec2 fxy = fract(texCoords);
    texCoords -= fxy;

    vec4 xcubic = CatmullRomWeights(fxy.x);
    vec4 ycubic = CatmullRomWeights(fxy.y);

    vec4 c = texCoords.xxyy + vec2 (-0.5, +1.5).xyxy;

    vec4 s = vec4(xcubic.xz + xcubic.yw, ycubic.xz + ycubic.yw);
    vec4 offset = c + vec4 (xcubic.yw, ycubic.yw) / s;

    offset *= invTexSize.xxyy;

    vec4 sample0 = textureLod(tex, offset.xz, lod);
    vec4 sample1 = textureLod(tex, offset.yz, lod);
    vec4 sample2 = textureLod(tex, offset.xw, lod);
    vec4 sample3 = textureLod(tex, offset.yw, lod);

    float sx = s.x / (s.x + s.y);
    float sy = s.z / (s.z + s.w);

    return mix(mix(sample3, sample2, sx), mix(sample1, sample0, sx), sy);
}

vec2 DirectionToCubemap(vec3 dir, out int face)
{
    vec3 a = abs(dir);
    vec2 uv;

    if (a.x >= a.y && a.x >= a.z)
    {
        if (dir.x > 0.0)
        {
            // +X
            face = 0;
            uv = vec2(-dir.z, -dir.y) / a.x;
        }
        else
        {
            // -X
            face = 1;
            uv = vec2( dir.z, -dir.y) / a.x;
        }
    }
    else if (a.y >= a.x && a.y >= a.z)
    {
        if (dir.y > 0.0)
        {
            // +Y
            face = 2;
            uv = vec2( dir.x,  dir.z) / a.y;
        }
        else
        {
            // -Y
            face = 3;
            uv = vec2( dir.x, -dir.z) / a.y;
        }
    }
    else
    {
        if (dir.z > 0.0)
        {
            // +Z
            face = 4;
            uv = vec2( dir.x, -dir.y) / a.z;
        }
        else
        {
            // -Z
            face = 5;
            uv = vec2(-dir.x, -dir.y) / a.z;
        }
    }

    uv = uv * 0.5 + 0.5;
    return uv;
}

vec3 CalculateUnitNormalFromCubemapFace(vec2 uv, int faceId)
{
    uv = uv * 2.0f - 1.0f;

    vec3 normal;
    if (faceId == 0)  // +X
    {
        normal = vec3(1.0f, -uv.y, -uv.x);
    }
    else if (faceId == 1)  // -X
    {
        normal = vec3(-1.0f, -uv.y, uv.x);
    }
    else if (faceId == 2)  // +Y
    {
        normal = vec3(uv.x, 1.0f, uv.y);
    }
    else if (faceId == 3)  // -Y
    {
        normal = vec3(uv.x, -1.0f, -uv.y);
    }
    else if (faceId == 4)  // +Z
    {
        normal = vec3(uv.x, -uv.y, 1.0f);
    }
    else  // -Z
    {
        normal = vec3(-uv.x, -uv.y, -1.0f);
    }

    return normalize(normal);
}

vec3 CalculateNormalFromCubemapFace(vec2 uv, int faceId)
{
    uv = uv * 2.0f - 1.0f;

    vec3 normal;
    if (faceId == 0)  // +X
    {
        normal = vec3(1.0f, -uv.y, -uv.x);
    }
    else if (faceId == 1)  // -X
    {
        normal = vec3(-1.0f, -uv.y, uv.x);
    }
    else if (faceId == 2)  // +Y
    {
        normal = vec3(uv.x, 1.0f, uv.y);
    }
    else if (faceId == 3)  // -Y
    {
        normal = vec3(uv.x, -1.0f, -uv.y);
    }
    else if (faceId == 4)  // +Z
    {
        normal = vec3(uv.x, -uv.y, 1.0f);
    }
    else  // -Z
    {
        normal = vec3(-uv.x, -uv.y, -1.0f);
    }

    return normal;
}

vec2 UnfoldCubeFaceUv(vec2 uv)
{
    vec2 c = uv * 2.0f - 1.0f;
    vec2 a = abs(c);

    if (a.x > 1.0f && a.y > 1.0f)
    {
        c = clamp(c, -1.0f, 1.0f);
    }
    else if (a.x > 1.0f)
    {
        float t = 2.0f - a.x;
        c = vec2(sign(c.x) / t, c.y / t);
    }
    else if (a.y > 1.0f)
    {
        float t = 2.0f - a.y;
        c = vec2(c.x / t, sign(c.y) / t);
    }

    return c * 0.5f + 0.5f;
}

float SampleCubeFacePointR(textureCube tex, sampler sam, vec2 uv, int face, int lod)
{
    vec3 dir = CalculateNormalFromCubemapFace(UnfoldCubeFaceUv(uv), face);
    return textureLod(samplerCube(tex, sam), dir, float(lod)).r;
}

float BicubicTapsR(textureCube tex, sampler sam, vec2 topLeft, vec2 frac, int face, float invFaceSize, int lod)
{
    vec4 wx = CatmullRomWeights(frac.x);
    vec4 wy = CatmullRomWeights(frac.y);

    float x0 = (topLeft.x - 0.5) * invFaceSize;
    float x1 = (topLeft.x + 0.5) * invFaceSize;
    float x2 = (topLeft.x + 1.5) * invFaceSize;
    float x3 = (topLeft.x + 2.5) * invFaceSize;

    float y0 = (topLeft.y - 0.5) * invFaceSize;
    float y1 = (topLeft.y + 0.5) * invFaceSize;
    float y2 = (topLeft.y + 1.5) * invFaceSize;
    float y3 = (topLeft.y + 2.5) * invFaceSize;

    float r0 = wx.x * SampleCubeFacePointR(tex, sam, vec2(x0, y0), face, lod)
    + wx.y * SampleCubeFacePointR(tex, sam, vec2(x1, y0), face, lod)
    + wx.z * SampleCubeFacePointR(tex, sam, vec2(x2, y0), face, lod)
    + wx.w * SampleCubeFacePointR(tex, sam, vec2(x3, y0), face, lod);

    float r1 = wx.x * SampleCubeFacePointR(tex, sam, vec2(x0, y1), face, lod)
    + wx.y * SampleCubeFacePointR(tex, sam, vec2(x1, y1), face, lod)
    + wx.z * SampleCubeFacePointR(tex, sam, vec2(x2, y1), face, lod)
    + wx.w * SampleCubeFacePointR(tex, sam, vec2(x3, y1), face, lod);

    float r2 = wx.x * SampleCubeFacePointR(tex, sam, vec2(x0, y2), face, lod)
    + wx.y * SampleCubeFacePointR(tex, sam, vec2(x1, y2), face, lod)
    + wx.z * SampleCubeFacePointR(tex, sam, vec2(x2, y2), face, lod)
    + wx.w * SampleCubeFacePointR(tex, sam, vec2(x3, y2), face, lod);

    float r3 = wx.x * SampleCubeFacePointR(tex, sam, vec2(x0, y3), face, lod)
    + wx.y * SampleCubeFacePointR(tex, sam, vec2(x1, y3), face, lod)
    + wx.z * SampleCubeFacePointR(tex, sam, vec2(x2, y3), face, lod)
    + wx.w * SampleCubeFacePointR(tex, sam, vec2(x3, y3), face, lod);

    return wy.x * r0 + wy.y * r1 + wy.z * r2 + wy.w * r3;
}

float TextureBicubicLodCubemapR(textureCube tex, sampler sam, vec3 direction, int lod)
{
    int face;
    vec2 uv = DirectionToCubemap(direction, face);

    float faceSize = float(textureSize(samplerCube(tex, sam), lod).x);

    vec2 texCoords = uv * faceSize - 0.5;
    vec2 topLeft = floor(texCoords);
    vec2 frac = texCoords - topLeft;

    return BicubicTapsR(tex, sam, topLeft, frac, face, 1.0 / faceSize, lod);
}

float TextureBicubicLodCubemapAnchoredR(textureCube tex, sampler sam, CubemapAnchor a, int lod)
{
    if (!CubemapAnchorIsUsable(a))
        return TextureBicubicLodCubemapR(tex, sam, a.direction, lod);

    float faceSize = float(textureSize(samplerCube(tex, sam), lod).x);

    vec2 topLeft, frac;
    AnchoredTexelCoord(a, faceSize, topLeft, frac);

    return BicubicTapsR(tex, sam, topLeft, frac, a.face, 1.0 / faceSize, lod);
}

// Point sampling with manual interpolation between mip levels.
float SampleHeightmapBicubicTrilinear(textureCube tex, sampler sam, vec3 texCoords, float lod)
{
    int currentLod = int(lod);
    float fractionalPart = lod - currentLod;
    int nextLod = currentLod + 1;

    return (1 - fractionalPart) * TextureBicubicLodCubemapR(tex, sam, texCoords, currentLod).r + TextureBicubicLodCubemapR(tex, sam, texCoords, nextLod).r * fractionalPart;
}

float SampleHeightmapBicubicTrilinearAnchored(textureCube tex, sampler sam, CubemapAnchor a, float lod)
{
    int currentLod = int(lod);
    float fractionalPart = lod - currentLod;
    int nextLod = currentLod + 1;

    return (1 - fractionalPart) * TextureBicubicLodCubemapAnchoredR(tex, sam, a, currentLod)
         + fractionalPart * TextureBicubicLodCubemapAnchoredR(tex, sam, a, nextLod);
}

vec4 SampleCubeFacePoint(textureCube tex, sampler sam, vec2 uv, int face, int lod)
{
    vec3 dir = CalculateNormalFromCubemapFace(UnfoldCubeFaceUv(uv), face);
    return textureLod(samplerCube(tex, sam), dir, float(lod));
}

vec4 BilinearTaps(textureCube tex, sampler sam, vec2 topLeft, vec2 frac, int face, float invFaceSize, int lod)
{
    float x0 = (topLeft.x + 0.5) * invFaceSize;
    float x1 = (topLeft.x + 1.5) * invFaceSize;

    float y0 = (topLeft.y + 0.5) * invFaceSize;
    float y1 = (topLeft.y + 1.5) * invFaceSize;

    vec4 s00 = SampleCubeFacePoint(tex, sam, vec2(x0, y0), face, lod);
    vec4 s10 = SampleCubeFacePoint(tex, sam, vec2(x1, y0), face, lod);
    vec4 s01 = SampleCubeFacePoint(tex, sam, vec2(x0, y1), face, lod);
    vec4 s11 = SampleCubeFacePoint(tex, sam, vec2(x1, y1), face, lod);

    vec4 top = s00 * (1.0 - frac.x) + s10 * frac.x;
    vec4 bottom = s01 * (1.0 - frac.x) + s11 * frac.x;

    return top * (1.0 - frac.y) + bottom * frac.y;
}

vec4 TextureBilinearLodCubemap(textureCube tex, sampler sam, vec3 direction, int lod)
{
    int face;
    vec2 uv = DirectionToCubemap(direction, face);

    float faceSize = float(textureSize(samplerCube(tex, sam), lod).x);

    vec2 texCoords = uv * faceSize - 0.5;
    vec2 topLeft = floor(texCoords);
    vec2 frac = texCoords - topLeft;

    return BilinearTaps(tex, sam, topLeft, frac, face, 1.0 / faceSize, lod);
}

vec4 TextureBilinearLodCubemapAnchored(textureCube tex, sampler sam, CubemapAnchor a, int lod)
{
    if (!CubemapAnchorIsUsable(a))
        return TextureBilinearLodCubemap(tex, sam, a.direction, lod);

    float faceSize = float(textureSize(samplerCube(tex, sam), lod).x);

    vec2 topLeft, frac;
    AnchoredTexelCoord(a, faceSize, topLeft, frac);

    return BilinearTaps(tex, sam, topLeft, frac, a.face, 1.0 / faceSize, lod);
}

vec4 TextureBilinearManual(texture2D tex, sampler sam, vec2 uv, vec2 texSize, vec2 texelSize)
{
    vec2 texel = fract(uv) * texSize - 0.5;
    vec2 base  = floor(texel);
    vec2 f = texel - base;

    vec2 uva = (base + vec2(0.5, 0.5)) * texelSize;
    vec2 uvb = (base + vec2(1.5, 0.5)) * texelSize;
    vec2 uvc = (base + vec2(0.5, 1.5)) * texelSize;
    vec2 uvd = (base + vec2(1.5, 1.5)) * texelSize;

    vec4 ta = textureLod(sampler2D(tex, sam), uva, 0.0);
    vec4 tb = textureLod(sampler2D(tex, sam), uvb, 0.0);
    vec4 tc = textureLod(sampler2D(tex, sam), uvc, 0.0);
    vec4 td = textureLod(sampler2D(tex, sam), uvd, 0.0);

    vec4 top = ta + (tb - ta) * f.x;
    vec4 bottom = tc + (td - tc) * f.x;
    vec4 result = top + (bottom - top) * f.y;

    return result;
}

// Inigo Quilez, https://iquilezles.org/articles/texturerepetition/

// The MIT License
// Copyright © 2015 Inigo Quilez
// Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions: The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
// https://www.youtube.com/c/InigoQuilez
// https://iquilezles.org

vec4 textureNoTileLodReduced(texture2D tex, sampler sam, ivec2 tile, vec2 fuv)
{
    vec2 texSize = vec2(textureSize(sampler2D(tex, sam), 0));
    vec2 texelSize = 1.0 / texSize;

    vec4 ofa = hash4_simple( tile + ivec2(0,0) );
    vec4 ofb = hash4_simple( tile + ivec2(1,0) );
    vec4 ofc = hash4_simple( tile + ivec2(0,1) );
    vec4 ofd = hash4_simple( tile + ivec2(1,1) );

    ofa.zw = sign( ofa.zw-0.5 );
    ofb.zw = sign( ofb.zw-0.5 );
    ofc.zw = sign( ofc.zw-0.5 );
    ofd.zw = sign( ofd.zw-0.5 );

    vec2 uva = fuv*ofa.zw + ofa.xy;
    vec2 uvb = fuv*ofb.zw + ofb.xy;
    vec2 uvc = fuv*ofc.zw + ofc.xy;
    vec2 uvd = fuv*ofd.zw + ofd.xy;

    vec4 ta = TextureBilinearManual( tex, sam, uva, texSize, texelSize );
    vec4 tb = TextureBilinearManual( tex, sam, uvb, texSize, texelSize );
    vec4 tc = TextureBilinearManual( tex, sam, uvc, texSize, texelSize );
    vec4 td = TextureBilinearManual( tex, sam, uvd, texSize, texelSize );

    vec2 b = smoothstep( 0.25, 0.75, fuv );

    vec4 top = ta + (tb - ta) * b.x;
    vec4 bottom = tc + (td - tc) * b.x;
    vec4 result = top + (bottom - top) * b.y;

    return result;
}

vec4 textureNoTileLodReducedHardware(texture2D tex, sampler sam, ivec2 tile, vec2 fuv, float lod)
{
    vec4 ofa = hash4_simple( tile + ivec2(0,0) );
    vec4 ofb = hash4_simple( tile + ivec2(1,0) );
    vec4 ofc = hash4_simple( tile + ivec2(0,1) );
    vec4 ofd = hash4_simple( tile + ivec2(1,1) );

    ofa.zw = sign( ofa.zw-0.5 );
    ofb.zw = sign( ofb.zw-0.5 );
    ofc.zw = sign( ofc.zw-0.5 );
    ofd.zw = sign( ofd.zw-0.5 );

    vec4 ta = textureLod( sampler2D(tex, sam), fuv*ofa.zw + ofa.xy, lod );
    vec4 tb = textureLod( sampler2D(tex, sam), fuv*ofb.zw + ofb.xy, lod );
    vec4 tc = textureLod( sampler2D(tex, sam), fuv*ofc.zw + ofc.xy, lod );
    vec4 td = textureLod( sampler2D(tex, sam), fuv*ofd.zw + ofd.xy, lod );

    vec2 b = smoothstep( 0.25, 0.75, fuv );

    vec4 top = ta + (tb - ta) * b.x;
    vec4 bottom = tc + (td - tc) * b.x;
    return top + (bottom - top) * b.y;
}

vec4 TextureBicubicHardwareLod(texture2D tex, sampler sam, vec2 uv, vec2 texSize, vec2 invTexSize, float lod)
{
    vec2 texel = uv * texSize - 0.5;
    vec2 base = floor(texel);
    vec2 f = texel - base;

    vec4 xw = Cubic(f.x);
    vec4 yw = Cubic(f.y);

    vec4 s = vec4(xw.xz + xw.yw, yw.xz + yw.yw);
    vec4 offset = base.xxyy + vec2(-0.5, 1.5).xyxy + vec4(xw.yw, yw.yw) / s;
    offset *= invTexSize.xxyy;

    vec4 t0 = textureLod(sampler2D(tex, sam), offset.xz, lod);
    vec4 t1 = textureLod(sampler2D(tex, sam), offset.yz, lod);
    vec4 t2 = textureLod(sampler2D(tex, sam), offset.xw, lod);
    vec4 t3 = textureLod(sampler2D(tex, sam), offset.yw, lod);

    float sx = s.x / (s.x + s.y);
    float sy = s.z / (s.z + s.w);

    return mix(mix(t3, t2, sx), mix(t1, t0, sx), sy);
}

vec4 textureNoTileLodReducedBicubic(texture2D tex, sampler sam, ivec2 tile, vec2 fuv, float lod)
{
    vec2 texSize = vec2(textureSize(sampler2D(tex, sam), int(lod)));
    vec2 invTexSize = 1.0 / texSize;

    vec4 ofa = hash4_simple( tile + ivec2(0,0) );
    vec4 ofb = hash4_simple( tile + ivec2(1,0) );
    vec4 ofc = hash4_simple( tile + ivec2(0,1) );
    vec4 ofd = hash4_simple( tile + ivec2(1,1) );

    ofa.zw = sign( ofa.zw-0.5 );
    ofb.zw = sign( ofb.zw-0.5 );
    ofc.zw = sign( ofc.zw-0.5 );
    ofd.zw = sign( ofd.zw-0.5 );

    vec4 ta = TextureBicubicHardwareLod( tex, sam, fuv*ofa.zw + ofa.xy, texSize, invTexSize, lod );
    vec4 tb = TextureBicubicHardwareLod( tex, sam, fuv*ofb.zw + ofb.xy, texSize, invTexSize, lod );
    vec4 tc = TextureBicubicHardwareLod( tex, sam, fuv*ofc.zw + ofc.xy, texSize, invTexSize, lod );
    vec4 td = TextureBicubicHardwareLod( tex, sam, fuv*ofd.zw + ofd.xy, texSize, invTexSize, lod );

    vec2 b = smoothstep( 0.25, 0.75, fuv );

    vec4 top = ta + (tb - ta) * b.x;
    vec4 bottom = tc + (td - tc) * b.x;
    return top + (bottom - top) * b.y;
}

vec4 textureNoTileLod(texture2D tex, sampler sam, vec2 uv)
{
    return textureNoTileLodReduced(tex, sam, ivec2(floor(uv)), fract(uv));
}

#endif
