#include tools.glsl
// Растягивает мягкую картинку, посчитанную в малом размере.
uniform sampler2D picture;
uniform vec2 size;
out vec4 color;
void main() { color = vec4(texture(picture, gl_FragCoord.xy / size).rgb + (grain(gl_FragCoord.xy) - 0.5) * 0.008, 1); }
