/// Часть наблюдателя: видео, которое сейчас идёт на телевизоре. На странице оно немое и повторяет за телевизором,
/// а то, что человек делает с ним здесь (пауза, перемотка, выход из полного экрана), уходит на телевизор.
const filmMirror = r'''
  let tied = null, asked = null, quietTill = 0;
  const now = () => Date.now();
  const isLive = (video) => !(video.duration < Infinity);

  const tie = ({video, mark, muted}) => {
    tied = {video, mark, src: video.currentSrc, muted, plays: null, pressed: 0, moved: 0, own: -1, fixed: 0,
      ran: !video.paused, shown: false, at: video.currentTime, heard: now()};
    video.muted = true;
  };
  const untie = (at) => {
    const old = tied;
    tied = null;
    if (!old) {
      if (asked && at !== -1) asked.video.muted = asked.muted;
      return;
    }
    const video = old.video;
    if (video.currentSrc === old.src && at >= 0 && !isLive(video) && Math.abs(video.currentTime - at) > 1.5) {
      try { video.currentTime = at; } catch (_) {}
    }
    video.muted = old.muted;
    // До телевизора не дошло: здесь всё идёт дальше как шло.
    if (old.ran && !old.shown && video.paused) Promise.resolve(video.play()).catch(() => {});
  };
  const placeOnTv = () => tied.at + (tied.plays ? (now() - tied.heard) / 1000 : 0);

  // Что телевизор делает сейчас. Только что нажатое человеком старый ответ не перебивает.
  const follow = (news) => {
    if (!tied) return;
    const {video} = tied;
    if (!video.muted) video.muted = true;
    tied.shown = tied.shown || news.plays;
    tied.at = news.at;
    tied.heard = now();
    if (now() - tied.pressed > 3000 || news.plays === !video.paused) {
      tied.plays = news.plays;
      if (news.plays && video.paused && !video.ended) Promise.resolve(video.play()).catch(() => {});
      if (!news.plays && !video.paused) video.pause();
    }
    const gap = Math.abs(video.currentTime - news.at);
    if (isLive(video) || video.seeking || video.readyState < 3 || gap < 2) return;
    if (now() - tied.moved < 4000 || now() - tied.fixed < 6000) return;
    tied.fixed = now();
    tied.own = news.at + (news.plays ? 0.3 : 0);
    video.currentTime = tied.own;
  };

  const press = (what, video) => {
    if (!tied || tied.video !== video || document.hidden) return;
    if (what === 'pause' && (video.ended || video.seeking || video.currentSrc !== tied.src)) return;
    if (tied.plays === null || tied.plays === (what === 'play')) return;
    tied.plays = what === 'play';
    tied.pressed = now();
    say(what, video);
  };
  const watchTied = (root) => {
    root.addEventListener('pause', (event) => press('pause', event.target), true);
    root.addEventListener('play', (event) => {
      if (!tied && now() < quietTill && event.target.nodeName === 'VIDEO') event.target.pause();
      press('play', event.target);
    }, true);
    root.addEventListener('seeking', ({target}) => {
      if (tied && tied.video === target && Math.abs(target.currentTime - tied.own) > 1) tied.moved = now();
    }, true);
    root.addEventListener('seeked', ({target}) => {
      if (!tied || tied.video !== target || document.hidden) return;
      // Плеер сайта и сам подталкивает видео на доли секунды: телевизор из-за этого дёргаться не должен.
      const isOwn = Math.abs(target.currentTime - tied.own) <= 1 || Math.abs(target.currentTime - placeOnTv()) < 3;
      tied.own = -1;
      if (!isOwn && target.currentSrc === tied.src) say('seek', target);
    }, true);
    root.addEventListener('volumechange', ({target}) => {
      if (tied && tied.video === target && !target.muted) target.muted = true;
    }, true);
    root.addEventListener('loadstart', ({target}) => {
      if (target.nodeName !== 'VIDEO') return;
      born(target);
      // В том же плеере открывается другое видео: на телевизоре прежнее ждёт, пока оно начнётся.
      if (tied && tied.video === target && target.currentSrc !== tied.src) say('swap', target);
    }, true);
  };

  // На телевизоре одно, а здесь заиграло другое: показываем то, что смотрит человек.
  const isNext = (video) => {
    if (!tied) return false;
    if (tied.video === video) return video.currentSrc !== tied.src;
    const place = fullPlace();
    return !!place && isInside(video, place);
  };

  const obey = (word) => {
    const space = word.indexOf(':'), news = space < 0 ? {} : JSON.parse(word.slice(space + 1));
    if (word.startsWith('tie:')) {
      if (tied && tied.mark !== news.mark) untie(-1);
      if (!tied && asked && asked.mark === news.mark) tie(asked);
      return follow(news);
    }
    if (word.startsWith('free:')) return untie(news.at);
    if (word === 'calm') {
      quietTill = now() + 1500;
      try { if (document.fullscreenElement) document.exitFullscreen(); } catch (_) {}
      for (const one of all()) {
        try { if (one.webkitDisplayingFullscreen) one.webkitExitFullscreen(); } catch (_) {}
        one.pause();
      }
    }
    if (word === 'tell') {
      const video = pick();
      if (video && video.currentTime > 0) say('told', video);
    }
  };
''';
