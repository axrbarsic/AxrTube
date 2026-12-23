// Что рой слышит: громкость, удары, высота и 24 полосы частот. Сглаживание то же, что в FogState.swift и WavesState.swift.
export const BANDS = 24;
const LOW = 90, HIGH = 9000, DEPTH = 34;
const ease = (step, settle) => 1 - Math.exp(-step / settle);
const clamp = (x, low, high) => Math.min(Math.max(x, low), high);

export class Ear {
    constructor() {
        Object.assign(this, { level: 0, energy: 0, flash: 0, hit: 0, pitch: 0.4, usual: 0, floor: -62, peak: -30, loudest: -40 });
        this.bands = new Float32Array(BANDS);
    }

    // sound: { volume: дБ, bands: дБ по полосам } или null, пока слушать нечего.
    advance(step, sound, sensitivity) {
        const loud = sound ? this.loudness(step, sound.volume, sensitivity) : 0;
        this.level += (loud - this.level) * ease(step, loud > this.level ? 0.025 : 0.11);
        this.usual += (this.level - this.usual) * ease(step, 0.35);
        this.hit = clamp((this.level - this.usual - 0.04) * 2.2, 0, 1);
        this.energy += (this.level - this.energy) * ease(step, this.level > this.energy ? 0.5 : 1.4);
        this.flash += (this.hit - this.flash) * ease(step, this.hit > this.flash ? 0.03 : 0.3);
        this.hear(step, sound);
    }

    // Подстраивается под комнату: шум вокруг становится тишиной, а самый громкий из недавних звуков — полной силой.
    loudness(step, volume, sensitivity) {
        if (!Number.isFinite(volume)) return 0;
        this.floor = clamp(this.floor + (volume - this.floor) * ease(step, volume < this.floor ? 0.4 : 20), -85, -42);
        this.peak = Math.max(this.peak + (volume - this.peak) * ease(step, volume > this.peak ? 0.08 : 9), this.floor + 24);
        const quiet = this.floor + 7;
        return clamp((volume - quiet) / (this.peak - quiet) * sensitivity, 0, 1);
    }

    hear(step, sound) {
        const heard = sound?.bands, top = heard ? Math.max(...heard) : -100;
        if (heard && top > -100) this.loudest += (top - this.loudest) * ease(step, top > this.loudest ? 0.12 : 4);
        let sum = 0, tilt = 0;
        for (let n = 0; n < BANDS; n++) {
            const part = heard ? clamp((heard[n] - this.loudest + DEPTH) / DEPTH, 0, 1.1) : 0, goal = part ** 1.5 * (0.1 + 0.9 * this.level) * (this.level > 0.02 ? 1 : 0);
            this.bands[n] += (goal - this.bands[n]) * ease(step, goal > this.bands[n] ? 0.03 : 0.16);
            sum += part; tilt += part * n;
        }
        if (sum > 0.5 && this.level > 0.1) this.pitch += (clamp(tilt / sum / (BANDS - 1) * 1.5 - 0.2, 0, 1) - this.pitch) * ease(step, 0.12);
    }
}

export class Microphone {
    // Вызывать прямо из нажатия: иначе Safari не даст ни микрофон, ни звук.
    async open() {
        this.context ??= new (window.AudioContext ?? window.webkitAudioContext)({ latencyHint: 'interactive' });
        const ready = this.context.resume();
        // Обработка для звонков съедает музыку и шум комнаты, поэтому она выключена.
        this.stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false } });
        await ready;
        this.analyser = new AnalyserNode(this.context, { fftSize: 2048, smoothingTimeConstant: 0 });
        this.source?.disconnect();
        this.source = this.context.createMediaStreamSource(this.stream);
        this.source.connect(this.analyser);
        this.wave = new Float32Array(2048);
        this.spectrum = new Float32Array(this.analyser.frequencyBinCount);
        const bin = f => Math.max(1, Math.round(f * 2048 / this.context.sampleRate));
        this.edges = Array.from({ length: BANDS + 1 }, (_, n) => bin(LOW * (HIGH / LOW) ** (n / BANDS)));
    }

    get isAlive() { return this.stream?.getAudioTracks().some(t => t.readyState === 'live') ?? false; }

    // После звонка или другой программы Safari глушит звук сам.
    async wake() {
        if (!this.context) return;
        if (!this.isAlive) return this.open();
        if (this.context.state !== 'running') await this.context.resume();
    }

    listen() {
        if (!this.analyser) return null;
        this.analyser.getFloatTimeDomainData(this.wave);
        this.analyser.getFloatFrequencyData(this.spectrum);
        let sum = 0;
        // Только последние 20 мс: так картинка не отстаёт от голоса.
        for (let n = 1088; n < 2048; n++) sum += this.wave[n] ** 2;
        const bands = Array.from({ length: BANDS }, (_, n) => {
            let top = -120;
            for (let k = this.edges[n]; k <= Math.max(this.edges[n + 1] - 1, this.edges[n]); k++) top = Math.max(top, this.spectrum[k]);
            return top;
        });
        return { volume: 10 * Math.log10(sum / 960 + 1e-12), bands };
    }
}

// Искусственная речь для проверки без микрофона: ?demo в адресе.
export class Robot {
    get isAlive() { return true; }
    async open() {}
    async wake() {}
    listen() {
        const t = performance.now() / 1000, talks = t % 7 < 5.2;
        const beat = talks ? Math.abs(Math.sin(t * 7.3)) ** 3 * (0.6 + 0.4 * Math.sin(t * 1.9)) : 0;
        const bands = Array.from({ length: BANDS }, (_, n) => -85 + 50 * beat * (0.5 + 0.5 * Math.sin(n * 0.7 + t * 5)));
        return { volume: -66 + 44 * beat, bands };
    }
}
