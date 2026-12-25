#include tools.glsl
in vec2 dash_at;
in float along, wide, light;
out vec4 color;
void main() {
    vec2 to = vec2(max(abs(dash_at.x) - along, 0.0), dash_at.y) / wide;
    color = vec4(light * ramp(1.0, 0.15, dot(to, to)), 0, 0, 0);
}
