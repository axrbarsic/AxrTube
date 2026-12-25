#include tools.glsl
#include sheet_state.glsl
out vec2 base_at, seen_at, slope;
out float squeeze;

void main() {
    const ivec2 corners[6] = ivec2[6](ivec2(0, 0), ivec2(1, 0), ivec2(0, 1), ivec2(1, 0), ivec2(1, 1), ivec2(0, 1));
    int cell = gl_VertexID / 6;
    ivec2 at = ivec2(cell % (columns - 1), cell / (columns - 1)) + corners[gl_VertexID % 6];
    vec3 u = texelFetch(nodes, ivec2(at.x, at.y), 0).xyz;
    ivec2 low = max(at - 1, 0), high = min(at + 1, ivec2(columns - 1, rows - 1));
    vec3 l = texelFetch(nodes, ivec2(low.x, at.y), 0).xyz, r = texelFetch(nodes, ivec2(high.x, at.y), 0).xyz;
    vec3 a = texelFetch(nodes, ivec2(at.x, low.y), 0).xyz, b = texelFetch(nodes, ivec2(at.x, high.y), 0).xyz;
    vec2 span = home(high) - home(low), base = home(at);
    vec2 seen = (base + u.xy - s.size * 0.5) * (1.0 + u.z * 0.0028) + s.size * 0.5;
    gl_Position = vec4(seen.x / s.size.x * 2.0 - 1.0, 1.0 - seen.y / s.size.y * 2.0, 0, 1);
    base_at = base;
    seen_at = seen;
    slope = vec2((r.z - l.z) / span.x, (b.z - a.z) / span.y);
    squeeze = (r.x - l.x) / span.x + (b.y - a.y) / span.y;
}
