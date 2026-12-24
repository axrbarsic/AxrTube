import { numbers } from './spring.js';
import { figure } from './figure.js';
import { terrain, ROWS, COLUMNS, FEED } from './terrain.js';
import { volume, CELLS, VOLUME, MAP, PIXELS } from './volume.js';

// «Полёт»: один рой на всё. Одни частицы лежат на волнах, из других собрано существо; при каждом всплеске они меняются местами.
const COUNT = 400_128, BOXES = [CELLS[0] / 8, CELLS[1] / 8, CELLS[2] / 4];

// Места частиц уже повёрнуты к глазу: вправо, вверх, вдаль.
const camera = /* wgsl */`
fn bulk(m: Mote) -> f32 { return m.was.w; }
fn project(q: vec3f, x: vec4f, y: vec4f, z: vec4f) -> vec4f { return vec4f(q.xy * 1.45 * w.size.y * 0.5 / max(q.z, 0.01), 0.6, q.z); }
`;

export const aloft = { count: COUNT, light: 1, camera, runs: [['mass', ...BOXES], ['lit', ...BOXES], ['sift', MAP[0] / 8, MAP[1] / 8], ['wipe', MAP[0] / 8, MAP[1] / 8], ['rise', COLUMNS / 8, Math.ceil(ROWS / 8)], ['hide', COLUMNS / 16], ['fly', COUNT / 256]],
    grids: [FEED * 4, ROWS * COLUMNS * 16, COUNT * 16, (VOLUME + PIXELS) * 4, (2 * VOLUME + PIXELS) * 4], code: numbers + terrain + volume + figure + /* wgsl */`
@group(0) @binding(5) var<storage, read_write> pull: array<vec4f>;
const AIR = 0.56;

// Вольные частицы: звёзды, пыль навстречу и шлейф за существом. Их место известно точно, пружина им не нужна.
const STARS = 0.02; const DUST = 0.06; const WAKE = 0.13;
fn astray(u: vec4f, v: vec4f, body: vec3f) -> vec4f {
    if (v.w < STARS) {
        let a = (fract(v.x - feed[4] / 1.8) - 0.5) * 1.8; let b = v.z * v.z * 1.1 - 0.12;
        let at = seen(sin(a) * cos(b), sin(b), cos(a) * cos(b)) * 9.0;
        return vec4f(at, (0.5 + 5.0 * pow(u.x, 6.0)) * above(at, true) * open(at));
    }
    if (v.w < DUST) {
        let p = (fract((v.xyz * vec3f(7.0, 5.0, 8.0) - eye()) / vec3f(7.0, 5.0, 8.0) + vec3f(0.5, 0.5, 0.0)) - vec3f(0.5, 0.5, 0.0)) * vec3f(7.0, 5.0, 8.0);
        let at = seen(p.x, p.y, p.z); return vec4f(at, 0.30 * smoothstep(8.0, 5.0, p.z) * above(at, false));
    }
    let age = fract(v.x * 53.0 + feed[7] * 0.5 * (0.7 + 0.6 * v.y));
    let at = nest() + body * (1.0 + 0.5 * age) + seen(0.0, 0.25 * age, -age * feed[15] * 0.55) + wind(body + v.xyz, feed[7]) * 0.12 * age;
    return vec4f(at, 0.55 * (1.0 - age) * (1.0 - age) * smoothstep(0.0, 0.08, age));
}
fn face(p: vec3f) -> vec3f { let q = w.turn[0].xyz * p.x + w.turn[1].xyz * p.y + w.turn[2].xyz * p.z; return vec3f(-q.y, q.x, -q.z); }
fn isAir(scene: i32, v: vec4f) -> bool { return fract(v.y * 61.7 + w.s[scene * 16 + 6].w * 7.0) < AIR; }

@compute @workgroup_size(256) fn fly(@builtin(global_invocation_id) which: vec3u) {
    let id = which.x;
    if (id >= arrayLength(&motes)) { return; }
    let u = fate(id); let v = fate(id + 7000003u); let m = motes[id]; let out = max(w.puff, 0.0); let home = nest();
    let first = isAir(1, v); let second = isAir(2, v);
    
    // Превращение идёт по фигуре волной, сверху вниз.
    var part = clamp(w.phase * 1.7 - 0.7 * (0.75 * u.x + 0.25 * v.x), 0.0, 1.0); part = part * part * (3.0 - 2.0 * part);
    // Сколько в частице существа, а сколько волны.
    let air = mix(select(0.0, 1.0, first), select(0.0, 1.0, second), part);
    var at = vec3f(0.0); var heat = 0.0; var bulk = 0.8;
    if (air > 0.0) {
        var one = skin(select(2, 1, first && (!second || part < 1.0)), u, v);
        if (first && second && part > 0.0 && part < 1.0) {
            let two = skin(2, u, v); let arc = part * (1.0 - part) * 4.0;
            one = Skin(mix(one.at, two.at, part) * (1.0 + 0.12 * arc) + cross(vec3f(1.0, 0.0, 0.0), one.at) * arc * 0.35, normalize(mix(one.normal, two.normal, part) + 0.0001), mix(one.shine, two.shine, part));
        }
        let loud = band(u.x); let spark = v.w * v.w * v.w; var goal = one.at * (1.0 + 0.10 * min(w.puff, 0.0));
        // Не камень, а сгусток дымки: частицы чуть парят над поверхностью, каждая седьмая отходит дальше и плывёт.
        let loose = fract(v.y * 29.3 + v.x * 5.1); let blow = wind(goal * 1.7 + v.xyz * 0.3, feed[7] * 1.4);
        let mist = select(0.003 + 0.013 * loose * loose, 0.02 + 0.10 * fract(loose * 91.0), loose > 0.86);
        goal += one.normal * mist + blow * mist * 0.32;
        goal += (one.normal * (0.02 + 0.9 * spark * v.w) + (v.zxy - 0.5) * (0.02 + 0.8 * spark * v.w) + wind(goal, w.time) * 0.03) * out;
        let isNewborn = w.isNew != 0 || (!first && part < 0.05);
        let was = select(m.speed.xyz, goal, isNewborn); let pace = select(pull[id].xyz, vec3f(0.0), isNewborn);
        let haste = (20.0 + 10.0 * v.z) * (1.0 + 0.9 * min(abs(w.puff), 1.0));
        let gap = was - goal; let k = pace + haste * gap; let fade = exp(-haste * w.dt); let s = (pace - haste * k * w.dt) * fade;
        let here = goal + (gap + k * w.dt) * fade;
        pull[id] = vec4f(s, 0.0); motes[id].speed = vec4f(here, 0.0);
        let wide_ = mix(w.s[16 + 8].w, w.s[32 + 8].w, part); let body = face(here); let normal = face(one.normal);
        if (v.w < WAKE) { let free = astray(u, v, body); at = free.xyz; heat = free.w; } else {
            at = home + body; bulk = mix(0.8, select(select(1.2, 1.0, one.shine > 0.0), 3.6, loose > 0.86) * clamp(sqrt(wide_), 0.6, 1.15), air);
            let cell = vec3i(floor(cellAt(body)));
            if (air > 0.5 && loose <= 0.86) { leave(at); if (isIn(cell)) { atomicAdd(&tally[cube(cell)], 1u); } }
            // К краю частицы на экране сбиваются в кучу. Без поправки светился бы контур, а не поверхность.
            let facing = -dot(normal, at) / length(at); let seen_ = open(at);
            // Свет считается только там, где поверхность видна.
            if (facing > -0.05 && seen_ > 0.0) {
                heat = (0.10 + 2.7 * pow(shine(body, normal, at), 1.6) + one.shine * (0.7 + 0.9 * loud)) * 3.4 * wide_ * clamp(facing * 1.5 + 0.12, 0.0, 1.5);
            }
            // Густота гуляет по телу медленными волнами: где-то плотнее, где-то сквозит.
            let q = body * 2.6 + vec3f(0.0, feed[7] * 0.22, feed[7] * 0.15); let thin = 0.5 + 0.5 * sin(q.x + 1.7 * sin(q.y * 1.3 + q.z)) * sin(q.y * 1.1 + 1.3 * sin(q.z * 1.4 - q.x));
            heat *= (0.58 + 0.60 * thin) * select(1.0, 0.075, loose > 0.86);
            // Во всплеске поверхность рассыпается, и частицы светят сами.
            heat = mix(heat, 0.7, min(out * 0.6, 0.6)) * mix(seen_, 1.0, min(out, 0.5)) * above(at, false);
        }
    }
    if (air < 1.0) {
        let ground = onWaves(u, v, vec4f(home, 0.35 + 2.2 * out));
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
    motes[id].was = vec4f(select(m.at.xyz, at, jumped), bulk);
}
` };
