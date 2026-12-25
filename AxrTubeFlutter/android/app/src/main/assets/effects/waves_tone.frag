#include tools.glsl
#include waves_ground.glsl
// Свет переводится в оттенки темы, вокруг яркого остаётся сияние, зерно убирает полосы на плавных переходах.
uniform sampler2D scene;
// Меньше единицы — картина темнее: под текстом она не должна спорить с буквами.
uniform float dim;
out vec4 color;

void main() {
    vec2 uv = gl_FragCoord.xy / w.size;
    float light = textureLod(scene, uv, 0.0).x;
    float halo = textureLod(scene, uv, 2.5).x * 0.20 + textureLod(scene, uv, 4.0).x * 0.20;
    float amount = 1.0 - exp(-(light + halo * (0.35 + 0.65 * w.level)) * 1.75);
    amount *= dim;
    amount += (hash(gl_FragCoord.xy + fract(w.time) * 61.0) - 0.5) * (0.010 + 0.020 * amount);
    color = vec4(shade(w.colors, amount), 1);
}
