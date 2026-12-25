#include tools.glsl
#include wall_state.glsl
in vec2 at;
flat in vec2 half_out;
flat in vec3 look_;
out vec4 color;

void main() {
    float round = min(half_out.y * 0.42, 14.0);
    vec2 q = abs(at) - half_out + round;
    float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - round;
    float body = ramp(0.7, -0.7, edge), halo = exp(-max(edge, 0.0) / 3.5) * ramp(10.0, 4.0, edge) * (0.25 + 0.5 * s.level);
    float alpha = max(body, halo) * look_.x;
    vec3 paint = shade(s.colors, 0.72 + 0.10 * s.level - 0.05 * at.y / half_out.y);
    color = vec4(paint * alpha, alpha);
}
