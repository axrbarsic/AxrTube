// Рой: только частицы. Каждую тянет на место пружина, несёт ветер и толкает звук.
struct Swarm {
    vec4 colors[5];
    vec4 turn[3];
    vec4 turnWas[3];
    vec4 spin;
    vec2 size;
    float time, dt, age, energy, flash, voice, presence, sinceShock, shock, distance, keep, contrast;
    float share, spread, order, stiffness, damping, swell, shareBefore;
    int style, isNew;
};
uniform Swarm w;

// Четыре независимых случайных числа на частицу.
vec4 fate(uint id) {
    uvec4 v = uvec4(id, id * 7u + 13u, id * 31u + 101u, id * 113u + 7u) * 1664525u + 1013904223u;
    v += v.yzwx * v.wxyz; v ^= v >> 16u; v += v.yzwx * v.wxyz;
    return vec4(v >> 8u) / 16777216.0;
}
