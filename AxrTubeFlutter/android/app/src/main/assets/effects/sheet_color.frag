#include tools.glsl
#include sheet_state.glsl
uniform sampler2D air;
in vec2 base_at, seen_at, slope;
in float squeeze;
out vec4 color;

void main() {
    vec2 at = base_at;
    // Свет сверху слева. Складки и сжатие ловят его, как на настоящей резине.
    float light = dot(slope, vec2(-0.55, -0.83)) * 1.5 - squeeze * 0.55;
    float shine = pow(clamp(light, 0.0, 1.0), 1.6), dark = clamp(-light, 0.0, 1.0);
    float body = 0.055 + 0.30 * shine + 0.05 * s.level;
    vec3 paint = shade(s.colors, body);
    paint = mix(paint, paint * s.colors[1].rgb, 0.55 * dark);

    // Буквы сверху теряют форму: рвутся, размываются и уходят в дым.
    float t = melting(at.y);
    float clear = ink(at), letters = clear;
    if (t > 0.01) {
        vec2 bend = (vec2(puffs(at / (42.0 * s.plume) + vec2(s.time * 0.10, s.time * 0.35), 3),
                              puffs(at / (42.0 * s.plume) + vec2(17.0 - s.time * 0.1, s.time * 0.3), 3)) - 0.5) * 58.0 * s.plume * t * t;
        letters = 0.0;
        for (int i = 0; i < 10; i++) {
            float turn = float(i) * 2.4, reach = sqrt(float(i) / 10.0) * t * t * 9.0;
            letters += ink(at + bend + vec2(cos(turn), sin(turn)) * reach) * 0.1;
        }
        letters *= mix(1.0, ramp(t * 0.8 - 0.12, t * 0.8 + 0.30, puffs(at / (24.0 * s.plume) + s.time * 0.25, 3) + 0.12), t);
    }

    // Плашка слова: край мягкий, раздувается вместе с голосом.
    float swell = 3.0 * s.level + 4.0 * s.hit;
    vec2 half_ = s.plate.zw * 0.5 + vec2(4.0, -2.0) + swell * vec2(0.45, 0.5);
    vec2 q = abs(at - middle()) - half_ + 10.0;
    float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 10.0;
    float plate = ramp(0.8, -0.8, edge) * s.glow;
    float halo = s.glow * exp(-max(edge, 0.0) / (9.0 + 26.0 * s.level)) * (0.10 + 0.42 * s.level + 0.3 * s.hit);
    paint = mix(paint, shade(s.colors, 0.62), halo * (1.0 - plate));

    bool said = at.y < s.plate.y || (at.y < s.plate.y + s.plate.w && at.x < s.plate.x);
    vec3 word = shade(s.colors, (said ? 0.86 : 0.50) + 0.35 * shine);
    paint = mix(paint, mix(word, word * s.colors[1].rgb, 0.3 * dark), letters * (1.0 - plate) * mix(1.0, 0.8, t));
    vec3 lit = mix(shade(s.colors, 0.75 + 0.2 * shine), s.colors[0].rgb, clear);
    paint = mix(paint, lit, plate);

    // Дым от сказанных слов: плотные клубы светлее, края прозрачны.
    vec2 drift = (vec2(noise(at / 11.0 + s.time * 0.3), noise(at / 11.0 + 9.0 - s.time * 0.3)) - 0.5) * 5.0;
    vec2 cloud = texture(air, (at + drift) / s.size).xy * ramp(0.0, 22.0, at.y);
    float threads = puffs(at / (17.0 * s.plume) + vec2(0, s.time * 0.5), 4);
    float dense = 1.0 - exp(-(cloud.x * (0.45 + 1.2 * threads) + cloud.y * 0.25) * 1.5);
    paint = mix(paint, shade(s.colors, 0.30 + 0.62 * dense), dense * 0.88);

    // Края окна тонут в фоне, зерно убирает полосы на плавных переходах.
    vec2 rim = ramp(0.0, 16.0, seen_at) * ramp(0.0, 16.0, s.size - seen_at);
    paint = mix(s.colors[0].rgb, paint, 0.35 + 0.65 * rim.x * rim.y);
    paint += (hash(gl_FragCoord.xy + fract(s.time) * 61.0) - 0.5) * 0.012;
    color = vec4(paint, 1);
}
