// Резиновое полотно: текст лежит на сетке пружин. Сами пружины считает процессор.
struct Sheet {
    vec4 colors[5];
    // Плашка слова в координатах окна: место и размер.
    vec4 plate;
    vec2 size, page, grabNow, grabSpeed;
    float time, scroll, level, hit, glow, grab, flow, plume;
};
uniform Sheet s;
// Насколько сдвинут каждый узел.
uniform sampler2D nodes;
uniform sampler2D page;
uniform int rows;
const int columns = 27;
const float overscan = 28.0;

// Полотно шире окна: когда его тянут, голых краёв не видно.
vec2 home(ivec2 at) { return vec2(at) / vec2(columns - 1, rows - 1) * (s.size + overscan * 2.0) - overscan; }
vec2 middle() { return s.plate.xy + s.plate.zw * 0.5; }
// За краем картинки пусто.
vec2 within(sampler2D list, vec2 uv) {
    return all(equal(clamp(uv, 0.0, 1.0), uv)) ? texture(list, uv).xy : vec2(0);
}
float ink(vec2 at) { return within(page, (at + vec2(0, s.scroll)) / s.page).x; }
// Сказанное тает у верхнего края.
float melting(float y) { return ramp(0.46, 0.04, y / s.size.y); }
