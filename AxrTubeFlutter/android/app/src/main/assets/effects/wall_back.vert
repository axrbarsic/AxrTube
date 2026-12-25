#include tools.glsl
#include wall_state.glsl
out vec2 at;

void main() {
    at = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2) * s.size;
    gl_Position = screen(at);
}
