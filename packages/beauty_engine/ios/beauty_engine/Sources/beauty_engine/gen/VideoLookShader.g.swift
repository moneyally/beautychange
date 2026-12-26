// 만든 파일 (tool/video_shader.sh) — 손으로 고치지 않는다. 원본 지문: a73626f4f0989b52b408dbe8c8724c4abf988b5ee2658454cb96dde0d9df4df9
enum VideoLookShader {
  static let source = #"""
#pragma clang diagnostic ignored "-Wmissing-prototypes"

#include <metal_stdlib>
#include <simd/simd.h>

using namespace metal;

// Implementation of the GLSL mod() function, which is slightly different than Metal fmod()
template<typename Tx, typename Ty>
inline Tx mod(Tx x, Ty y)
{
    return x - y * floor(x / y);
}

// Implementation of the GLSL radians() function
template<typename T>
inline T radians(T d)
{
    return d * T(0.01745329251);
}

// Implementation of the GLSL degrees() function
template<typename T>
inline T degrees(T r)
{
    return r * T(57.2957795131);
}

struct Params
{
    float4 uMain;
    float4 uFrom;
    float4 uDown;
    float4 uLeft;
    float4 uSkin;
    float4 uFx;
    float4 uGrain;
    float4 uPair;
    float4 uInner;
    float4 uEye0;
    float4 uEye1;
    float4 uEye2;
    float4 uEye3;
    float4 uEye4;
    float4 uEye5;
};

struct videoLook_out
{
    float4 fragColor [[color(0)]];
};

struct videoLook_in
{
    float2 vPos [[user(locn0)]];
};

static inline __attribute__((always_inline))
float2 eyeSource(thread const float2& p, thread const float4& e, constant Params& v_143)
{
    float2 v = p - e.xy;
    float rho = length(v * float2(1.0, v_143.uMain.y / v_143.uMain.x));
    bool _1738 = e.w == 0.0;
    bool _1746;
    if (!_1738)
    {
        _1746 = rho >= e.z;
    }
    else
    {
        _1746 = _1738;
    }
    if (_1746)
    {
        return p;
    }
    float t = (rho / e.z) - 1.0;
    return e.xy + (v * (1.0 - ((t * t) * e.w)));
}

static inline __attribute__((always_inline))
float2 eyesSource(thread float2& p, constant Params& v_143)
{
    float2 param = p;
    float4 param_1 = v_143.uEye0;
    p = eyeSource(param, param_1, v_143);
    float2 param_2 = p;
    float4 param_3 = v_143.uEye1;
    p = eyeSource(param_2, param_3, v_143);
    float2 param_4 = p;
    float4 param_5 = v_143.uEye2;
    p = eyeSource(param_4, param_5, v_143);
    float2 param_6 = p;
    float4 param_7 = v_143.uEye3;
    p = eyeSource(param_6, param_7, v_143);
    float2 param_8 = p;
    float4 param_9 = v_143.uEye4;
    p = eyeSource(param_8, param_9, v_143);
    float2 param_10 = p;
    float4 param_11 = v_143.uEye5;
    return eyeSource(param_10, param_11, v_143);
}

static inline __attribute__((always_inline))
float4 source(thread float2& p, texture2d<float> uImage, sampler uImageSmplr, constant Params& v_143)
{
    p = fast::clamp(p, float2(0.0), float2(1.0));
    return float4(uImage.sample(uImageSmplr, ((v_143.uFrom.xy + (v_143.uFrom.zw * p.x)) + (v_143.uDown.xy * p.y))).xyz, 1.0);
}

static inline __attribute__((always_inline))
float3 sampleLeft(thread const float& size, thread const float3& c, texture2d<float> uLutLeft, sampler uLutLeftSmplr)
{
    float n = size - 1.0;
    float3 f = fast::clamp(c, float3(0.0), float3(1.0)) * n;
    float3 i0 = fast::min(floor(f), float3(n - 1.0));
    float3 d = f - i0;
    float r0 = i0.x;
    float g0 = i0.y;
    float b0 = i0.z;
    float3 c000 = uLutLeft.sample(uLutLeftSmplr, float2(((r0 + (b0 * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz;
    float3 c111 = uLutLeft.sample(uLutLeftSmplr, float2((((r0 + 1.0) + ((b0 + 1.0) * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz;
    if (d.x >= d.y)
    {
        if (d.y >= d.z)
        {
            return (((c000 * (1.0 - d.x)) + (uLutLeft.sample(uLutLeftSmplr, float2((((r0 + 1.0) + (b0 * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.x - d.y))) + (uLutLeft.sample(uLutLeftSmplr, float2((((r0 + 1.0) + (b0 * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.y - d.z))) + (c111 * d.z);
        }
        else
        {
            if (d.x >= d.z)
            {
                return (((c000 * (1.0 - d.x)) + (uLutLeft.sample(uLutLeftSmplr, float2((((r0 + 1.0) + (b0 * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.x - d.z))) + (uLutLeft.sample(uLutLeftSmplr, float2((((r0 + 1.0) + ((b0 + 1.0) * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.z - d.y))) + (c111 * d.y);
            }
        }
        return (((c000 * (1.0 - d.z)) + (uLutLeft.sample(uLutLeftSmplr, float2(((r0 + ((b0 + 1.0) * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.z - d.x))) + (uLutLeft.sample(uLutLeftSmplr, float2((((r0 + 1.0) + ((b0 + 1.0) * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.x - d.y))) + (c111 * d.y);
    }
    if (d.z >= d.y)
    {
        return (((c000 * (1.0 - d.z)) + (uLutLeft.sample(uLutLeftSmplr, float2(((r0 + ((b0 + 1.0) * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.z - d.y))) + (uLutLeft.sample(uLutLeftSmplr, float2(((r0 + ((b0 + 1.0) * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.y - d.x))) + (c111 * d.x);
    }
    else
    {
        if (d.z >= d.x)
        {
            return (((c000 * (1.0 - d.y)) + (uLutLeft.sample(uLutLeftSmplr, float2(((r0 + (b0 * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.y - d.z))) + (uLutLeft.sample(uLutLeftSmplr, float2(((r0 + ((b0 + 1.0) * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.z - d.x))) + (c111 * d.x);
        }
    }
    return (((c000 * (1.0 - d.y)) + (uLutLeft.sample(uLutLeftSmplr, float2(((r0 + (b0 * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.y - d.x))) + (uLutLeft.sample(uLutLeftSmplr, float2((((r0 + 1.0) + (b0 * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.x - d.z))) + (c111 * d.z);
}

static inline __attribute__((always_inline))
float3 rgbToHsv(thread const float3& c)
{
    float mx = fast::max(c.x, fast::max(c.y, c.z));
    float mn = fast::min(c.x, fast::min(c.y, c.z));
    float d = mx - mn;
    float h = 0.0;
    if (d > 0.0)
    {
        if (mx == c.x)
        {
            h = 60.0 * mod((c.y - c.z) / d, 6.0);
        }
        else
        {
            if (mx == c.y)
            {
                h = 60.0 * (((c.z - c.x) / d) + 2.0);
            }
            else
            {
                h = 60.0 * (((c.x - c.y) / d) + 4.0);
            }
        }
    }
    if (h < 0.0)
    {
        h += 360.0;
    }
    float _994;
    if (mx <= 0.0)
    {
        _994 = 0.0;
    }
    else
    {
        _994 = d / mx;
    }
    return float3(h, _994, mx);
}

static inline __attribute__((always_inline))
float3 toLinear(thread const float3& c)
{
    return mix(c / float3(12.9200000762939453125), pow((c + float3(0.054999999701976776123046875)) / float3(1.05499994754791259765625), float3(2.400000095367431640625)), step(float3(0.040449999272823333740234375), c));
}

static inline __attribute__((always_inline))
float cbrtSigned(thread const float& x)
{
    return sign(x) * pow(abs(x), 0.3333333432674407958984375);
}

static inline __attribute__((always_inline))
float3 srgbToOkLch(thread const float3& c)
{
    float3 param = c;
    float3 lin = toLinear(param);
    float param_1 = dot(float3(0.4122214615345001220703125, 0.536332547664642333984375, 0.0514459945261478424072265625), lin);
    float l = cbrtSigned(param_1);
    float param_2 = dot(float3(0.21190349757671356201171875, 0.680699527263641357421875, 0.10739696025848388671875), lin);
    float m = cbrtSigned(param_2);
    float param_3 = dot(float3(0.0883024632930755615234375, 0.28171885013580322265625, 0.629978716373443603515625), lin);
    float s = cbrtSigned(param_3);
    float okL = ((0.2104542553424835205078125 * l) + (0.793617784976959228515625 * m)) - (0.004072046838700771331787109375 * s);
    float okA = ((1.9779984951019287109375 * l) - (2.428592205047607421875 * m)) + (0.4505937099456787109375 * s);
    float okB = ((0.025904037058353424072265625 * l) + (0.782771766185760498046875 * m)) - (0.8086757659912109375 * s);
    float h = degrees(precise::atan2(okB, okA));
    float _808;
    if (h < 0.0)
    {
        _808 = h + 360.0;
    }
    else
    {
        _808 = h;
    }
    return float3(okL, length(float2(okA, okB)), _808);
}

static inline __attribute__((always_inline))
float hueDelta(thread const float& from, thread const float& to)
{
    return mod((to - from) + 540.0, 360.0) - 180.0;
}

static inline __attribute__((always_inline))
float softCap(thread const float& x, thread const float& m)
{
    return x / sqrt(1.0 + ((x / m) * (x / m)));
}

static inline __attribute__((always_inline))
float cube(thread const float& x)
{
    return (x * x) * x;
}

static inline __attribute__((always_inline))
float3 toSrgb(thread float3& c)
{
    c = fast::max(c, float3(0.0));
    return mix(c * 12.9200000762939453125, (pow(c, float3(0.4166666567325592041015625)) * 1.05499994754791259765625) - float3(0.054999999701976776123046875), step(float3(0.003130800090730190277099609375), c));
}

static inline __attribute__((always_inline))
float3 okLchToSrgb(thread const float3& v)
{
    float hr = radians(v.z);
    float a = v.y * cos(hr);
    float b = v.y * sin(hr);
    float param = (v.x + (0.3963377773761749267578125 * a)) + (0.21580375730991363525390625 * b);
    float l = cube(param);
    float param_1 = (v.x - (0.1055613458156585693359375 * a)) - (0.06385417282581329345703125 * b);
    float m = cube(param_1);
    float param_2 = (v.x - (0.089484177529811859130859375 * a)) - (1.2914855480194091796875 * b);
    float s = cube(param_2);
    float3 param_3 = float3(((4.076741695404052734375 * l) - (3.30771160125732421875 * m)) + (0.2309699356555938720703125 * s), (((-1.26843798160552978515625) * l) + (2.60975742340087890625 * m)) - (0.341319382190704345703125 * s), (((-0.0041960864327847957611083984375) * l) - (0.70341861248016357421875 * m)) + (1.7076146602630615234375 * s));
    float3 _910 = toSrgb(param_3);
    return _910;
}

static inline __attribute__((always_inline))
float3 protectSkin(thread const float3& inputColor, thread const float3& outputColor, thread const float& amount)
{
    float3 param = inputColor;
    float3 hsv = rgbToHsv(param);
    float pale = 1.0 - smoothstep(0.0500000007450580596923828125, 0.180000007152557373046875, hsv.y);
    float far = 180.0 - abs(abs(hsv.x - 30.0) - 180.0);
    float hueW = 1.0 - smoothstep(18.0 - (8.0 * pale), 28.0 + (42.0 * pale), far);
    float satW = smoothstep(0.014999999664723873138427734375, 0.0500000007450580596923828125, hsv.y) * (1.0 - smoothstep(0.699999988079071044921875, 0.85000002384185791015625, hsv.y));
    float valW = smoothstep(0.0199999995529651641845703125, 0.0599999986588954925537109375, hsv.z);
    float w = ((hueW * satW) * valW) * amount;
    if (w <= 0.0)
    {
        return outputColor;
    }
    float3 param_1 = inputColor;
    float3 a = srgbToOkLch(param_1);
    float3 param_2 = outputColor;
    float3 b = srgbToOkLch(param_2);
    float param_3 = a.z;
    float param_4 = b.z;
    float dh = hueDelta(param_3, param_4);
    float dc = b.y - a.y;
    float param_5 = dh;
    float param_6 = 4.0;
    float h2 = dh + ((softCap(param_5, param_6) - dh) * w);
    float cm = 0.100000001490116119384765625 * fast::max(a.y, 0.0199999995529651641845703125);
    float param_7 = dc;
    float param_8 = cm;
    float c2 = dc + ((softCap(param_7, param_8) - dc) * w);
    float3 param_9 = float3(b.x, fast::max(0.0, a.y + c2), a.z + h2);
    return fast::clamp(okLchToSrgb(param_9), float3(0.0), float3(1.0));
}

static inline __attribute__((always_inline))
float3 finish(thread const float4& p, thread const float3& src, thread const float3& graded)
{
    float3 mixed = mix(src, fast::clamp(graded, float3(0.0), float3(1.0)), float3(p.y));
    float3 _1178;
    if (p.z > 0.0)
    {
        float3 param = src;
        float3 param_1 = mixed;
        float param_2 = p.z;
        _1178 = protectSkin(param, param_1, param_2);
    }
    else
    {
        _1178 = mixed;
    }
    return _1178;
}

static inline __attribute__((always_inline))
float3 unpremul(thread const float4& p)
{
    float3 _1237;
    if (p.w > 0.0)
    {
        _1237 = p.xyz / float3(p.w);
    }
    else
    {
        _1237 = p.xyz;
    }
    return _1237;
}

static inline __attribute__((always_inline))
float3 blurAt(thread const float2& uv, thread const float& share, texture2d<float> uImage, sampler uImageSmplr, constant Params& v_143)
{
    float sigma = fast::max(v_143.uMain.x, v_143.uMain.y) * share;
    float2 px = float2(1.0) / v_143.uMain.xy;
    float2 param = uv;
    float4 _1271 = source(param, uImage, uImageSmplr, v_143);
    float4 param_1 = _1271;
    float3 sum = unpremul(param_1);
    float wsum = 1.0;
    for (int i = 0; i < 6; i++)
    {
        float a = float(i) * 1.0471975803375244140625;
        float2 d1 = float2(cos(a), sin(a)) * sigma;
        float2 d2 = (float2(cos(a + 0.52359879016876220703125), sin(a + 0.52359879016876220703125)) * 2.0) * sigma;
        float2 param_2 = uv + (d1 * px);
        float4 _1316 = source(param_2, uImage, uImageSmplr, v_143);
        float4 param_3 = _1316;
        sum += (unpremul(param_3) * 0.60650002956390380859375);
        float2 param_4 = uv + (d2 * px);
        float4 _1329 = source(param_4, uImage, uImageSmplr, v_143);
        float4 param_5 = _1329;
        sum += (unpremul(param_5) * 0.13529999554157257080078125);
        wsum += 0.741800010204315185546875;
    }
    return sum / float3(wsum);
}

static inline __attribute__((always_inline))
float skinWeight(thread const float3& c)
{
    float3 param = c;
    float3 hsv = rgbToHsv(param);
    float hueW = 1.0 - smoothstep(18.0, 28.0, abs(hsv.x - 30.0));
    float satW = smoothstep(0.014999999664723873138427734375, 0.0500000007450580596923828125, hsv.y) * (1.0 - smoothstep(0.699999988079071044921875, 0.85000002384185791015625, hsv.y));
    float valW = smoothstep(0.0199999995529651641845703125, 0.0599999986588954925537109375, hsv.z);
    return (hueW * satW) * valW;
}

static inline __attribute__((always_inline))
float luma(thread const float3& c)
{
    return dot(c, float3(0.2125999927520751953125, 0.715200006961822509765625, 0.072200000286102294921875));
}

static inline __attribute__((always_inline))
float3 applySkin(thread float3& c, thread const float3& blur, constant Params& v_143)
{
    float3 param = blur;
    float w = skinWeight(param);
    if (w <= 0.0)
    {
        return c;
    }
    float3 param_1 = c;
    float3 param_2 = blur;
    float e = (luma(param_1) - luma(param_2)) / 0.119999997317790985107421875;
    float k = (v_143.uSkin.x * w) * exp((-e) * e);
    c += (((blur + ((c - blur) * v_143.uSkin.y)) - c) * k);
    c += (float3((v_143.uSkin.z * 0.0500000007450580596923828125) + (v_143.uSkin.w * 0.07999999821186065673828125), v_143.uSkin.w * 0.07999999821186065673828125, ((-v_143.uSkin.z) * 0.0500000007450580596923828125) + (v_143.uSkin.w * 0.07999999821186065673828125)) * w);
    float3 param_3 = c;
    float hi = smoothstep(0.7200000286102294921875, 0.949999988079071044921875, luma(param_3));
    c *= (1.0 - (((v_143.uMain.z * w) * hi) * 0.180000007152557373046875));
    return fast::clamp(c, float3(0.0), float3(1.0));
}

static inline __attribute__((always_inline))
float3 halationAt(thread const float2& uv, thread const float2& frag, texture2d<float> uImage, sampler uImageSmplr, constant Params& v_143)
{
    float side = fast::max(v_143.uMain.x, v_143.uMain.y);
    float2 px = float2(1.0) / v_143.uMain.xy;
    float turn = fract(52.98291778564453125 * fract(dot(frag, float2(0.067110560834407806396484375, 0.005837149918079376220703125)))) * 6.283185482025146484375;
    float3 tint = float3(1.0, 0.3499999940395355224609375, 0.07999999821186065673828125);
    float3 near = float3(0.0);
    float3 wide = float3(0.0);
    for (int i = 0; i < 12; i++)
    {
        float t = (float(i) + 0.5) / 12.0;
        float r = sqrt((-2.0) * log(1.0 - (t * 0.959999978542327880859375)));
        float a = turn + (float(i) * 2.3999631404876708984375);
        float2 d = (float2(cos(a), sin(a)) * r) * side;
        float2 param = fast::clamp(uv + ((d / float2(150.0)) * px), float2(0.0), float2(1.0));
        float4 _1659 = source(param, uImage, uImageSmplr, v_143);
        float4 param_1 = _1659;
        float3 param_2 = unpremul(param_1);
        near += (tint * fast::clamp((4.0 * luma(param_2)) - 3.0, 0.0, 1.0));
        float2 param_3 = fast::clamp(uv - ((d / float2(42.0)) * px), float2(0.0), float2(1.0));
        float4 _1683 = source(param_3, uImage, uImageSmplr, v_143);
        float4 param_4 = _1683;
        float3 param_5 = unpremul(param_4);
        wide += (tint * fast::clamp((4.0 * luma(param_5)) - 3.0, 0.0, 1.0));
    }
    return (float3(1.0) - ((near / float3(12.0)) * fast::min(v_143.uMain.w * 0.89999997615814208984375, 1.0))) * (float3(1.0) - ((wide / float3(12.0)) * fast::min(v_143.uMain.w * 0.550000011920928955078125, 1.0)));
}

static inline __attribute__((always_inline))
float3 bloomAt(thread const float2& uv, thread const float2& frag, texture2d<float> uImage, sampler uImageSmplr, constant Params& v_143)
{
    float side = fast::max(v_143.uMain.x, v_143.uMain.y) * v_143.uFx.w;
    float2 px = float2(1.0) / v_143.uMain.xy;
    float turn = fract(52.98291778564453125 * fract(dot(frag, float2(0.067110560834407806396484375, 0.005837149918079376220703125)))) * 6.283185482025146484375;
    float near = 0.0;
    float wide = 0.0;
    for (int i = 0; i < 12; i++)
    {
        float t = (float(i) + 0.5) / 12.0;
        float r = sqrt((-2.0) * log(1.0 - (t * 0.959999978542327880859375)));
        float a = turn + (float(i) * 2.3999631404876708984375);
        float2 d = (float2(cos(a), sin(a)) * r) * side;
        float2 param = fast::clamp(uv + ((d / float2(90.0)) * px), float2(0.0), float2(1.0));
        float4 _1523 = source(param, uImage, uImageSmplr, v_143);
        float4 param_1 = _1523;
        float3 param_2 = unpremul(param_1);
        near += fast::clamp((2.5 * luma(param_2)) - 1.5, 0.0, 1.0);
        float2 param_3 = fast::clamp(uv - ((d / float2(28.0)) * px), float2(0.0), float2(1.0));
        float4 _1545 = source(param_3, uImage, uImageSmplr, v_143);
        float4 param_4 = _1545;
        float3 param_5 = unpremul(param_4);
        wide += fast::clamp((2.5 * luma(param_5)) - 1.5, 0.0, 1.0);
    }
    float3 tint = float3(1.0, 0.980000019073486328125, 0.939999997615814208984375);
    float3 keep = float3(1.0) - (((tint * (near / 12.0)) * 0.550000011920928955078125) * v_143.uFx.z);
    return keep * (float3(1.0) - (((tint * (wide / 12.0)) * 0.4000000059604644775390625) * v_143.uFx.z));
}

static inline __attribute__((always_inline))
float3 tonePair(thread const float3& c, thread const float2& p, thread const float& px, texture2d<float> uTone, sampler uToneSmplr)
{
    float x = fast::clamp(p.x * 0.5, px * 0.5, 0.5 - (px * 0.5));
    float3 k = uTone.sample(uToneSmplr, float2(x, p.y)).xyz;
    float3 w = uTone.sample(uToneSmplr, float2(x + 0.5, p.y)).xyz;
    return fast::clamp((c * (w - k)) + k, float3(0.0), float3(1.0));
}

static inline __attribute__((always_inline))
float2 grainUv(thread const float2& p, constant Params& v_143)
{
    float2 cell = floor((p * v_143.uMain.xy) / float2(fast::max(v_143.uGrain.z, 0.00999999977648258209228515625))) + floor(float2(83.0, 47.0) * v_143.uGrain.w);
    return (mod(cell, float2(256.0)) + float2(0.5)) / float2(256.0);
}

static inline __attribute__((always_inline))
float3 overlay(thread const float3& d, thread const float3& s, thread const float& a)
{
    float3 lo = (s * 2.0) * d;
    float3 hi = float3(1.0) - (((float3(1.0) - s) * 2.0) * (float3(1.0) - d));
    return mix(d, mix(lo, hi, step(float3(0.5), d)), float3(a));
}

static inline __attribute__((always_inline))
float3 stampPair(thread const float3& c, thread const float2& p, thread const float& px, texture2d<float> uStamp, sampler uStampSmplr)
{
    float x = fast::clamp(p.x * 0.5, px * 0.5, 0.5 - (px * 0.5));
    float3 k = uStamp.sample(uStampSmplr, float2(x, p.y)).xyz;
    float3 w = uStamp.sample(uStampSmplr, float2(x + 0.5, p.y)).xyz;
    return fast::clamp((c * (w - k)) + k, float3(0.0), float3(1.0));
}

static inline __attribute__((always_inline))
float3 overPair(thread const float3& c, thread const float2& p, thread const float& px, texture2d<float> uOver, sampler uOverSmplr)
{
    float x = fast::clamp(p.x * 0.5, px * 0.5, 0.5 - (px * 0.5));
    float3 k = uOver.sample(uOverSmplr, float2(x, p.y)).xyz;
    float3 w = uOver.sample(uOverSmplr, float2(x + 0.5, p.y)).xyz;
    return fast::clamp((c * (w - k)) + k, float3(0.0), float3(1.0));
}

fragment videoLook_out videoLook(videoLook_in in [[stage_in]], constant Params& v_143 [[buffer(0)]], texture2d<float> uImage [[texture(1)]], texture2d<float> uLutLeft [[texture(2)]], texture2d<float> uDodge [[texture(3)]], texture2d<float> uTone [[texture(4)]], texture2d<float> uStamp [[texture(5)]], texture2d<float> uOver [[texture(6)]], texture2d<float> uGrainGray [[texture(7)]], texture2d<float> uGrainColor [[texture(8)]], sampler uImageSmplr [[sampler(1)]], sampler uLutLeftSmplr [[sampler(2)]], sampler uDodgeSmplr [[sampler(3)]], sampler uToneSmplr [[sampler(4)]], sampler uStampSmplr [[sampler(5)]], sampler uOverSmplr [[sampler(6)]], sampler uGrainGraySmplr [[sampler(7)]], sampler uGrainColorSmplr [[sampler(8)]])
{
    videoLook_out out = {};
    float2 pos = (in.vPos - v_143.uInner.xy) / v_143.uInner.zw;
    bool _2012 = all(pos >= float2(0.0));
    bool _2018;
    if (_2012)
    {
        _2018 = all(pos <= float2(1.0));
    }
    else
    {
        _2018 = _2012;
    }
    bool inside = _2018;
    pos = fast::clamp(pos, float2(0.0), float2(1.0));
    float2 param = pos;
    float2 _2026 = eyesSource(param, v_143);
    float2 at = _2026;
    float2 param_1 = at;
    float4 _2030 = source(param_1, uImage, uImageSmplr, v_143);
    float3 src = _2030.xyz;
    float3 c = src;
    bool _2037 = v_143.uLeft.x >= 2.0;
    bool _2043;
    if (_2037)
    {
        _2043 = v_143.uLeft.y > 0.0;
    }
    else
    {
        _2043 = _2037;
    }
    if (_2043)
    {
        float param_2 = v_143.uLeft.x;
        float3 param_3 = src;
        float4 param_4 = v_143.uLeft;
        float3 param_5 = src;
        float3 param_6 = sampleLeft(param_2, param_3, uLutLeft, uLutLeftSmplr);
        c = finish(param_4, param_5, param_6);
    }
    bool _2061 = v_143.uSkin.x > 0.0;
    bool _2068;
    if (!_2061)
    {
        _2068 = v_143.uSkin.z != 0.0;
    }
    else
    {
        _2068 = _2061;
    }
    bool _2075;
    if (!_2068)
    {
        _2075 = v_143.uSkin.w != 0.0;
    }
    else
    {
        _2075 = _2068;
    }
    bool _2082;
    if (!_2075)
    {
        _2082 = v_143.uMain.z > 0.0;
    }
    else
    {
        _2082 = _2075;
    }
    if (_2082)
    {
        float2 param_7 = at;
        float param_8 = 0.004999999888241291046142578125;
        float3 blur = fast::clamp(blurAt(param_7, param_8, uImage, uImageSmplr, v_143) + (c - src), float3(0.0), float3(1.0));
        float3 param_9 = c;
        float3 param_10 = blur;
        float3 _2102 = applySkin(param_9, param_10, v_143);
        c = _2102;
    }
    if (v_143.uFx.x > 0.0)
    {
        float2 param_11 = at;
        float param_12 = v_143.uFx.y;
        c = mix(c, fast::clamp(blurAt(param_11, param_12, uImage, uImageSmplr, v_143) + (c - src), float3(0.0), float3(1.0)), float3(v_143.uFx.x));
    }
    if (v_143.uMain.w > 0.0)
    {
        float2 param_13 = pos;
        float2 param_14 = floor(pos * v_143.uMain.xy) + float2(0.5);
        c = float3(1.0) - ((float3(1.0) - c) * halationAt(param_13, param_14, uImage, uImageSmplr, v_143));
    }
    if (v_143.uFx.z > 0.0)
    {
        float2 param_15 = pos;
        float2 param_16 = floor(pos * v_143.uMain.xy) + float2(0.5);
        c = float3(1.0) - ((float3(1.0) - c) * bloomAt(param_15, param_16, uImage, uImageSmplr, v_143));
    }
    c = fast::clamp(c / fast::max(float3(1.0) - uDodge.sample(uDodgeSmplr, pos).xyz, float3(0.0500000007450580596923828125)), float3(0.0), float3(1.0));
    float3 param_17 = c;
    float2 param_18 = pos;
    float param_19 = v_143.uPair.x;
    c = tonePair(param_17, param_18, param_19, uTone, uToneSmplr);
    if (v_143.uGrain.x > 0.0)
    {
        float2 param_20 = pos;
        float3 param_21 = c;
        float3 param_22 = uGrainGray.sample(uGrainGraySmplr, grainUv(param_20, v_143)).xyz;
        float param_23 = v_143.uGrain.x;
        c = overlay(param_21, param_22, param_23);
    }
    if (v_143.uGrain.y > 0.0)
    {
        float2 param_24 = pos;
        float3 param_25 = c;
        float3 param_26 = uGrainColor.sample(uGrainColorSmplr, grainUv(param_24, v_143)).xyz;
        float param_27 = v_143.uGrain.y;
        c = overlay(param_25, param_26, param_27);
    }
    float3 param_28 = c;
    float2 param_29 = in.vPos;
    float param_30 = v_143.uPair.y;
    c = stampPair(param_28, param_29, param_30, uStamp, uStampSmplr);
    if (inside)
    {
        float3 param_31 = c;
        float2 param_32 = pos;
        float param_33 = v_143.uPair.z;
        c = overPair(param_31, param_32, param_33, uOver, uOverSmplr);
    }
    out.fragColor = float4(c, 1.0);
    return out;
}

"""#
}
