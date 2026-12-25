// Проверка эффектов без телефона: те же файлы рисунка, что и в приложении, играет обычный браузер.
export const canvas = document.querySelector('canvas');
export const gl = canvas.getContext('webgl2', {antialias: false, preserveDrawingBuffer: true});
gl.getExtension('EXT_color_buffer_float');
const folder = '/android/app/src/main/assets/effects/';

async function read(name) {
  const text = await (await fetch(folder + name, {cache: 'no-store'})).text();
  const parts = await Promise.all(text.split('\n').map(line => line.startsWith('#include ') ? read(line.slice(9).trim()) : line));
  return parts.join('\n');
}

export async function program(vertex, fragment, {defines = '', outputs} = {}) {
  const id = gl.createProgram();
  for (const [type, name] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
    const shader = gl.createShader(type), source = '#version 300 es\n' + defines + await read(name);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
      const log = gl.getShaderInfoLog(shader), line = +(/0:(\d+)/.exec(log) ?? [])[1];
      throw Error(`${name}: ${log} >> ${source.split('\n')[line - 1]}`);
    }
    gl.attachShader(id, shader);
  }
  if (outputs) gl.transformFeedbackVaryings(id, outputs, gl.INTERLEAVED_ATTRIBS);
  gl.linkProgram(id);
  if (!gl.getProgramParameter(id, gl.LINK_STATUS)) throw Error(`${vertex}+${fragment}: ${gl.getProgramInfoLog(id)}`);
  const places = {}, place = name => places[name] ??= gl.getUniformLocation(id, name);
  return {
    use(values = {}, textures = {}) {
      gl.useProgram(id);
      for (const [name, value] of Object.entries(values)) {
        const list = [value].flat(), size = list.length > 4 ? 4 : list.length;
        gl[`uniform${size}fv`](place(name), list);
      }
      Object.entries(textures).forEach(([name, texture], unit) => {
        gl.activeTexture(gl.TEXTURE0 + unit);
        gl.bindTexture(gl.TEXTURE_2D, texture.id ?? texture);
        gl.uniform1i(place(name), unit);
      });
    },
    ints(values) { for (const [name, value] of Object.entries(values)) gl.uniform1i(place(name), value); },
  };
}

const formats = {R16F: ['RED', 'HALF_FLOAT'], RG16F: ['RG', 'HALF_FLOAT'], RGBA32F: ['RGBA', 'FLOAT'], R32F: ['RED', 'FLOAT'], RG32F: ['RG', 'FLOAT'], R8: ['RED', 'UNSIGNED_BYTE']};
export function target(format, width, height, {mips = false, data = null} = {}) {
  const id = gl.createTexture(), exact = format.endsWith('32F'), [part, type] = formats[format];
  gl.bindTexture(gl.TEXTURE_2D, id);
  gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl[format], width, height, 0, gl[part], gl[type], data);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, exact ? gl.NEAREST : mips ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, exact ? gl.NEAREST : gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  let frame;
  return {
    id, width, height,
    fill(data) { gl.bindTexture(gl.TEXTURE_2D, id); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, width, height, gl[part], gl[type], data); },
    draw() {
      if (!frame) {
        frame = gl.createFramebuffer();
        gl.bindFramebuffer(gl.FRAMEBUFFER, frame);
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, id, 0);
      }
      gl.bindFramebuffer(gl.FRAMEBUFFER, frame);
      gl.viewport(0, 0, width, height);
    },
    shrink() { gl.bindTexture(gl.TEXTURE_2D, id); gl.generateMipmap(gl.TEXTURE_2D); },
  };
}
export function screen() { gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, canvas.width, canvas.height); }
export function whole() { gl.drawArrays(gl.TRIANGLES, 0, 3); }
export function blend(mode) {
  if (!mode) return gl.disable(gl.BLEND);
  gl.enable(gl.BLEND);
  gl.blendFunc(gl.ONE, mode === 'over' ? gl.ONE_MINUS_SRC_ALPHA : gl.ONE);
}
