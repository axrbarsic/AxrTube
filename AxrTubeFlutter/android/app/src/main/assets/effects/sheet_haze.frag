#include tools.glsl
#include sheet_state.glsl
uniform sampler2D before;
// Клубы для тающих букв и дыма. Они плавные, поэтому считаются в малом размере, а полотно берёт готовое.
out vec4 color;

void main() {
    vec2 at = gl_FragCoord.xy / vec2(textureSize(before, 0)) * s.size;
    if (at.y > s.size.y * 0.5) {
        // Ниже середины буквы ещё целы, а дыма почти нет.
        color = vec4(0.5, 0.5, 0.5, 0.5);
        return;
    }
    vec2 p = at / (42.0 * s.plume);
    color = vec4(puffs(p + vec2(s.time * 0.10, s.time * 0.35), 3), puffs(p + vec2(17.0 - s.time * 0.1, s.time * 0.3), 3),
                 puffs(at / (24.0 * s.plume) + s.time * 0.25, 3), puffs(at / (17.0 * s.plume) + vec2(0, s.time * 0.5), 4));
}
