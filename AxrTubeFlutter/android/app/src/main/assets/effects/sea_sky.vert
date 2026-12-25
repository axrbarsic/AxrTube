#include tools.glsl
#include sea_state.glsl
out float light;

void main() {
    vec2 uv = vec2(float(gl_VertexID / 2) / 24.0, (float(gl_InstanceID) + float(gl_VertexID % 2)) / 20.0) * 1.5 - 0.25;
    vec2 from = (uv * s.window - vec2(s.window.x * 0.5, s.horizon)) / s.deck;
    float c = cos(s.roll), n = sin(s.roll);
    vec2 at = vec2(from.x * c + from.y * n, from.y * c - from.x * n) * s.deck + vec2(s.window.x * 0.5, s.horizon - s.bob);
    float cloud = puffs(from * vec2(0.34, 0.62) + vec2(s.yaw * 5.0 + s.time * 0.06, s.time * 0.03), 4);
    float glow = exp(-abs(from.y) * (from.y > 0.0 ? 2.2 : 0.75)) * exp(-from.x * from.x * 0.035);
    gl_Position = onScreen(at);
    light = glow * (0.10 + 0.30 * s.energy + 0.16 * s.hit) * (0.35 + 1.1 * cloud)
        + ramp(0.48, 0.85, cloud) * (0.03 + 0.10 * s.energy) * step(from.y, 0.0);
}
