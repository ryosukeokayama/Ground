#include <metal_stdlib>
using namespace metal;

// Ground の描画。値の並びは GroundLayout(GroundFrame.swift)を参照。
// 1. groundScene      シーン(レイヤー + エフェクト)を HDR(リニア)で描く。切り替え中は前のシーンに足す
// 2. groundFeedback   前のコマを残して光の尾(Trails)を作る
// 3. groundBloomPrefilter / groundBlur  明るいところをにじませる(Bloom)
// 4. groundComposite  仕上げ(Bloom・RGB Split・トーンマップ・コントラスト・ビネット・粒子・ディザ)をして書き出す

constant float PI = 3.14159265;
constant float TAU = 6.28318531;

// GroundLayout と同じ並び
constant int kTime = 0;
constant int kBrightness = 1;
constant int kBeatPhase = 2;
constant int kLayerCount = 3;
constant int kBlendMode = 4;
constant int kLayerMix = 5;
constant int kSamples = 6;
constant int kLayerBase = 8;
constant int kLayerStride = 48;
constant int kEffectCount = 104;
constant int kEffectBase = 105;
constant int kEffectStride = 5;
constant int kBloom = 148;
constant int kBloomThreshold = 149;
constant int kBloomRadius = 150;
constant int kChroma = 151;
constant int kVignette = 152;
constant int kGrain = 153;
constant int kScanlines = 154;
constant int kTrails = 155;
constant int kTrailZoom = 156;
constant int kTrailRotate = 157;
constant int kExposure = 158;
constant int kContrast = 159;
constant int kSaturation = 160;
constant int kFlash = 161;
constant int kGlassRefraction = 164;
constant int kGlassFrost = 165;
constant int kHasSolidText = 166;
constant int kHasGlassText = 167;

constexpr sampler linearClamp(filter::linear, address::clamp_to_edge);

// MARK: - 乱数とノイズ

static uint pcgHash(uint value) {
    uint state = value * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

static uint cellSeed(int2 cell) {
    return pcgHash(as_type<uint>(cell.x) * 1597334677u ^ pcgHash(as_type<uint>(cell.y)));
}

/// 整数の座標ごとの乱数 0...1
static float hashCell(int2 cell) {
    return float(cellSeed(cell) & 0xFFFFFFu) / 16777215.0;
}

static float2 hashCell2(int2 cell) {
    uint h = cellSeed(cell);
    uint h2 = pcgHash(h);
    return float2(float(h & 0xFFFFu), float(h2 & 0xFFFFu)) / 65535.0;
}

/// 連続した座標の乱数(粒子・ディザ用)
static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

/// グラディエントノイズ 0...1(5 次の補間で格子が目立たない)
static float gnoise(float2 p) {
    float2 i = floor(p);
    float2 f = p - i;
    float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    int2 c = int2(i);
    float2 ga = hashCell2(c) * 2.0 - 1.0;
    float2 gb = hashCell2(c + int2(1, 0)) * 2.0 - 1.0;
    float2 gc = hashCell2(c + int2(0, 1)) * 2.0 - 1.0;
    float2 gd = hashCell2(c + int2(1, 1)) * 2.0 - 1.0;
    float va = dot(ga, f);
    float vb = dot(gb, f - float2(1, 0));
    float vc = dot(gc, f - float2(0, 1));
    float vd = dot(gd, f - float2(1, 1));
    return clamp(0.5 + 0.75 * mix(mix(va, vb, u.x), mix(vc, vd, u.x), u.y), 0.0, 1.0);
}

static float fbm(float2 p, int octaves) {
    float value = 0.0;
    float amplitude = 0.5;
    float total = 0.0;
    float2x2 rotation = float2x2(float2(0.8, 0.6), float2(-0.6, 0.8));
    for (int i = 0; i < 8; i++) {
        if (i >= octaves) { break; }
        value += amplitude * gnoise(p);
        total += amplitude;
        p = rotation * p * 2.02 + float2(17.1, 9.2);
        amplitude *= 0.5;
    }
    return value / max(total, 0.0001);
}

static float2 rotate2(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c * p.x - s * p.y, s * p.x + c * p.y);
}

/// 0...1 の三角波
static float triangleWave(float x) {
    return 1.0 - abs(2.0 * fract(x) - 1.0);
}

// MARK: - 色

static float3 oklabToLinear(float3 lab) {
    float l_ = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z;
    float m_ = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z;
    float s_ = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z;
    float l = l_ * l_ * l_, m = m_ * m_ * m_, s = s_ * s_ * s_;
    return float3(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                  -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                  -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s);
}

static float3 linearToOklab(float3 c) {
    c = max(c, 0.0);
    float l = pow(0.4122214708 * c.r + 0.5363325363 * c.g + 0.0514459929 * c.b, 1.0 / 3.0);
    float m = pow(0.2119034982 * c.r + 0.6806995451 * c.g + 0.1073969566 * c.b, 1.0 / 3.0);
    float s = pow(0.0883024619 * c.r + 0.2817188376 * c.g + 0.6299787005 * c.b, 1.0 / 3.0);
    return float3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                  1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                  0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s);
}

static float3 linearToSRGB(float3 c) {
    c = max(c, 0.0);
    float3 low = c * 12.92;
    float3 high = 1.055 * pow(c, float3(1.0 / 2.4)) - 0.055;
    return select(high, low, c <= 0.0031308);
}

static float3 srgbToLinear(float3 c) {
    c = max(c, 0.0);
    float3 low = c / 12.92;
    float3 high = pow((c + 0.055) / 1.055, float3(2.4));
    return select(high, low, c <= 0.04045);
}

static float3 hueRotate(float3 linearColor, float turns) {
    if (abs(turns) < 0.0001) { return linearColor; }
    float3 lab = linearToOklab(linearColor);
    lab.yz = rotate2(lab.yz, turns * TAU);
    return max(oklabToLinear(lab), 0.0);
}

/// 0...1 をレイヤーの色の並びで色にする。色どうしは OKLab で混ぜる(途中がくすまない)
static float3 palette(float t, constant float *layer) {
    int count = int(layer[1]);
    if (count <= 0) { return float3(0); }
    // Color Scroll: 並びを往復させる(0 ならそのまま)
    t = 1.0 - abs(1.0 - 2.0 * fract((clamp(t, 0.0, 1.0) + layer[3]) * 0.5));
    constant float *colors = layer + 12;
    float3 lab = float3(colors[0], colors[1], colors[2]);
    if (count > 1 && t > colors[3]) {
        lab = float3(colors[(count - 1) * 4], colors[(count - 1) * 4 + 1], colors[(count - 1) * 4 + 2]);
        for (int i = 0; i < 5; i++) {
            if (i + 1 >= count) { break; }
            int a = i * 4;
            int b = a + 4;
            if (t <= colors[b + 3]) {
                float span = max(colors[b + 3] - colors[a + 3], 0.0001);
                float k = clamp((t - colors[a + 3]) / span, 0.0, 1.0);
                k = k * k * (3.0 - 2.0 * k) * 0.35 + k * 0.65;
                lab = mix(float3(colors[a], colors[a + 1], colors[a + 2]), float3(colors[b], colors[b + 1], colors[b + 2]), k);
                break;
            }
        }
    }
    // Hue Shift
    lab.yz = rotate2(lab.yz, layer[2] * TAU);
    return max(oklabToLinear(lab), 0.0);
}

// MARK: - 模様

/// 模様の値 → (色の位置 0...1, 明るさ)。p は画面の中心が原点・高さ 1(y は下向き)
static float2 generate(int kind, float2 p, float time, constant float *g, float aspect) {
    float g0 = g[0], g1 = g[1], g2 = g[2], g3 = g[3], g4 = g[4];
    if (kind == 0) {
        // Gradients
        float scale = mix(0.4, 4.0, g0);
        float speed = g1 * 0.6;
        int octaves = 3 + int(g4 * 4.0);
        float2 q = p * scale;
        float2 warp = float2(fbm(q + time * speed, octaves), fbm(q + float2(5.2, 1.3) - time * speed * 0.8, octaves));
        float t = fbm(q + g2 * 3.0 * warp + time * speed * 0.3, octaves);
        t = clamp((t - 0.5) * 2.6 + 0.5, 0.0, 1.0);
        t = 1.0 - abs(1.0 - 2.0 * fract((t + g3) * 0.5));
        return float2(t, 1.0);
    } else if (kind == 1) {
        // Rings
        float count = mix(3.0, 30.0, g0);
        float r = length(p);
        float f = fract(r * count - time * g1 * 4.0);
        float sine = 0.5 + 0.5 * cos(TAU * f);
        float t = mix(f, sine, g3);
        t *= smoothstep(0.0, mix(0.02, 0.9, g2), r);
        return float2(t, 1.0);
    } else if (kind == 2) {
        // Waves
        float frequency = mix(2.0, 20.0, g0);
        float amplitude = g1 * 0.25;
        float x = p.x + amplitude * sin(p.y * 4.0 + time * g2 * 4.0);
        float f = fract(x * frequency * 0.5);
        return float2(pow(f, mix(0.35, 2.5, g3)), 1.0);
    } else if (kind == 3) {
        // Orb
        float size = mix(0.2, 1.5, g0);
        float2 center = float2(0.0, mix(0.5, -0.5, g1));
        float d = length(p - center) / size;
        d += 0.04 * sin(time * g3 * 6.0);
        return float2(clamp(d / mix(0.3, 1.6, g2), 0.0, 1.0), 1.0);
    } else if (kind == 4) {
        // Plasma
        float2 q = p * mix(1.0, 9.0, g0);
        float tt = time * g1 * 2.0;
        float value = sin(q.x + tt) + sin((q.y + tt) * 0.5) + sin((q.x + q.y + tt) * 0.5);
        float2 c = q + float2(sin(tt / 3.0), cos(tt / 2.0)) * 2.5;
        value += sin(sqrt(dot(c, c) + 1.0) + tt);
        value += g2 * 1.5 * sin(length(q * 1.7 - float2(cos(tt * 0.7), sin(tt * 0.5)) * 3.0) * 2.0 - tt);
        return float2(0.5 + 0.5 * sin(value * mix(0.6, 1.4, g2) + g3 * TAU), 1.0);
    } else if (kind == 5) {
        // Tunnel
        float r = max(mix(length(p), max(abs(p.x), abs(p.y)), g3), 0.002);
        float angle = atan2(p.y, p.x) / TAU;
        float depth = 0.25 / r;
        float z = depth + time * mix(0.1, 3.0, g0);
        float rings = 0.5 + 0.5 * cos(TAU * z * mix(1.0, 6.0, g2));
        float segments = floor(mix(2.0, 16.0, g1));
        float spokes = 0.5 + 0.5 * cos(TAU * (angle * segments + z * 0.25));
        float t = rings * mix(1.0, spokes, 0.6);
        float fog = mix(1.0, clamp(r * 4.0, 0.0, 1.0), g4);
        return float2(t * fog, 1.0);
    } else if (kind == 6) {
        // Horizon Grid(y は下向きなので、地平線より下が地面)
        float horizon = mix(-0.25, 0.3, 1.0 - g1);
        if (p.y > horizon) {
            float d = p.y - horizon;
            float z = 0.35 / max(d, 0.001);
            float density = mix(0.6, 3.0, g2);
            float2 grid = float2(p.x * z, z + time * mix(0.3, 8.0, g0)) * density;
            float2 cell = abs(fract(grid) - 0.5);
            float edge = min(0.5 - cell.x, 0.5 - cell.y);
            float width = clamp(0.012 * z * density + 0.015, 0.0, 0.5);
            float line = 1.0 - smoothstep(0.0, width, edge);
            float glow = exp(-edge / max(width * 4.0, 0.0001)) * g3;
            float fade = exp(-z * 0.06);
            return float2(clamp(line + glow * 0.6, 0.0, 1.0) * fade, 1.0);
        }
        // 太陽と空
        float radius = mix(0.12, 0.42, g4);
        float2 center = float2(0.0, horizon - radius * 0.55);
        float dist = length(p - center);
        float sky = 0.18 * exp(-(horizon - p.y) * 5.0);
        float inside = 1.0 - smoothstep(radius - 0.004, radius + 0.004, dist);
        // 下半分に横の切れ目
        float k = (p.y - center.y) / radius;
        float stripe = k > 0.0 ? step(k * 0.45, fract(k * 5.0 - time * 0.4)) : 1.0;
        float sunT = mix(1.0, 0.55, clamp((p.y - (center.y - radius)) / (2.0 * radius), 0.0, 1.0));
        float halo = exp(-max(dist - radius, 0.0) * 9.0) * 0.35 * g3;
        return float2(max(max(sky, halo), inside * stripe * sunT), 1.0);
    } else if (kind == 7) {
        // Aurora
        float tt = time * mix(0.05, 0.6, g0);
        float sum = 0.0;
        for (int i = 0; i < 4; i++) {
            float fi = float(i);
            float base = mix(0.35, -0.2, g1) + fi * 0.07;
            float wave = (gnoise(float2(p.x * mix(0.5, 3.0, g2) + fi * 3.1, tt + fi * 1.7)) - 0.5) * 0.8;
            float band = (base + wave) - p.y;
            float curtain = band > 0.0 ? exp(-band * 5.0) : exp(band * 70.0);
            float rays = 0.55 + 0.45 * gnoise(float2(p.x * 24.0 + fi * 7.0, tt * 2.0));
            sum += curtain * rays * (1.0 - fi * 0.18);
        }
        return float2(clamp(sum * mix(0.3, 1.1, g3), 0.0, 1.0), 1.0);
    } else if (kind == 8) {
        // Cells
        float2 q = p * mix(2.0, 12.0, g0);
        int2 ip = int2(floor(q));
        float2 fp = q - floor(q);
        float d1 = 8.0, d2 = 8.0, id = 0.0;
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                int2 o = int2(x, y);
                float2 h = hashCell2(ip + o);
                float2 site = 0.5 + 0.45 * sin(time * g1 * 2.0 + TAU * h);
                float2 r = float2(o) + site - fp;
                float d = dot(r, r);
                if (d < d1) { d2 = d1; d1 = d; id = hashCell(ip + o); }
                else if (d < d2) { d2 = d; }
            }
        }
        float edge = sqrt(d2) - sqrt(d1);
        float border = smoothstep(0.0, mix(0.02, 0.3, g2), edge);
        return float2(mix(sqrt(d1), id, g3) * border, 1.0);
    } else if (kind == 9) {
        // Starfield
        float sum = 0.0;
        float2 direction = normalize(p + float2(0.0001, 0.0001));
        for (int layer = 0; layer < 4; layer++) {
            float fl = float(layer);
            float depth = fract(fl * 0.25 + time * mix(0.02, 0.6, g0));
            float scale = mix(24.0, 1.5, depth);
            float fade = smoothstep(0.0, 0.3, depth) * smoothstep(1.0, 0.85, depth);
            float2 q = p * scale + float2(fl * 17.3, fl * 31.7);
            int2 cell = int2(floor(q));
            float2 f = q - floor(q) - 0.5;
            if (hashCell(cell + int2(layer * 101, 7)) < mix(0.1, 0.9, g1)) {
                float2 offset = (hashCell2(cell + int2(3, layer)) - 0.5) * 0.6;
                float2 d = f - offset;
                float along = dot(d, direction);
                float across = dot(d, float2(-direction.y, direction.x));
                float streak = mix(0.0, 0.45, g2) * depth;
                float dist = length(float2(across, max(abs(along) - streak, 0.0)));
                float star = 1.0 - smoothstep(0.02, 0.09, dist);
                float twinkle = mix(1.0, 0.5 + 0.5 * sin(time * 9.0 + hashCell(cell) * 60.0), g3);
                sum += star * fade * twinkle;
            }
        }
        return float2(clamp(sum, 0.0, 1.0), 1.0);
    } else if (kind == 10) {
        // Lava(メタボール)
        int count = int(mix(3.0, 8.0, g0));
        float radius = mix(0.06, 0.22, g1);
        float field = 0.0;
        for (int i = 0; i < 8; i++) {
            if (i >= count) { break; }
            float fi = float(i);
            float speed = g2 * 1.5;
            float2 center = float2(sin(time * speed * (0.31 + 0.13 * fi) + fi * 1.7) * aspect * 0.38,
                                   cos(time * speed * (0.27 + 0.11 * fi) + fi * 2.3) * 0.36);
            float2 d = p - center;
            field += radius * radius / (dot(d, d) + 0.0004);
        }
        float softness = mix(0.03, 0.6, g3);
        return float2(smoothstep(1.0 - softness, 1.0 + softness, field), 1.0);
    } else if (kind == 11) {
        // Bars
        float angle = g1 * PI;
        float x = dot(p, float2(cos(angle), sin(angle)));
        float tri = triangleWave(x * mix(1.0, 15.0, g0) - time * g2 * 2.0);
        float soft = max((1.0 - g3) * 0.5, 0.01);
        return float2(smoothstep(0.5 - soft, 0.5 + soft, tri), 1.0);
    } else if (kind == 12) {
        // Liquid(ドメインワープを重ねた大理石)
        float2 q = p * mix(0.5, 4.0, g0);
        float tt = time * g1 * 0.4;
        float2 a = float2(fbm(q + tt, 5), fbm(q + float2(3.1, 7.2) - tt, 5));
        float turbulence = mix(1.0, 6.0, g2);
        float2 b = float2(fbm(q + turbulence * a + float2(1.7, 9.2) + tt * 0.5, 5), fbm(q + turbulence * a + float2(8.3, 2.8), 5));
        float n = fbm(q + turbulence * b, 5);
        n = clamp((n - 0.5) * 2.4 + 0.5, 0.0, 1.0);
        float ridged = pow(1.0 - abs(2.0 * n - 1.0), 3.0);
        return float2(mix(n, ridged, g3), 1.0);
    } else if (kind == 13) {
        // Spiral
        float r = length(p);
        float angle = atan2(p.y, p.x);
        float arms = floor(mix(1.0, 9.0, g0));
        float s = angle * arms / TAU + r * mix(0.0, 20.0, g1) - time * mix(0.0, 3.0, g2);
        float tri = triangleWave(s);
        float thickness = mix(0.1, 0.9, g3);
        float t = smoothstep(1.0 - thickness - 0.08, 1.0 - thickness + 0.08, tri);
        return float2(t * smoothstep(0.0, 0.06, r), 1.0);
    } else if (kind == 14) {
        // Hexagons
        float scale = mix(3.0, 20.0, g0);
        float2 q = p * scale;
        float2 s = float2(1.0, 1.7320508);
        float2 h = s * 0.5;
        float2 a = q - s * floor(q / s) - h;
        float2 qb = q - h;
        float2 b = qb - s * floor(qb / s) - h;
        float2 gv = dot(a, a) < dot(b, b) ? a : b;
        float2 id = q - gv;
        float hexDistance = max(dot(abs(gv), normalize(s)), abs(gv.x));
        float random = hashCell(int2(floor(id * 2.0 + 0.5)));
        float wave = 0.5 + 0.5 * sin(length(id) * 0.5 - time * mix(0.0, 4.0, g1) + random * TAU * g3);
        float line = smoothstep(0.5 - mix(0.01, 0.15, g2), 0.5, hexDistance);
        return float2(wave * (1.0 - line), 1.0);
    } else {
        // Sunburst
        float r = length(p);
        float angle = atan2(p.y, p.x) / TAU;
        float rays = floor(mix(4.0, 32.0, g0));
        float tri = triangleWave(angle * rays + time * g1 * 0.5);
        float soft = mix(0.02, 0.5, g2);
        float beams = smoothstep(0.5 - soft, 0.5 + soft, tri);
        float core = exp(-r * mix(10.0, 1.5, g3));
        return float2(clamp(beams * 0.65 * (1.0 - core) + core, 0.0, 1.0), 1.0);
    }
}

static float3 renderLayer(constant float *v, int index, float2 p, float time, float aspect) {
    constant float *layer = v + kLayerBase + index * kLayerStride;
    float2 result = generate(int(layer[0]), p, time, layer + 4, aspect);
    return palette(result.x, layer) * result.y;
}

static float3 blendLayers(float3 a, float3 b, int mode, float amount) {
    if (mode == 1) { return a + b * amount; }
    if (mode == 2) { return mix(a, 1.0 - (1.0 - saturate(a)) * (1.0 - saturate(b)), amount); }
    if (mode == 3) { return mix(a, a * b, amount); }
    if (mode == 4) { return mix(a, abs(a - b), amount); }
    if (mode == 5) { return mix(a, max(a, b), amount); }
    return mix(a, b, amount);
}

// MARK: - シーン

/// 1 点(サブピクセル)の色。座標を変えるエフェクト → 模様 → 色を変えるエフェクト
static float3 shadePoint(constant float *v, float2 p, float2 pixel, float time, float aspect, float height) {
    float2 screen = p;
    float shade = 1.0;
    int effectCount = min(int(v[kEffectCount]), 8);

    // 座標を変えるエフェクト。上から順にかけた見た目になるよう、下のエフェクトから座標を戻す
    for (int i = effectCount - 1; i >= 0; i--) {
        constant float *e = v + kEffectBase + i * kEffectStride;
        int kind = int(e[0]);
        float a = e[1], b = e[2], c = e[3], d = e[4];
        if (kind == 0) {
            // Glass
            float strips = mix(3.0, 40.0, a);
            bool horizontal = c > 0.5;
            float coordinate = horizontal ? p.y : p.x;
            float s = (coordinate + 10.0) * strips;
            float f = fract(s);
            float bent = (floor(s) + 0.5 + (f - 0.5) * mix(1.0, -1.6, b)) / strips - 10.0;
            float slide = (f - 0.5) * b * 0.15;
            if (horizontal) { p = float2(p.x + slide, bent); } else { p = float2(bent, p.y + slide); }
            float edge = pow(abs(f - 0.5) * 2.0, 2.0);
            shade *= mix(1.0, 1.15 - edge * 0.75, d);
        } else if (kind == 1) {
            // Distortion
            float amount = a * 0.35;
            float frequency = mix(1.0, 14.0, b);
            float speed = c * 3.0;
            p += amount * float2(sin(p.y * frequency + time * speed), cos(p.x * frequency * 0.83 + time * speed * 0.77));
        } else if (kind == 2) {
            // Kaleidoscope
            float segments = floor(mix(2.0, 12.0, a));
            float rotation = b * TAU + time * d * 1.5;
            float zoom = mix(0.4, 2.5, c);
            float r = length(p);
            float sector = TAU / segments;
            float angle = atan2(p.y, p.x) + rotation;
            angle = fmod(angle + 20.0 * PI, sector);
            angle = abs(angle - sector * 0.5);
            p = r * zoom * float2(cos(angle), sin(angle));
        } else if (kind == 5) {
            // Mirror: 左右 / 上下 / 四方
            float offset = b * 0.5;
            if (a < 0.34) { p.x = abs(p.x) - offset; }
            else if (a < 0.67) { p.y = abs(p.y) - offset; }
            else { p = abs(p) - offset; }
        } else if (kind == 6) {
            // Pixelate
            float cells = mix(160.0, 8.0, a);
            p = (floor(p * cells) + 0.5) / cells;
        } else if (kind == 7) {
            // Swirl
            float radius = mix(0.1, 1.2, b);
            float r = length(p);
            float w = max(1.0 - r / radius, 0.0);
            float angle = a * 8.0 * w * w * (1.0 + 0.6 * sin(time * c * 3.0));
            p = rotate2(p, angle);
        } else if (kind == 8) {
            // Tile
            float count = floor(mix(1.0, 8.0, a)) + 1.0;
            float2 q = p * count + 0.5;
            float2 cell = floor(q);
            float2 f = q - cell - 0.5;
            if (b > 0.5) {
                if (fmod(abs(cell.x), 2.0) >= 1.0) { f.x = -f.x; }
                if (fmod(abs(cell.y), 2.0) >= 1.0) { f.y = -f.y; }
            }
            p = f;
        } else if (kind == 9) {
            // Transform
            float zoom = exp2(mix(-2.0, 2.0, a));
            float angle = b * TAU + time * (c - 0.5) * 4.0;
            p.y += (d - 0.5);
            p = rotate2(p, angle) / zoom;
        } else if (kind == 10) {
            // Fisheye(50% でそのまま、上げると膨らむ・下げるとすぼむ)
            float k = (a - 0.5) * 3.0;
            p /= max(1.0 + k * dot(p, p), 0.2);
        } else if (kind == 14) {
            // Ripple
            float r = length(p);
            float wave = sin(r * mix(5.0, 60.0, b) - time * c * 10.0);
            p += normalize(p + float2(0.0001, 0.0)) * wave * a * 0.06;
        }
    }

    // レイヤー
    int layerCount = clamp(int(v[kLayerCount]), 1, 2);
    float3 color = renderLayer(v, 0, p, time, aspect);
    if (layerCount > 1) {
        float3 second = renderLayer(v, 1, p, time, aspect);
        color = blendLayers(color, second, int(v[kBlendMode]), v[kLayerMix]);
    }

    // 色を変えるエフェクト
    for (int i = 0; i < effectCount; i++) {
        constant float *e = v + kEffectBase + i * kEffectStride;
        int kind = int(e[0]);
        float a = e[1], b = e[2], c = e[3];
        if (kind == 3) {
            // Invert(見た目の明るさで反転)
            float3 display = linearToSRGB(saturate(color));
            color = mix(color, srgbToLinear(1.0 - display), a);
        } else if (kind == 4) {
            float grain = hash21(pixel + fract(time * 13.7) * 100.0) - 0.5;
            color = max(color + grain * a * 0.25, 0.0);
        } else if (kind == 11) {
            // Posterize
            float levels = floor(mix(2.0, 12.0, a));
            float3 display = linearToSRGB(saturate(color));
            color = srgbToLinear(floor(display * levels + 0.5) / levels);
        } else if (kind == 12) {
            color = hueRotate(color, a + time * b * 0.25);
        } else if (kind == 13) {
            // Halftone
            float cells = mix(140.0, 20.0, a);
            float2 q = rotate2(screen, (c - 0.5) * PI * 0.5) * cells;
            float2 f = fract(q) - 0.5;
            float luminance = dot(color, float3(0.2126, 0.7152, 0.0722));
            float radius = sqrt(saturate(linearToSRGB(float3(luminance)).x)) * 0.62;
            float aa = cells / height * 1.5;
            float dotMask = 1.0 - smoothstep(radius - aa, radius + aa, length(f));
            float peak = max(max(color.r, color.g), max(color.b, 0.0001));
            color = mix(color, color / peak * dotMask, b);
        }
    }
    return color * shade;
}

kernel void groundScene(texture2d<float, access::write> output [[texture(0)]],
                        texture2d<float, access::read> prior [[texture(1)]],
                        constant float *v [[buffer(0)]],
                        constant float &accumulate [[buffer(1)]],
                        uint2 gid [[thread_position_in_grid]]) {
    float width = float(output.get_width());
    float height = float(output.get_height());
    if (float(gid.x) >= width || float(gid.y) >= height) { return; }

    float aspect = width / height;
    float time = v[kTime];
    float brightness = v[kBrightness];
    float3 color = float3(0);
    if (brightness > 0.0001) {
        // 1 ピクセルを samples × samples に分けて平均する(輪郭・細い線のギザギザを消す)
        int samples = clamp(int(v[kSamples]), 1, 4);
        float invSamples = 1.0 / float(samples);
        for (int sy = 0; sy < samples; sy++) {
            for (int sx = 0; sx < samples; sx++) {
                float2 offset = (float2(sx, sy) + 0.5) * invSamples;
                float2 uv = (float2(gid) + offset) / float2(width, height);
                float2 p = (uv - 0.5) * float2(aspect, 1.0);
                color += shadePoint(v, p, float2(gid), time, aspect, height);
            }
        }
        color *= invSamples * invSamples * brightness;
    }
    if (accumulate > 0.5) {
        color += prior.read(gid).rgb;
    }
    output.write(float4(color, 1.0), gid);
}

// MARK: - Trails

kernel void groundFeedback(texture2d<float, access::read> current [[texture(0)]],
                           texture2d<float, access::sample> history [[texture(1)]],
                           texture2d<float, access::write> output [[texture(2)]],
                           constant float *v [[buffer(0)]],
                           constant float &historyValid [[buffer(1)]],
                           uint2 gid [[thread_position_in_grid]]) {
    float width = float(output.get_width());
    float height = float(output.get_height());
    if (float(gid.x) >= width || float(gid.y) >= height) { return; }
    float4 color = current.read(gid);
    float amount = v[kTrails];
    if (amount > 0.001 && historyValid > 0.5) {
        float aspect = width / height;
        float2 uv = (float2(gid) + 0.5) / float2(width, height);
        float2 d = (uv - 0.5) * float2(aspect, 1.0);
        float zoom = mix(0.94, 1.06, v[kTrailZoom]);
        d = rotate2(d, (v[kTrailRotate] - 0.5) * 0.12) / zoom;
        float2 source = d / float2(aspect, 1.0) + 0.5;
        float4 previous = history.sample(linearClamp, source);
        float decay = mix(0.6, 0.97, amount);
        color.rgb = max(color.rgb, previous.rgb * decay);
    }
    output.write(color, gid);
}

// MARK: - Bloom

kernel void groundBloomPrefilter(texture2d<float, access::sample> source [[texture(0)]],
                                 texture2d<float, access::write> output [[texture(1)]],
                                 constant float *v [[buffer(0)]],
                                 uint2 gid [[thread_position_in_grid]]) {
    float width = float(output.get_width());
    float height = float(output.get_height());
    if (float(gid.x) >= width || float(gid.y) >= height) { return; }
    float2 texel = 1.0 / float2(width, height);
    float2 uv = (float2(gid) + 0.5) * texel;
    // 4 点を平均して縮める(ちらつき防止)
    float3 c = source.sample(linearClamp, uv + texel * float2(-0.25, -0.25)).rgb
             + source.sample(linearClamp, uv + texel * float2(0.25, -0.25)).rgb
             + source.sample(linearClamp, uv + texel * float2(-0.25, 0.25)).rgb
             + source.sample(linearClamp, uv + texel * float2(0.25, 0.25)).rgb;
    c *= 0.25;
    float threshold = mix(0.05, 1.0, v[kBloomThreshold]);
    float knee = threshold * 0.5;
    float brightness = max(max(c.r, c.g), c.b);
    float soft = clamp(brightness - threshold + knee, 0.0, 2.0 * knee);
    soft = soft * soft / (4.0 * knee + 0.0001);
    float contribution = max(soft, brightness - threshold) / max(brightness, 0.0001);
    output.write(float4(c * contribution, 1.0), gid);
}

/// 9 タップのガウスぼかし(線形補間で 5 回の読み込み)。parameters = (方向 x, 方向 y, 間隔, 0)
kernel void groundBlur(texture2d<float, access::sample> source [[texture(0)]],
                       texture2d<float, access::write> output [[texture(1)]],
                       constant float4 &parameters [[buffer(0)]],
                       uint2 gid [[thread_position_in_grid]]) {
    float width = float(output.get_width());
    float height = float(output.get_height());
    if (float(gid.x) >= width || float(gid.y) >= height) { return; }
    float2 texel = 1.0 / float2(width, height);
    float2 uv = (float2(gid) + 0.5) * texel;
    float2 offsetStep = parameters.xy * texel * parameters.z;
    float3 sum = source.sample(linearClamp, uv).rgb * 0.2270270270;
    sum += source.sample(linearClamp, uv + offsetStep * 1.3846153846).rgb * 0.3162162162;
    sum += source.sample(linearClamp, uv - offsetStep * 1.3846153846).rgb * 0.3162162162;
    sum += source.sample(linearClamp, uv + offsetStep * 3.2307692308).rgb * 0.0702702703;
    sum += source.sample(linearClamp, uv - offsetStep * 3.2307692308).rgb * 0.0702702703;
    output.write(float4(sum, 1.0), gid);
}

// MARK: - 仕上げ

/// 0.8 まではそのまま、それより明るいところだけなだらかに丸める(パレットの色を崩さない)
static float3 softShoulder(float3 c) {
    float knee = 0.8;
    float3 over = max(c - knee, 0.0);
    float3 rolled = knee + (1.0 - knee) * (1.0 - exp(-over / (1.0 - knee)));
    return select(c, rolled, c > knee);
}

kernel void groundComposite(texture2d<float, access::sample> scene [[texture(0)]],
                            texture2d<float, access::sample> bloom [[texture(1)]],
                            texture2d<float, access::write> output [[texture(2)]],
                            texture2d<float, access::sample> solidText [[texture(3)]],
                            texture2d<float, access::sample> glassText [[texture(4)]],
                            constant float *v [[buffer(0)]],
                            constant float &frameIndex [[buffer(1)]],
                            uint2 gid [[thread_position_in_grid]]) {
    float width = float(output.get_width());
    float height = float(output.get_height());
    if (float(gid.x) >= width || float(gid.y) >= height) { return; }
    float aspect = width / height;
    float2 uv = (float2(gid) + 0.5) / float2(width, height);

    // RGB Split(外側ほど色がずれる)
    float split = v[kChroma] * 0.012;
    float3 color;
    if (split > 0.00001) {
        float2 direction = (uv - 0.5);
        color.r = scene.sample(linearClamp, uv + direction * split).r;
        color.g = scene.sample(linearClamp, uv).g;
        color.b = scene.sample(linearClamp, uv - direction * split).b;
    } else {
        color = scene.sample(linearClamp, uv).rgb;
    }

    color += bloom.sample(linearClamp, uv).rgb * v[kBloom] * 1.6;

    // ガラスの文字: 形の傾きで後ろの映像を屈折させ、すりガラス状にぼかして色を薄く乗せ、縁を光らせる
    if (v[kHasGlassText] > 0.5) {
        float mask = glassText.sample(linearClamp, uv).a;
        float r = 0.006;
        float2 px = float2(r / aspect, 0.0), py = float2(0.0, r);
        float right = glassText.sample(linearClamp, uv + px).a, left = glassText.sample(linearClamp, uv - px).a;
        float down = glassText.sample(linearClamp, uv + py).a, up = glassText.sample(linearClamp, uv - py).a;
        float2 gradient = float2(right - left, down - up);
        if (mask > 0.001 || length(gradient) > 0.001) {
            float2 bent = uv - gradient * v[kGlassRefraction] * 0.035;
            float frost = v[kGlassFrost] * 0.012;
            float3 behind = scene.sample(linearClamp, bent).rgb * 0.2;
            for (int i = 0; i < 8; i++) {
                float angle = float(i) * (TAU / 8.0);
                behind += scene.sample(linearClamp, bent + float2(cos(angle) / aspect, sin(angle)) * frost).rgb * 0.1;
            }
            float4 tintSample = glassText.sample(linearClamp, uv);
            float3 tint = srgbToLinear(tintSample.rgb / max(tintSample.a, 0.001));
            float3 glassColor = behind * mix(float3(1.0), tint, 0.35) * 1.08 + tint * 0.06;
            // 左上から光が当たっているように縁を光らせる
            float edge = saturate(dot(gradient, float2(-0.7, -0.7))) * 1.4 + length(gradient) * 0.25;
            glassColor += edge;
            color = mix(color, glassColor, saturate(mask));
        }
    }

    color *= exp2((v[kExposure] - 0.5) * 3.0);

    float luminance = dot(color, float3(0.2126, 0.7152, 0.0722));
    color = max(mix(float3(luminance), color, v[kSaturation] * 2.0), 0.0);
    color = softShoulder(color);

    float3 display = linearToSRGB(color);
    float contrast = exp2((v[kContrast] - 0.5) * 2.0);
    display = (display - 0.5) * contrast + 0.5;
    display = mix(display, float3(1.0), v[kFlash]);

    // 塗り・縁取りの文字(sRGB・乗算済み)
    if (v[kHasSolidText] > 0.5) {
        float4 text = solidText.sample(linearClamp, uv);
        display = display * (1.0 - text.a) + text.rgb;
    }

    float2 centered = (uv - 0.5) * float2(aspect, 1.0);
    float vignette = smoothstep(1.1, 0.25, length(centered) * 1.2);
    display *= mix(1.0, vignette, v[kVignette]);

    float scanPeriod = max(2.0, height / 270.0);
    display *= 1.0 - v[kScanlines] * 0.35 * (0.5 + 0.5 * cos(TAU * float(gid.y) / scanPeriod));

    float2 pixel = float2(gid);
    float grain = hash21(pixel * 0.731 + fract(frameIndex * 0.6180339) * 211.0) - 0.5;
    display += grain * v[kGrain] * 0.14;

    // 8 bit に落とすときの縞(バンディング)を消す三角分布のディザ
    float dither = hash21(pixel + fract(frameIndex * 0.1234) * 97.0) + hash21(pixel.yx * 1.37 + 13.1) - 1.0;
    display += dither / 255.0;

    output.write(float4(saturate(display), 1.0), gid);
}

// MARK: - エフェクトトラック

/// エフェクトトラックのエフェクト 1 つ(画面全体にかける)。入力と出力は表示用(sRGB)の値。
/// 値の並びは GroundFrame.swift の ScreenEffectLayout とそろえる
/// [0] 種類(0 Flash, 1 Segment Flash, 2 Hue Invert, 3 Glass, 4 Distort) [1] 強さ [2] 白黒・模様・向き
/// [3..6] 分割した場所(x, y, 幅, 高さ) [7] 時刻(秒) [8] 細かさ [9] 速さ
kernel void groundScreenEffect(texture2d<float, access::sample> source [[texture(0)]],
                               texture2d<float, access::write> output [[texture(1)]],
                               constant float *e [[buffer(0)]],
                               uint2 gid [[thread_position_in_grid]]) {
    float width = float(output.get_width());
    float height = float(output.get_height());
    if (float(gid.x) >= width || float(gid.y) >= height) { return; }
    float aspect = width / height;
    float2 uv = (float2(gid) + 0.5) / float2(width, height);
    int kind = int(e[0] + 0.5);
    float amount = saturate(e[1]);
    int variant = int(e[2] + 0.5);
    float time = e[7];
    float scale = e[8];
    float speed = e[9];
    float3 color = source.sample(linearClamp, uv).rgb;

    if (kind == 0) {
        // 全体の点滅
        color = variant == 1 ? color * (1.0 - amount) : mix(color, float3(1.0), amount);
    } else if (kind == 1) {
        // 分割した一部の点滅(境目は 1 ピクセルだけなめらかにする)
        float2 lo = float2(e[3], e[4]);
        float2 hi = lo + float2(e[5], e[6]);
        float2 px = 1.0 / float2(width, height);
        float2 inside = smoothstep(lo - px, lo + px, uv) * (1.0 - smoothstep(hi - px, hi + px, uv));
        float m = inside.x * inside.y * amount;
        color = variant == 1 ? color * (1.0 - m) : mix(color, float3(1.0), m);
    } else if (kind == 2) {
        // 色相の反転(OKLab で a, b を反対にするので、明るさは変わらない)
        float3 lab = linearToOklab(srgbToLinear(saturate(color)));
        lab.yz = -lab.yz;
        float3 inverted = linearToSRGB(saturate(oklabToLinear(lab)));
        color = mix(color, inverted, amount);
    } else if (kind == 3) {
        // ガラス: 模様の 1 マスごとにレンズのように屈折させ、縁を光らせる
        float cells = mix(4.0, 40.0, scale);
        float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5);
        float drift = time * speed * 0.3;
        float2 normal = float2(0.0);
        float edge = 0.5;
        if (variant == 0) {
            float f = fract(p.x * cells + drift) - 0.5;
            normal = float2(f, 0.0);
            edge = 0.5 - abs(f);
        } else if (variant == 1) {
            float f = fract(p.y * cells + drift) - 0.5;
            normal = float2(0.0, f);
            edge = 0.5 - abs(f);
        } else if (variant == 2) {
            float2 f = fract(p * cells + drift) - 0.5;
            normal = f;
            edge = 0.5 - max(abs(f.x), abs(f.y));
        } else if (variant == 3) {
            float r = length(p);
            float f = fract(r * cells - drift) - 0.5;
            normal = p / max(r, 0.0001) * f;
            edge = 0.5 - abs(f);
        } else if (variant == 4) {
            float f = fract((p.x + p.y) * 0.7071 * cells + drift) - 0.5;
            normal = float2(f, f) * 0.7071;
            edge = 0.5 - abs(f);
        } else {
            // 泡: 少しずらしたマスの中に丸いレンズ
            float2 q = p * cells * 0.5 + float2(drift, drift * 0.6);
            float2 cell = floor(q);
            float2 jitter = hashCell2(int2(cell)) * 0.3 - 0.15;
            float2 f = fract(q) - 0.5 - jitter;
            float r = length(f);
            normal = f * smoothstep(0.5, 0.3, r);
            edge = 0.45 - r;
        }
        float2 offset = normal * (1.2 / cells) * amount;
        float2 bent = uv - float2(offset.x / aspect, offset.y);
        float3 glass = source.sample(linearClamp, bent).rgb;
        // 光が左上から当たっているように陰影を付け、縁に細い光を入れる
        glass *= 1.0 + dot(normal, float2(-0.6, -0.6)) * 0.35;
        glass += (1.0 - smoothstep(0.0, 0.05, edge)) * 0.18;
        color = mix(color, glass, amount);
    } else {
        // 歪み
        float freq = mix(2.0, 30.0, scale);
        float t = time * mix(0.2, 4.0, speed);
        float strength = amount * 0.04;
        float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5);
        float2 warped = uv;
        if (variant == 0) {
            warped.x += sin(uv.y * freq + t) * strength;
        } else if (variant == 1) {
            warped.y += sin(uv.x * aspect * freq + t) * strength;
        } else if (variant == 2) {
            float r = length(p);
            float2 direction = p / max(r, 0.0001);
            float2 shift = direction * sin(r * freq * 2.0 - t * 2.0) * strength;
            warped += float2(shift.x / aspect, shift.y);
        } else if (variant == 3) {
            float r = length(p);
            float angle = amount * 4.0 * (1.0 - smoothstep(0.0, 0.8, r)) * sin(t * 0.5 + 1.0);
            float2 q = rotate2(p, angle);
            warped = float2(q.x / aspect + 0.5, q.y + 0.5);
        } else if (variant == 4) {
            float2 n = float2(gnoise(p * freq * 0.3 + t * 0.3), gnoise(p * freq * 0.3 + float2(17.3, 4.1) - t * 0.3)) * 2.0 - 1.0;
            warped += float2(n.x / aspect, n.y) * strength * 1.5;
        } else {
            float pulse = 0.5 + 0.5 * sin(t * 2.0);
            warped = 0.5 + (uv - 0.5) * (1.0 - strength * 2.5 * pulse);
        }
        color = source.sample(linearClamp, warped).rgb;
    }
    output.write(float4(saturate(color), 1.0), gid);
}
