/// Наблюдатель внутри каждой страницы и каждого вложенного плеера. Знает настоящий адрес видео, даже когда плеер
/// собирает его из кусков сам, и говорит, что видео раскрыли на весь экран. Один на iPhone и Android.
const filmWatcher = r'''
(() => {
  const road = window.axrFilm || (window.webkit && webkit.messageHandlers && webkit.messageHandlers.axrFilm);
  if (!road) return;
  const send = road.postMessage.bind(road), pack = JSON.stringify;
  const lists = [];
  let locked = false, lastFull = 0;

  const kindOf = (url, type) =>
    /mpegurl/i.test(type) || /\.m3u8?($|[?#&])/i.test(url) ? 'hls'
      : /dash\+xml/i.test(type) || /\.mpd($|[?#&])/i.test(url) ? 'dash' : null;

  // Плеер спросил список кусков: это и есть настоящий адрес. Главный список важнее списков отдельных качеств.
  const look = (address, type, start) => {
    const text = start.trimStart();
    const kind = text.startsWith('#EXTM3U') ? 'hls' : text.slice(0, 2000).includes('<MPD') ? 'dash' : null;
    if (!kind) return;
    const url = new URL(address, document.baseURI).href;
    if (!/^https?:/.test(url)) return;
    const old = lists.findIndex((one) => one.url === url);
    if (old >= 0) lists.splice(old, 1);
    lists.push({url, kind, whole: kind === 'dash' || text.includes('#EXT-X-STREAM-INF')});
    if (lists.length > 60) lists.shift();
  };
  const mayBeList = (url, type) => kindOf(url, type) || /^$|octet-stream|text\/plain|binary/i.test(type);

  const open = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function (method, address) {
    try {
      this.addEventListener('load', () => {
        try {
          const type = this.getResponseHeader('content-type') || '', back = this.response;
          if (!mayBeList(String(address), type)) return;
          if (typeof back === 'string') look(address, type, back.slice(0, 20000));
          else if (back instanceof ArrayBuffer) look(address, type, new TextDecoder().decode(back.slice(0, 20000)));
        } catch (_) {}
      }, {once: true});
    } catch (_) {}
    return open.apply(this, arguments);
  };
  const pull = window.fetch;
  if (pull) window.fetch = function (what) {
    const answer = pull.apply(this, arguments);
    answer.then((back) => {
      const address = what && what.url ? what.url : String(what), type = back.headers.get('content-type') || '';
      const size = Number(back.headers.get('content-length') || 0);
      // Куски самого видео не копируем: только то, что похоже на список.
      if (!kindOf(address, type) && !(mayBeList(address, type) && size > 0 && size < 300000)) return;
      back.clone().text().then((text) => look(address, type, text.slice(0, 20000))).catch(() => {});
    }).catch(() => {});
    return answer;
  };

  // Часть плееров прячет видео внутрь своих меток: наружу оттуда не видно ни его, ни его событий.
  const roots = [document];
  const attach = Element.prototype.attachShadow;
  if (attach) Element.prototype.attachShadow = function () {
    const root = attach.apply(this, arguments);
    try { roots.push(root); listen(root); } catch (_) {}
    return root;
  };
  const area = (one) => one.offsetWidth * one.offsetHeight;
  const all = () => roots.flatMap((root) => [...root.querySelectorAll('video')]).filter((one) => one.isConnected);
  const isInside = (one, place) => {
    for (; one; one = one.parentNode || one.host) if (one === place) return true;
    return false;
  };
  const pick = (place) => {
    const known = all(), near = place ? known.filter((one) => isInside(one, place)) : [];
    return (near.length ? near : known)
      .sort((a, b) => (b.currentTime > 0) - (a.currentTime > 0) || area(b) - area(a))[0];
  };

  const about = (video) => {
    const own = video.currentSrc || video.src || '', isOwn = /^https?:/.test(own);
    const mark = [...video.querySelectorAll('source')].find((one) => one.src === own);
    const known = lists.find((one) => one.url === own);
    const list = isOwn ? null : lists.findLast((one) => one.whole) || lists[lists.length - 1];
    return {
      url: isOwn ? own : list ? list.url : '',
      kind: isOwn ? (known && known.kind) || kindOf(own, (mark && mark.type) || '') || 'file' : list ? list.kind : '',
      pulled: !isOwn, at: video.currentTime || 0, live: video.duration === Infinity,
      locked: locked || !!video.mediaKeys || !!video.webkitKeys,
      page: location.href, title: document.title, agent: navigator.userAgent,
    };
  };
  const say = (what, video) => {
    try { send(pack({what, ...(video ? about(video) : {})})); } catch (_) {}
  };

  const full = (video) => {
    if (Date.now() - lastFull < 700) return;
    lastFull = Date.now();
    say('full', video);
  };
  const opened = () => {
    const one = document.fullscreenElement || document.webkitFullscreenElement;
    if (one) full(one.nodeName === 'IFRAME' ? null : pick(one));
  };
  const listen = (root) => {
    root.addEventListener('fullscreenchange', opened, true);
    root.addEventListener('webkitfullscreenchange', opened, true);
    root.addEventListener('webkitbeginfullscreen', (event) => full(event.target), true);
    root.addEventListener('encrypted', () => { locked = true; }, true);
    root.addEventListener('webkitneedkey', () => { locked = true; }, true);
    root.addEventListener('playing', (event) => {
      const video = event.target;
      // Немые ролики-украшения и мелкая реклама не в счёт.
      if (video.nodeName === 'VIDEO' && video.offsetWidth >= 160 && !(video.muted && video.loop)) say('seen', video);
    }, true);
  };
  listen(document);

  // Приложение спрашивает или просит замолчать. Вложенным страницам передаём дальше.
  addEventListener('message', (event) => {
    if (event.data !== 'axr-tell' && event.data !== 'axr-calm') return;
    event.stopImmediatePropagation();
    for (let place = 0; place < frames.length; place++) frames[place].postMessage(event.data, '*');
    if (event.data === 'axr-calm') {
      try { if (document.fullscreenElement) document.exitFullscreen(); } catch (_) {}
      for (const one of all()) {
        try { if (one.webkitDisplayingFullscreen) one.webkitExitFullscreen(); } catch (_) {}
        one.pause();
      }
    } else {
      const video = pick();
      if (video && video.currentTime > 0) say('told', video);
    }
  }, true);
})();
''';
