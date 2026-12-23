import { build, Scenes } from './scene.js';
import { still, around, times, unit, blend, columns } from './quat.js';

const ease = (step, settle) => 1 - Math.exp(-step / settle);
const between = (low, high) => low + Math.random() * (high - low), chance = part => Math.random() < part;
const side = () => chance(0.5) ? 1 : -1;
const SOFT = ['grain', 'trail', 'hue', 'contrast', 'roll'], SHORTEST = 0.22;

// Ничего не идёт по расписанию: и смена сцен, и всё, что случается внутри них, приходит внезапно.
export class Director {
    constructor(held) {
        this.scenes = new Scenes();
        this.held = held ? build(held) : null;
        this.now = this.before = this.held ?? this.scenes.take();
        Object.assign(this, { age: 1, life: 0, sinceShock: 10, shock: 0, distance: 4.2, goal: 4.2, sway: between(0, 6.28), lean: between(0, 6.28), settled: still(), pose: still(),
            flip: null, clock: 0, tempo: 1, pull: 1, untilSurprise: 1, grain: 1, trail: 0.03, hue: 0, contrast: 0.5, roll: 0 });
    }

    advance(step, { level, energy, flash, hit }, speed) {
        const { now } = this;
        this.age += step;
        this.life += step * speed;
        this.sinceShock += step;
        this.scenes.prepare();
        // Время то мчится, то вязнет, то идёт вспять.
        this.tempo += (this.pull - this.tempo) * ease(step, 0.12);
        this.clock += step * speed * now.rush * this.tempo * (0.7 + 3 * energy + 2 * level);
        if (hit > 0.1 && this.sinceShock > 0.1 && chance(0.7)) this.strikeShock(hit * 1.4);
        if (this.life > now.length) this.change();
        else if ((this.untilSurprise -= step * speed * now.restless) <= 0) this.surprise();
        this.turn(step * speed, energy);
        this.distance += (this.goal - 0.35 * flash - this.distance) * ease(step, 0.35);
        for (const name of SOFT) this[name] += (this.now[name] - this[name]) * ease(step, 0.14);
    }

    strikeShock(force) { [this.sinceShock, this.shock] = [0, Math.min(force, 1)]; }

    // Касание экрана: удар и новая сцена.
    strike() {
        this.strikeShock(1);
        this.change();
    }

    surprise() {
        // Промежутки случайны, как между каплями дождя: предугадать следующий нельзя.
        this.untilSurprise = -Math.log(1 - Math.random()) * 0.8 + 0.08;
        const roll = Math.random();
        if (roll < 0.3) this.become(this.held ? null : this.scenes.mutate(this.now));
        else if (roll < 0.45) this.pull = side() * Math.exp(between(-2.2, 1.3));
        else if (roll < 0.6) this.tumble();
        else if (roll < 0.75) this.goal = between(2.7, 5.8);
        else if (roll < 0.9) this.strikeShock(between(0.3, 1));
        else Object.assign(this.now, { hue: between(-1, 1), grain: Math.exp(between(-0.5, 0.7)), roll: between(-1, 1) });
    }

    change() {
        [this.life, this.pull] = [0, chance(0.8) ? 1 : side() * between(0.2, 2.5)];
        if (this.held) return;
        this.become(this.scenes.take());
        this.now.main.birth = this.now.side.birth = this.clock;
        this.goal = this.now.distance;
        if (chance(0.2)) this.tumble();
    }

    become(scene) {
        if (!scene || this.age < SHORTEST) return;
        [this.before, this.now, this.age] = [this.now, scene, 0];
    }

    tumble() {
        if (this.flip) return;
        const loose = between(0, 1), axis = unit([between(-1, 1) + side() * 0.4, between(-1, 1) * loose, between(-1, 1) * loose]);
        this.flip = { axis, angle: Math.PI * between(0.5, 4) * side(), done: 0, length: between(0.35, 1.8) };
    }

    turn(step, energy) {
        this.sway += step * this.now.sway * 2 * (0.4 + 1.5 * energy);
        this.lean += step * this.now.sway * 1.4;
        const base = times(times(around(this.roll, [0, 0, 1]), around(0.3 * Math.sin(this.sway), [0, 1, 0])), around(0.7 * Math.sin(this.lean), [1, 0, 0]));
        let whirl = still();
        this.settled = blend(this.settled, still(), ease(step, 0.9));
        if (this.flip) {
            const flip = this.flip, t = flip.done = Math.min(flip.done + step / flip.length, 1);
            whirl = around(flip.angle * t * t * t * (t * (t * 6 - 15) + 10), flip.axis);
            if (t >= 1) [this.settled, this.flip, whirl] = [unit(times(whirl, this.settled)), null, still()];
        }
        this.pose = unit(times(times(base, whirl), this.settled));
    }

    get state() {
        const { now, before, clock, age, sinceShock, shock, distance, hue, contrast } = this;
        const { share, spread, order, stiffness, damping, swell, style, folds } = now;
        return { turn: columns(this.pose), genes: [now.main, now.side, before.main, before.side], time: clock, age, sinceShock, shock, distance, hue, contrast,
            share, shareBefore: before.share, spread, order, stiffness, damping, swell, style, folds };
    }
}
