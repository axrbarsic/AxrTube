#include tools.glsl
#include sheet_state.glsl
// То же, что `sheet_color.frag`, но дорогое считается только там, где оно видно.
uniform sampler2D air;
uniform sampler2D haze;
uniform int isCode;
uniform int isClear;
in vec2 base_at, seen_at, page_at, air_at;
in float melt, shine, cover_;
in vec3 ground_, said_, next_;
out vec4 color;

#include sheet_code.glsl

void main() {
    vec3 paint = ground_;
    float cover = cover_, clear = texture(page, page_at).x, letters = clear;
    vec2 from = base_at;
    if (melt > 0.01) {
        vec4 puff = texture(haze, air_at);
        vec2 bend = (puff.xy - 0.5) * 58.0 * s.plume * melt * melt, uv = page_at + bend / s.page;
        from += bend;
        letters = texture(page, uv).x;
        if (melt > 0.3) {
            vec2 wide = melt * melt * 9.0 / s.page;
            letters = (letters + texture(page, uv + vec2(-0.55, 0.40) * wide).x + texture(page, uv + vec2(0.62, 0.30) * wide).x
                + texture(page, uv + vec2(0.02, -0.70) * wide).x) * 0.25;
        }
        letters *= mix(1.0, ramp(melt * 0.8 - 0.12, melt * 0.8 + 0.30, puff.z + 0.12), melt);
    }

    vec2 half_ = s.plate.zw * 0.5 + vec2(4.0, -2.0) + (3.0 * s.level + 4.0 * s.hit) * vec2(0.45, 0.5);
    vec2 q = abs(base_at - middle()) - half_ + 10.0;
    float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 10.0, plate = 0.0;
    bool isNear = edge < 60.0;
    if (isNear) {
        plate = ramp(0.8, -0.8, edge) * s.glow;
        float halo = s.glow * exp(-max(edge, 0.0) / (9.0 + 26.0 * s.level)) * (0.10 + 0.42 * s.level + 0.3 * s.hit) * (1.0 - plate) * unit((60.0 - edge) / 20.0);
        paint = mix(paint, shade(s.colors, 0.62), halo);
        cover = mix(cover, 1.0, halo);
    }
    if (isClear == 1) {
        float shadow = texture(page, page_at + vec2(1.6, 1.8) / s.page).x + texture(page, page_at + vec2(-1.6, -1.8) / s.page).x;
        shadow = min(shadow * 0.7, 0.8) * (1.0 - melt) * (1.0 - plate);
        paint = mix(paint, s.colors[0].rgb, shadow);
        cover = mix(cover, 1.0, shadow);
    }
    if (letters > 0.01) {
        bool said = base_at.y < s.plate.y || (base_at.y < s.plate.y + s.plate.w && base_at.x < s.plate.x);
        vec3 word = isCode == 1 ? dye(from, said, shine) : said ? said_ : next_;
        float body = letters * mix(1.0, 0.8, melt) * (1.0 - plate);
        paint = mix(paint, word, body);
        cover = mix(cover, 1.0, body);
    }
    if (isNear) {
        paint = mix(paint, mix(shade(s.colors, 0.80), s.colors[0].rgb, clear), plate);
        cover = mix(cover, 1.0, plate);
        if (isCode == 1) {
            vec2 caret = abs(base_at - vec2(s.plate.x + s.plate.z + 7.0, middle().y)) - vec2(1.1, s.plate.w * 0.5 + 1.0);
            float reach = max(caret.x, caret.y);
            paint = mix(paint, shade(s.colors, 1.0), ramp(0.6, -0.4, reach) * s.glow);
            paint += shade(s.colors, 0.75) * exp(-max(reach, 0.0) / 5.0) * (0.12 + 0.3 * s.hit) * s.glow * (1.0 - plate);
        }
    }

    // Дым живёт только в верхней половине.
    if (air_at.y < 0.6) {
        vec2 cloud = texture(air, air_at).xy;
        if (max(cloud.x, cloud.y) > 0.01) {
            cloud *= unit(base_at.y / 22.0);
            float dense = 1.0 - exp(-(cloud.x * (0.45 + 1.2 * texture(haze, air_at).w) + cloud.y * 0.25) * 1.5);
            paint = mix(paint, shade(s.colors, 0.30 + 0.62 * dense), dense * 0.88);
            cover = mix(cover, 1.0, dense * 0.88);
        }
    }

    vec2 rim = min(seen_at, s.size - seen_at);
    float inside = 0.35 + 0.65 * unit(min(rim.x, rim.y) / 16.0);
    paint = mix(s.colors[0].rgb, paint, inside);
    cover = mix(1.0, cover, inside);
    color = vec4(paint + (grain(gl_FragCoord.xy) - 0.5) * 0.012, cover);
}
