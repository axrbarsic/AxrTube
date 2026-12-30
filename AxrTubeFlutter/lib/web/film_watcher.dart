import 'film_lists.dart';
import 'film_mirror.dart';

/// Наблюдатель внутри каждой страницы и каждого вложенного плеера. Знает настоящий адрес видео, даже когда плеер
/// собирает его из кусков сам, говорит, что видео раскрыли на весь экран, и держит его вровень с телевизором.
/// Один на iPhone и Android.
const filmWatcher =
    r'''
(() => {
  const road = window.axrFilm || (window.webkit && webkit.messageHandlers && webkit.messageHandlers.axrFilm);
  if (!road) return;
  const send = road.postMessage.bind(road), pack = JSON.stringify;
  let locked = false, lastFull = 0;
'''
    '$filmLists$_media$filmMirror$_ears})();';

const _media = r'''
  const open = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function (method, address) {
    try {
      this.addEventListener('load', () => {
        try {
          const type = this.getResponseHeader('content-type') || '', back = this.response;
          if (!mayBeList(String(address), type)) return;
          if (typeof back === 'string') look(address, back);
          else if (back instanceof ArrayBuffer && back.byteLength < 3e6) {
            const start = new TextDecoder().decode(back.slice(0, 3000));
            if (/#EXTM3U|<MPD/.test(start)) look(address, new TextDecoder().decode(back));
          }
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
      back.clone().text().then((text) => look(address, text)).catch(() => {});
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
  // То, что играет сейчас, важнее того, что смотрели раньше.
  const rank = (one) => (one.paused ? 0 : one.muted && one.loop ? 1 : 4) + (one.currentTime > 0 ? 2 : 0);
  const pick = (place) => {
    const known = all(), near = place ? known.filter((one) => isInside(one, place)) : [];
    return (near.length ? near : known).sort((a, b) => rank(b) - rank(a) || area(b) - area(a))[0];
  };
  const fullPlace = () => document.fullscreenElement || document.webkitFullscreenElement
    || all().find((one) => one.webkitDisplayingFullscreen);

  const about = (video) => {
    const own = video.currentSrc || video.src || '', isOwn = /^https?:/.test(own);
    const mark = [...video.querySelectorAll('source')].find((one) => one.src === own);
    const known = lists.find((one) => one.url === own), list = isOwn ? null : listOf(video);
    return {
      url: isOwn ? own : list ? list.url : '',
      kind: isOwn ? (known && known.kind) || kindOf(own, (mark && mark.type) || '') || 'file' : list ? list.kind : '',
      pulled: !isOwn, at: video.currentTime || 0, live: video.duration === Infinity,
      locked: locked || !!video.mediaKeys || !!video.webkitKeys,
      page: location.href, title: document.title, agent: navigator.userAgent,
    };
  };
  const say = (what, video) => {
    try {
      const isOffer = what === 'full' || what === 'told';
      if (isOffer && video) asked = {video, mark: Math.random().toString(36).slice(2), muted: video.muted};
      const mark = isOffer ? video && asked.mark : tied && tied.mark;
      send(pack({what, mark: mark || '', ...(video ? about(video) : {})}));
    } catch (_) {}
  };
''';

const _ears = r'''
  const full = (video) => {
    if (Date.now() - lastFull < 700 || tied && tied.video === video && video.currentSrc === tied.src) return;
    lastFull = Date.now();
    say('full', video);
  };
  const turned = () => {
    const one = document.fullscreenElement || document.webkitFullscreenElement;
    if (one) full(one.nodeName === 'IFRAME' ? null : pick(one));
    else if (tied) say('small', tied.video);
  };
  const listen = (root) => {
    root.addEventListener('fullscreenchange', turned, true);
    root.addEventListener('webkitfullscreenchange', turned, true);
    root.addEventListener('webkitbeginfullscreen', (event) => full(event.target), true);
    root.addEventListener('webkitendfullscreen', () => { if (tied) say('small', tied.video); }, true);
    root.addEventListener('encrypted', () => { locked = true; }, true);
    root.addEventListener('webkitneedkey', () => { locked = true; }, true);
    root.addEventListener('playing', (event) => {
      const video = event.target;
      // Немые ролики-украшения и мелкая реклама не в счёт.
      if (video.nodeName !== 'VIDEO' || video.offsetWidth < 160 || video.muted && video.loop) return;
      if (!isNext(video)) return say('seen', video);
      // Пока телевизор переключается, здесь тихо: иначе оба заговорили бы вместе.
      const muted = tied.muted;
      untie(-1);
      say('full', video);
      asked.muted = muted;
      video.muted = true;
    }, true);
    watchTied(root);
  };
  listen(document);

  // Приложение спрашивает или рассказывает о телевизоре. Вложенным страницам передаём дальше.
  addEventListener('message', (event) => {
    if (typeof event.data !== 'string' || !event.data.startsWith('axr-')) return;
    event.stopImmediatePropagation();
    for (let place = 0; place < frames.length; place++) frames[place].postMessage(event.data, '*');
    try { obey(event.data.slice(4)); } catch (_) {}
  }, true);
''';
