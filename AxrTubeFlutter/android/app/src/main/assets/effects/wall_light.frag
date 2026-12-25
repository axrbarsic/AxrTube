#include tools.glsl
#include wall_state.glsl
// За текстом медленно ходит свет: ярче он у звучащего слова и вспыхивает вместе с голосом.
in vec2 at;
out vec4 color;

void main() {
    vec2 gap = (at - s.light.xy) / vec2(s.light.z * 1.25, s.light.z);
    float mist = puffs(at / 95.0 + vec2(s.time * 0.10, -s.time * 0.16), 3);
    float near = exp(-dot(gap, gap)) * s.glow * (0.10 + 0.28 * s.level + 0.26 * s.hit);
    float amount = 0.035 + 0.06 * mist + near * (0.55 + 0.75 * mist);
    float grain = (hash(gl_FragCoord.xy + fract(s.time) * 61.0) - 0.5) * 0.012;
    color = vec4(shade(s.colors, amount) + grain, 1);
}
