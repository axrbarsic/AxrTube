#include tools.glsl
#include wall_state.glsl
layout(location = 0) in vec4 place;
layout(location = 1) in vec4 ink;
// Звучит, сказано, поднято волной голоса, высота букв.
layout(location = 2) in vec4 look;
out vec2 ink_at;
flat out vec3 look_;

void main() {
    // Высота строки — от верха прописной до низа хвостика, рамка слова выше и ниже неё.
    float tall = look.w, base = place.y + place.w * 0.5 + tall * 0.25;
    vec2 low = vec2(place.x, base - tall * 0.96), size = vec2(place.z, tall * 1.24);
    gl_Position = screen(low + corner(gl_VertexID) * size);
    ink_at = ink.xy + corner(gl_VertexID) * ink.zw;
    look_ = look.xyz;
}
