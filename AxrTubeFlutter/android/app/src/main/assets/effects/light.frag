#include tools.glsl
// Готовый свет: заслоняет то, что под ним, или прибавляется к нему.
uniform float solid;
in float light;
out vec4 color;
void main() { color = vec4(light, 0, 0, solid); }
