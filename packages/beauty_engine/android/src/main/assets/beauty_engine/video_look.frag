#version 100
// 만든 파일 (tool/video_shader.sh) — 손으로 고치지 않는다. 원본 지문: 3f1b5cebb9f02673a49503ace4d8eca333323c1dc599d094e3eb06606adbe485
precision mediump float;
precision highp int;

uniform highp sampler2D uImage;
uniform highp vec4 uFrom;
uniform highp vec4 uDown;
uniform highp sampler2D uLutLeft;
uniform highp vec4 uMain;
uniform highp vec4 uSkin;
uniform highp vec4 uFx;
uniform highp sampler2D uTone;
uniform highp sampler2D uStamp;
uniform highp sampler2D uOver;
uniform highp vec4 uGrain;
uniform highp vec4 uInner;
uniform highp vec4 uLeft;
uniform highp sampler2D uDodge;
uniform highp vec4 uPair;
uniform highp sampler2D uGrainGray;
uniform highp sampler2D uGrainColor;

varying highp vec2 vPos;

highp vec4 source(inout highp vec2 p)
{
    p = clamp(p, vec2(0.0), vec2(1.0));
    return vec4(texture2D(uImage, (uFrom.xy + (uFrom.zw * p.x)) + (uDown.xy * p.y)).xyz, 1.0);
}

highp vec3 sampleLeft(highp float size, highp vec3 c)
{
    highp float n = size - 1.0;
    highp vec3 f = clamp(c, vec3(0.0), vec3(1.0)) * n;
    highp vec3 i0 = min(floor(f), vec3(n - 1.0));
    highp vec3 d = f - i0;
    highp float r0 = i0.x;
    highp float g0 = i0.y;
    highp float b0 = i0.z;
    highp vec3 c000 = texture2D(uLutLeft, vec2(((r0 + (b0 * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz;
    highp vec3 c111 = texture2D(uLutLeft, vec2((((r0 + 1.0) + ((b0 + 1.0) * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz;
    if (d.x >= d.y)
    {
        if (d.y >= d.z)
        {
            return (((c000 * (1.0 - d.x)) + (texture2D(uLutLeft, vec2((((r0 + 1.0) + (b0 * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.x - d.y))) + (texture2D(uLutLeft, vec2((((r0 + 1.0) + (b0 * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.y - d.z))) + (c111 * d.z);
        }
        else
        {
            if (d.x >= d.z)
            {
                return (((c000 * (1.0 - d.x)) + (texture2D(uLutLeft, vec2((((r0 + 1.0) + (b0 * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.x - d.z))) + (texture2D(uLutLeft, vec2((((r0 + 1.0) + ((b0 + 1.0) * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.z - d.y))) + (c111 * d.y);
            }
        }
        return (((c000 * (1.0 - d.z)) + (texture2D(uLutLeft, vec2(((r0 + ((b0 + 1.0) * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.z - d.x))) + (texture2D(uLutLeft, vec2((((r0 + 1.0) + ((b0 + 1.0) * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.x - d.y))) + (c111 * d.y);
    }
    if (d.z >= d.y)
    {
        return (((c000 * (1.0 - d.z)) + (texture2D(uLutLeft, vec2(((r0 + ((b0 + 1.0) * size)) + 0.5) / (size * size), (g0 + 0.5) / size)).xyz * (d.z - d.y))) + (texture2D(uLutLeft, vec2(((r0 + ((b0 + 1.0) * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.y - d.x))) + (c111 * d.x);
    }
    else
    {
        if (d.z >= d.x)
        {
            return (((c000 * (1.0 - d.y)) + (texture2D(uLutLeft, vec2(((r0 + (b0 * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.y - d.z))) + (texture2D(uLutLeft, vec2(((r0 + ((b0 + 1.0) * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.z - d.x))) + (c111 * d.x);
        }
    }
    return (((c000 * (1.0 - d.y)) + (texture2D(uLutLeft, vec2(((r0 + (b0 * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.y - d.x))) + (texture2D(uLutLeft, vec2((((r0 + 1.0) + (b0 * size)) + 0.5) / (size * size), ((g0 + 1.0) + 0.5) / size)).xyz * (d.x - d.z))) + (c111 * d.z);
}

highp vec3 rgbToHsv(highp vec3 c)
{
    highp float mx = max(c.x, max(c.y, c.z));
    highp float mn = min(c.x, min(c.y, c.z));
    highp float d = mx - mn;
    highp float h = 0.0;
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
    highp float _975;
    if (mx <= 0.0)
    {
        _975 = 0.0;
    }
    else
    {
        _975 = d / mx;
    }
    return vec3(h, _975, mx);
}

highp vec3 toLinear(highp vec3 c)
{
    return mix(c / vec3(12.9200000762939453125), pow((c + vec3(0.054999999701976776123046875)) / vec3(1.05499994754791259765625), vec3(2.400000095367431640625)), step(vec3(0.040449999272823333740234375), c));
}

highp float cbrtSigned(highp float x)
{
    return sign(x) * pow(abs(x), 0.3333333432674407958984375);
}

highp vec3 srgbToOkLch(highp vec3 c)
{
    highp vec3 param = c;
    highp vec3 lin = toLinear(param);
    highp float param_1 = dot(vec3(0.4122214615345001220703125, 0.536332547664642333984375, 0.0514459945261478424072265625), lin);
    highp float l = cbrtSigned(param_1);
    highp float param_2 = dot(vec3(0.21190349757671356201171875, 0.680699527263641357421875, 0.10739696025848388671875), lin);
    highp float m = cbrtSigned(param_2);
    highp float param_3 = dot(vec3(0.0883024632930755615234375, 0.28171885013580322265625, 0.629978716373443603515625), lin);
    highp float s = cbrtSigned(param_3);
    highp float okL = ((0.2104542553424835205078125 * l) + (0.793617784976959228515625 * m)) - (0.004072046838700771331787109375 * s);
    highp float okA = ((1.9779984951019287109375 * l) - (2.428592205047607421875 * m)) + (0.4505937099456787109375 * s);
    highp float okB = ((0.025904037058353424072265625 * l) + (0.782771766185760498046875 * m)) - (0.8086757659912109375 * s);
    highp float h = degrees(atan(okB, okA));
    highp float _789;
    if (h < 0.0)
    {
        _789 = h + 360.0;
    }
    else
    {
        _789 = h;
    }
    return vec3(okL, length(vec2(okA, okB)), _789);
}

highp float hueDelta(highp float from, highp float to)
{
    return mod((to - from) + 540.0, 360.0) - 180.0;
}

highp float softCap(highp float x, highp float m)
{
    return x / sqrt(1.0 + ((x / m) * (x / m)));
}

highp float cube(highp float x)
{
    return (x * x) * x;
}

highp vec3 toSrgb(inout highp vec3 c)
{
    c = max(c, vec3(0.0));
    return mix(c * 12.9200000762939453125, (pow(c, vec3(0.4166666567325592041015625)) * 1.05499994754791259765625) - vec3(0.054999999701976776123046875), step(vec3(0.003130800090730190277099609375), c));
}

highp vec3 okLchToSrgb(highp vec3 v)
{
    highp float hr = radians(v.z);
    highp float a = v.y * cos(hr);
    highp float b = v.y * sin(hr);
    highp float param = (v.x + (0.3963377773761749267578125 * a)) + (0.21580375730991363525390625 * b);
    highp float l = cube(param);
    highp float param_1 = (v.x - (0.1055613458156585693359375 * a)) - (0.06385417282581329345703125 * b);
    highp float m = cube(param_1);
    highp float param_2 = (v.x - (0.089484177529811859130859375 * a)) - (1.2914855480194091796875 * b);
    highp float s = cube(param_2);
    highp vec3 param_3 = vec3(((4.076741695404052734375 * l) - (3.30771160125732421875 * m)) + (0.2309699356555938720703125 * s), (((-1.26843798160552978515625) * l) + (2.60975742340087890625 * m)) - (0.341319382190704345703125 * s), (((-0.0041960864327847957611083984375) * l) - (0.70341861248016357421875 * m)) + (1.7076146602630615234375 * s));
    highp vec3 _891 = toSrgb(param_3);
    return _891;
}

highp vec3 protectSkin(highp vec3 inputColor, highp vec3 outputColor, highp float amount)
{
    highp vec3 param = inputColor;
    highp vec3 hsv = rgbToHsv(param);
    highp float hueW = 1.0 - smoothstep(18.0, 28.0, abs(hsv.x - 30.0));
    highp float satW = smoothstep(0.014999999664723873138427734375, 0.0500000007450580596923828125, hsv.y) * (1.0 - smoothstep(0.699999988079071044921875, 0.85000002384185791015625, hsv.y));
    highp float valW = smoothstep(0.0199999995529651641845703125, 0.0599999986588954925537109375, hsv.z);
    highp float w = ((hueW * satW) * valW) * amount;
    if (w <= 0.0)
    {
        return outputColor;
    }
    highp vec3 param_1 = inputColor;
    highp vec3 a = srgbToOkLch(param_1);
    highp vec3 param_2 = outputColor;
    highp vec3 b = srgbToOkLch(param_2);
    highp float param_3 = a.z;
    highp float param_4 = b.z;
    highp float dh = hueDelta(param_3, param_4);
    highp float dc = b.y - a.y;
    highp float param_5 = dh;
    highp float param_6 = 4.0;
    highp float h2 = dh + ((softCap(param_5, param_6) - dh) * w);
    highp float cm = 0.100000001490116119384765625 * max(a.y, 0.0199999995529651641845703125);
    highp float param_7 = dc;
    highp float param_8 = cm;
    highp float c2 = dc + ((softCap(param_7, param_8) - dc) * w);
    highp vec3 param_9 = vec3(b.x, max(0.0, a.y + c2), a.z + h2);
    return clamp(okLchToSrgb(param_9), vec3(0.0), vec3(1.0));
}

highp vec3 finish(highp vec4 p, highp vec3 src, highp vec3 graded)
{
    highp vec3 mixed = mix(src, clamp(graded, vec3(0.0), vec3(1.0)), vec3(p.y));
    highp vec3 _1140;
    if (p.z > 0.0)
    {
        highp vec3 param = src;
        highp vec3 param_1 = mixed;
        highp float param_2 = p.z;
        _1140 = protectSkin(param, param_1, param_2);
    }
    else
    {
        _1140 = mixed;
    }
    return _1140;
}

highp vec3 unpremul(highp vec4 p)
{
    highp vec3 _1199;
    if (p.w > 0.0)
    {
        _1199 = p.xyz / vec3(p.w);
    }
    else
    {
        _1199 = p.xyz;
    }
    return _1199;
}

highp vec3 blurAt(highp vec2 uv, highp float share)
{
    highp float sigma = max(uMain.x, uMain.y) * share;
    highp vec2 px = vec2(1.0) / uMain.xy;
    highp vec2 param = uv;
    highp vec4 _1232 = source(param);
    highp vec4 param_1 = _1232;
    highp vec3 sum = unpremul(param_1);
    highp float wsum = 1.0;
    for (int i = 0; i < 6; i++)
    {
        highp float a = float(i) * 1.0471975803375244140625;
        highp vec2 d1 = vec2(cos(a), sin(a)) * sigma;
        highp vec2 d2 = (vec2(cos(a + 0.52359879016876220703125), sin(a + 0.52359879016876220703125)) * 2.0) * sigma;
        highp vec2 param_2 = uv + (d1 * px);
        highp vec4 _1279 = source(param_2);
        highp vec4 param_3 = _1279;
        sum += (unpremul(param_3) * 0.60650002956390380859375);
        highp vec2 param_4 = uv + (d2 * px);
        highp vec4 _1292 = source(param_4);
        highp vec4 param_5 = _1292;
        sum += (unpremul(param_5) * 0.13529999554157257080078125);
        wsum += 0.741800010204315185546875;
    }
    return sum / vec3(wsum);
}

highp float skinWeight(highp vec3 c)
{
    highp vec3 param = c;
    highp vec3 hsv = rgbToHsv(param);
    highp float hueW = 1.0 - smoothstep(18.0, 28.0, abs(hsv.x - 30.0));
    highp float satW = smoothstep(0.014999999664723873138427734375, 0.0500000007450580596923828125, hsv.y) * (1.0 - smoothstep(0.699999988079071044921875, 0.85000002384185791015625, hsv.y));
    highp float valW = smoothstep(0.0199999995529651641845703125, 0.0599999986588954925537109375, hsv.z);
    return (hueW * satW) * valW;
}

highp float luma(highp vec3 c)
{
    return dot(c, vec3(0.2125999927520751953125, 0.715200006961822509765625, 0.072200000286102294921875));
}

highp vec3 applySkin(inout highp vec3 c, highp vec3 blur)
{
    highp vec3 param = blur;
    highp float w = skinWeight(param);
    if (w <= 0.0)
    {
        return c;
    }
    highp vec3 param_1 = c;
    highp vec3 param_2 = blur;
    highp float e = (luma(param_1) - luma(param_2)) / 0.119999997317790985107421875;
    highp float k = (uSkin.x * w) * exp((-e) * e);
    c += (((blur + ((c - blur) * uSkin.y)) - c) * k);
    c += (vec3((uSkin.z * 0.0500000007450580596923828125) + (uSkin.w * 0.07999999821186065673828125), uSkin.w * 0.07999999821186065673828125, ((-uSkin.z) * 0.0500000007450580596923828125) + (uSkin.w * 0.07999999821186065673828125)) * w);
    highp vec3 param_3 = c;
    highp float hi = smoothstep(0.7200000286102294921875, 0.949999988079071044921875, luma(param_3));
    c *= (1.0 - (((uMain.z * w) * hi) * 0.180000007152557373046875));
    return clamp(c, vec3(0.0), vec3(1.0));
}

highp vec3 bloomAt(highp vec2 uv, highp vec2 frag)
{
    highp float side = max(uMain.x, uMain.y) * uFx.w;
    highp vec2 px = vec2(1.0) / uMain.xy;
    highp float turn = fract(52.98291778564453125 * fract(dot(frag, vec2(0.067110560834407806396484375, 0.005837149918079376220703125)))) * 6.283185482025146484375;
    highp float near = 0.0;
    highp float wide = 0.0;
    for (int i = 0; i < 12; i++)
    {
        highp float t = (float(i) + 0.5) / 12.0;
        highp float r = sqrt((-2.0) * log(1.0 - (t * 0.959999978542327880859375)));
        highp float a = turn + (float(i) * 2.3999631404876708984375);
        highp vec2 d = (vec2(cos(a), sin(a)) * r) * side;
        highp vec2 param = clamp(uv + ((d / vec2(90.0)) * px), vec2(0.0), vec2(1.0));
        highp vec4 _1487 = source(param);
        highp vec4 param_1 = _1487;
        highp vec3 param_2 = unpremul(param_1);
        near += clamp((2.5 * luma(param_2)) - 1.5, 0.0, 1.0);
        highp vec2 param_3 = clamp(uv - ((d / vec2(28.0)) * px), vec2(0.0), vec2(1.0));
        highp vec4 _1509 = source(param_3);
        highp vec4 param_4 = _1509;
        highp vec3 param_5 = unpremul(param_4);
        wide += clamp((2.5 * luma(param_5)) - 1.5, 0.0, 1.0);
    }
    highp vec3 tint = vec3(1.0, 0.980000019073486328125, 0.939999997615814208984375);
    highp vec3 keep = vec3(1.0) - (((tint * (near / 12.0)) * 0.550000011920928955078125) * uFx.z);
    return keep * (vec3(1.0) - (((tint * (wide / 12.0)) * 0.4000000059604644775390625) * uFx.z));
}

highp vec3 tonePair(highp vec3 c, highp vec2 p, highp float px)
{
    highp float x = clamp(p.x * 0.5, px * 0.5, 0.5 - (px * 0.5));
    highp vec3 k = texture2D(uTone, vec2(x, p.y)).xyz;
    highp vec3 w = texture2D(uTone, vec2(x + 0.5, p.y)).xyz;
    return clamp((c * (w - k)) + k, vec3(0.0), vec3(1.0));
}

highp vec2 grainUv(highp vec2 p)
{
    highp vec2 cell = floor((p * uMain.xy) / vec2(max(uGrain.z, 0.00999999977648258209228515625))) + floor(vec2(83.0, 47.0) * uGrain.w);
    return (mod(cell, vec2(256.0)) + vec2(0.5)) / vec2(256.0);
}

highp vec3 overlay(highp vec3 d, highp vec3 s, highp float a)
{
    highp vec3 lo = (s * 2.0) * d;
    highp vec3 hi = vec3(1.0) - (((vec3(1.0) - s) * 2.0) * (vec3(1.0) - d));
    return mix(d, mix(lo, hi, step(vec3(0.5), d)), vec3(a));
}

highp vec3 stampPair(highp vec3 c, highp vec2 p, highp float px)
{
    highp float x = clamp(p.x * 0.5, px * 0.5, 0.5 - (px * 0.5));
    highp vec3 k = texture2D(uStamp, vec2(x, p.y)).xyz;
    highp vec3 w = texture2D(uStamp, vec2(x + 0.5, p.y)).xyz;
    return clamp((c * (w - k)) + k, vec3(0.0), vec3(1.0));
}

highp vec3 overPair(highp vec3 c, highp vec2 p, highp float px)
{
    highp float x = clamp(p.x * 0.5, px * 0.5, 0.5 - (px * 0.5));
    highp vec3 k = texture2D(uOver, vec2(x, p.y)).xyz;
    highp vec3 w = texture2D(uOver, vec2(x + 0.5, p.y)).xyz;
    return clamp((c * (w - k)) + k, vec3(0.0), vec3(1.0));
}

void main()
{
    highp vec2 pos = (vPos - uInner.xy) / uInner.zw;
    bool _1748 = all(greaterThanEqual(pos, vec2(0.0)));
    bool _1754;
    if (_1748)
    {
        _1754 = all(lessThanEqual(pos, vec2(1.0)));
    }
    else
    {
        _1754 = _1748;
    }
    bool inside = _1754;
    pos = clamp(pos, vec2(0.0), vec2(1.0));
    highp vec2 param = pos;
    highp vec4 _1762 = source(param);
    highp vec3 src = _1762.xyz;
    highp vec3 c = src;
    bool _1769 = uLeft.x >= 2.0;
    bool _1775;
    if (_1769)
    {
        _1775 = uLeft.y > 0.0;
    }
    else
    {
        _1775 = _1769;
    }
    if (_1775)
    {
        highp float param_1 = uLeft.x;
        highp vec3 param_2 = src;
        highp vec4 param_3 = uLeft;
        highp vec3 param_4 = src;
        highp vec3 param_5 = sampleLeft(param_1, param_2);
        c = finish(param_3, param_4, param_5);
    }
    bool _1792 = uSkin.x > 0.0;
    bool _1799;
    if (!_1792)
    {
        _1799 = uSkin.z != 0.0;
    }
    else
    {
        _1799 = _1792;
    }
    bool _1806;
    if (!_1799)
    {
        _1806 = uSkin.w != 0.0;
    }
    else
    {
        _1806 = _1799;
    }
    bool _1813;
    if (!_1806)
    {
        _1813 = uMain.z > 0.0;
    }
    else
    {
        _1813 = _1806;
    }
    if (_1813)
    {
        highp vec2 param_6 = pos;
        highp float param_7 = 0.004999999888241291046142578125;
        highp vec3 blur = clamp(blurAt(param_6, param_7) + (c - src), vec3(0.0), vec3(1.0));
        highp vec3 param_8 = c;
        highp vec3 param_9 = blur;
        highp vec3 _1833 = applySkin(param_8, param_9);
        c = _1833;
    }
    if (uFx.x > 0.0)
    {
        highp vec2 param_10 = pos;
        highp float param_11 = uFx.y;
        c = mix(c, clamp(blurAt(param_10, param_11) + (c - src), vec3(0.0), vec3(1.0)), vec3(uFx.x));
    }
    if (uFx.z > 0.0)
    {
        highp vec2 param_12 = pos;
        highp vec2 param_13 = floor(pos * uMain.xy) + vec2(0.5);
        c = vec3(1.0) - ((vec3(1.0) - c) * bloomAt(param_12, param_13));
    }
    c = clamp(c / max(vec3(1.0) - texture2D(uDodge, pos).xyz, vec3(0.0500000007450580596923828125)), vec3(0.0), vec3(1.0));
    highp vec3 param_14 = c;
    highp vec2 param_15 = pos;
    highp float param_16 = uPair.x;
    c = tonePair(param_14, param_15, param_16);
    if (uGrain.x > 0.0)
    {
        highp vec2 param_17 = pos;
        highp vec3 param_18 = c;
        highp vec3 param_19 = texture2D(uGrainGray, grainUv(param_17)).xyz;
        highp float param_20 = uGrain.x;
        c = overlay(param_18, param_19, param_20);
    }
    if (uGrain.y > 0.0)
    {
        highp vec2 param_21 = pos;
        highp vec3 param_22 = c;
        highp vec3 param_23 = texture2D(uGrainColor, grainUv(param_21)).xyz;
        highp float param_24 = uGrain.y;
        c = overlay(param_22, param_23, param_24);
    }
    highp vec3 param_25 = c;
    highp vec2 param_26 = vPos;
    highp float param_27 = uPair.y;
    c = stampPair(param_25, param_26, param_27);
    if (inside)
    {
        highp vec3 param_28 = c;
        highp vec2 param_29 = pos;
        highp float param_30 = uPair.z;
        c = overPair(param_28, param_29, param_30);
    }
    gl_FragData[0] = vec4(c, 1.0);
}

