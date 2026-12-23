import { act, reshape, between, chance, pick } from './figure.js';
import { still, around, times, unit, blend, columns } from './quat.js';

const MEMORY = 6, REST = { shock: 0.1, flip: 0.7 }, SHORTEST = 0.13;
const ease = (step, settle) => 1 - Math.exp(-step / settle);

// Решает, что рою делать дальше. Отличие от SwarmDirector.swift: время фигуры отмеряет звук, в тишине она почти замирает.
export class Director {
    constructor() {
        this.act = act(0, [], 0.4);
        this.before = this.act;
        this.recent = [this.act.main.kind];
        Object.assign(this, { age: 1, life: 0, sinceShock: 10, shock: 0, sinceFlip: 0, distance: 4.2, goal: 4.2,
            sway: between(0, 6.28), swayRate: 0.5, settled: still(), pose: still(), flip: null, clock: 0 });
    }

    // speed: ползунок «Скорость».
    advance(step, ear, speed) {
        const { level, energy, flash, hit, pitch } = ear;
        this.age += step;
        this.sinceShock += step;
        this.sinceFlip += step;
        this.life += step * speed * (0.07 + 1.15 * Math.max(level, energy));
        this.clock += step * speed * (0.55 + 8 * energy + 3 * level);
        let struck = false;
        if (hit > 0.1 && this.sinceShock > REST.shock) [this.sinceShock, this.shock, struck] = [0, Math.min(hit * 1.4, 1), true];

        const loud = Math.max(level * 0.6, 0.5 * (level + energy)), tier = loud < 0.13 ? 0 : loud < 0.66 ? 1 : 2;
        // Звук после тишины будит рой сразу.
        const isWoken = tier > 0 && this.act.tier === 0 && this.age > SHORTEST;
        if (this.life > this.act.length || isWoken || struck && this.age > SHORTEST / speed && chance(0.85)) this.change(tier, pitch);
        if (!this.flip && this.sinceFlip > REST.flip && (struck && chance(0.4) || this.sinceFlip > 9 && loud > 0.13)) this.tumble(this.shock, speed);
        this.turn(step * speed, energy);
        this.distance += (this.goal - 0.35 * flash - this.distance) * ease(step, 1.1);
    }

    // Касание экрана: удар и новая фигура.
    strike(pitch) {
        [this.sinceShock, this.shock] = [0, 1];
        this.change(pick([1, 2]), pitch);
    }

    change(tier, pitch) {
        this.before = this.act;
        // Иногда заглядывает в соседний ярус: так сплетения не повторяются.
        this.act = act(tier && chance(0.25) ? 3 - tier : tier, this.recent, pitch);
        // Тот же вид с новыми числами: узор перестраивается, а фигура узнаётся.
        if (tier === this.before.tier && chance(0.35)) this.act.main = reshape(this.before.main, pitch);
        this.recent = [...this.recent, this.act.main.kind].slice(-MEMORY);
        [this.age, this.life] = [0, 0];
        this.goal = between(3.5, 4.9);
        this.swayRate = between(0.25, 0.75) * (chance(0.5) ? 1 : -1);
        if (tier && !this.flip && chance(0.25)) this.tumble(0.5, 1);
    }

    tumble(force) {
        const axis = unit([1, between(-0.15, 0.15), between(-0.15, 0.15)]), turns = pick([1, 1, 1, 2, 0.5]);
        this.flip = { axis, angle: turns * 2 * Math.PI * (chance(0.5) ? 1 : -1), done: 0,
            length: (0.9 + 0.75 * turns) * 0.42 * between(0.85, 1.3) * (1.2 - 0.3 * force) };
        this.sinceFlip = 0;
    }

    turn(step, energy) {
        this.settled = blend(this.settled, still(), ease(step, 0.8));
        this.sway += step * this.swayRate * 2.5 * (0.3 + 1.5 * energy);
        const base = times(around(0.24 * Math.sin(this.sway), [0, 1, 0]), around(0.38 * Math.sin(this.sway * 0.71 + 1), [1, 0, 0]));
        let whirl = still();
        if (this.flip) {
            const now = this.flip, t = now.done = Math.min(now.done + step / now.length, 1);
            whirl = around(now.angle * t * t * t * (t * (t * 6 - 15) + 10), now.axis);
            if (t >= 1) [this.settled, this.flip, whirl] = [unit(times(whirl, this.settled)), null, still()];
        }
        this.pose = unit(times(times(base, whirl), this.settled));
    }

    get state() {
        const { act: now, before } = this;
        return { turn: columns(this.pose), figures: [now.main, now.side, before.main, before.side], time: this.clock % 3600, age: this.age,
            sinceShock: this.sinceShock, shock: this.shock, distance: this.distance, share: now.share, shareBefore: before.share, spread: now.spread,
            order: now.order, stiffness: now.stiffness, damping: now.damping, swell: now.swell, style: now.style };
    }
}
