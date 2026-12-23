import { Glide } from './glide.js';
import { between, chance, next } from './random.js';
import { around, times, unit, columns } from './quat.js';

const side = () => chance(0.5) ? 1 : -1;
const SOFT = ['grain', 'trail', 'hue', 'contrast', 'roll', 'sway', 'rush', 'swell', 'distance'];

// Одна сцена перетекает в другую без остановки. Частицы отправляются в путь не разом, а волной: пока одни прибывают, другие уже летят дальше.
// На виду три сцены подряд, phase от 0 до 1 — путь от первой пары ко второй. Что и когда случится, по-прежнему решает случай.
export class Director {
    // scenes: кто сочиняет сцены этого эффекта; held: код одной удержанной сцены.
    constructor(scenes, held) {
        this.scenes = scenes;
        this.held = held ? scenes.build(held) : null;
        this.line = [this.fresh(), this.fresh(), this.fresh()];
        Object.assign(this, { phase: 0, pace: new Glide(1 / this.line[1].length, 0.8), hurry: 1, sinceShock: 10, shock: 0, clock: 0, tempo: new Glide(1, 1.6), pull: 1,
            lean: between(0, 6.28), swing: between(0, 6.28), flip: null, untilSurprise: 1, frames: 0 });
        this.soft = Object.fromEntries(SOFT.map(name => [name, new Glide(this.line[1][name], 1.4)]));
    }

    fresh() {
        const old = this.line?.[2], scene = this.held ?? (old && !this.scenes.look && chance(0.2) ? this.scenes.mutate(old) : null) ?? this.scenes.take();
        if (!scene.main || this.held) return scene;
        // Копии: мутация делит вторую фигуру с прежней сценой, а часы у каждой свои.
        const birth = this.clock ?? 0;
        return { ...scene, main: { ...scene.main, birth }, side: { ...scene.side, birth } };
    }

    advance(step, { energy }, speed) {
        const time = step * speed;
        this.sinceShock += step;
        // Пробы идут вразрядку, чтобы не занимать несколько кадров подряд.
        if (this.frames++ % 5 === 0) this.scenes.prepare();
        this.march(step, time);
        if ((this.untilSurprise -= time) <= 0) this.surprise();
        for (const name of SOFT) this.soft[name].to(this.line[this.phase < 0.4 ? 1 : 2][name], step);
        this.clock += time * this.soft.rush.value * this.tempo.to(this.pull, step) * (0.6 + 1.2 * energy) * this.rush;
        this.turn(time, energy);
    }

    // Ровный путь от сцены к сцене.
    march(step, time) {
        this.hurry += (1 - this.hurry) * (1 - Math.exp(-step / 0.8));
        this.phase += time * this.pace.to(this.hurry / this.line[1].length, step);
        if (this.phase >= 1) {
            this.phase -= 1;
            this.line = [this.line[1], this.line[2], this.fresh()];
        }
    }

    get rush() { return 1; }

    // Касание экрана: мягкая волна, и превращение ускоряется.
    strike() { [this.sinceShock, this.shock, this.hurry] = [0, 0.8, 3.2]; }

    surprise() {
        // Промежутки случайны, как между каплями дождя: предугадать следующий нельзя.
        this.untilSurprise = -Math.log(1 - next()) * 2.2 + 0.3;
        // Время то ускоряется, то вязнет, то плавно идёт вспять.
        if (chance(0.6)) this.pull = chance(0.2) ? -between(0.2, 0.9) : Math.exp(between(-1, 0.7));
        else if (!this.flip) this.flip = { angle: 2 * Math.PI * side(), axis: unit([1, between(-0.35, 0.35), between(-0.35, 0.35)]), done: 0, length: between(3.5, 7) };
    }

    turn(step, energy) {
        const { roll, sway } = this.soft;
        this.swing += step * sway.value * (0.5 + 0.6 * energy);
        this.lean += step * sway.value * 0.7;
        const base = times(times(around(roll.value, [0, 0, 1]), around(0.3 * Math.sin(this.swing), [0, 1, 0])), around(0.7 * Math.sin(this.lean), [1, 0, 0]));
        if (!this.flip) { this.pose = base; return; }
        // Полный оборот начинается и кончается в покое, поэтому швов у него нет.
        const flip = this.flip, t = flip.done = Math.min(flip.done + step / flip.length, 1);
        this.pose = unit(times(base, around(flip.angle * t * t * t * (t * (t * 6 - 15) + 10), flip.axis)));
        if (t >= 1) this.flip = null;
    }

    // Сцена, которой на экране сейчас больше всего: частицы отправляются в среднем на четверть пути позже.
    get now() { return this.line[this.phase < 0.75 ? 1 : 2]; }

    get state() {
        const { line, phase, clock, sinceShock, shock, soft } = this;
        return { turn: columns(this.pose), line, phase, time: clock, sinceShock, shock: shock * (1 - Math.exp(-sinceShock / 0.15)), distance: soft.distance.value,
            hue: soft.hue.value, contrast: soft.contrast.value, swell: soft.swell.value };
    }
}
