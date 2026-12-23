// Ползунки и счётчик кадров. Значения переживают перезагрузку, их же удобно назвать словами: «скорость 1,5».
const KEY = 'pulse.panel', LIKED = 'pulse.liked', $ = id => document.getElementById(id);
const NAMES = ['speed', 'power', 'grain', 'light'];

export class Panel {
    values = { speed: 1, power: 1, grain: 1, light: 1 };

    liked = [];

    // modes: эффекты витрины; turn(±1) листает их.
    constructor(modes, turn) {
        this.modes = modes;
        $('back').addEventListener('click', () => turn(-1));
        $('forth').addEventListener('click', () => turn(1));
        try { this.liked = JSON.parse(localStorage.getItem(LIKED)) ?? []; } catch { /* первый запуск */ }
        try { Object.assign(this.values, JSON.parse(localStorage.getItem(KEY)) ?? {}); } catch { /* первый запуск */ }
        for (const name of NAMES) $(name).addEventListener('input', event => this.set(name, Number(event.target.value)));
        $('reset').addEventListener('click', () => NAMES.forEach(name => this.set(name, 1)));
        $('cap').addEventListener('click', () => { this.isToldAboutCap = true; document.body.classList.remove('capped'); });
        $('tune').addEventListener('click', () => {
            const isOpen = document.body.classList.toggle('tuning');
            $('tune').setAttribute('aria-expanded', isOpen);
        });
        NAMES.forEach(name => this.set(name, this.values[name]));
        $('like').addEventListener('click', () => this.like());
        $('liked').addEventListener('click', () => this.share());
        this.count();
        // Кнопки прячутся, чтобы не мешать смотреть; касание их возвращает.
        addEventListener('pointerdown', () => this.wake());
        this.wake();
    }

    name(mode, at) {
        $('name').textContent = mode.name;
        $('place').textContent = `${at + 1} из ${this.modes.length}`;
        this.wake();
    }

    wake() {
        clearTimeout(this.sleep);
        document.body.classList.remove('idle');
        this.sleep = setTimeout(() => document.body.classList.add('idle'), 4000);
    }

    set(name, value) {
        this.values[name] = value;
        $(name).value = value;
        $(`${name}-value`).textContent = value.toLocaleString('ru', { minimumFractionDigits: 1, maximumFractionDigits: 1 });
        try { localStorage.setItem(KEY, JSON.stringify(this.values)); } catch { /* частный режим */ }
    }

    // Код сцены: по нему её можно вырастить заново в любой момент, ?scene=код.
    like() {
        if (!this.scene || this.liked.includes(this.scene)) return;
        this.liked = [...this.liked, this.scene];
        try { localStorage.setItem(LIKED, JSON.stringify(this.liked)); } catch { /* частный режим */ }
        this.count();
    }

    async share() {
        const text = this.liked.join('\n');
        try { await (navigator.share ? navigator.share({ text }) : navigator.clipboard.writeText(text)); } catch { /* передумал */ }
    }

    count() {
        $('like').textContent = this.liked.length ? `Нравится · ${this.liked.length}` : 'Нравится';
        $('liked').hidden = !this.liked.length;
        $('liked').textContent = `Отправить коды сцен (${this.liked.length})`;
    }

    show(pace, canvas, director, mode) {
        // Пока палец дотянется до кнопки, сцена может смениться: тогда понравилась предыдущая.
        this.scene = `${mode.key}:${(director.age < 0.5 ? director.before : director.now).code}`;
        if (this.shown === pace.seconds) return;
        this.shown = pace.seconds;
        $('fps').textContent = `${Math.round(pace.fps)} к/с`;
        $('detail').textContent = `${canvas.width} × ${canvas.height}, сцена № ${director.scenes.count}`;
        // Safari по умолчанию держит страницы около 60 кадров.
        const isCapped = !this.isToldAboutCap && pace.seconds > 4 && pace.limit < 80 && matchMedia('(pointer: coarse)').matches;
        document.body.classList.toggle('capped', isCapped);
    }
}
