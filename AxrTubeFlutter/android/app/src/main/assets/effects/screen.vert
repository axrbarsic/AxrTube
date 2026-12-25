#include tools.glsl
// Один треугольник на весь холст.
void main() {
    vec2 at = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    gl_Position = vec4(at * 2.0 - 1.0, 0, 1);
}
