// «Море слов»: искры живут в памяти видеочипа, складываются в буквы и осыпаются в воду.
struct Sea {
    vec4 colors[5];
    vec3 touch;
    vec2 window;
    float time, dt, level, hit, energy, shift, yaw, roll, bob, horizon, deck, away, spark, flight, thick;
};
uniform Sea s;
// Строка — одно мгновение звука.
uniform sampler2D history;
const int bands = 24, slots = 40;

vec3 chance(uint id, float salt) {
    vec2 seed = vec2(float(id & 1023u), float(id >> 10)) + salt;
    return vec3(hash(seed + 0.17), hash(seed + 7.31), hash(seed + 13.7));
}
// Громкость частоты: басы в середине, шипящие по краям, вдаль уходит то, что звучало раньше.
float heard(float x, float z) {
    float u = min(abs(x) / (s.window.x * 0.5 + max(z, 0.0) * 0.55), 1.0);
    float slot = clamp(max(z, 0.0) / (s.away * 3.2) * float(slots - 2) + 1.0 - s.shift, 0.0, float(slots) - 1.001);
    int low = int(slot);
    return mix(value(history, low, bands, u), value(history, low + 1, bands, u), slot - float(low));
}
// Уровень воды: частоты поднимают её, зыбь бежит навстречу.
float tide(float x, float z) {
    float loud = heard(x, z), far = z + s.flight, unit = s.deck;
    float swell = sin(x / (unit * 1.5) + s.time * 0.8) * sin(far / (unit * 1.1) - s.time * 0.5) * 0.12
        + sin((x * 0.7 + far) / (unit * 0.62) + s.time * 1.3) * 0.06;
    float rock = noise(vec2(x / (unit * 1.15), far / (unit * 1.15)));
    return -unit + unit * (swell + loud * (0.35 + 1.5 * rock) * ramp(-0.35, 0.5, z / s.away));
}
// Камера обходит слова дугой: x и y на экране, z — во сколько раз ближе обычного.
vec3 seen(vec3 p) {
    float c = cos(s.yaw), n = sin(s.yaw);
    p = vec3(p.x * c - p.z * n, p.y + s.bob, p.x * n + p.z * c);
    float near = s.away / max(s.away + p.z, s.away * 0.06);
    vec2 at = vec2(p.x, -p.y) * near;
    c = cos(s.roll); n = sin(s.roll);
    at = vec2(at.x * c + at.y * n, at.y * c - at.x * n);
    return vec3(at + vec2(s.window.x * 0.5, s.horizon), near);
}
vec4 onScreen(vec2 at) {
    return vec4(at.x / s.window.x * 2.0 - 1.0, 1.0 - at.y / s.window.y * 2.0, 0, 1);
}
