#include tools.glsl
#include wall_state.glsl
uniform sampler2D page;
in vec2 ink_at;
flat in vec3 paint_;
out vec4 color;

void main() {
    float alpha = texture(page, ink_at).x;
    color = vec4(paint_ * alpha, alpha);
}
