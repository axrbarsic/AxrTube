#include tools.glsl
#include wall_state.glsl
// Плашка чуть шире слова; у соседних слов одна гаснет, пока загорается другая.
layout(location = 0) in vec4 place;
layout(location = 1) in vec4 ink;
// Звучит, сказано, поднято волной голоса, высота букв.
layout(location = 2) in vec4 look;
out vec2 at;
flat out vec2 half_out;
flat out vec3 look_;

void main() {
    const float soft = 10.0;
    vec2 half_ = place.zw * 0.5 + vec2(3.5, -0.5) + s.hit * 2.0;
    half_ *= 0.86 + 0.14 * look.x;
    at = (corner(gl_VertexID) * 2.0 - 1.0) * (half_ + soft);
    gl_Position = look.x > 0.004 ? screen(place.xy + place.zw * 0.5 + at) : vec4(2, 2, 0, 1);
    half_out = half_;
    look_ = look.xyz;
}
