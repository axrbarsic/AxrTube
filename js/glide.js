// Скользит к цели без толчков: непрерывно и место, и скорость.
export class Glide {
    constructor(value, settle) { Object.assign(this, { value, settle, speed: 0 }); }
    to(goal, step) {
        const rate = 2 / this.settle, gap = this.value - goal, push = this.speed + rate * gap, fade = Math.exp(-rate * step);
        this.value = goal + (gap + push * step) * fade;
        this.speed = (this.speed - rate * push * step) * fade;
        return this.value;
    }
}
