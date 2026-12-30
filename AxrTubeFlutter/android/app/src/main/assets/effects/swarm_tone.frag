#include tools.glsl
#include swarm_state.glsl
uniform sampler2D scene;
out vec4 color;

void main() {
    vec2 uv = gl_FragCoord.xy / w.size;
    float light = textureLod(scene, uv, 0.0).x;
#ifdef LIGHT
    float halo = glowing(scene, uv, 0.22, 0.26);
#else
    float halo = textureLod(scene, uv, 2.5).x * 0.22 + textureLod(scene, uv, 4.5).x * 0.26;
#endif
    // Логарифм, как у глаза: видна и одинокая искра, и отдельные частицы в самой гуще.
    light += halo * (0.10 + 0.25 * w.voice);
    float amount = log(1.0 + light * 7.0) / log(1.0 + 7.0 * 11.0);
    amount = mix(amount, amount * amount * (3.0 - 2.0 * amount), w.contrast);
    amount += (grain(gl_FragCoord.xy + fract(w.time) * 61.0) - 0.5) * (0.006 + 0.016 * amount);
    color = vec4(shade(w.colors, amount), 1);
}
