#include tools.glsl
#include waves_ground.glsl
// Высоты считаются один раз за кадр, сетка гуще у ног и реже к горизонту.
out vec4 color;

void main() {
    vec2 id = floor(gl_FragCoord.xy);
    float away = nearest * pow(reach / nearest, id.y / float(rows - 1));
    float half_ = away * w.size.x / w.size.y / focal * 1.35 + 0.7;
    float side = (id.x / float(columns - 1) * 2.0 - 1.0) * half_;
    float c = cos(w.yaw), n = sin(w.yaw);
    vec2 to = vec2(side * c + away * n, away * c - side * n);
    Land at = land(w.eye.x + to.x, to.y, length(to));
    color = vec4(to.x, at.height, to.y, at.tall + floor(unit(at.loud / 1.6) * 255.0) * 16.0);
}
