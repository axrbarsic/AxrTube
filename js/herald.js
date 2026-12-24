// Тот, кто летит впереди: у существа своё место в мире, свой курс и крен. Камера гонится за ним по той же дороге.
import { Glide } from './glide.js';
import { between, next } from './random.js';
import { around, times } from './quat.js';

const BEND = 0.4, soft = (x, limit) => limit * Math.tanh(x / limit);

export class Herald {
    // ahead: насколько впереди; lift: насколько выше камеры; lean: насколько завалился вперёд, по ходу полёта.
    ahead = new Glide(4.4, 1.6);
    lift = new Glide(0.7, 1.4);
    lean = new Glide(-0.4, 0.8);
    goals = [4.4, 0.7, 0.5];
    until = 0;
    nest = [0, 0.7, 4.4];
    course = [0, 0, 0];

    advance(step, land, low, high) {
        // То уходит вперёд, то подпускает ближе, то ныряет, то поворачивается к нам спиной или боком.
        if ((this.until -= step) <= 0) [this.until, this.goals] = [between(1.2, 3.5), [between(3.9, 5.1), between(0.25, 0.75), next()]];
        [this.ahead, this.lift, this.lean].forEach((glide, n) => glide.to(n < 2 ? this.goals[n] : low + (high - low) * this.goals[2], step));
        const { center, floor, yaw, pitch, roll } = land, away = this.ahead.value, z = land.z + away;
        const slope = line => (line.at(z + BEND) - line.at(z - BEND)) / (2 * BEND), turn = (center.at(z + BEND) - 2 * center.at(z) + center.at(z - BEND)) / BEND ** 2;
        // Место в мире глазами камеры: сначала её курс, потом тангаж и крен.
        const dx = center.at(z) - land.x, up = soft(floor.at(z) + land.clear - land.y, 0.8) + this.lift.value;
        const across = soft(dx * Math.cos(yaw) - away * Math.sin(yaw), away * 0.17), far = away;
        const rise = up * Math.cos(pitch) - far * Math.sin(pitch), [a, b] = [Math.cos(roll), Math.sin(roll)];
        this.nest = [across * a - rise * b, across * b + rise * a, far * Math.cos(pitch) + up * Math.sin(pitch)];
        const bank = soft(turn * land.speed ** 2 * 0.035, 0.95);
        this.course = [roll - bank, yaw - Math.atan(slope(center)), this.lean.value - soft(slope(floor), 0.5) - pitch];
    }

    // Поворот тела: поза сцены, затем наклон по ходу, курс и крен в вираже. Ось x тела на экране смотрит вверх, y влево, z к нам.
    face(pose) {
        const [bank, heading, lean] = this.course;
        return times(times(times(around(bank, [0, 0, 1]), around(heading, [1, 0, 0])), around(lean, [0, 1, 0])), pose);
    }
}
