#include tools.glsl
#include waves_ground.glsl
// Небо редкой сеткой: дымка плавная, чаще её считать незачем.
out float light;

// Свет воздуха: у горизонта ярче всего, голос его раздувает.
float air(float side, float up) {
    return exp(-abs(up) * 2.6) * (0.13 + 0.46 * w.energy + 0.30 * w.flash) * (0.40 + 0.60 * exp(-side * side * 0.5));
}

void main() {
    float wide = w.size.x / w.size.y;
    vec2 p = vec2((float(gl_VertexID / 2) / 40.0 * 2.8 - 1.4) * wide, mix(2.6, -1.8, (float(gl_InstanceID) + float(gl_VertexID % 2)) / 24.0));
    float up = p.y + tan(w.pitch) * focal, side = p.x + tan(w.yaw) * focal;
    float cloud = puffs(vec2(side * 0.9 + w.time * 0.02, up * 2.2), 4);
    float c = cos(w.roll), n = sin(w.roll);
    vec2 at = vec2(p.x * c - p.y * n, p.x * n + p.y * c);
    
    gl_Position = vec4(at.x / wide, at.y, 1, 1);
    light = air(p.x, up) * (0.45 + 1.0 * cloud) + ramp(0.46, 0.85, cloud) * (0.05 + 0.14 * w.energy);
}
