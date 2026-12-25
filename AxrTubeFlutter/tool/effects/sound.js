// Придуманный голос вместо ролика: слоги, удары и паузы. Всё остальное считается так же, как в приложении.
const share = (step, settle) => 1 - Math.exp(-step / settle);
const clamp = (x, a, b) => Math.min(Math.max(x, a), b);

export class Sound {
  time = 0; step = 0; level = 0; hit = 0; surge = 0; usual = 0; presence = 1; energy = 0; flash = 0; shift = 0; sinceSlot = 0; sincePrint = 0;
  waves = new Float32Array(128 * 7); history = new Float32Array(24 * 40);

  advance(step) {
    const t = this.time += step, before = this.level;
    this.step = step;
    const loud = clamp(0.25 + 0.55 * Math.max(0, Math.sin(t * 9)) * (0.5 + 0.5 * Math.sin(t * 1.7)) + (t % 0.9 < 0.09 ? 0.6 : 0), 0, 1);
    this.level += (loud - this.level) * share(step, loud > this.level ? 0.025 : 0.11);
    this.surge = clamp((this.level - before) / step, -5, 9);
    this.usual += (this.level - this.usual) * share(step, 0.35);
    this.hit = Math.min(Math.max(this.level - this.usual - 0.04, 0) * 2.2, 1);
    if ((this.sincePrint += step) >= 0.045) { this.sincePrint = 0; this.waves.copyWithin(128, 0, 128 * 5); }
    for (let i = 0; i < 128; i++) {
      const x = i / 127, goal = loud * (0.5 * Math.sin(x * 19 + t * 31) + 0.3 * Math.sin(x * 47 - t * 53) + 0.2 * Math.sin(x * 83 + t * 71));
      const move = (goal - this.waves[i]) * share(step, 0.022);
      this.waves[i] += move;
      this.waves[128 * 6 + i] = move;
    }
    this.energy += (this.level - this.energy) * share(step, this.level > this.energy ? 0.5 : 1.4);
    this.flash += (this.hit - this.flash) * share(step, this.hit > this.flash ? 0.03 : 0.3);
    if ((this.sinceSlot += step) >= 1 / 24) { this.sinceSlot %= 1 / 24; this.history.copyWithin(24, 0, 24 * 39); }
    for (let i = 0; i < 24; i++) {
      const goal = this.level * Math.max(0, Math.sin(i * 0.7 + t * 2.3) * 0.6 + Math.sin(i * 1.9 - t * 5) * 0.5);
      this.history[i] += (goal - this.history[i]) * share(step, goal > this.history[i] ? 0.03 : 0.16);
    }
    this.shift = this.sinceSlot * 24;
  }
}

const hex = list => list.flatMap(x => [x >> 16 & 255, x >> 8 & 255, x & 255, 255].map(v => v / 255));
export const palettes = {
  matrix: hex([0x030B07, 0x06402A, 0x12A05A, 0x4FFF94, 0xE4FFEF]),
  dark: hex([0x14181D, 0x163A5F, 0x2272B8, 0x3EA6FF, 0xE6F4FF]),
  light: hex([0xF2F4F7, 0xC4DBF5, 0x74ABEA, 0x1F74DB, 0x04306E]),
};
