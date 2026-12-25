#include tools.glsl
flat in float light;
flat in vec3 trail_;
out vec4 color;

void main() {
    vec2 to = gl_PointCoord * 2.0 - 1.0;
    float along = dot(to, trail_.xy), aside = dot(to, vec2(-trail_.y, trail_.x)), body = trail_.z;
    float past = max(abs(along) - (1.0 - body), 0.0);
    float glow = ramp(1.0, 0.35, (past * past + aside * aside) / (body * body));
    color = vec4(light * glow * (body < 0.99 ? 0.35 + 0.65 * ramp(-1.0, 0.8, along) : 1.0), 0, 0, 0);
}
