#include tools.glsl
#include wall_state.glsl
uniform sampler2D page;
in vec2 ink_at;
flat in vec3 look_;
out vec4 color;

void main() {
    float alpha = texture(page, ink_at).x;
    vec3 paint = shade(s.colors, mix(0.50, 0.90, look_.y) + max(look_.z, -0.12) * 0.5);
    paint = mix(paint, s.colors[0].rgb, ramp(0.25, 0.75, look_.x));
    color = vec4(paint * alpha, alpha);
}
