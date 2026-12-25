#include tools.glsl
// Круглая искра с мягким краем: прибавляет свет к тому, что под ней.
uniform float edge;
in float light;
out vec4 color;
void main() {
    vec2 to = gl_PointCoord * 2.0 - 1.0;
    color = vec4(light * ramp(1.0, edge, dot(to, to)), 0, 0, 0);
}
