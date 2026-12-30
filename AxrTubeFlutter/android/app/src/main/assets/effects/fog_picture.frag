#include tools.glsl
// Рисунок тумана: клубы, луч с тающим следом и редкие искры.
struct Fog {
    vec4 colors[5];
    vec2 size;
    float time, level, hit, presence, sparks;
};
uniform Fog fog;
uniform sampler2D waves, smoke, air;
out vec4 color;
const int points = 128;
#ifdef LIGHT
const int trails = 4, rays = 4;
#else
const int trails = 6, rays = 6;
#endif

// Расстояние до луча с учётом его соседних точек, поэтому крутые места светят ровно.
float away(int row, vec2 uv, float y, float aspect) {
#ifdef LIGHT
    // Луч рядом с точкой почти прямой: хватает его высоты и наклона.
    float left = value(waves, row, points, uv.x - 0.012) * 0.82, right = value(waves, row, points, uv.x + 0.012) * 0.82;
    float slope = (right - left) / (0.048 * aspect);
    return abs((left + right) * 0.5 - y) * inversesqrt(1.0 + slope * slope);
#else
    float nearest = 1e3;
    vec2 before = vec2(-0.05 * aspect * 2.0, curve(waves, row, points, uv.x - 0.05) * 0.82 - y);
    for (int i = -4; i <= 5; i++) {
        float shift = float(i) * 0.01;
        vec2 after = vec2(shift * aspect * 2.0, curve(waves, row, points, uv.x + shift) * 0.82 - y);
        vec2 along = after - before;
        float t = unit(-dot(before, along) / max(dot(along, along), 1e-6));
        nearest = min(nearest, length(before + along * t));
        before = after;
    }
    return nearest;
#endif
}

void main() {
    // Дым и звук считают сверху вниз, а экран — снизу вверх.
    vec2 uv = vec2(gl_FragCoord.x, fog.size.y - gl_FragCoord.y) / fog.size;
    float aspect = fog.size.x / fog.size.y, y = uv.y * 2.0 - 1.0, time = fog.time;
    vec2 p = vec2(uv.x * aspect, uv.y);

    // Мелкие волокна мельче сетки: их рисует шум, сдвинутый тем же воздухом.
    vec2 flow = texture(air, uv).xy;
    float threads = puffs(p * 6.0 - flow * 0.55 + vec2(time * 0.12, 0), 4);
    vec2 bend = (vec2(noise(p * 9.0 + time * 0.2), noise(p * 9.0 + 31.0 - time * 0.2)) - 0.5) * 0.03;
    vec2 cloud = texture(smoke, uv + bend).xy;
    // Дальний слой: тот же дым, но размытый и темнее. Он даёт глубину.
    float back = 0.0;
    for (int i = 0; i < rays; i++) {
        float turn = float(i) * 6.2832 / float(rays);
        back += texture(smoke, uv + vec2(cos(turn) / aspect, sin(turn)) * 0.11).x;
    }
    float density = cloud.x * (0.35 + 1.15 * threads) + back / float(rays) * 0.35;
    // Едва заметная дымка есть везде, даже в тишине.
    density += 0.09 * ramp(0.3, 0.8, puffs(p * 1.1 + vec2(time * 0.03, -time * 0.02), 3));

    // Луч и его тающий след.
    float light = 0.0, core = 0.0;
    for (int i = 0; i < trails; i++) {
        float gap = away(i, uv, -y, aspect), age = float(i) / float(trails);
        light += exp(-gap * (10.0 - age * 4.5)) * (1.0 - age) * (1.0 - age) * (i == 0 ? 0.34 : 0.10);
        if (i == 0) core = exp(-gap * gap * 1800.0);
    }
    light *= 1.0 + fog.hit * 0.8;

    // Чем ярче, тем медленнее прибавляется свет: вместо белых пятен остаются полутона.
    float amount = 1.0 - exp(-(density * 0.75 + cloud.y * 0.22 + light * (0.26 + 0.6 * density) * fog.presence) * 1.05);
    amount += core * (0.34 + 0.55 * (1.0 - amount)) * fog.presence;

    // Редкие искры летят вместе с дымом и вспыхивают на ударах.
    vec2 grid = p * 13.0 - flow * 0.9 + vec2(-time * 0.5, time * 0.22), cell = floor(grid);
    float seed = hash(cell);
    vec2 spot = vec2(hash(cell + 3.1), hash(cell + 7.7)) * 0.6 + 0.2;
    float blink = pow(max(0.0, sin(time * (1.5 + seed * 2.5) + seed * 40.0)), 8.0);
    amount += step(0.86, seed) * blink * exp(-length(fract(grid) - spot) * 26.0)
        * ramp(0.1, 0.5, cloud.x) * min(1.0, fog.level * 0.6 + fog.hit) * fog.sparks * fog.presence;

    // Зерно заодно убирает полосы на плавных переходах.
    amount += (hash(gl_FragCoord.xy + fract(time) * 61.0) - 0.5) * (0.012 + 0.04 * min(density, 1.0));
    amount *= mix(0.62, 1.0, ramp(0.0, 0.1, uv.x) * ramp(0.0, 0.1, 1.0 - uv.x));
    color = vec4(shade(fog.colors, amount), 1);
}
