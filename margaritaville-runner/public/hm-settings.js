// Margaritaville settings: nested dark screens, typography bench, directories,
// test data and backup. All settings persist locally and apply immediately.
(() => {
  'use strict';
  const I = Houseman._internals();
  const { h, icon, ICONS, T, run, toast, fx } = I;
  const { screen, confirmDialog } = window.HMUI;
  const S = () => I.settings();
  const update = mutate => { const next = I.merge(S(), {}); mutate(next); I.setSettings(next); I.render(); };

  // ---------- Controls ----------
  const group = (...rows) => h('div', { class: 'hm-group' }, rows);
  const navRow = (label, onclick, value) => h('button', { type: 'button', class: 'hm-row-btn', onclick }, h('span', { text: label }), value ? h('small', { text: value }) : null, icon(ICONS.chevron));
  function toggleRow(label, get, set, hint) {
    const sw = h('button', { type: 'button', class: 'hm-switch', role: 'switch', 'aria-checked': String(!!get()), 'aria-label': label, onclick: () => { const v = !get(); set(v); sw.setAttribute('aria-checked', String(v)); fx(v ? 'select' : 'deselect'); } });
    return h('div', { class: 'hm-row-btn static' }, h('span', {}, label, hint ? h('small', { class: 'hm-row-hint', text: hint }) : null), sw);
  }
  function segRow(label, options, get, set) {
    return h('div', { class: 'hm-row-btn static' }, h('span', { text: label }), h('div', { class: 'hm-seg', role: 'radiogroup', 'aria-label': label }, options.map(([v, l]) => h('button', { type: 'button', role: 'radio', 'aria-checked': String(get() === v), class: get() === v ? 'on' : '', onclick: e => { set(v); fx('select'); e.currentTarget.parentElement.querySelectorAll('button').forEach(b => { const on = b === e.currentTarget; b.classList.toggle('on', on); b.setAttribute('aria-checked', String(on)); }); } }, l))));
  }
  function sliderRow(label, min, max, step, get, set, fmt = v => String(v)) {
    const out = h('b', { class: 'hm-slider-value', text: fmt(get()) });
    const input = h('input', { type: 'range', min: String(min), max: String(max), step: String(step), class: 'hm-range', 'aria-label': label });
    input.value = String(get());
    input.addEventListener('input', () => { out.textContent = fmt(Number(input.value)); set(Number(input.value), false); });
    input.addEventListener('change', () => { set(Number(input.value), true); fx('select', { haptics: false }); });
    return h('div', { class: 'hm-row-btn static column' }, h('div', { class: 'hm-slider-head' }, h('span', { text: label }), out), input);
  }
  const selectRow = (label, options, get, set) => h('div', { class: 'hm-row-btn static' }, h('span', { text: label }),
    h('select', { class: 'hm-select', 'aria-label': label, onchange: e => { set(e.target.value); fx('select'); } }, options.map(([v, l]) => { const o = h('option', { value: v, text: l }); if (String(get()) === String(v)) o.selected = true; return o; })));

  // ---------- Root ----------
  function open() {
    return screen(T('Настройки'), () => {
      const shared = window.Runner?.shared() || {};
      return [
        group(segRow(T('Режим'), [['runner', 'Runner'], ['houseman', 'Margaritaville']], () => window.Runner?.mode || 'houseman', v => window.Runner?.setMode(v))),
        group(navRow(T('Внешний вид'), appearance), navRow(T('Фон'), background, bgName(S().bg.kind)), navRow(T('Работа'), work), navRow(T('Звуки'), sounds),
          navRow(T('Справочники'), directories), navRow(T('Тестовые данные'), testData), navRow(T('Разработчик'), developer), navRow(T('Что нового'), whatsNew)),
        group(selectRow(T('Язык'), (typeof LANGS !== 'undefined' ? LANGS : ['ru', 'en']).map(l => [l, (typeof I18N !== 'undefined' && I18N[l]?.langName) || l]), () => shared.lang, v => { window.Runner?.setShared('lang', v); I.render(); }))
      ];
    });
  }
  function appearance() {
    const hdr = matchMedia('(dynamic-range: high)').matches;
    return screen(T('Внешний вид'), () => [
      group(segRow(T('Колонки'), [[3, '3'], [4, '4']], () => S().columns, v => update(s => { s.columns = v; })),
        toggleRow(T('Насыщенная палитра'), () => S().palette === 'vivid', v => update(s => { s.palette = v ? 'vivid' : 'normal'; })),
        toggleRow(T('Живые 3D-ячейки'), () => S().effects.depth, v => update(s => { s.effects.depth = v; }))),
      group(toggleRow(T('Пружина'), () => S().effects.spring, v => update(s => { s.effects.spring = v; })),
        toggleRow(T('Тряска'), () => S().effects.shake, v => update(s => { s.effects.shake = v; })),
        sliderRow(T('Амплитуда'), 0.2, 2, 0.1, () => S().effects.amplitude, (v, commit) => commit && update(s => { s.effects.amplitude = v; }), v => v.toFixed(1)),
        sliderRow(T('Скорость'), 0.3, 2.5, 0.1, () => S().effects.speed, (v, commit) => commit && update(s => { s.effects.speed = v; }), v => v.toFixed(1)),
        toggleRow(T('VIP-желе'), () => S().effects.jelly, v => update(s => { s.effects.jelly = v; })),
        toggleRow('VIP HDR', () => S().effects.hdr, v => update(s => { s.effects.hdr = v; }), hdr ? 'P3 / HDR display detected: wide-gamut glow (no true HDR brightness in CSS)' : 'SDR glow on this screen'),
        toggleRow(T('Всплеск статуса'), () => S().effects.burst, v => update(s => { s.effects.burst = v; }))),
      group(navRow(T('Стенд типографики'), typographyBench))
    ]);
  }
  const BG_KINDS = [['off', 'Выключено'], ['matrix', 'Matrix Rain'], ['tv', 'Сломанный телевизор'], ['video', 'Локальное видео'], ['brooklyn', 'Brooklyn'], ['camera', 'Камера']];
  const bgName = k => T((BG_KINDS.find(x => x[0] === k) || BG_KINDS[0])[1]);
  const TV_VARIANTS = [['classic', 'Классический'], ['snow', 'Мелкий снег'], ['tear', 'Горизонтальный разрыв'], ['terminal', 'Зелёный терминал'], ['contrast', 'Высокий контраст']];
  function background() {
    return screen(T('Фон'), () => {
      const bg = S().bg, kinds = BG_KINDS.filter(([k]) => k !== 'camera' || S().experimental);
      const rows = [group(...kinds.map(([k, l]) => h('button', { type: 'button', role: 'radio', 'aria-checked': String(bg.kind === k), class: 'hm-row-btn' + (bg.kind === k ? ' on' : ''), onclick: () => { update(s => { s.bg.kind = k; }); fx('select'); } }, h('span', { text: T(l) }), bg.kind === k ? icon(ICONS.check) : null)))];
      if (!S().experimental) rows.push(h('p', { class: 'hm-hint pad', text: T('Камера') + ': ' + T('Разработчик') + ' → ' + T('Экспериментальные функции') }));
      if (bg.kind === 'matrix') rows.push(group(sliderRow(T('Скорость'), 0.2, 3, 0.1, () => bg.matrixSpeed, (v, c) => c && update(s => { s.bg.matrixSpeed = v; }), v => v.toFixed(1))));
      if (bg.kind === 'tv') rows.push(group(selectRow(T('Вариант'), TV_VARIANTS.map(([v, l]) => [v, T(l)]), () => bg.tv.variant, v => update(s => { s.bg.tv.variant = v; })),
        sliderRow(T('Скорость'), 0.2, 3, 0.1, () => bg.tv.speed, (v, c) => c && update(s => { s.bg.tv.speed = v; }), v => v.toFixed(1)),
        sliderRow(T('Размер'), 1, 6, 1, () => bg.tv.size, (v, c) => c && update(s => { s.bg.tv.size = v; })),
        sliderRow(T('Яркость'), 0.2, 1.5, 0.05, () => bg.tv.brightness, (v, c) => c && update(s => { s.bg.tv.brightness = v; }), v => v.toFixed(2)),
        sliderRow(T('Зелёный оттенок'), 0, 1, 0.05, () => bg.tv.green, (v, c) => c && update(s => { s.bg.tv.green = v; }), v => v.toFixed(2))));
      if (bg.kind === 'video') rows.push(group(
        h('button', { type: 'button', class: 'hm-row-btn', onclick: async () => { const f = await HMMedia.pickFile({ accept: 'video/*' }); if (f) { await window.HMBackground?.setVideo(f); fx('confirm'); I.render(); } } }, h('span', { text: T('Выбрать видео') }), h('small', { text: window.HMBackground?.videoName || '' }), icon(ICONS.chevron)),
        sliderRow(T('Матовость'), 0, 1, 0.05, () => bg.video.matte, (v, c) => c && update(s => { s.bg.video.matte = v; }), v => v.toFixed(2)),
        sliderRow(T('Яркость'), 0.1, 1.5, 0.05, () => bg.video.brightness, (v, c) => c && update(s => { s.bg.video.brightness = v; }), v => v.toFixed(2)),
        sliderRow(T('Зелёный оттенок'), 0, 1, 0.05, () => bg.video.green, (v, c) => c && update(s => { s.bg.video.green = v; }), v => v.toFixed(2)),
        toggleRow(T('Сетка'), () => bg.video.grid, v => update(s => { s.bg.video.grid = v; }))));
      if (bg.kind === 'brooklyn') rows.push(group(
        sliderRow(T('Масштаб'), 0.5, 2, 0.05, () => bg.brooklyn.scale, (v, c) => c && update(s => { s.bg.brooklyn.scale = v; }), v => v.toFixed(2)),
        sliderRow(T('Оттенок'), -180, 180, 5, () => bg.brooklyn.hue, (v, c) => c && update(s => { s.bg.brooklyn.hue = v; }), v => v + '°'),
        sliderRow(T('Яркость'), 0.2, 2, 0.05, () => bg.brooklyn.brightness, (v, c) => c && update(s => { s.bg.brooklyn.brightness = v; }), v => v.toFixed(2)),
        sliderRow(T('Контраст'), 0.5, 2, 0.05, () => bg.brooklyn.contrast, (v, c) => c && update(s => { s.bg.brooklyn.contrast = v; }), v => v.toFixed(2)),
        h('p', { class: 'hm-hint pad', text: 'Own procedural scene and textures; the native mesh and textures are not available.' })));
      if (bg.kind === 'camera' && S().experimental) {
        const cats = window.HMBackground?.cameraEffects || {};
        const cam = bg.camera;
        rows.push(group(
          h('button', { type: 'button', class: 'hm-row-btn', onclick: () => { update(s => { s.bg.camera.facing = s.bg.camera.facing === 'user' ? 'environment' : 'user'; }); fx('select'); } }, h('span', { text: T('Переключить камеру') }), h('small', { text: cam.facing === 'user' ? 'front' : 'back' })),
          selectRow(T('Эффект'), Object.entries(cats).flatMap(([c, list]) => list.map(([id, name]) => [id, T(c) + ' · ' + name])), () => cam.effect, v => update(s => { s.bg.camera.effect = v; })),
          sliderRow(T('Ореол'), 0, 1, 0.05, () => cam.halo, (v, c) => c && update(s => { s.bg.camera.halo = v; }), v => v.toFixed(2)),
          sliderRow(T('Глубина'), 0, 1, 0.05, () => cam.depth, (v, c) => c && update(s => { s.bg.camera.depth = v; }), v => v.toFixed(2)),
          sliderRow(T('Свет'), 0, 1, 0.01, () => cam.light, (v, c) => c && update(s => { s.bg.camera.light = v; }), v => Math.round(v * 360) + '°'),
          toggleRow(T('Свет по кругу'), () => cam.orbit, v => update(s => { s.bg.camera.orbit = v; })),
          h('p', { class: 'hm-hint pad', text: window.HMBackground?.cameraState || '' })));
      }
      return rows;
    });
  }
  function work() {
    return screen(T('Работа'), () => [
      group(toggleRow(T('Расширенные ячейки'), () => S().extended, v => update(s => { s.extended = v; }), 'Hold ~520 ms opens a large card'),
        toggleRow(T('Мульти-меню'), () => S().multiMenu, v => update(s => { s.multiMenu = v; if (!v) I.ui.openMenus.clear(); }))),
      group(h('button', { type: 'button', class: 'hm-row-btn', disabled: !HM.isLocked(HMStore.state), onclick: async () => { if (await run('unlock')) { fx('drop'); I.render(); } } }, h('span', { text: T('Вернуться к выбору') })),
        h('button', { type: 'button', class: 'hm-row-btn danger', onclick: resetShift }, h('span', { text: T('Сбросить смену') })))
    ]);
  }
  async function resetShift() {
    if (!(await confirmDialog(T('Сбросить всю смену Margaritaville? Runner не изменится.'), T('Сбросить'), true))) return;
    const ids = Object.keys(HMStore.state.attachments);
    if (await run('resetShift', null, { remove: ids })) { ids.forEach(HMMedia.revoke); I.ui.cart = 1; I.ui.openMenus.clear(); fx('drop'); I.render(); }
  }
  function sounds() {
    return screen(T('Звуки'), () => {
      const sh = window.Runner?.shared() || {};
      return [group(toggleRow(T('Звук'), () => window.Runner?.shared().sound, v => window.Runner?.setShared('sound', v)),
        h('div', { class: 'hm-row-btn static' }, h('span', { text: T('Тактильный отклик') }), h('button', { type: 'button', class: 'hm-btn small', text: T('Проверить'), onclick: () => { try { Feedback.test(); } catch {} fx('confirm', { haptics: false }); } }),
          h('button', { type: 'button', class: 'hm-switch', role: 'switch', 'aria-checked': String(!!sh.haptics), 'aria-label': T('Тактильный отклик'), onclick: e => { const v = !window.Runner.shared().haptics; window.Runner.setShared('haptics', v); e.currentTarget.setAttribute('aria-checked', String(v)); } })))];
    });
  }

  // ---------- Directories ----------
  function directories() {
    return screen(T('Справочники'), () => [group(navRow(T('Уборщицы'), cleanersScreen, String(I.cleaners().length)), navRow(T('Каталог комнат'), roomsScreen, String(HM.catalog(HMStore.state).rooms.length)), navRow(T('Расходники'), suppliesScreen, String(HMStore.state.supplyCatalog.length)))]);
  }
  function cleanersScreen() {
    let editing = null;
    const entry = screen(T('Уборщицы'), () => {
      const list = [...I.cleaners()].sort(I.cmpPeople()), palette = window.Runner?.palette || [];
      const editor = person => {
        let color = person?.color || palette[list.length % palette.length] || '#25d366';
        const input = h('input', { class: 'hm-input', value: person?.name || '', placeholder: 'Name', maxlength: '40', 'aria-label': 'Name' });
        const sw = h('div', { class: 'hm-swatches' }, palette.map(c => h('button', { type: 'button', class: 'hm-swatch-btn', role: 'radio', 'aria-checked': String(c === color), 'aria-label': c, style: 'background:' + c, onclick: e => { color = c; sw.querySelectorAll('button').forEach(b => b.setAttribute('aria-checked', String(b === e.currentTarget))); fx('select'); } })));
        setTimeout(() => input.focus(), 30);
        return h('div', { class: 'hm-editor' }, input, sw, h('div', { class: 'hm-row-actions' },
          h('button', { type: 'button', class: 'hm-btn', text: T('Отмена'), onclick: () => { editing = null; entry.refresh(); } }),
          h('button', { type: 'button', class: 'hm-btn primary', text: T('Сохранить'), onclick: () => {
            const name = input.value.trim(); if (!name) { fx('warning'); return; }
            if (person) window.Runner.updateEmployee(person.id, { name, color }); else window.Runner.addEmployee(name, color);
            editing = null; fx('confirm'); entry.refresh(); I.render();
          } })));
      };
      return [group(...list.map(p => editing === p.id ? editor(p) : h('div', { class: 'hm-row-btn static' }, h('span', { class: 'hm-dot', style: 'background:' + p.color }), h('span', { class: 'grow', text: p.name }),
        h('button', { type: 'button', class: 'hm-btn small', text: T('Изменить'), onclick: () => { editing = p.id; entry.refresh(); } }),
        h('button', { type: 'button', class: 'hm-btn small danger', text: T('Удалить'), onclick: async () => { if (await confirmDialog(T('Удалить') + ' ' + p.name + '?', T('Удалить'), true)) { window.Runner.removeEmployee(p.id); fx('drop'); entry.refresh(); I.render(); } } })))),
        editing === '__new' ? editor(null) : h('button', { type: 'button', class: 'hm-btn wide', text: '+ ' + T('Добавить'), onclick: () => { editing = '__new'; entry.refresh(); } })];
    });
  }
  function roomsScreen() {
    const entry = screen(T('Каталог комнат'), () => {
      const s = HMStore.state, cat = HM.catalog(s);
      const input = h('input', { class: 'hm-input', placeholder: T('Номер комнаты'), inputmode: 'text', autocapitalize: 'characters', 'aria-label': T('Номер комнаты') });
      const add = async () => { const id = HM.normalizeRoomId(input.value); if (!id) { fx('warning'); return; } if (await run('addCatalogRoom', { room: id })) { fx('confirm'); toast(id + ' → ' + HM.zoneForRoom(id)); entry.refresh(); } else { fx('warning'); } };
      input.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); add(); } });
      return [h('div', { class: 'hm-editor' }, input, h('button', { type: 'button', class: 'hm-btn primary', text: T('Добавить'), onclick: add })),
        h('p', { class: 'hm-hint pad', text: cat.rooms.length + ' · ' + cat.zones.map(z => z.id + ' ' + z.rooms.length).join(' · ') }),
        ...cat.zones.map(z => [h('div', { class: 'hm-label', text: z.id }), h('div', { class: 'hm-chips wrap' }, z.rooms.map(id => h('button', { type: 'button', class: 'hm-chip small', 'aria-label': T('Удалить') + ' ' + id, onclick: async () => {
          if (HM.cartOf(HMStore.state, id) !== null) { fx('warning'); toast(T('Комната в текущей смене, удалить нельзя')); return; }
          if (await confirmDialog(T('Удалить') + ' ' + id + '?', T('Удалить'), true) && await run('removeCatalogRoom', { room: id })) { fx('drop'); entry.refresh(); }
        } }, h('b', { text: id }))))])];
    });
  }
  function suppliesScreen() {
    const entry = screen(T('Расходники'), () => {
      const list = HMStore.state.supplyCatalog;
      const input = h('input', { class: 'hm-input', placeholder: T('Добавить'), 'aria-label': T('Добавить') });
      return [group(...list.map(item => { const name = h('input', { class: 'hm-input inline', value: item.name, 'aria-label': item.id });
        return h('div', { class: 'hm-row-btn static' }, name,
          h('button', { type: 'button', class: 'hm-btn small', text: T('Сохранить'), onclick: async () => { if (await run('renameSupply', { id: item.id, name: name.value })) { fx('confirm'); entry.refresh(); } } }),
          h('button', { type: 'button', class: 'hm-btn small danger', text: T('Удалить'), onclick: async () => { if (await confirmDialog(T('Удалить') + ' ' + item.name + '?', T('Удалить'), true) && await run('removeSupply', { id: item.id })) { fx('drop'); entry.refresh(); } } })); })),
        h('div', { class: 'hm-editor' }, input, h('button', { type: 'button', class: 'hm-btn primary', text: T('Добавить'), onclick: async () => { if (await run('addSupply', { name: input.value })) { fx('confirm'); entry.refresh(); } } }))];
    });
  }

  // ---------- Test data ----------
  function demoState() {
    const now = Date.now(), C = HM.commands, people = [...I.cleaners()].sort(I.cmpPeople());
    let s = HM.emptyState(); s.rev = HMStore.state.rev; s.catalog = HMStore.state.catalog; s.supplyCatalog = HMStore.state.supplyCatalog; s.events = HMStore.state.events;
    const cat = HM.catalog(s);
    for (let no = 1; no <= 6; no++) {
      const zone = HM.preferredZone(no), rooms = cat.zones.find(z => z.id === zone).rooms.slice(0, 6);
      s = C.setCartZone(s, { cart: no, zone }, now) || s;
      if (people[no - 1]) s = C.setCartCleaner(s, { cart: no, cleanerId: people[no - 1].id }, now) || s;
      rooms.forEach((id, i) => {
        s = C.toggleRoom(s, { cart: no, room: id, category: HM.CATEGORIES[i % 5], dueHour: i % 5 === 0 ? 12 + (no % 3) * 2 : null }, now) || s;
        if (i % 3 === 1) s = C.advance(s, { room: id }, now) || s;
        if (i % 3 === 2) { s = C.advance(s, { room: id }, now) || s; s = C.advance(s, { room: id }, now) || s; }
      });
      s = C.setSupply(s, { cart: no, supply: 'bath_towel', count: 4 + no % 4 }, now) || s;
      s = C.setSupply(s, { cart: no, supply: 'sheet', count: 2 + no % 5 }, now) || s;
    }
    const first = cat.zones[0].rooms;
    s = C.setVip(s, { room: first[0], value: true }, now) || s;
    s = C.setVip(s, { room: cat.zones[1].rooms[2], value: true }, now) || s;
    s = C.schedule(s, { room: cat.zones[2].rooms[0], at: now + 3600000 }, now) || s;
    s = C.setRoomNote(s, { room: first[1], text: 'Demo note' }, now) || s;
    s = C.lock(s, null, now) || s;
    return s;
  }
  function testData() {
    return screen(T('Тестовые данные'), () => [group(h('button', { type: 'button', class: 'hm-row-btn', onclick: async () => {
      const busy = Object.keys(HMStore.state.selection.roomCarts).length > 0;
      if (busy && !(await confirmDialog(T('Заменить текущую смену демо-данными?'), T('Готово'), true))) return;
      const ids = Object.keys(HMStore.state.attachments), next = demoState();
      if (await HMStore.run(() => next, null, { remove: ids })) { fx('confirm'); toast(T('Сохранено')); I.render(); }
    } }, h('span', { text: T('Загрузить демо-смену') })))]);
  }

  // ---------- Developer ----------
  function developer() {
    return screen(T('Разработчик'), () => [
      group(toggleRow(T('Экспериментальные функции'), () => S().experimental, v => update(s => { s.experimental = v; if (!v && s.bg.kind === 'camera') s.bg.kind = 'matrix'; }), 'Camera background'),
        navRow(T('Стенд типографики'), typographyBench)),
      group(h('button', { type: 'button', class: 'hm-row-btn', onclick: exportBackup }, h('span', { text: T('Экспорт резервной копии') })),
        h('button', { type: 'button', class: 'hm-row-btn', onclick: importBackup }, h('span', { text: T('Импорт резервной копии') }))),
      h('p', { class: 'hm-hint pad', text: 'rev ' + HMStore.state.rev + ' · events ' + HMStore.state.events.length + ' · attachments ' + Object.keys(HMStore.state.attachments).length + ' · schema ' + HMStore.state.schemaVersion + ' · AI presets: not included (needs a separately agreed secure integration)' })
    ]);
  }
  function exportBackup() {
    const data = JSON.stringify({ kind: 'margaritaville-houseman-backup', schemaVersion: HM.SCHEMA_VERSION, exportedAt: new Date().toISOString(), shift: HMStore.state }, null, 1);
    const a = h('a', { href: URL.createObjectURL(new Blob([data], { type: 'application/json' })), download: 'margaritaville-backup-' + new Date().toISOString().slice(0, 10) + '.json' });
    document.body.append(a); a.click(); setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 1000); fx('confirm');
  }
  async function importBackup() {
    const f = await HMMedia.pickFile({ accept: 'application/json,.json' }); if (!f) return;
    let data; try { data = JSON.parse(await f.text()); } catch { data = null; }
    if (!data || data.kind !== 'margaritaville-houseman-backup' || !HM.validSnapshot(data.shift)) { toast(T('Файл не похож на резервную копию')); fx('warning'); return; }
    if (!(await confirmDialog(T('Заменить смену данными из файла? Медиа в копию не входят.'), T('Готово'), true))) return;
    const next = HM.migrate(data.shift);
    for (const r of Object.values(next.rooms)) r.attachments = []; for (const c of Object.values(next.carts)) c.attachments = []; next.attachments = {};
    const ids = Object.keys(HMStore.state.attachments);
    if (await HMStore.run(base => ({ ...next, rev: base.rev }), null, { remove: ids })) { fx('confirm'); I.render(); }
  }
  function whatsNew() {
    return screen(T('Что нового'), () => h('div', { class: 'hm-prose' },
      h('h3', { text: '2.0 · Margaritaville' }),
      h('ul', {}, ['Второй режим Margaritaville в той же PWA, переключатель в настройках.', 'Каталог 186 комнат, выбор смены по тележкам 1-100, категории дня.', 'Сводка со статусами, VIP, назначенным временем и автоматическим открытием.', 'Тележки, расходники, заметки, голос, фото и видео, история смены. Данные в IndexedDB на устройстве.', 'Фоны: Matrix Rain, сломанный телевизор, локальное видео, Brooklyn, камера с эффектами (эксперимент).'].map(t => h('li', { text: T(t) }))),
      h('h3', { text: '1.x · Runner' }), h('p', { text: 'Runner не изменился: лист, отметки, порядок и справочник сохранены.' })));
  }

  // ---------- Typography bench ----------
  const RANGES = { numSize: [36, 48, 1], numOffset: [-8, 8, 1], timeSize: [12, 18, 1], timeOffset: [-8, 8, 1] };
  function typographyBench() {
    const saved = () => { try { const p = JSON.parse(localStorage.getItem(I.TYPO_KEY) || 'null'); return p && p.schemaVersion === 1 ? p : null; } catch { return null; } };
    let draft = { ...HMCells.DEFAULT_TYPE, ...(saved()?.typography || {}) };
    const clampDraft = () => { for (const [k, [a, b]] of Object.entries(RANGES)) draft[k] = Math.max(a, Math.min(b, Math.round(draft[k]))); };
    let entry = null;
    const repaint = () => entry?.repaint();
    let previewEl = null, jsonEl = null, samplesRef = null;
    const drawPreview = () => {
      if (!previewEl) return; clampDraft();
      HMCells.grid(previewEl, samplesRef.map(x => x[0]), id => ({ ...samplesRef.find(x => x[0] === id)[1], aria: 'Sample ' + id }), { columns: S().columns, palette: S().palette, type: draft });
      if (jsonEl) jsonEl.textContent = JSON.stringify({ schemaVersion: 1, typography: draft }, null, 1);
    };
    entry = screen(T('Стенд типографики'), () => {
      clampDraft();
      const preview = h('div', { class: 'hm-grid bench-grid' });
      const samples = [['101', { kind: 'status', status: 'pending' }], ['142', { kind: 'status', status: 'open', time: '2:30p' }], ['261', { kind: 'status', status: 'ready' }], ['305', { kind: 'status', status: 'scheduled', time: '5p' }],
        ['330', { kind: 'status', status: 'inProgress' }], ['168', { kind: 'status', status: 'pending', vip: true, media: 2 }], ['270', { kind: 'status', status: 'ready', vip: true, time: '12p', category: 'DO' }], ['999', { kind: 'status', status: 'open', category: 'OOO', media: 1 }]];
      previewEl = preview; samplesRef = samples;
      setTimeout(() => { drawPreview(); preview.querySelectorAll('.hm-cell').forEach((c, i) => { if (i % 2 === 0) HMCells.pulse(c.dataset.room, 'select'); }); }, 0);
      const ctl = (key, label) => { const [a, b, st] = RANGES[key]; return sliderRow(label, a, b, st, () => draft[key], v => { draft[key] = v; drawPreview(); }, v => String(v)); };
      const weight = (key, label) => selectRow(label, [400, 500, 600, 700, 800, 900].map(w => [w, String(w)]), () => draft[key], v => { draft[key] = Number(v); drawPreview(); });
      const json = JSON.stringify({ schemaVersion: 1, typography: draft }, null, 1);
      return [preview, h('p', { class: 'hm-hint pad', text: T('Пресет не меняет рабочую типографику.') }),
        group(ctl('numSize', T('Номер') + ' · ' + T('Размер')), weight('numWeight', T('Номер') + ' · ' + T('Вес')), ctl('numOffset', T('Номер') + ' · ' + T('Смещение')),
          ctl('timeSize', T('Время') + ' · ' + T('Размер')), weight('timeWeight', T('Время') + ' · ' + T('Вес')), ctl('timeOffset', T('Время') + ' · ' + T('Смещение'))),
        (jsonEl = h('pre', { class: 'hm-json', text: json })),
        h('div', { class: 'hm-row-actions wrap' },
          h('button', { type: 'button', class: 'hm-btn primary', text: T('Сохранить'), onclick: () => { try { localStorage.setItem(I.TYPO_KEY, JSON.stringify({ schemaVersion: 1, typography: draft })); toast(T('Сохранено')); fx('confirm'); repaint(); } catch { toast(T('Ошибка сохранения')); } } }),
          h('button', { type: 'button', class: 'hm-btn', text: T('Копировать JSON'), onclick: async () => { try { await navigator.clipboard.writeText(JSON.stringify({ schemaVersion: 1, typography: draft }, null, 1)); toast(T('Скопировано')); fx('confirm'); } catch { toast('—'); } } }),
          h('button', { type: 'button', class: 'hm-btn', text: T('Сбросить редактор'), onclick: () => { draft = { ...HMCells.DEFAULT_TYPE }; fx('undo'); repaint(); } }),
          h('button', { type: 'button', class: 'hm-btn danger', text: T('Удалить пресет'), disabled: !saved(), onclick: async () => { if (await confirmDialog(T('Удалить сохранённый пресет?'), T('Удалить'), true)) { localStorage.removeItem(I.TYPO_KEY); fx('drop'); repaint(); } } }))];
    }, { live: false });
    return entry;
  }
  window.HMSettings = { open };
})();
