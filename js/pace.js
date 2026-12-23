// Следит за частотой кадров и подбирает чёткость: плавность важнее. Чёткость растёт, пока кадры успевают, и больше не возвращается туда, где они срывались.
const STEPS = [1, 1.25, 1.5, 1.75, 2, 2.5, 3];

export class Pace {
    constructor(limit) {
        this.steps = STEPS.filter(s => s <= limit + 0.01);
        this.at = Math.min(2, this.steps.length - 1);
        Object.assign(this, { ceiling: this.steps.length - 1, best: 1000, times: [], fps: 0, seconds: 0 });
    }

    get scale() { return this.steps[this.at]; }
    // Сколько кадров в секунду разрешает браузер.
    get limit() { return this.best < 1000 ? Math.round(1000 / this.best) : 0; }

    // true: пора сменить чёткость.
    count(gap) {
        if (gap > 250) { this.times = []; return false; }
        this.times.push(gap);
        const total = this.times.reduce((a, b) => a + b, 0);
        if (total < 1000) return false;
        const sorted = [...this.times].sort((a, b) => a - b), middle = sorted[sorted.length >> 1], mean = total / sorted.length;
        [this.times, this.fps] = [[], 1000 / mean];
        this.seconds++;
        this.best = Math.min(this.best, middle);
        if (mean > this.best * 1.12 && this.seconds > 2) {
            if (this.at === 0) return false;
            this.ceiling = --this.at;
            return true;
        }
        if (this.seconds % 4 === 0 && this.seconds < 25 && this.at < this.ceiling) { this.at++; return true; }
        return false;
    }
}
