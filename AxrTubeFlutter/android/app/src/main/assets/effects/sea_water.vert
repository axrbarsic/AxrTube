#include tools.glsl
#include sea_state.glsl
// Вода: ряды точек летят навстречу, гребни горят.
uniform float scale;
out float light;

void main() {
#ifdef LIGHT
    const int across = 90, deep = 60;
    const float sparse = 2.0;
#else
    const int across = 150, deep = 120;
    const float sparse = 1.0;
#endif
    float row = float(gl_VertexID / across), column = float(gl_VertexID % across);
    // Ряды гуще у ног и реже вдали.
    float gap = s.deck * 0.20 * sparse, near = -s.away * 0.62;
    float k = row - fract(s.flight / gap), z = near + gap * k * (1.0 + k * 0.012 * sparse);
    float span = s.window.x * 0.62 * (1.0 + max(z, 0.0) / s.away) + 40.0;
    float x = ((column + 0.5) / float(across) * 2.0 - 1.0) * span;
    float level = tide(x, z), loud = heard(x, z), tall = (level + s.deck) / s.deck;
    vec3 at = seen(vec3(x, level, z));
    gl_Position = onScreen(at.xy);
    float size = s.spark * 1.25 * (sparse * 0.5 + 0.5) * clamp(at.z, 0.35, 2.4) * scale;
    gl_PointSize = max(size, 1.0);
    float shade = ramp(float(deep), float(deep) * 0.55, k) * ramp(0.0, 6.0, k);
    // Слова светят на воду под собой.
    float lamp = exp(-abs(z) / (s.away * 0.30)) * exp(-x * x / (s.window.x * s.window.x * 0.12)) * (0.10 + 0.35 * s.level);
    light = (0.10 + 0.55 * max(tall, 0.0) + 0.55 * loud + lamp) * shade * min(size, 1.0);
}
