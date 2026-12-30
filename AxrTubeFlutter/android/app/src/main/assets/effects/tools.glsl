// Общее для всех эффектов. Числа те же, что в версии для iPhone.
precision highp float;
precision highp int;
precision highp sampler2D;

float unit(float x) { return clamp(x, 0.0, 1.0); }
// Встроенный smoothstep не обещает ничего, когда первая граница больше второй, а здесь это нужно часто.
float ramp(float a, float b, float x) { float t = unit((x - a) / (b - a)); return t * t * (3.0 - 2.0 * t); }
vec2 ramp(float a, float b, vec2 x) { return vec2(ramp(a, b, x.x), ramp(a, b, x.y)); }

float hash(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
// Четыре угла каждой клетки посчитаны заранее, см. `NoiseGrid`.
uniform sampler2D noise_grid;
float noise(vec2 p) {
    vec2 cell = floor(p), f = p - cell;
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    vec4 corners = texelFetch(noise_grid, ivec2(cell) & 255, 0);
    vec2 sides = mix(corners.xz, corners.yw, f.x);
    return mix(sides.x, sides.y, f.y);
}
// Клубы: крупный шум, поверх которого лежит всё более мелкий.
float puffs(vec2 p, int depth) {
    float sum = 0.0, weight = 0.5;
    const mat2 turn = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < depth; i++) {
        sum += weight * noise(p);
        p = turn * p * 2.03 + 11.7;
        weight *= 0.5;
    }
    return sum / (1.0 - weight * 2.0);
}

// Ряды чисел о звуке приходят картинкой: строка — один ряд.
float item(sampler2D list, int row, int at) { return texelFetch(list, ivec2(at, row), 0).x; }
float value(sampler2D list, int row, int count, float x) {
    float at = unit(x) * float(count - 1);
    int low = min(int(at), count - 2);
    return mix(item(list, row, low), item(list, row, low + 1), ramp(0.0, 1.0, at - float(low)));
}
// Кривая без изломов: проходит через все точки и гладко их соединяет.
float curve(sampler2D list, int row, int count, float x) {
    float at = unit(x) * float(count - 1);
    int low = min(int(at), count - 2);
    float t = at - float(low);
    float a = item(list, row, max(low - 1, 0)), b = item(list, row, low), c = item(list, row, low + 1);
    float d = item(list, row, min(low + 2, count - 1));
    return b + 0.5 * t * (c - a + t * (2.0 * a - 5.0 * b + 4.0 * c - d + t * (3.0 * (b - c) + d - a)));
}
// Зерно: убирает полосы на плавных переходах.
#ifdef LIGHT
float grain(vec2 p) { return fract(52.98 * fract(dot(p, vec2(0.06711, 0.00584)))); }
#else
float grain(vec2 p) { return hash(p); }
#endif
// Пять оттенков темы: от фона до самого яркого места.
vec3 shade(vec4 colors[5], float amount) {
#ifdef LIGHT
    // Ровно те же числа, но без выбора по номеру: слабому видеочипу он дорог.
    float part = amount * 4.0;
    vec3 paint = mix(colors[0].rgb, colors[1].rgb, unit(part));
    paint = mix(paint, colors[2].rgb, unit(part - 1.0));
    paint = mix(paint, colors[3].rgb, unit(part - 2.0));
    return mix(paint, colors[4].rgb, unit(part - 3.0));
#else
    float at = unit(amount) * 4.0;
    int low = min(int(at), 3);
    return mix(colors[low].rgb, colors[low + 1].rgb, at - float(low));
#endif
}
// Сияние из уменьшенных копий. Для слабого видеочипа две пробы на целых ступенях вместо плавных.
float glowing(sampler2D scene, vec2 uv, float near, float far) {
#ifdef LIGHT
    return textureLod(scene, uv, 3.0).x * near + textureLod(scene, uv, 5.0).x * far;
#else
    return textureLod(scene, uv, 2.5).x * near + textureLod(scene, uv, 4.0).x * far;
#endif
}
