#include tools.glsl
#include sheet_state.glsl
uniform sampler2D air;
uniform sampler2D haze;
// По полотну бежит код: слова разного цвета, за курсором черта.
uniform int isCode;
// Полотно прозрачное, под ним другая картина. Краски тогда умножены на плотность.
uniform int isClear;
in vec2 base_at, seen_at, slope;
in float squeeze;
out vec4 color;

// Краска слова: оттенок и насколько оно светлее или темнее соседей. Порядок тот же, что у `CodeInk`.
const vec4 dyes[9] = vec4[9](
    vec4(1, 1, 1, 0), vec4(1, 1, 1, 0), vec4(1.25, 1.0, 1.05, 0.14), vec4(0.55, 0.96, 1.5, 0.03), vec4(1.05, 1.0, 0.62, 0.03),
    vec4(1.35, 1.0, 0.3, -0.04), vec4(1.3, 0.96, 0.5, 0.02), vec4(0.9, 0.85, 1.0, -0.2), vec4(1, 1, 1, -0.12)
);
vec4 dye(vec2 at) {
    ivec2 size = textureSize(page, 0);
    ivec2 spot = clamp(ivec2((at + vec2(0, s.scroll)) / s.page * vec2(size)), ivec2(0), size - 1);
    return dyes[clamp(int(texelFetch(page, spot, 0).y * 8.0 + 0.5), 0, 8)];
}

// Пробы вокруг буквы: по кругу, всё дальше от середины.
const vec2 around[6] = vec2[6](vec2(-0.30, 0.28), vec2(0.05, -0.57), vec2(0.43, 0.56), vec2(-0.80, -0.14), vec2(0.76, -0.49), vec2(-0.26, 0.96));

void main() {
    vec2 at = base_at;
    // Свет сверху слева. Складки и сжатие ловят его, как на настоящей резине.
    float light = dot(slope, vec2(-0.55, -0.83)) * 1.5 - squeeze * 0.55;
    float shine = pow(clamp(light, 0.0, 1.0), 1.6), dark = clamp(-light, 0.0, 1.0);
    float body = 0.055 + 0.30 * shine + 0.05 * s.level;
    vec3 paint = shade(s.colors, body);
    paint = mix(paint, paint * s.colors[1].rgb, 0.55 * dark);
    float cover = isClear == 1 ? unit(0.16 + 0.30 * shine + 0.35 * dark) : 1.0;
    paint *= cover;

    // Буквы сверху теряют форму: рвутся, размываются и уходят в дым.
    float t = melting(at.y);
    float clear = ink(at), letters = clear;
    if (t > 0.01) {
        vec4 puff = texture(haze, at / s.size);
        vec2 bend = (puff.xy - 0.5) * 58.0 * s.plume * t * t;
        letters = ink(at + bend);
        // Пока размытие меньше точки, хватает одной пробы.
        if (t > 0.3) {
            for (int i = 0; i < 6; i++) { letters += ink(at + bend + around[i] * t * t * 9.0); }
            letters /= 7.0;
        }
        letters *= mix(1.0, ramp(t * 0.8 - 0.12, t * 0.8 + 0.30, puff.z + 0.12), t);
    }

    // Плашка слова: край мягкий, раздувается вместе с голосом.
    float swell = 3.0 * s.level + 4.0 * s.hit;
    vec2 half_ = s.plate.zw * 0.5 + vec2(4.0, -2.0) + swell * vec2(0.45, 0.5);
    vec2 q = abs(at - middle()) - half_ + 10.0;
    float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 10.0;
    float plate = ramp(0.8, -0.8, edge) * s.glow;
    float halo = s.glow * exp(-max(edge, 0.0) / (9.0 + 26.0 * s.level)) * (0.10 + 0.42 * s.level + 0.3 * s.hit);
    paint = mix(paint, shade(s.colors, 0.62), halo * (1.0 - plate));
    cover = mix(cover, 1.0, halo * (1.0 - plate));
    // Поверх хребтов буквам нужна тень, иначе светлый гребень их съест.
    if (isClear == 1) {
        float shadow = ink(at + vec2(2.2, 1.2)) + ink(at + vec2(-2.2, 1.2)) + ink(at + vec2(0, -2.6)) + ink(at + vec2(0, 3.4));
        shadow = min(shadow * 0.45, 0.8) * (1.0 - t) * (1.0 - plate);
        paint = mix(paint, s.colors[0].rgb, shadow);
        cover = mix(cover, 1.0, shadow);
    }

    bool said = at.y < s.plate.y || (at.y < s.plate.y + s.plate.w && at.x < s.plate.x);
    vec4 tint = isCode == 1 ? dye(at) : vec4(1, 1, 1, 0);
    vec3 word = min(shade(s.colors, (said ? 0.86 : isCode == 1 ? 0.62 : isClear == 1 ? 0.70 : 0.50) + tint.a + 0.35 * shine) * tint.rgb, vec3(1));
    paint = mix(paint, mix(word, word * s.colors[1].rgb, 0.3 * dark), letters * (1.0 - plate) * mix(1.0, 0.8, t));
    cover = mix(cover, 1.0, max(letters * mix(1.0, 0.8, t), plate));
    vec3 lit = mix(shade(s.colors, 0.75 + 0.2 * shine), s.colors[0].rgb, clear);
    paint = mix(paint, lit, plate);
    // Курсор стоит за читаемым словом и вспыхивает на громком звуке.
    if (isCode == 1) {
        vec2 caret = abs(at - vec2(s.plate.x + s.plate.z + 7.0, middle().y)) - vec2(1.1, s.plate.w * 0.5 + 1.0);
        float reach = max(caret.x, caret.y);
        paint = mix(paint, shade(s.colors, 1.0), ramp(0.6, -0.4, reach) * s.glow);
        paint += shade(s.colors, 0.75) * exp(-max(reach, 0.0) / 5.0) * (0.12 + 0.3 * s.hit) * s.glow * (1.0 - plate);
    }

    // Дым от сказанных слов: плотные клубы светлее, края прозрачны.
    vec2 cloud = texture(air, at / s.size).xy;
    // На большей части полотна дыма нет: там и считать нечего.
    if (max(cloud.x, cloud.y) > 0.002) {
        vec2 drift = (vec2(noise(at / 11.0 + s.time * 0.3), noise(at / 11.0 + 9.0 - s.time * 0.3)) - 0.5) * 5.0;
        cloud = texture(air, (at + drift) / s.size).xy * ramp(0.0, 22.0, at.y);
        float threads = texture(haze, at / s.size).w;
        float dense = 1.0 - exp(-(cloud.x * (0.45 + 1.2 * threads) + cloud.y * 0.25) * 1.5);
        paint = mix(paint, shade(s.colors, 0.30 + 0.62 * dense), dense * 0.88);
        cover = mix(cover, 1.0, dense * 0.88);
    }

    // Края окна тонут в фоне, зерно убирает полосы на плавных переходах.
    vec2 rim = ramp(0.0, 16.0, seen_at) * ramp(0.0, 16.0, s.size - seen_at);
    float inside = 0.35 + 0.65 * rim.x * rim.y;
    paint = mix(s.colors[0].rgb, paint, inside);
    cover = mix(1.0, cover, inside);
    paint += (hash(gl_FragCoord.xy + fract(s.time) * 61.0) - 0.5) * 0.012;
    color = vec4(paint, cover);
}
