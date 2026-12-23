// Ползунки и счётчик кадров. Значения переживают перезагрузку, их же удобно назвать словами: «скорость 1,5».
const KEY = 'pulse.panel', $ = id => document.getElementById(id);
const NAMES = ['speed', 'sensitivity', 'grain', 'light'];

export class Panel {
    values = { speed: 1, sensitivity: 1, grain: 1, light: 1 };

    constructor() {
        try { Object.assign(this.values, JSON.parse(localStorage.getItem(KEY)) ?? {}); } catch { /* первый запуск */ }
        for (const name of NAMES) $(name).addEventListener('input', event => this.set(name, Number(event.target.value)));
        $('reset').addEventListener('click', () => NAMES.forEach(name => this.set(name, 1)));
        $('cap').addEventListener('click', () => { this.isToldAboutCap = true; document.body.classList.remove('capped'); });
        $('tune').addEventListener('click', () => {
            const isOpen = document.body.classList.toggle('tuning');
            $('tune').setAttribute('aria-expanded', isOpen);
        });
        NAMES.forEach(name => this.set(name, this.values[name]));
    }

    set(name, value) {
        this.values[name] = value;
        $(name).value = value;
        $(`${name}-value`).textContent = value.toLocaleString('ru', { minimumFractionDigits: 1, maximumFractionDigits: 1 });
        try { localStorage.setItem(KEY, JSON.stringify(this.values)); } catch { /* частный режим */ }
    }

    show(pace, level, canvas) {
        $('level').style.transform = `scaleX(${level.toFixed(3)})`;
        if (this.shown === pace.seconds) return;
        this.shown = pace.seconds;
        $('fps').textContent = `${Math.round(pace.fps)} к/с`;
        $('detail').textContent = `${canvas.width} × ${canvas.height}`;
        // Safari по умолчанию держит страницы около 60 кадров.
        const isCapped = !this.isToldAboutCap && pace.seconds > 4 && pace.limit < 80 && matchMedia('(pointer: coarse)').matches;
        document.body.classList.toggle('capped', isCapped);
    }
}
