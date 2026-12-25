import {gl, canvas, program, target, screen, whole, blend} from './gl.js';

// Виды стенограммы. Чёткость тройная, как на телефоне: размеры текста в точках экрана.
const scale = 3, share = (step, settle) => 1 - Math.exp(-step / settle);
const said = ('Маяк стоит на краю скалы уже двести лет, и каждую ночь смотритель поднимается по лестнице. Он знает каждую ступень на ощупь, '
  + 'потому что свет внизу давно не горит. Однажды зимой пришла волна, которая накрыла весь остров, но огонь наверху не погас. '
  + 'С тех пор моряки рассказывают, что маяк отвечает на голос, если говорить с ним спокойно и долго.').split(' ');
const area = () => [canvas.width / scale, canvas.height / scale];

function sheet(width, height) {
  const page = new OffscreenCanvas(width, height), pen = page.getContext('2d', {willReadFrequently: true});
  pen.fillStyle = '#fff';
  const alpha = () => { const all = pen.getImageData(0, 0, width, height).data; return Uint8Array.from({length: width * height}, (_, i) => all[i * 4 + 3]); };
  return {pen, alpha};
}
const letters = (pen, size, weight) => { pen.font = `${weight} ${size}px Roboto, ui-rounded, sans-serif`; };

// Строки слов: место каждого и общая высота.
function rows(list, size, width, side, pitch) {
  const {pen} = sheet(1, 1), space = size * 0.27, places = [];
  letters(pen, size, 600);
  let x = side, y = 0;
  for (const word of list) {
    const wide = pen.measureText(word).width;
    if (x > side && x + wide > width - side) { x = side; y += pitch; }
    places.push([x, y, wide, pitch]);
    x += wide + space;
  }
  return {places, height: y + pitch};
}

export async function jelly() {
  const [w, h] = area(), isStage = h > 500, font = isStage ? 35 : 25, rowsOf = isStage ? 45 : 19, plume = isStage ? 2.6 : 1, pitch = Math.round(font * 1.48);
  const [smoke, paint] = await Promise.all([program('screen.vert', 'sheet_smoke.frag'), program('sheet_point.vert', 'sheet_color.frag')]);
  const {places, height} = rows([...said, ...said, ...said], font, w, 18, pitch), {pen, alpha} = sheet(w * scale, Math.ceil(height * scale));
  pen.scale(scale, scale);
  letters(pen, font, 600);
  places.forEach(([x, y], i) => pen.fillText([...said, ...said, ...said][i], x, y + pitch * 0.72));
  const page = target('R8', w * scale, Math.ceil(height * scale), {data: alpha()}), nodes = target('RGBA32F', 27, rowsOf);
  const wide = Math.round(w * (isStage ? 0.6 : 1)), high = Math.round(h * (isStage ? 0.6 : 1)), air = [0, 1].map(() => target('RG16F', wide, high));
  return (sound, colors) => {
    const at = places[Math.min(20 + Math.floor(sound.time * 3), places.length - 1)], scroll = at[1] + at[3] / 2 - h * 0.54, t = sound.time;
    // Пружины проверяются отдельно, здесь вместо них готовая волна.
    nodes.fill(Float32Array.from({length: 27 * rowsOf * 4}, (_, i) => {
      const x = (i >> 2) % 27, y = Math.floor((i >> 2) / 27), wave = Math.sin(Math.hypot(x - 13, y - rowsOf / 2) * 0.9 - t * 9) * sound.level;
      return [wave * 4, wave * 3, wave * 26, 0][i % 4];
    }));
    const values = {'s.colors': colors, 's.plate': [at[0], at[1] - scroll, at[2], at[3]], 's.size': [w, h], 's.page': [w, height], 's.time': t, 's.scroll': scroll,
      's.level': sound.level, 's.hit': sound.hit, 's.glow': 1, 's.flow': sound.step, 's.plume': plume, 's.grab': 0};
    air[1].draw();
    smoke.use(values, {before: air[0], page, nodes});
    whole();
    air.reverse();
    screen();
    paint.use(values, {nodes, page, air: air[0]});
    paint.ints({rows: rowsOf});
    gl.drawArrays(gl.TRIANGLES, 0, 26 * (rowsOf - 1) * 6);
  };
}

export async function sea() {
  const [w, h] = area(), isStage = h > 500, count = 56000, horizon = h * (isStage ? 0.6 : 0.66), deck = h * (isStage ? 0.085 : 0.13), away = Math.max(w * 1.15, h * 0.75);
  const [fly, sky, water, dots, tone] = await Promise.all([program('sea_fly.vert', 'none.frag', {outputs: ['at_now', 'speed_now']}), program('sea_sky.vert', 'light.frag'),
    program('sea_water.vert', 'dot.frag'), program('sea_spark.vert', 'sea_streak.frag'), program('screen.vert', 'sea_tone.frag')]);
  const words = said.slice(0, 9), font = isStage ? 46 : 26, pitch = font * 1.22, {places, height} = rows(words, font, w, 22, pitch), bottom = -deck + 12 + Math.max(horizon - 14 - height, 0) * 0.42;
  const homes = [], centers = [];
  words.forEach((word, index) => {
    const {pen, alpha} = sheet(Math.round(w * 2), Math.round(height * 2)), [x, y, wide] = places[index], ink = [];
    pen.scale(2, 2);
    letters(pen, font, 700);
    pen.fillText(word, x, y + pitch * 0.72);
    alpha().forEach((value, at) => { if (value > 100) ink.push([(at % Math.round(w * 2)) / 2 - w / 2, bottom + height - Math.floor(at / Math.round(w * 2)) / 2]); });
    for (let i = 0; i < count / words.length; i++) homes.push(...ink[Math.floor(Math.random() * ink.length)], (Math.random() - 0.5) * font * 0.24, index);
    centers.push(x + wide / 2 - w / 2, bottom + height - y - pitch * 0.72 + font * 0.3, 0, 0);
  });
  while (homes.length < count * 4) homes.push(...homes.slice(0, count * 4 - homes.length));
  const buffer = data => { const id = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, id); gl.bufferData(gl.ARRAY_BUFFER, data, gl.DYNAMIC_COPY); return id; };
  const asleep = Float32Array.from({length: count * 8}, (_, i) => [Math.random() * 520 - 260, -4000, Math.random() * 420 - 120, 0, 0, 0, 0, 0][i % 8]);
  const motes = [buffer(asleep), buffer(asleep)], text = buffer(Float32Array.from(homes).subarray(0, count * 4));
  const history = target('R32F', 24, 40), wave = target('R32F', 128, 1), scene = target('R16F', canvas.width, canvas.height, {mips: true});
  const feed = (id, slot, offset, stride) => { gl.bindBuffer(gl.ARRAY_BUFFER, id); gl.enableVertexAttribArray(slot); gl.vertexAttribPointer(slot, 4, gl.FLOAT, false, stride, offset); };
  const rest = () => [0, 1, 2].forEach(slot => gl.disableVertexAttribArray(slot));
  return (sound, colors) => {
    history.fill(sound.history);
    wave.fill(sound.waves.subarray(0, 128));
    const t = sound.time, values = {'s.colors': colors, 's.touch': [0, 0, 0], 's.window': [w, h], 's.time': t, 's.dt': sound.step, 's.level': sound.level, 's.hit': sound.hit,
      's.energy': sound.energy, 's.shift': sound.shift, 's.yaw': 0.2 * Math.sin(t * 0.5), 's.roll': 0.04 * Math.sin(t * 0.5), 's.bob': 0, 's.horizon': horizon, 's.deck': deck,
      's.away': away, 's.spark': isStage ? 1.9 : 1.25, 's.flight': t * deck, 's.thick': font * 0.24, scale, edge: 0.35};
    // Фраза собирается с полусекунды и рассыпается на третьей.
    fly.use({...values, 'flock.age': t - 0.3, 'flock.fallen': t > 3 ? t - 3 : -1, 'flock.word': Math.min(t * 3 - 3, words.length)}, {history, wave});
    fly.use({centers}, {history, wave});
    fly.ints({words: words.length});
    feed(motes[0], 0, 0, 32); feed(motes[0], 1, 16, 32); feed(text, 2, 0, 16);
    gl.bindBuffer(gl.ARRAY_BUFFER, null);
    gl.enable(gl.RASTERIZER_DISCARD);
    gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, motes[1]);
    gl.beginTransformFeedback(gl.POINTS);
    gl.drawArrays(gl.POINTS, 0, count);
    gl.endTransformFeedback();
    gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, null);
    gl.disable(gl.RASTERIZER_DISCARD);
    motes.reverse();
    rest();
    scene.draw();
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT);
    blend('add');
    sky.use(values);
    gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 50, 20);
    water.use(values, {history});
    gl.drawArrays(gl.POINTS, 0, 150 * 120);
    dots.use(values, {history});
    feed(motes[0], 0, 0, 32); feed(motes[0], 1, 16, 32);
    gl.drawArraysInstanced(gl.POINTS, 0, count, 2);
    rest();
    blend();
    scene.shrink();
    screen();
    tone.use(values, {scene});
    whole();
  };
}

export async function wall() {
  const [w, h] = area(), [light, plate, ink] = await Promise.all([program('wall_back.vert', 'wall_light.frag'), program('wall_plate.vert', 'wall_glow.frag'), program('wall_letter.vert', 'wall_ink.frag')]);
  const font = 34, {places, height} = rows(said, font, w, 8, font), atlas = 2048, size = font * scale, {pen, alpha} = sheet(atlas, atlas), spots = [];
  letters(pen, size, 700);
  let x = 6, y = 6;
  for (const word of said) {
    const wide = Math.ceil(pen.measureText(word).width), tall = Math.ceil(size * 1.24);
    if (x + wide + 6 > atlas) { x = 6; y += tall + 6; }
    pen.fillText(word, x, y + size * 0.96);
    spots.push([x, y, wide, tall].map(v => v / atlas));
    x += wide + 6;
  }
  const page = target('R8', atlas, atlas, {data: alpha()}), cells = gl.createBuffer(), stretch = h / height;
  return (sound, colors) => {
    const now = Math.floor(sound.time * 3) % said.length, list = places.flatMap(([x, y, wide, tall], i) =>
      [x, y * stretch, wide, tall * stretch, ...spots[i], i === now ? 1 : 0, i < now ? 1 : 0, 0, font]);
    const [cx, cy, cw, ch] = places[now], values = {'s.colors': colors, 's.light': [cx + cw / 2, (cy + ch / 2) * stretch, Math.min(w, h) * 0.4, 0], 's.size': [w, h],
      's.time': sound.time, 's.level': sound.level, 's.hit': sound.hit, 's.glow': 1};
    screen();
    light.use(values);
    whole();
    blend('over');
    gl.bindBuffer(gl.ARRAY_BUFFER, cells);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(list), gl.DYNAMIC_DRAW);
    [0, 1, 2].forEach(slot => { gl.enableVertexAttribArray(slot); gl.vertexAttribPointer(slot, 4, gl.FLOAT, false, 48, slot * 16); gl.vertexAttribDivisor(slot, 1); });
    for (const tool of [plate, ink]) { tool.use(values, {page}); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, said.length); }
    [0, 1, 2].forEach(slot => { gl.vertexAttribDivisor(slot, 0); gl.disableVertexAttribArray(slot); });
    blend();
  };
}
