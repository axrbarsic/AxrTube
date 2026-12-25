#include tools.glsl
#include sheet_state.glsl
uniform sampler2D before;
out vec4 color;

// Завихрения без источников: дым закручивается, а не расползается пятном.
vec2 swirl(vec2 p, float time) {
    const float e = 0.08;
    vec2 q = p + vec2(time * 0.05, time * 0.22);
    float a = puffs(q + vec2(0, e), 3) - puffs(q - vec2(0, e), 3);
    float b = puffs(q + vec2(e, 0), 3) - puffs(q - vec2(e, 0), 3);
    return vec2(a, -b) / (2.0 * e);
}

void main() {
    vec2 uv = gl_FragCoord.xy / vec2(textureSize(before, 0)), at = uv * s.size;
    vec2 wind = swirl(at / (62.0 * s.plume), s.time / sqrt(s.plume)) * s.plume * (30.0 + 80.0 * s.level + 170.0 * s.hit) + vec2(0, -13.0 - 26.0 * s.level) * s.plume;
    vec2 gap = at - s.grabNow;
    wind += s.grabSpeed * exp(-dot(gap, gap) / 5000.0) * 0.8 * s.grab;
    vec2 from = (at - wind * s.flow) / s.size;
    vec2 old = within(before, from);
    float t = melting(at.y);
    vec2 tear = (vec2(noise(at / 15.0 + s.time), noise(at / 15.0 + 40.0 - s.time)) - 0.5) * 16.0 * t;
    float fresh = ink(at + tear) * t * (1.0 - t * 0.35);
    vec2 smoke = old * exp(-s.flow * vec2(0.95, 2.4) / sqrt(s.plume)) + fresh * s.flow * vec2(3.6, 6.5) / sqrt(s.plume) * (1.0 + 1.6 * s.hit);
    color = vec4(min(smoke, vec2(1.6)), 0, 1);
}
