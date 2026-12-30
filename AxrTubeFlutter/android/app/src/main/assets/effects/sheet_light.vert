#include tools.glsl
#include sheet_state.glsl
// Полотно для слабого видеочипа. Свет, складки и краски букв плавные, поэтому считаются в узлах, а не в каждой точке.
uniform int isCode;
uniform int isClear;
out vec2 base_at, seen_at, page_at, air_at;
out float melt, shine, cover_;
out vec3 ground_, said_, next_;

void main() {
    const ivec2 corners[6] = ivec2[6](ivec2(0, 0), ivec2(1, 0), ivec2(0, 1), ivec2(1, 0), ivec2(1, 1), ivec2(0, 1));
    int cell = gl_VertexID / 6;
    ivec2 at = ivec2(cell % (columns - 1), cell / (columns - 1)) + corners[gl_VertexID % 6];
    vec3 u = texelFetch(nodes, ivec2(at.x, at.y), 0).xyz;
    ivec2 low = max(at - 1, 0), high = min(at + 1, ivec2(columns - 1, rows - 1));
    vec3 l = texelFetch(nodes, ivec2(low.x, at.y), 0).xyz, r = texelFetch(nodes, ivec2(high.x, at.y), 0).xyz;
    vec3 a = texelFetch(nodes, ivec2(at.x, low.y), 0).xyz, b = texelFetch(nodes, ivec2(at.x, high.y), 0).xyz;
    vec2 span = home(high) - home(low);
    base_at = home(at);
    seen_at = (base_at + u.xy - s.size * 0.5) * (1.0 + u.z * 0.0028) + s.size * 0.5;
    gl_Position = vec4(seen_at.x / s.size.x * 2.0 - 1.0, 1.0 - seen_at.y / s.size.y * 2.0, 0, 1);
    page_at = (base_at + vec2(0, s.scroll)) / s.page;
    air_at = base_at / s.size;
    melt = melting(base_at.y);

    float squeeze = (r.x - l.x) / span.x + (b.y - a.y) / span.y;
    float light = dot(vec2((r.z - l.z) / span.x, (b.z - a.z) / span.y), vec2(-0.55, -0.83)) * 1.5 - squeeze * 0.55;
    shine = pow(clamp(light, 0.0, 1.0), 1.6);
    float dark = clamp(-light, 0.0, 1.0);
    vec3 paint = shade(s.colors, 0.055 + 0.30 * shine + 0.05 * s.level);
    paint = mix(paint, paint * s.colors[1].rgb, 0.55 * dark);
    cover_ = isClear == 1 ? unit(0.16 + 0.30 * shine + 0.35 * dark) : 1.0;
    ground_ = paint * cover_;
    vec3 shadow = mix(vec3(1), s.colors[1].rgb, 0.3 * dark);
    said_ = shade(s.colors, 0.86 + 0.35 * shine) * shadow;
    next_ = shade(s.colors, (isClear == 1 ? 0.70 : 0.50) + 0.35 * shine) * shadow;
}
