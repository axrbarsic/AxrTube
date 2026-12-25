#include tools.glsl
#include swarm_state.glsl
// Прежний кадр гаснет не сразу: быстрые частицы тянут за собой световой след.
uniform sampler2D scene;
out vec4 color;
void main() { color = vec4(max(texelFetch(scene, ivec2(gl_FragCoord.xy), 0).x * w.keep - 0.0004, 0.0), 0, 0, 1); }
