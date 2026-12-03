// Margaritaville mode (internal name: houseman): screens, gestures and settings.
// Data lives in HMStore (IndexedDB); rules in HM; cells in HMCells.
const Houseman = (() => {
  'use strict';
  const SETTINGS_KEY = 'margaritaville.houseman.settings.v1';
  const TYPO_KEY = 'margaritaville.houseman.typography.v1';
  const HOLD_STATUS_MS = 460, HOLD_CARD_MS = 520, MOVE_TOL = 10, SWIPE_OPEN = 48;
  const DEFAULTS = {
    columns: 4, palette: 'normal', extended: false, multiMenu: false, experimental: false,
    effects: { spring: true, shake: false, amplitude: 1, speed: 1, jelly: true, hdr: false, burst: true, depth: false },
    bg: { kind: 'matrix', matrixSpeed: 1,
      tv: { variant: 'classic', speed: 1, size: 2, brightness: 0.8, green: 0 },
      video: { matte: 0.35, brightness: 0.7, green: 0, grid: false },
      brooklyn: { scale: 1, hue: 0, brightness: 1, contrast: 1 },
      camera: { facing: 'environment', category: 'classic', effect: 'normal', halo: 0.6, depth: 0.6, light: 0.5, orbit: true } }
  };
  const merge = (a, b) => { const out = Array.isArray(a) ? [...a] : { ...a }; for (const [k, v] of Object.entries(b || {})) out[k] = v && typeof v === 'object' && !Array.isArray(v) && a[k] && typeof a[k] === 'object' ? merge(a[k], v) : v; return out; };
  function loadSettings() {
    try { const raw = JSON.parse(localStorage.getItem(SETTINGS_KEY) || 'null'); const s = merge(DEFAULTS, raw && typeof raw === 'object' ? raw : {}); if (s.columns !== 3) s.columns = 4; return s; }
    catch { return merge(DEFAULTS, {}); }
  }
  let settings = loadSettings();
  function saveSettings() { try { localStorage.setItem(SETTINGS_KEY, JSON.stringify(settings)); } catch {} applySettings(); }

  // ---------- Language (shared with Runner) ----------
  const EN = {
    'Начать': 'Start', 'Выбор смены': 'Shift setup', 'Сводка': 'Summary', 'Тележка': 'Cart', 'Уборщица': 'Housekeeper', 'Уборщица тележки': 'Cart housekeeper',
    'Начните вводить имя': 'Start typing a name', 'Без уборщицы': 'No housekeeper', 'Зона': 'Zone', 'Категория при назначении': 'Category on assign', 'Показать': 'Show',
    'Все': 'All', 'Без времени': 'No time', 'Выбрано': 'Selected', 'Комнаты других зон': 'Rooms from other zones', 'Занята тележкой': 'Taken by cart',
    'Загрузка смены…': 'Loading shift…', 'Не удалось прочитать смену': 'Could not read the shift', 'Данные не изменены. Попробуйте ещё раз.': 'Your data is unchanged. Try again.', 'Повторить': 'Retry',
    'готово': 'ready', 'Жёлтый': 'Yellow', 'Красный': 'Red', 'Зелёный': 'Green', 'Розовый': 'Pink', 'Синий': 'Blue', 'Потяни, чтобы вернуться к выбору': 'Pull to return to setup',
    'Голос/медиа': 'Voice/media', 'Время': 'Time', 'В жёлтый': 'To yellow', 'VIP': 'VIP', 'Назначить время': 'Set time', 'Изменить время': 'Change time', 'Снять время': 'Clear time',
    'Сохранить': 'Save', 'Отмена': 'Cancel', 'Закрыть': 'Close', 'Удалить': 'Delete', 'Готово': 'Done', 'Назад': 'Back', 'Сбросить': 'Reset', 'Комната': 'Room',
    'Статус': 'Status', 'Категория': 'Category', 'Работы': 'Tasks', 'Снято бельё': 'Stripped', 'Застелено': 'Linen', 'Балкон': 'Balcony',
    'Текстовая заметка': 'Text note', 'Голос / аудио': 'Voice / audio', 'Фото, видео, галерея': 'Photo, video, gallery', 'Хронология': 'Timeline',
    'Записать': 'Record', 'Остановить': 'Stop', 'Расшифровка': 'Transcript', 'Распознавание речи недоступно в этом браузере, аудио сохраняется.': 'Speech recognition is not available in this browser; audio is still saved.',
    'Снять фото': 'Take photo', 'Снять видео': 'Record video', 'Из галереи': 'From library', 'Вложений нет': 'No attachments', 'Сброс комнаты': 'Reset room',
    'Вернуть комнату в жёлтый? Заметки, вложения и VIP сохранятся.': 'Return the room to yellow? Notes, attachments and VIP stay.', 'Выбрана': 'Selected', 'Открыта': 'Opened', 'Готова': 'Ready',
    'Заметка': 'Note', 'Расходники': 'Supplies', 'Обнуление через': 'Clearing in', 'Комнаты': 'Rooms', 'История': 'History', 'Событий пока нет': 'No events yet',
    'Настройки': 'Settings', 'Режим': 'Mode', 'Внешний вид': 'Appearance', 'Фон': 'Background', 'Работа': 'Work', 'Звуки': 'Sounds', 'Справочники': 'Directories',
    'Тестовые данные': 'Test data', 'Разработчик': 'Developer', 'Что нового': "What's new", 'Язык': 'Language', 'Колонки': 'Columns', 'Насыщенная палитра': 'Saturated palette',
    'Живые 3D-ячейки': 'Live 3D cells', 'Пружина': 'Spring', 'Тряска': 'Shake', 'Амплитуда': 'Amplitude', 'Скорость': 'Speed', 'VIP-желе': 'VIP jelly', 'Всплеск статуса': 'Status burst',
    'Расширенные ячейки': 'Expanded cells', 'Мульти-меню': 'Multi-menu', 'Сбросить смену': 'Reset shift', 'Вернуться к выбору': 'Back to setup',
    'Сбросить всю смену Margaritaville? Runner не изменится.': 'Reset the whole Margaritaville shift? Runner stays unchanged.', 'Звук': 'Sound', 'Тактильный отклик': 'Haptics', 'Проверить': 'Test',
    'Уборщицы': 'Housekeepers', 'Каталог комнат': 'Room catalog', 'Добавить': 'Add', 'Номер комнаты': 'Room number', 'Комната в текущей смене, удалить нельзя': 'The room is in the current shift and cannot be removed',
    'Загрузить демо-смену': 'Load demo shift', 'Заменить текущую смену демо-данными?': 'Replace the current shift with demo data?', 'Стенд типографики': 'Typography bench',
    'Экспериментальные функции': 'Experimental features', 'Экспорт резервной копии': 'Export backup', 'Импорт резервной копии': 'Import backup', 'Заменить смену данными из файла? Медиа в копию не входят.': 'Replace the shift with the file? Media is not included in backups.',
    'Файл не похож на резервную копию': 'This file is not a backup', 'Создать новую уборщицу': 'Create a new housekeeper', 'Сохранено': 'Saved', 'Ошибка сохранения': 'Save failed',
    'Нет доступа к микрофону': 'No microphone access', 'Запись не поддерживается': 'Recording is not supported', 'Удалить вложение?': 'Delete this attachment?', 'Файл недоступен': 'File unavailable',
    'Выключено': 'Off', 'Сломанный телевизор': 'Broken TV', 'Локальное видео': 'Local video', 'Камера': 'Camera', 'Вариант': 'Variant', 'Размер': 'Size', 'Яркость': 'Brightness', 'Зелёный оттенок': 'Green tint',
    'Матовость': 'Matte', 'Сетка': 'Grid', 'Выбрать видео': 'Choose video', 'Масштаб': 'Scale', 'Оттенок': 'Hue', 'Контраст': 'Contrast', 'Эффект': 'Effect', 'Ореол': 'Halo', 'Глубина': 'Depth', 'Свет': 'Light', 'Свет по кругу': 'Orbiting light',
    'Переключить камеру': 'Switch camera', 'Камера недоступна, используется резервный фон': 'Camera unavailable, using the fallback background', 'Пресет': 'Preset', 'Номер': 'Number', 'Вес': 'Weight', 'Смещение': 'Offset',
    'Копировать JSON': 'Copy JSON', 'Сбросить редактор': 'Reset editor', 'Удалить пресет': 'Delete preset', 'Удалить сохранённый пресет?': 'Delete the saved preset?', 'Скопировано': 'Copied',
    'Пресет не меняет рабочую типографику.': 'The preset does not change the working typography.', 'Итого расходников': 'Supplies total', 'Нет назначенных комнат': 'No rooms assigned',
    'Комната уже у тележки': 'The room already belongs to cart', 'Выбери уборщицу из списка или создай новую.': 'Pick a housekeeper from the list or create a new one.', 'Классика': 'Classic', 'Приборы': 'Instruments', 'Пиксели': 'Pixels', 'Ретро': 'Retro', 'Рисунок': 'Drawing', 'Неон': 'Neon', 'Рельеф': 'Relief'
  };
  const lang = () => (window.Runner?.shared().lang) || 'ru';
  const T = s => lang() === 'ru' ? s : (EN[s] || s);
  const locale = () => ({ ru: 'ru', en: 'en', uk: 'uk', es: 'es', ht: 'fr', jam: 'en' })[lang()] || 'ru';
  const STATUS_LABEL = { pending: 'Жёлтый', open: 'Красный', ready: 'Зелёный', scheduled: 'Розовый', inProgress: 'Синий' };
  const CATEGORY_NAME = { DO: 'Due Out', ST: 'Stayover', DP: 'Departed', PU: 'Pick Up', OOO: 'Out of Order' };
  const fx = (kind, opts) => { try { Feedback.fire(kind, opts); } catch {} };

  // ---------- DOM helpers ----------
  function h(tag, attrs, ...children) {
    const el = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs || {})) {
      if (v === undefined || v === null || v === false) continue;
      if (k === 'class') el.className = v;
      else if (k === 'text') el.textContent = v;
      else if (k === 'style') el.style.cssText = v;
      else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
      else if (k === 'value') el.value = v;
      else el.setAttribute(k, v === true ? '' : v);
    }
    for (const c of children.flat(3)) if (c !== null && c !== undefined && c !== false) el.append(c);
    return el;
  }
  const icon = path => { const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'); s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('aria-hidden', 'true'); s.innerHTML = path; return s; };
  const ICONS = {
    menu: '<path d="M4 6.5h16M4 12h16M4 17.5h16"/>', back: '<path d="M15 5l-7 7 7 7"/>', history: '<path d="M12 7v5l3 2"/><path d="M3.5 12a8.5 8.5 0 1 0 2.5-6M3.5 4v4h4"/>',
    cart: '<path d="M4 5h2l2 10h10l2-7H7"/><circle cx="10" cy="19" r="1.5"/><circle cx="17" cy="19" r="1.5"/>', check: '<path d="M5 12.5l4.2 4.2L19 7"/>',
    close: '<path d="M6 6l12 12M18 6L6 18"/>', chevron: '<path d="M9 5l7 7-7 7"/>', mic: '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21"/>',
    camera: '<path d="M4 8h3l2-2.5h6L17 8h3v11H4z"/><circle cx="12" cy="13" r="3.6"/>', video: '<rect x="3" y="6.5" width="13" height="11" rx="2"/><path d="M16 10.5l5-3v9l-5-3"/>',
    image: '<rect x="3.5" y="4.5" width="17" height="15" rx="2"/><circle cx="9" cy="10" r="1.8"/><path d="M5 18l5-5 4 4 2.5-2.5L20 18"/>', star: '<path d="M12 3.5l2.6 5.6 6 .6-4.5 4.1 1.3 6-5.4-3.2-5.4 3.2 1.3-6L3.4 9.7l6-.6z"/>',
    clock: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>', note: '<path d="M5 4h10l4 4v12H5z"/><path d="M8.5 11h7M8.5 15h7"/>', puzzle: '<path d="M9 4h4v2.5a2 2 0 1 0 4 0V4h3v6h-2.5a2 2 0 1 0 0 4H20v6h-6v-2.5a2 2 0 1 0-4 0V20H4v-6h2.5a2 2 0 1 0 0-4H4V4z"/>'
  };
  const cleaners = () => window.Runner?.directory() || [];
  const cleanerById = id => cleaners().find(c => c.id === id) || null;
  const cmpPeople = () => HM.personComparator(locale());
  const fmtClock = ms => new Date(ms).toLocaleTimeString(locale(), { hour: 'numeric', minute: '2-digit' });
  const fmtDateTime = ms => new Date(ms).toLocaleString(locale(), { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' });
  let toastTimer;
  function toast(text) { const el = root.querySelector('.hm-toast'); el.textContent = text; el.hidden = false; clearTimeout(toastTimer); toastTimer = setTimeout(() => { el.hidden = true; }, 2400); }
  async function run(command, args, media) {
    try { return await HMStore.run(HM.commands[command], args, media); }
    catch (e) { console.error(e); toast(T('Ошибка сохранения')); fx('warning'); return false; }
  }

  // ---------- Root ----------
  let root, main, foot, layer, started = false, visible = false;
  const ui = { cart: 1, query: '', suggestOpen: false, category: null, dueHour: null, filterCat: 'all', statusFilter: 'all', openMenus: new Set(), drafts: {}, scrollTo: null };
  let gesture = null, renderPending = false;
  function build() {
    if (root) return;
    root = h('div', { id: 'hm-root', class: 'hm-root', hidden: true },
      h('div', { class: 'hm-bg', 'aria-hidden': 'true' }, h('canvas', { id: 'hm-bg2d' }), h('video', { id: 'hm-bgvideo', muted: true, playsinline: true, loop: true }), h('canvas', { id: 'hm-bggl' }), h('div', { class: 'hm-bg-grid' }), h('div', { class: 'hm-vignette' })),
      h('div', { class: 'hm-app' },
        h('header', { class: 'hm-top' },
          h('button', { type: 'button', class: 'hm-icon-btn', id: 'hm-menu', 'aria-label': 'Settings', onclick: () => openSettings() }, icon(ICONS.menu)),
          h('div', { class: 'hm-title' }, h('span', { text: 'Margaritaville' }), h('small', { id: 'hm-subtitle' })),
          h('button', { type: 'button', class: 'hm-icon-btn', id: 'hm-history', 'aria-label': 'History', onclick: () => openHistory() }, icon(ICONS.history))),
        h('main', { class: 'hm-main', id: 'hm-main' }),
        h('footer', { class: 'hm-foot', id: 'hm-foot' })),
      h('div', { class: 'hm-layer', id: 'hm-layer' }),
      h('div', { class: 'hm-toast', role: 'status', hidden: true }));
    document.body.append(root);
    main = root.querySelector('#hm-main'); foot = root.querySelector('#hm-foot'); layer = root.querySelector('#hm-layer');
    // Inside the media video element "muted" must be a property for autoplay rules.
    root.querySelector('#hm-bgvideo').muted = true;
  }
  function applySettings() {
    if (!root) return;
    root.classList.toggle('palette-vivid', settings.palette === 'vivid');
    root.classList.toggle('hm-depth', !!settings.effects.depth);
    root.classList.toggle('hm-hdr', !!settings.effects.hdr);
    HMCells.configure({ ...settings.effects });
    window.HMBackground?.configure(settings.bg, { experimental: settings.experimental, active: visible });
  }

  function render() {
    if (!visible) return;
    if (gesture) { renderPending = true; return; }
    renderPending = false;
    const status = HMStore.status;
    const subtitle = root.querySelector('#hm-subtitle');
    if (status === 'loading' || status === 'idle') {
      subtitle.textContent = ''; foot.replaceChildren();
      main.replaceChildren(h('div', { class: 'hm-state' }, h('div', { class: 'hm-spinner' }), h('p', { text: T('Загрузка смены…') })));
      return;
    }
    if (status === 'error') {
      subtitle.textContent = ''; foot.replaceChildren();
      main.replaceChildren(h('div', { class: 'hm-state hm-error', role: 'alert' }, h('h2', { text: T('Не удалось прочитать смену') }), h('p', { text: T('Данные не изменены. Попробуйте ещё раз.') }),
        h('button', { type: 'button', class: 'hm-btn primary', text: T('Повторить'), onclick: () => start(true) })));
      return;
    }
    const scroll = main.scrollTop;
    if (HM.isLocked(HMStore.state)) renderSummary(); else renderSetup();
    main.scrollTop = ui.scrollTo !== null ? ui.scrollTo : scroll; ui.scrollTo = null;
    refreshOverlays();
  }
  const viewText = (s, id) => {
    const r = s.rooms[id];
    if (!r) return '';
    if (r.status.v === 'scheduled' && r.scheduledAt.v) return HMCells.fmtTime(r.scheduledAt.v);
    if (r.category.v === 'DO' && r.dueTime.v) return HMCells.fmtTime(r.dueTime.v);
    return '';
  };
  const typography = () => ({ ...HMCells.DEFAULT_TYPE });
  const gridOptions = extra => ({ columns: settings.columns, palette: settings.palette, type: typography(), ...extra });

  // ---------- Setup ----------
  function renderSetup() {
    const s = HMStore.state, cat = HM.catalog(s), no = ui.cart, zone = HM.zoneOfCart(s, no);
    root.querySelector('#hm-subtitle').textContent = T('Выбор смены');
    const mine = HM.roomsOfCart(s, no), cleanerId = s.selection.cartCleaners[no]?.cleanerId || null, cleaner = cleanerById(cleanerId);
    // Cart strip 1..100
    const strip = h('div', { class: 'hm-strip', role: 'listbox', 'aria-label': T('Тележка') });
    for (let n = HM.CART_MIN; n <= HM.CART_MAX; n++) {
      const cid = s.selection.cartCleaners[n]?.cleanerId, count = HM.roomsOfCart(s, n).length, c = cleanerById(cid);
      strip.append(h('button', { type: 'button', class: 'hm-chip cart-chip' + (n === no ? ' on' : ''), role: 'option', 'aria-selected': String(n === no), 'data-cart': n, onclick: () => { ui.cart = n; ui.query = ''; ui.suggestOpen = false; fx('select'); render(); } },
        c ? h('span', { class: 'hm-dot', style: 'background:' + c.color }) : null, h('b', { text: String(n) }), count ? h('small', { text: String(count) }) : null));
    }
    // Housekeeper picker: prefix search + full sorted list.
    const input = h('input', { type: 'text', class: 'hm-input', id: 'hm-cleaner-input', placeholder: T('Начните вводить имя'), autocomplete: 'off', autocapitalize: 'words', spellcheck: 'false', enterkeyhint: 'done', 'aria-label': T('Уборщица тележки') + ' ' + no, value: ui.suggestOpen ? ui.query : (cleaner?.name || '') });
    const suggest = h('div', { class: 'hm-suggest', role: 'listbox', id: 'hm-suggest', hidden: true });
    const paintSuggest = () => {
      const list = HM.searchPeople(cleaners(), ui.query, locale()).slice(0, 8);
      suggest.replaceChildren(...list.map(p => h('button', { type: 'button', class: 'hm-suggest-item', role: 'option', onpointerdown: e => e.preventDefault(), onclick: () => chooseCleaner(p.id) }, h('span', { class: 'hm-dot', style: 'background:' + p.color }), h('span', { text: p.name }))));
      suggest.hidden = !ui.suggestOpen || !ui.query.trim() || !list.length;
    };
    input.addEventListener('focus', () => { ui.suggestOpen = true; ui.query = input.value === (cleaner?.name || '') ? '' : input.value; paintSuggest(); });
    input.addEventListener('input', () => { ui.suggestOpen = true; ui.query = input.value; paintSuggest(); });
    input.addEventListener('blur', () => setTimeout(() => { if (document.activeElement !== input) { ui.suggestOpen = false; suggest.hidden = true; } }, 150));
    input.addEventListener('keydown', async e => {
      if (e.key !== 'Enter') return;
      e.preventDefault();
      const list = HM.searchPeople(cleaners(), ui.query, locale());
      const exact = list.find(p => HM.fold(p.name) === HM.fold(ui.query));
      if (exact || list.length === 1) return chooseCleaner((exact || list[0]).id);
      const name = ui.query.trim();
      if (!name) return;
      if (list.length) { toast(T('Выбери уборщицу из списка или создай новую.')); return; }
      if (await confirmDialog(T('Создать новую уборщицу') + ' «' + name + '»?', T('Добавить'))) {
        const id = window.Runner?.addEmployee(name);
        if (id) chooseCleaner(id);
      }
    });
    const people = [...cleaners()].sort(cmpPeople());
    const peopleRow = h('div', { class: 'hm-strip people' }, people.map(p => h('button', { type: 'button', class: 'hm-chip person' + (p.id === cleanerId ? ' on' : ''), 'aria-pressed': String(p.id === cleanerId), onclick: () => chooseCleaner(p.id) }, h('span', { class: 'hm-dot', style: 'background:' + p.color }), h('span', { text: p.name }))));
    // Zones with counts of this cart's rooms
    const zones = h('div', { class: 'hm-chips' }, cat.zones.map(z => {
      const n = mine.filter(id => HM.zoneForRoom(id) === z.id).length;
      return h('button', { type: 'button', class: 'hm-chip' + (z.id === zone ? ' on' : ''), 'aria-pressed': String(z.id === zone), onclick: () => { run('setCartZone', { cart: no, zone: z.id }); fx('select'); } }, h('b', { text: z.id === HM.OTHER_ZONE ? '…' : z.id }), n ? h('small', { text: String(n) }) : null);
    }));
    // Category on assign + Due Out time; filter by category
    const zoneRooms = (cat.zones.find(z => z.id === zone)?.rooms) || [];
    const counts = HM.categoryCounts(s, zoneRooms);
    const catRow = h('div', { class: 'hm-chips' }, [null, ...HM.CATEGORIES].map(c => h('button', { type: 'button', class: 'hm-chip small' + (ui.category === c ? ' on' : ''), title: c ? CATEGORY_NAME[c] : '', 'aria-pressed': String(ui.category === c), onclick: () => { ui.category = c; if (c !== 'DO') ui.dueHour = null; fx('select'); render(); } }, h('b', { text: c || '—' }))));
    const dueRow = ui.category === 'DO' ? h('div', { class: 'hm-chips' }, HM.DUE_TIMES.map(hr => h('button', { type: 'button', class: 'hm-chip small' + (ui.dueHour === hr ? ' on' : ''), 'aria-pressed': String(ui.dueHour === hr), onclick: () => { ui.dueHour = hr; fx('select'); render(); } }, h('b', { text: hr === null ? T('Без времени') : (hr > 12 ? hr - 12 : hr) + ' PM' })))) : null;
    const filterRow = h('div', { class: 'hm-chips' }, ['all', ...HM.CATEGORIES].map(c => h('button', { type: 'button', class: 'hm-chip small ghost' + (ui.filterCat === c ? ' on' : ''), 'aria-pressed': String(ui.filterCat === c), onclick: () => { ui.filterCat = c; fx('select'); render(); } }, h('b', { text: c === 'all' ? T('Все') : c }), h('small', { text: String(c === 'all' ? counts.all : counts[c]) }))));
    const visibleRooms = ui.filterCat === 'all' ? zoneRooms : zoneRooms.filter(id => s.rooms[id]?.category.v === ui.filterCat);
    const gridBox = h('div', { class: 'hm-grid', id: 'hm-setup-grid' });
    const sections = [h('section', { class: 'hm-panel' },
      h('div', { class: 'hm-label', text: T('Тележка') }), strip,
      h('div', { class: 'hm-label', text: T('Уборщица тележки') + ' ' + no }), h('div', { class: 'hm-search' }, input, suggest), peopleRow,
      h('div', { class: 'hm-label', text: T('Зона') }), zones,
      h('div', { class: 'hm-label', text: T('Категория при назначении') }), catRow, dueRow,
      h('div', { class: 'hm-label', text: T('Показать') }), filterRow)];
    main.replaceChildren(...sections, h('div', { class: 'hm-group-title', id: 'hm-grid-title', text: zone + ' · ' + T('Тележка') + ' ' + no + (cleaner ? ' · ' + cleaner.name : '') }), gridBox);
    const viewOf = id => setupView(s, id, no);
    HMCells.grid(gridBox, visibleRooms, viewOf, gridOptions());
    // Rooms of this cart in other zones, as separate groups
    const others = {};
    for (const id of mine) { const z = HM.zoneForRoom(id); if (z !== zone) (others[z] ||= []).push(id); }
    for (const [z, ids] of Object.entries(others)) {
      const box = h('div', { class: 'hm-grid' });
      main.append(h('div', { class: 'hm-group-title', text: T('Комнаты других зон') + ': ' + z + ' · ' + ids.length }), box);
      HMCells.grid(box, ids, viewOf, gridOptions());
    }
    // Footer: selection counter, zone summary, Start
    const all = Object.keys(s.selection.roomCarts);
    const byZone = {}; for (const id of all) { const z = HM.zoneForRoom(id); byZone[z] = (byZone[z] || 0) + 1; }
    const summary = Object.entries(byZone).sort().map(([z, n]) => z + ' ' + n).join(' · ');
    foot.replaceChildren(h('div', { class: 'hm-foot-info' }, h('b', { text: T('Выбрано') + ': ' + all.length }), h('small', { text: summary })),
      h('button', { type: 'button', class: 'hm-btn primary', id: 'hm-start', disabled: !all.length, text: T('Начать'), onclick: async () => { if (await run('lock')) { fx('confirm'); ui.scrollTo = 0; render(); } } }));
    paintSuggest();
    if (ui.suggestOpen) { input.focus({ preventScroll: true }); const v = input.value; input.setSelectionRange(v.length, v.length); }
    requestAnimationFrame(() => root.querySelector('.cart-chip.on')?.scrollIntoView({ block: 'nearest', inline: 'center' }));
  }
  function setupView(s, id, no) {
    const owner = HM.cartOf(s, id), r = s.rooms[id];
    const base = { time: viewText(s, id), category: r?.category.v || '', media: (r?.attachments.length) || 0 };
    if (owner === no) return { ...base, kind: 'mine', pressed: true, aria: T('Комната') + ' ' + id + ', ' + T('Выбрана') };
    if (owner !== null) { const c = cleanerById(s.selection.cartCleaners[owner]?.cleanerId); return { ...base, kind: 'reserved', owner: '#' + owner + (c ? ' ' + c.name.slice(0, 1) : ''), disabled: true, aria: T('Комната') + ' ' + id + ', ' + T('Занята тележкой') + ' ' + owner }; }
    return { ...base, kind: 'free', pressed: false, aria: T('Комната') + ' ' + id };
  }
  async function chooseCleaner(id) {
    const s = HMStore.state, no = ui.cart;
    const changed = (s.selection.cartCleaners[no]?.cleanerId || null) !== id;
    ui.suggestOpen = false; ui.query = '';
    document.activeElement?.blur?.();
    if (changed && await run('setCartCleaner', { cart: no, cleanerId: id })) {
      fx('select');
      requestAnimationFrame(() => requestAnimationFrame(() => { const g = root.querySelector('#hm-grid-title'); if (g) main.scrollTo({ top: g.offsetTop - 8, behavior: 'smooth' }); }));
    } else render();
  }
  async function toggleSetupRoom(id) {
    const s = HMStore.state, no = ui.cart, owner = HM.cartOf(s, id);
    if (owner !== null && owner !== no) { fx('warning'); toast(T('Комната уже у тележки') + ' ' + owner); return; }
    const adding = owner === null;
    const ok = await run('toggleRoom', { cart: no, room: id, ...(adding && ui.category ? { category: ui.category, dueHour: ui.dueHour } : {}) });
    if (!ok) return;
    if (adding) { HMCells.pulse(id, 'select'); fx('select'); } else fx('deselect');
  }

  // ---------- Summary ----------
  function renderSummary() {
    const s = HMStore.state, carts = HM.activeCarts(s).filter(no => HM.roomsOfCart(s, no).length);
    const allRooms = carts.flatMap(no => HM.roomsOfCart(s, no));
    const c = HM.counters(s, allRooms);
    root.querySelector('#hm-subtitle').textContent = T('Сводка') + ' · ' + c.ready + '/' + c.total + ' ' + T('готово');
    const progress = h('div', { class: 'hm-progress', role: 'progressbar', 'aria-valuemin': '0', 'aria-valuemax': String(c.total), 'aria-valuenow': String(c.ready) }, h('i', { style: 'width:' + (c.total ? (c.ready / c.total * 100) : 0) + '%' }));
    const filters = h('div', { class: 'hm-chips' }, ['all', 'pending', 'open', 'ready', 'scheduled', ...(c.inProgress ? ['inProgress'] : [])].map(f => h('button', { type: 'button', class: 'hm-chip small status-chip f-' + f + (ui.statusFilter === f ? ' on' : ''), 'aria-pressed': String(ui.statusFilter === f), onclick: () => { ui.statusFilter = f; fx('select'); render(); } },
      f === 'all' ? h('b', { text: T('Все') }) : h('span', { class: 'hm-swatch' }), h('small', { text: String(f === 'all' ? c.total : c[f]) }))));
    const totals = HM.supplyTotals(s);
    const supplyLine = h('div', { class: 'hm-supply-line', 'aria-label': T('Итого расходников') }, s.supplyCatalog.map(x => h('span', {}, x.name + ' ', h('b', { text: String(totals[x.id] || 0) }))));
    const pull = puzzleTab();
    const header = h('section', { class: 'hm-panel hm-summary-head' }, progress, filters, supplyLine);
    main.replaceChildren(pull, header);
    if (!carts.length) main.append(h('p', { class: 'hm-empty', text: T('Нет назначенных комнат') }));
    for (const no of carts) {
      const ids = HM.roomsOfCart(s, no).filter(id => ui.statusFilter === 'all' || HM.statusOf(s, id) === ui.statusFilter);
      const cl = cleanerById(s.selection.cartCleaners[no]?.cleanerId);
      const zonesOf = [...new Set(HM.roomsOfCart(s, no).map(HM.zoneForRoom))].join(' ');
      const cc = HM.counters(s, HM.roomsOfCart(s, no));
      main.append(h('div', { class: 'hm-cart-head' },
        h('span', { class: 'hm-dot big', style: 'background:' + (cl?.color || '#555') }),
        h('div', { class: 'hm-cart-name' }, h('b', { text: cl?.name || T('Без уборщицы') }), h('small', { text: T('Тележка') + ' ' + no + ' · ' + zonesOf + ' · ' + cc.ready + '/' + cc.total })),
        h('button', { type: 'button', class: 'hm-btn small', 'data-open-cart': no, onclick: () => openCart(no) }, icon(ICONS.cart), h('span', { text: '#' + no }))));
      const box = h('div', { class: 'hm-grid summary-grid', 'data-cart': no });
      main.append(box);
      if (ids.length) HMCells.grid(box, ids, id => summaryView(s, id), gridOptions({ extra: id => ui.openMenus.has(id) ? actionRow(id) : null }));
    }
    foot.replaceChildren(h('div', { class: 'hm-foot-info' }, h('b', { text: c.ready + '/' + c.total }), h('small', { text: T('готово') })),
      h('button', { type: 'button', class: 'hm-btn', onclick: () => openHistory() }, icon(ICONS.history), h('span', { text: T('История') })));
  }
  function summaryView(s, id) {
    const r = s.rooms[id] || HM.blankRoom(), status = r.status.v;
    return { kind: 'status', status, vip: r.vip.v, time: viewText(s, id), category: r.category.v || '', media: r.attachments.length,
      aria: T('Комната') + ' ' + id + ', ' + T(STATUS_LABEL[status]) + (r.vip.v ? ', VIP' : '') };
  }
  function actionRow(id) {
    const s = HMStore.state, r = s.rooms[id] || HM.blankRoom();
    const close = () => { ui.openMenus.delete(id); render(); };
    const act = (label, ic, fn, extra = '') => h('button', { type: 'button', class: 'hm-action ' + extra, onclick: async () => { await fn(); } }, icon(ic), h('span', { text: label }));
    return h('div', { class: 'hm-actions', 'data-menu': id, role: 'toolbar', 'aria-label': T('Комната') + ' ' + id },
      h('b', { class: 'hm-actions-room', text: id }),
      act(T('Голос/медиа'), ICONS.mic, () => { close(); openRoom(id, 'media'); }),
      act('VIP', ICONS.star, async () => { if (await run('setVip', { room: id, value: !r.vip.v })) { fx(r.vip.v ? 'deselect' : 'select'); close(); } }, r.vip.v ? 'on' : ''),
      act(T('Время'), ICONS.clock, () => openTimeSheet(id, () => close())),
      r.status.v !== 'pending' ? act(T('В жёлтый'), ICONS.back, async () => { if (await run('resetRoom', { room: id })) { fx('undo'); close(); } }) : null,
      h('button', { type: 'button', class: 'hm-icon-btn small', 'aria-label': T('Закрыть'), onclick: () => { fx('close'); close(); } }, icon(ICONS.close)));
  }
  // Pull-out puzzle piece: follows the finger, springs back when not pulled far enough.
  function puzzleTab() {
    const tab = h('div', { class: 'hm-pull', role: 'button', tabindex: '0', 'aria-label': T('Потяни, чтобы вернуться к выбору') },
      h('div', { class: 'hm-pull-piece' }, icon(ICONS.puzzle), h('span', { text: T('Вернуться к выбору') })), h('i', { class: 'hm-pull-bar' }));
    const piece = tab.firstChild, bar = tab.lastChild;
    let drag = null;
    tab.addEventListener('pointerdown', e => {
      drag = { x: e.clientX, id: e.pointerId, max: Math.max(120, tab.clientWidth * 0.55) }; gesture = { kind: 'pull' };
      tab.setPointerCapture(e.pointerId); piece.style.transition = 'none'; fx('lift');
    });
    tab.addEventListener('pointermove', e => {
      if (!drag || e.pointerId !== drag.id) return;
      const dx = Math.max(0, e.clientX - drag.x), p = Math.min(1, dx / drag.max);
      piece.style.transform = 'translateX(' + Math.min(dx, drag.max + 20) + 'px)'; bar.style.transform = 'scaleX(' + p + ')'; tab.classList.toggle('armed', p >= 1);
    });
    const end = async (commit, e) => {
      if (!drag || (e && e.pointerId !== drag.id)) return;
      const armed = tab.classList.contains('armed'); drag = null; gesture = null;
      piece.style.transition = ''; piece.style.transform = ''; bar.style.transform = ''; tab.classList.remove('armed');
      if (commit && armed) { if (await run('unlock')) { fx('drop'); ui.scrollTo = 0; render(); } }
      else { fx('cancel'); if (renderPending) render(); }
    };
    tab.addEventListener('pointerup', e => end(true, e));
    tab.addEventListener('pointercancel', e => end(false, e));
    tab.addEventListener('keydown', async e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); if (await run('unlock')) { fx('drop'); render(); } } });
    return tab;
  }
  // Timer, wake-up and focus: process due schedules (sleep, unload and offline pauses included).
  setInterval(() => { if (visible) processDue(); }, 15000);
  document.addEventListener('visibilitychange', () => { if (!document.hidden && visible) processDue(); });
  window.addEventListener('focus', () => { if (visible) processDue(); });
  // Implemented in the second part of this file.
  let openRoom, openCart, openHistory, openSettings, openTimeSheet, confirmDialog, refreshOverlays, openCard;

  return {
    _internals: () => ({ h, icon, ICONS, T, EN, ui, settings: () => settings, setSettings: next => { settings = next; saveSettings(); }, saveSettings, run, render, toast, fx, cleaners, cleanerById, cmpPeople, fmtClock, fmtDateTime, gridOptions, summaryView, setupView, toggleSetupRoom, STATUS_LABEL, CATEGORY_NAME, locale, lang, TYPO_KEY, DEFAULTS, merge,
      get root() { return root; }, get main() { return main; }, get layer() { return layer; }, get gesture() { return gesture; }, set gesture(v) { gesture = v; }, get renderPending() { return renderPending; },
      bind(fns) { ({ openRoom, openCart, openHistory, openSettings, openTimeSheet, confirmDialog, refreshOverlays, openCard } = fns); } }),
    build, applySettings, render,
    get visible() { return visible; },
    async start(retry) {
      if (!root) build();
      if (!started || retry) {
        started = true;
        HMStore.subscribe(() => render());
        // Card font metrics drive the number tracking check: re-layout once the face is ready.
        document.fonts?.load('900 45px "HM Card"').then(() => render()).catch(() => {});
        window.Runner?.onChange(() => { render(); });
        render();
        if (await HMStore.load()) processDue();
      }
    },
    show() { if (!root) build(); visible = true; root.hidden = false; applySettings(); this.start(); render(); processDue(); },
    hide() { visible = false; if (root) root.hidden = true; window.HMBackground?.configure(settings.bg, { experimental: settings.experimental, active: false }); },
    get busy() { return !!gesture || (layer && layer.childElementCount > 0); }
  };
  function start(retry) { return Houseman.start(retry); }
  // Open every due scheduled room, once per schedule (command checks status inside the transaction).
  async function processDue() {
    if (HMStore.status !== 'ready') return;
    const s = HMStore.state, now = Date.now();
    const due = Object.entries(s.rooms).filter(([, r]) => r.status.v === 'scheduled' && r.scheduledAt.v !== null && r.scheduledAt.v <= now).map(([id]) => id);
    if (!due.length) return;
    if (await run('processDue')) { due.forEach(id => HMCells.pulse(id, 'burst-open')); fx('action'); }
  }
})();

window.Houseman = Houseman;
