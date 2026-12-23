import { numbers } from './spring.js';
import { herd } from './creature.js';
import { terrain, ROWS, COLUMNS, FEED } from './terrain.js';

// «Полёт»: один рой на всё. Одни частицы лежат на волнах, из других собрано существо; при каждом всплеске они меняются местами.
const COUNT = 400_128;

// Места частиц уже повёрнуты к глазу: вправо, вверх, вдаль.
const camera = /* wgsl */`
fn project(q: vec3f, x: vec4f, y: vec4f, z: vec4f) -> vec4f { return vec4f(q.xy * 1.45 * w.size.y * 0.5 / max(q.z, 0.01), 0.6, q.z); }
`;

export const aloft = { count: COUNT, light: 1, camera, runs: [['rise', COLUMNS / 8, Math.ceil(ROWS / 8)], ['hide', COLUMNS / 16], ['fly', COUNT / 256]],
    grids: [FEED * 4, ROWS * COLUMNS * 16, COUNT * 16], code: numbers + herd + terrain + /* wgsl */`
@group(0) @binding(5) var<storage, read_write> pull: array<vec4f>;
const AIR = 0.36;

// Существо висит впереди: на крен и тангаж отзывается вполовину, поэтому видно, что оно в воздухе, а не приклеено к стеклу.
fn hang() -> vec3f {
    let lean = feed[6] * 0.5; let up = 0.95 - feed[5] * w.distance * 0.5 + 0.10 * sin(w.time * 0.9);
    return vec3f(-up * sin(lean) + 0.12 * sin(w.time * 0.53), up * cos(lean), w.distance);
}
fn isAir(scene: i32, v: vec4f) -> bool { return fract(v.y * 61.7 + w.s[scene * 16 + 6].w * 7.0) < AIR; }

@compute @workgroup_size(256) fn fly(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x;
    if (id >= arrayLength(&motes)) { return; }
    let u = fate(id); let v = fate(id + 7000003u); let m = motes[id]; let out = max(w.puff, 0.0); let nest = hang();
    let first = isAir(1, v); let second = isAir(2, v);
    var part = clamp(w.phase * 1.4 - 0.4 * v.x, 0.0, 1.0); part = part * part * (3.0 - 2.0 * part);
    // Сколько в частице существа, а сколько волны.
    let air = mix(select(0.0, 1.0, first), select(0.0, 1.0, second), part);
    var at = vec3f(0.0); var heat = 0.0;
    if (air > 0.0) {
        var goal = vec3f(0.0);
        if (first && second) { goal = place(u, v); } else { goal = herd(select(2, 1, first), u, v); }
        let blow = wind(goal, w.time); let away = goal / max(length(goal), 0.1); let loud = band(u.x); let spark = v.w * v.w * v.w;
        goal += away * loud * w.swell * 0.12;
        goal *= 1.0 + 0.3 * min(w.puff, 0.0);
        goal += (away * (0.04 + 1.3 * spark * v.w) + (v.zxy - 0.5) * (0.04 + 1.0 * spark * v.w) + blow * 0.05) * out;
        let isLoose = v.w < 0.06;
        if (isLoose) { goal = (vec3f(v.x, u.y, u.z) - 0.5) * vec3f(3.2, 2.6, 1.6) + blow * 0.16; }
        let isNewborn = w.isNew != 0 || (!first && part < 0.05);
        let was = select(m.speed.xyz, goal, isNewborn); let pace = select(pull[id].xyz, vec3f(0.0), isNewborn);
        let haste = (20.0 + 10.0 * v.z) * (1.0 + 0.9 * min(abs(w.puff), 1.0)) * select(1.0, 0.25, isLoose);
        let gap = was - goal; let k = pace + haste * gap; let fade = exp(-haste * w.dt); let s = (pace - haste * k * w.dt) * fade;
        let here = goal + (gap + k * w.dt) * fade;
        pull[id] = vec4f(s, 0.0); motes[id].speed = vec4f(here, 0.0);
        let p = (w.turn[0].xyz * here.x + w.turn[1].xyz * here.y + w.turn[2].xyz * here.z) * 0.82;
        at = nest + vec3f(-p.y, p.x, -p.z);
        heat = select((0.45 + 1.1 * loud + min(length(s) * 0.02, 0.5) + 0.45 * abs(w.puff)) * clamp(0.6 + 0.8 * p.z, 0.15, 1.8), 0.22 + 0.3 * out, isLoose);
    }
    if (air < 1.0) {
        let ground = onWaves(u, v, vec4f(nest, 0.9 + 2.2 * out));
        // Частица вне кадра в превращении не участвует: лететь ей неоткуда.
        if (ground.z < 0.0) { heat *= step(0.999, air); } else {
            // По пути вниз и вверх частицы закручиваются.
            let arc = air * (1.0 - air) * 4.0;
            at = mix(ground.xyz, at, air) + (v.zxw - 0.5) * vec3f(1.6, 0.5, 0.8) * arc;
            heat = mix(ground.w, heat, air) + 0.5 * arc;
        }
        if (ground.z < 0.0 && air == 0.0) { at = vec3f(0.0, 0.0, -1.0); }
    }
    // Перескочившая на новое место загорается там заново, а не чертит полосу через экран.
    let jumped = w.isNew != 0 || distance(at, m.at.xyz) > 0.5 + 12.0 * w.dt;
    motes[id].at = vec4f(at, select(m.at.w + (heat - m.at.w) * min(w.dt * 14.0, 1.0), 0.0, jumped));
    motes[id].was = vec4f(select(m.at.xyz, at, jumped), 0.0);
}
` };
