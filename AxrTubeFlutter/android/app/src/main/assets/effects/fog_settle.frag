#include tools.glsl
// Вычитает давление: остаётся только то, что течёт по кругу.
uniform sampler2D air, pressure;
out vec4 color;

void main() {
    ivec2 at = ivec2(gl_FragCoord.xy), last = textureSize(air, 0) - 1;
    float l = texelFetch(pressure, max(at - ivec2(1, 0), 0), 0).x, r = texelFetch(pressure, min(at + ivec2(1, 0), last), 0).x;
    float t = at.y == 0 ? 0.0 : texelFetch(pressure, at - ivec2(0, 1), 0).x;
    float b = at.y == last.y ? 0.0 : texelFetch(pressure, at + ivec2(0, 1), 0).x;
    color = vec4(texelFetch(air, at, 0).xy - 0.5 * vec2(r - l, b - t), 0, 0);
}
