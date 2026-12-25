#include tools.glsl
// Давление: воздух не сжимается, поэтому толчок в одном месте закручивает соседние.
uniform sampler2D pressure, air;
out vec4 color;

void main() {
    ivec2 at = ivec2(gl_FragCoord.xy), last = textureSize(air, 0) - 1;
    ivec2 l = max(at - ivec2(1, 0), 0), r = min(at + ivec2(1, 0), last);
    ivec2 t = max(at - ivec2(0, 1), 0), b = min(at + ivec2(0, 1), last);
    float spread = 0.5 * (texelFetch(air, r, 0).x - texelFetch(air, l, 0).x + texelFetch(air, b, 0).y - texelFetch(air, t, 0).y);
    // Сверху и снизу открыто: дым может уйти за край.
    float top = at.y == 0 ? 0.0 : texelFetch(pressure, t, 0).x, bottom = at.y == last.y ? 0.0 : texelFetch(pressure, b, 0).x;
    color = vec4((texelFetch(pressure, l, 0).x + texelFetch(pressure, r, 0).x + top + bottom - spread) * 0.25, 0, 0, 0);
}
