// Local media capture for Margaritaville. Nothing leaves the device.
// Audio: MediaRecorder in a format the browser supports (audio/mp4 on Safari,
// audio/webm on Chrome) plus optional live speech recognition. Photo and video:
// the system camera or library through a file input. Cancel returns null, so
// no empty attachment is ever created.
const HMMedia = (() => {
  const SpeechRec = window.SpeechRecognition || window.webkitSpeechRecognition;
  const audioType = () => {
    if (!window.MediaRecorder) return null;
    for (const t of ['audio/mp4', 'audio/webm;codecs=opus', 'audio/webm', 'audio/ogg']) if (MediaRecorder.isTypeSupported?.(t)) return t;
    return '';
  };
  const canRecord = () => !!(navigator.mediaDevices?.getUserMedia && window.MediaRecorder);
  async function recordAudio({ lang = 'ru-RU', onTranscript } = {}) {
    if (!canRecord()) throw Object.assign(new Error('Recording is not supported'), { code: 'unsupported' });
    const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
    const type = audioType();
    const rec = new MediaRecorder(stream, type ? { mimeType: type } : undefined);
    const chunks = [];
    rec.ondataavailable = e => { if (e.data && e.data.size) chunks.push(e.data); };
    let transcript = '', interim = '', recognition = null;
    if (SpeechRec) {
      try {
        recognition = new SpeechRec();
        recognition.lang = lang; recognition.continuous = true; recognition.interimResults = true;
        recognition.onresult = e => {
          interim = '';
          for (let i = e.resultIndex; i < e.results.length; i++) {
            const r = e.results[i];
            if (r.isFinal) transcript += (transcript ? ' ' : '') + r[0].transcript.trim(); else interim += r[0].transcript;
          }
          onTranscript?.((transcript + ' ' + interim).trim());
        };
        recognition.onerror = () => {};
        recognition.start();
      } catch { recognition = null; }
    }
    rec.start(250);
    const started = Date.now();
    const finish = () => new Promise(resolve => {
      rec.onstop = () => {
        stream.getTracks().forEach(t => t.stop());
        try { recognition?.stop(); } catch {}
        const blob = new Blob(chunks, { type: rec.mimeType || type || 'audio/webm' });
        resolve(blob.size ? { blob, mime: blob.type, transcript: (transcript + ' ' + interim).trim(), duration: Date.now() - started } : null);
      };
      try { rec.stop(); } catch { resolve(null); }
    });
    return {
      stop: finish,
      cancel() { try { rec.onstop = null; rec.stop(); } catch {} stream.getTracks().forEach(t => t.stop()); try { recognition?.abort(); } catch {} },
      get recognition() { return !!recognition; }
    };
  }
  // System capture or library. Resolves the File, or null when cancelled.
  function pickFile({ accept = 'image/*,video/*', capture = null, multiple = false } = {}) {
    return new Promise(resolve => {
      const input = document.createElement('input');
      input.type = 'file'; input.accept = accept; input.multiple = multiple;
      if (capture) input.setAttribute('capture', capture);
      input.style.cssText = 'position:fixed;left:-1000px;top:0;opacity:0';
      let settled = false;
      const finish = value => { if (settled) return; settled = true; window.removeEventListener('focus', onFocus); setTimeout(() => input.remove(), 0); resolve(value); };
      input.addEventListener('change', () => finish(input.files?.length ? (multiple ? [...input.files] : input.files[0]) : null));
      input.addEventListener('cancel', () => finish(null));
      // Fallback for browsers without the cancel event: focus returns without a file.
      const onFocus = () => setTimeout(() => { if (!input.files?.length) finish(null); }, 1200);
      setTimeout(() => window.addEventListener('focus', onFocus, { once: true }), 300);
      document.body.append(input);
      input.click();
    });
  }
  const kindOf = file => file?.type?.startsWith('video/') ? 'video' : file?.type?.startsWith('audio/') ? 'audio' : 'photo';
  const urls = new Map();
  function objectURL(key, blob) {
    if (urls.has(key)) return urls.get(key);
    const url = URL.createObjectURL(blob); urls.set(key, url); return url;
  }
  function revoke(key) { const u = urls.get(key); if (u) { URL.revokeObjectURL(u); urls.delete(key); } }
  return { recordAudio, pickFile, kindOf, objectURL, revoke, canRecord, get speech() { return !!SpeechRec; } };
})();
