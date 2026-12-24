// Общая основа новых эффектов: у каждого свои вычисления, а числа сцены, черты и экран одинаковы.
import { dashes, camera, screen } from './pulse.js';
import { Stage, chance } from './stage.js';
import { Live } from '../js/live.js';
import { word } from '../js/random.js';

const AT = { turn: 20, was: 32, bands: 44, scenes: 68, rest: 260 }, WORLD = 288;

// s — числа трёх сцен подряд, по 16 четвёрок на сцену; их смысл знает только сам эффект.
const world = /* wgsl */`
struct World {
    colors: array<vec4f, 5>, turn: array<vec4f, 3>, turnWas: array<vec4f, 3>, bands: array<vec4f, 6>, s: array<vec4f, 48>,
    size: vec2f, time: f32, dt: f32,
    phase: f32, energy: f32, flash: f32, voice: f32, presence: f32, sinceShock: f32, shock: f32, distance: f32,
    keep: f32, contrast: f32, swell: f32, grain: f32, light: f32, speed: f32, isNew: i32, puff: f32, salt: vec4u, pads: vec4u,
};
struct Mote { at: vec4f, speed: vec4f, was: vec4f };
@group(0) @binding(0) var<uniform> w: World;
`;

const flight = /* wgsl */`
@group(0) @binding(1) var<storage, read_write> motes: array<Mote>;
// Свежие случайные числа частицы: соль кадра каждый раз новая.
fn luck(id: u32) -> vec4f { return vec4f((grit[(id + w.salt.x) & 524287u] ^ w.salt.yzwx) >> vec4u(8u)) / 16777216.0; }
fn band(x: f32) -> f32 {
    let at = clamp(x, 0.0, 1.0) * 23.0; let low = min(i32(at), 22);
    return mix(w.bands[low / 4][low % 4], w.bands[(low + 1) / 4][(low + 1) % 4], smoothstep(0.0, 1.0, at - f32(low)));
}
// Плоские эффекты видят одну сцену: её числа плавно переходят от прежних к новым.
fn num(at: i32) -> vec4f { let t = w.phase; return mix(w.s[16 + at], w.s[32 + at], t * t * t * (t * (t * 6.0 - 15.0) + 10.0)); }
`;

// Плоские эффекты живут прямо на экране: место частицы — доля ширины и высоты.
const flat = /* wgsl */`
fn bulk(m: Mote) -> f32 { return 1.0; }
fn project(q: vec3f, x: vec4f, y: vec4f, z: vec4f) -> vec4f { return vec4f((q.xy - 0.5) * w.size, 0.0, 4.2); }
`;

export class Swarm extends Stage {
    // kind: { count, code, runs, first, grids, isFlat, camera, live }
    static open(shared, kind) {
        const swarm = new Swarm(shared, kind.count, WORLD);
        swarm.kind = kind;
        return swarm.build(world + chance, { flight: flight + kind.code, dashes: (kind.camera ?? (kind.isFlat ? flat : camera)) + dashes, screen }, [...new Set([...kind.runs, ...(kind.jobs ?? []).flat()].map(r => r[0]))], kind.grids);
    }

    draw(state) {
        const { f, i } = this, s = state;
        s.turn.forEach((c, n) => f.set(c, AT.turn + n * 4));
        (this.turnWas ?? s.turn).forEach((c, n) => f.set(c, AT.was + n * 4));
        this.turnWas = s.turn;
        f.set(s.bands, AT.bands);
        s.line.forEach((scene, n) => f.set(scene.p, AT.scenes + n * 64));
        if (this.isNew && this.kind.live) this.live = new Live(this.kind.live);
        // У перерождающихся эффектов вместо первой сцены — нынешние числа.
        if (this.live) f.set(this.live.step(s.line, s.phase, s.time, s.dt), AT.scenes);
        this.paint(s.hue);
        f.set([this.canvas.width, this.canvas.height, s.time, s.dt, s.phase, s.energy, s.flash, s.voice, s.presence, s.sinceShock, s.shock, s.distance,
            this.hasTrail ? s.keep : 0, s.contrast, s.swell, s.grain, s.light * this.kind.light, s.speed], AT.rest);
        i.set([this.isNew ? 1 : 0, 0, word(), word(), word(), word()], AT.rest + 18);
        f[AT.rest + 19] = s.puff ?? 0;
        if (s.feed) this.device.queue.writeBuffer(this.grids[0], 0, s.feed);
        this.show(s.extra?.length ? [...this.kind.runs, ...s.extra] : this.kind.runs);
    }
}
