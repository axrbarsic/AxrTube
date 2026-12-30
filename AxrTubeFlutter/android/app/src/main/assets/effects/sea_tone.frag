#include tools.glsl
#include sea_state.glsl
// Сияние вокруг ярких искр берётся из уменьшенных копий картинки, цвета — из темы.
uniform sampler2D scene;
out vec4 color;

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(textureSize(scene, 0));
    float light = textureLod(scene, uv, 0.0).x;
#ifdef LIGHT
    float halo = glowing(scene, uv, 0.42, 0.50);
#else
    float halo = textureLod(scene, uv, 2.5).x * 0.28 + textureLod(scene, uv, 4.0).x * 0.30 + textureLod(scene, uv, 5.5).x * 0.34;
#endif
    float amount = 1.0 - exp(-(light + halo * (0.60 + 0.35 * s.level)) * 1.25);
    amount += (grain(gl_FragCoord.xy + fract(s.time) * 61.0) - 0.5) * (0.008 + 0.016 * amount);
    color = vec4(shade(s.colors, amount), 1);
}
