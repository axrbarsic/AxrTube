// Местность: одна и та же высота нужна и поверхности, и искрам на ней.
struct Flight {
    vec4 colors[5];
    vec3 eye;
    vec2 size;
    float yaw, pitch, roll, time, level, presence, shift, energy, flash, sparks;
};
uniform Flight w;
// Строка — одно мгновение звука.
uniform sampler2D history;
// Отметки пути: середина ущелья и высота дна.
uniform sampler2D path;
const int bands = 24, slots = 40, marks = 200;
#ifdef LIGHT
const int rows = 72, columns = 100;
#else
const int rows = 190, columns = 240;
#endif
// На высоком экране взгляд шире: иначе ущелье не поместилось бы по бокам.
#define focal (w.size.x < w.size.y ? max(0.9, 1.45 * sqrt(w.size.x / w.size.y)) : 1.45)
const float nearest = 0.16, reach = 34.0, lapse = 1024.0;

// Неровность и её уклон. Числа целые, поэтому узор замыкается в круг без шва.
float grain(ivec2 cell, int lap) {
    uint h = uint(cell.x) * 374761393u + uint(cell.y & (lap - 1)) * 668265263u;
    h = (h ^ (h >> 13)) * 1274126177u;
    return float((h ^ (h >> 16)) & 0xffffffu) / 16777215.0;
}
vec3 rough(vec2 p, float often) {
    p *= often;
    int lap = int(lapse * often);
    ivec2 cell = ivec2(floor(p));
    vec2 f = fract(p), u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0), du = 30.0 * f * f * (f * (f - 2.0) + 1.0);
    float a = grain(cell, lap), b = grain(cell + ivec2(1, 0), lap), c = grain(cell + ivec2(0, 1), lap), d = grain(cell + ivec2(1), lap);
    float k = a - b - c + d;
    return vec3(a + (b - a) * u.x + (c - a) * u.y + k * u.x * u.y,
                  du * vec2(b - a + k * u.y, c - a + k * u.x) * often);
}

// Полосы соединены плавно: вершины круглые, а не ломаные.
float smoothBand(int slot, float u) { return max(curve(history, slot, bands, u), 0.0); }
float heard(float u, float far) {
    float at = clamp(far * float(slots - 2) + 1.0 - w.shift, 0.0, float(slots) - 1.001);
    int slot = int(at);
    return mix(smoothBand(slot, u), smoothBand(slot + 1, u), at - float(slot));
}

// Хребет там, где неровность проходит через середину.
float crest(float n, float blunt) {
    n = n * 2.0 - 1.0;
    return 1.0 - sqrt(n * n + blunt) + sqrt(blunt);
}

struct Land { float height, tall, loud; };

// Высота в точке: `x` в мире, `dz` от камеры вперёд, `away` — дальность. Мелочь вдали не считается.
Land land(float x, float dz, float away) {
    float at = clamp((dz - (-8.0)) / 0.25, 0.0, float(marks) - 1.001);
    vec2 mark = mix(texelFetch(path, ivec2(int(at), 0), 0).xy, texelFetch(path, ivec2(int(at) + 1, 0), 0).xy, fract(at));
    vec2 p = vec2(x, w.eye.z + dz);
    float bend = rough(p, 0.25).x;
    float side = x - mark.x + (bend - 0.5) * 1.2, a = abs(side);
    // Ущелье то сужается, то раскрывается.
    float wide = 0.45 + 1.1 * rough(vec2(3.0, p.y), 0.125).x;
    float wall = ramp(wide, wide + 3.0, a), high = ramp(2.0, 11.0, a);
    vec2 q = p + vec2(bend, rough(p + 40.0, 0.25).x) * 1.6;
    // Гребни чуть скруглены, вдали сильнее: острые рвались бы на зубцы.
    float blunt = min(0.03 + 0.028 * away, 0.45);
    float r1 = crest(rough(q, 0.5).x, blunt), r2 = crest(rough(q + 9.0, 1.0).x, blunt * 4.0);
    float ridge = r1 * r1 * (0.62 + 0.38 * r2);
    float fine = (rough(p, 2.0).x - 0.5) * ramp(16.0, 7.0, away) * 0.5 + (rough(p, 4.0).x - 0.5) * ramp(8.0, 3.0, away) * 0.22;

    // Басы на дне ущелья, шипящие на дальних склонах.
    float spread = a / 4.2, turn = fract(spread * 0.5) * 2.0, u = turn > 1.0 ? 2.0 - turn : turn;
    float loud = heard(u, unit(away / reach)) * exp(-max(spread - 1.2, 0.0) * 0.5);

    Land spot;
    spot.loud = loud;
    spot.tall = wall * (0.18 + 1.55 * ridge) + high * (0.5 + 1.3 * r1) + fine * (0.22 + 0.9 * wall)
        + loud * (0.20 + wall * (0.35 + 2.3 * ridge)) * ramp(0.5, 2.6, away);
    spot.height = mark.y + spot.tall;
    return spot;
}

// Мир глазами камеры: сначала нос вверх или вниз, потом крен. В `w` — дальность вдоль взгляда.
vec4 seen(float side, float up, float ahead) {
    float c = cos(w.pitch), n = sin(w.pitch);
    float depth = ahead * c + up * n, rise = up * c - ahead * n;
    c = cos(w.roll); n = sin(w.roll);
    vec2 at = vec2(side * c - rise * n, side * n + rise * c) * focal;
    return vec4(at.x * w.size.y / w.size.x, at.y, (depth - 0.08) * 2.004 - depth, depth);
}
