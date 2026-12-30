/// Часть наблюдателя: какой из списков, которые запросила страница, принадлежит видео на экране.
/// На странице их бывает много: прошлый ролик, реклама, соседние превью, отдельные качества.
const filmLists = r'''
  const lists = [], births = new WeakMap();
  const bare = (url) => url.split(/[?#]/)[0];
  const born = (video) => births.set(video, Date.now());

  const kindOf = (url, type) =>
    /mpegurl/i.test(type) || /\.m3u8?($|[?#&])/i.test(url) ? 'hls'
      : /dash\+xml/i.test(type) || /\.mpd($|[?#&])/i.test(url) ? 'dash' : null;
  const mayBeList = (url, type) => kindOf(url, type) || /^$|octet-stream|text\/plain|binary/i.test(type);

  const hlsLength = (text) => {
    if (!text.includes('#EXT-X-ENDLIST')) return 0;
    let sum = 0;
    for (const one of text.matchAll(/#EXTINF:\s*([\d.]+)/g)) sum += Number(one[1]) || 0;
    return sum;
  };
  const dashLength = (text) => {
    const at = /mediaPresentationDuration="P(?:([\d.]+)D)?T?(?:([\d.]+)H)?(?:([\d.]+)M)?(?:([\d.]+)S)?"/.exec(text);
    return at ? (at[1] || 0) * 86400 + (at[2] || 0) * 3600 + (at[3] || 0) * 60 + Number(at[4] || 0) : 0;
  };

  // Плеер спросил список кусков: это и есть настоящий адрес.
  const look = (address, start) => {
    const text = start.trimStart();
    const kind = text.startsWith('#EXTM3U') ? 'hls' : text.slice(0, 2000).includes('<MPD') ? 'dash' : null;
    if (!kind) return;
    const url = new URL(address, document.baseURI).href;
    if (!/^https?:/.test(url)) return;
    const isMain = kind === 'hls' && text.includes('#EXT-X-STREAM-INF'), kids = [];
    if (isMain) for (const line of text.split('\n')) {
      const name = line.startsWith('#') ? (/URI="([^"]+)"/.exec(line) || [])[1] : line.trim();
      if (name) try { kids.push(bare(new URL(name, url).href)); } catch (_) {}
    }
    const old = lists.findIndex((one) => one.url === url);
    if (old >= 0) lists.splice(old, 1);
    lists.push({
      url, kind, kids, whole: kind === 'dash' || isMain, at: Date.now(),
      length: isMain ? 0 : kind === 'hls' ? hlsLength(text) : dashLength(text),
    });
    if (lists.length > 60) lists.shift();
  };

  // Сначала узнаём по длине: она у видео и у его списка одна. Не вышло — по времени, когда видео началось.
  const listOf = (video) => {
    const long = video.duration, last = (fits) => lists.findLast(fits);
    if (long > 0 && long < Infinity) {
      const same = last((one) => one.length > 0 && Math.abs(one.length - long) < 1.5);
      if (same) return last((one) => one.kids.includes(bare(same.url))) || same;
    }
    const since = (births.get(video) || 0) - 5000, isFresh = (one) => one.at >= since;
    return last((one) => one.whole && isFresh(one)) || last(isFresh) || last((one) => one.whole) || last(() => true);
  };
''';
