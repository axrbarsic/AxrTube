import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../account/account.dart';
import '../account/device_sign_in.dart';
import '../account/profile.dart';
import '../channel/channels.dart';
import '../channel/followed.dart';
import '../cinema/cinema.dart';
import '../cinema/cinema_file.dart';
import '../cinema/cinema_link.dart';
import '../cinema/open_film.dart';
import '../core/calm.dart';
import '../core/device.dart';
import '../core/saved_map.dart';
import '../downloads/fresh_sounds.dart';
import '../downloads/heard.dart';
import '../downloads/saves.dart';
import '../downloads/sound_library.dart';
import '../downloads/track_pull.dart';
import '../downloads/warnings.dart';
import '../feed/feed_shelf.dart';
import '../feed/feeds.dart';
import '../feed/news.dart';
import '../feed/news_check.dart';
import '../feed/visibility.dart';
import '../iphone/iphone_films.dart';
import '../journal/app_watch.dart';
import '../journal/journal.dart';
import '../journal/metered_client.dart';
import '../look/picture_store.dart';
import '../look/toast.dart';
import '../mac/mac_cinema.dart';
import '../mac/mac_link.dart';
import '../mac/mac_services.dart';
import '../neighbours/beacon.dart';
import '../neighbours/neighbourhood.dart';
import '../player/background_pause.dart';
import '../player/kept_streams.dart';
import '../player/next_ahead.dart';
import '../player/playback.dart';
import '../player/playback_stats.dart';
import '../player/player.dart';
import '../player/receiver.dart';
import '../player/sponsors.dart';
import '../player/stream_store.dart';
import '../rss/rss_feeds.dart';
import '../sense/sense.dart';
import '../settings/settings.dart';
import '../torrents/film_shop.dart';
import '../torrents/pulse_watch.dart';
import '../torrents/phone_torrents.dart';
import '../torrents/torrents.dart';
import '../tv/start_tv_films.dart';
import '../tv/tv_films.dart';
import '../transcript/phone_translator.dart';
import '../transcript/transcripts.dart';
import '../tv/tv_air.dart';
import '../tv/tv_finder.dart';
import '../tv/tv_host.dart';
import '../tv/tv_link.dart';
import '../tv/tv_player.dart';
import '../watch/comments.dart';
import '../watch/watch_page.dart';
import '../watch/recent.dart';
import '../watch/watch_reports.dart';
import '../watch/watch_time.dart';
import '../youtube/innertube.dart';
import '../youtube/source_resolver.dart';
import 'pages.dart';

/// Всё, из чего собрано приложение. Экраны берут отсюда готовые части.
class Services {
  Services({
    required Device device,
    required Player player,
    required http.Client client,
    required Directory folder,
    StreamStore streams = const SystemStreams(),
    CinemaLink cinemaLink = const SystemCinemaLink(),
    bool isApart = false,
  }) : this._(device, player, MeteredClient(client), folder, streams, Calm(onFail: _notDone), cinemaLink, isApart);

  Services._(
    this.device,
    Player player,
    MeteredClient client,
    Directory folder,
    this.streams,
    this.calm,
    CinemaLink cinemaLink,
    bool isApart,
  ) : memory = SavedMap(File('${folder.path}/settings.json'), calm: calm),
      account = Account(DeviceSignIn(client), device) {
    SavedMap file(String name) => SavedMap(File('${folder.path}/$name.json'), calm: calm);
    tube = InnerTube(client, token: account.token, networkName: device.network, isApart: isApart);
    final resolver = SourceResolver(tube, client);
    settings = Settings(memory);
    pictures = PictureStore(Directory('${folder.path}/pictures'), client);
    feeds = Feeds(tube);
    shelf = FeedShelf(Directory('${folder.path}/feeds'), isSignedIn: () => account.isSignedIn);
    transcripts = Transcripts(
      tube,
      saved: (id) => library[id],
      folder: Directory('${folder.path}/transcripts'),
      memory: memory,
      translate: Platform.isIOS ? PhoneTranslator.translate : null,
    );
    channels = Channels(tube);
    profile = Profile(account, tube, memory);
    rss = RssFeeds(client, file('rss'));
    watchPages = WatchPages(tube);
    comments = Comments(tube);
    avatars = Avatars(channels, file('avatars'));
    followed = Followed(channels, account, file('channels'));
    news = SubscriptionNews(file('news'));
    library = SoundLibrary(
      Directory('${folder.path}/sounds'),
      device,
      client,
      // Для офлайна берём самый лёгкий звук: он быстрее качается и меньше занимает.
      (id) => resolver.resolve(id, audioOnly: true, lightest: true, forSaving: true),
      textOf: transcripts.textOf,
      // На телефоне закачка живёт в своём потоке.
      pull: isApart ? TrackPull.apart((bytes) => client.onBytes?.call(bytes), calm) : null,
      calm: calm,
    );
    library
      ..filmSide = (() => settings.filmSide)
      ..filmsNeedWifi = (() => settings.filmsNeedWifi);
    saves = Saves(feeds, library, account, memory, toasts)
      ..wantsPicture = () async => !settings.isSoundOnly(isMetered: !await device.isUnmetered());
    tv = TvPlayer(player);
    cinema = Cinema(cinemaLink, file('cinema'), hash: device.sha256, keyOf: () => profile.key);
    playback = Playback(
      player: tv,
      resolve: (id, {audioOnly = false, lightest = false, excluded = const {}}) async {
        if (isCinema(id)) {
          // Пульт мог вернуться сам, а этот фильм до телевизора не дойдёт: смотрим здесь.
          if (tv.isOn && !mayLend(id)) await tv.disconnect(stops: false);
          if (!tv.isOn || !tvTakes(id)) await films?.ready(id);
          await tvFilms?.ready(id);
        }
        return tv.isOn
            ? tv.sourceOf(id)
            : isCinema(id)
            ? cinema.source(id)
            : await resolver.resolve(id, audioOnly: audioOnly, lightest: lightest, excluded: excluded);
      },
      saved: (id) => library[id],
      sponsorsOf: Sponsors(client, device.sha256).of,
      memory: memory,
      streams: KeptStreams(streams, file('streams')),
      settings: settings,
      pageOf: _pageOf,
      isMetered: () async => !await device.isUnmetered(),
      isOnScreen: () => WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused,
    );
    watchTv();
    final hints = ReceiverHints((text) => toasts.show(text, time: const Duration(seconds: 8)));
    playback.state.addListener(() => hints.see(playback.state.value.receiver));
    library.mustYield = () => playback.needsNetwork;
    nextAhead = NextAhead(playback, settings, resolver.resolve, streams);
    recent = Recent(playback, settings, file('recent'), last: LastWatched(playback, file('last')));
    watchTime = WatchTime(playback, settings, WatchReports(client, tube, memory));
    client.onBytes = (bytes) => playback.traffic.add(bytes, DateTime.now());
    stats = PlaybackStats(playback);
    visibility = FeedVisibility(settings, playback);
    newsCheck = NewsCheck(
      feeds,
      news,
      account,
      isAllowed: () async => !settings.combatMode || await device.isUnmetered(),
    );
    fresh = FreshSounds(
      feed: feeds.subscriptions,
      library: library,
      playback: playback,
      device: device,
      memory: memory,
      isSignedIn: () => account.isSignedIn,
      onNoRoom: DownloadWarnings(library, memory, toasts).newsPaused,
    );
    Heard(playback, file('heard'), isSaved: (id) => library[id] != null, onHeard: _heard);
    playback.addListener(_played);
    _wasCombat = settings.combatMode;
    settings.addListener(_modeChanged);
  }

  static void _notDone(Object error) => const AppLog('Calm').error('отложенное не сделано: $error');

  static Future<Services> start(Device device, {bool isDesk = false}) async {
    final folder = Directory(await device.folder());
    Journal.shared = Journal(Directory('${folder.path}/journal'));
    final services =
        Services(
            device: device,
            player: SystemPlayer(),
            client: http.Client(),
            folder: folder,
            isApart: true,
            cinemaLink: isDesk ? const MacCinema(MacLink()) : const SystemCinemaLink(),
          )
          ..isTv = await device.isTelevision()
          ..isDesk = isDesk;
    unawaited(AppWatch(device, services.memory).start());
    services.sense = Sense(
      services.playback,
      SavedMap(File('${folder.path}/norms.json'), calm: services.calm),
      services.calm,
      about: () => services.library.running == 0 ? '' : ', качается ${services.library.running}',
    );
    await services.account.restore();
    services._watchAccount();
    services.library.resume();
    unawaited(services.streams.setLimit(services.settings.streamLimit));
    services.background = BackgroundPause(services.playback, services.settings);
    if (isDesk) {
      unawaited(services.profile.load());
      services.startMac(folder);
      return services;
    }
    services._meetNeighbours(Directory('${folder.path}/sounds'));
    services.meetTv();
    unawaited(services.profile.load());
    // Телевизор ничего не хранит: раздачу он держит, только пока её смотрят.
    if (services.isTv) return services..startTvFilms(folder);
    if (Platform.isAndroid) services.openShop(PhoneTorrents(services.settings));
    if (Platform.isIOS) services.startIphoneFilms(folder);
    services.fresh.watch();
    unawaited(services.saves.sync());
    unawaited(services.newsCheck.run());
    return services;
  }

  final Device device;
  final StreamStore streams;

  /// Знает, что экран листают, и придерживает остальную работу.
  final Calm calm;
  late final InnerTube tube;
  final SavedMap memory;
  final Account account;
  final toasts = Toasts();
  final pages = Pages();
  late final Settings settings;
  late final PictureStore pictures;
  late final Feeds feeds;
  late final FeedShelf shelf;
  late final Channels channels;
  late final Profile profile;
  late final RssFeeds rss;
  late final WatchPages watchPages;
  late final Comments comments;
  late final Avatars avatars;
  late final Followed followed;
  late final SubscriptionNews news;
  late final NewsCheck newsCheck;
  late final SoundLibrary library;
  late final Saves saves;
  late final FreshSounds fresh;
  late final Playback playback;

  /// Фильмы из файлов на телефоне.
  late final Cinema cinema;

  /// Плеер, который умеет играть и на телевизоре.
  late final TvPlayer tv;

  /// Это приложение само стоит на телевизоре.
  bool isTv = false;

  /// Это приложение для Mac: только просмотр, телевизор и торренты, без закачек и боевого режима.
  bool isDesk = false;

  /// Телевизор, который нашёл Mac: сам Mac соседом не объявляется.
  TvFinder? finder;

  /// Фильмы из файлов и торрентов.
  FilmShop? films;

  /// Что происходит с фильмом из раздачи.
  PulseWatch? pulse;

  /// Раздачи, которые телевизор качает сам. Только в приложении на телевизоре.
  TvFilms? tvFilms;

  /// Этот фильм телевизор возьмёт из раздачи сам: качать его ещё и телефону незачем.
  bool Function(String id) tvTakes = (_) => false;

  /// Дойдёт ли этот фильм до телевизора прямо сейчас.
  bool Function(String id) mayLend = (_) => true;

  void openShop(Torrents torrents) {
    films = FilmShop(device, cinema, torrents, toasts, show: showFilm);
    pulse = PulseWatch(torrents, playback, cinema);
    unawaited(torrents.start());
  }

  late final PlaybackStats stats;
  late final WatchTime watchTime;
  late final Recent recent;
  late final NextAhead nextAhead;
  late final BackgroundPause background;

  /// В проверках соседей нет.
  Neighbourhood? neighbours;
  TvAir? air;
  late final wake = TvWake(sendTv);
  late final Sense sense;
  late final FeedVisibility visibility;
  late final Transcripts transcripts;

  /// Раскрыт ли плеер на весь экран.
  bool isPlayerOpen = false;

  /// Вошли или вышли: ленты прежнего владельца больше не нужны.
  void _watchAccount() {
    var wasSignedIn = account.isSignedIn;
    account.addListener(() {
      if (account.isSignedIn == wasSignedIn) return;
      wasSignedIn = account.isSignedIn;
      shelf.forgetEverything();
      recent.forgetEverything();
    });
  }

  /// Один на Wi-Fi и Bluetooth: иначе у телевизора было бы два хозяина.
  late final tvHost = TvHost(playback, comeForward: device.comeForward, cinema: cinema);

  void _meetNeighbours(Directory folder) {
    final near = neighbours = Neighbourhood(
      library: library,
      beacon: const SystemBeacon(),
      // Свой клиент: обмен внутри дома не идёт в счёт трафика плеера.
      client: http.Client(),
      folder: folder,
      freeSpace: device.freeSpace,
      hash: device.sha256,
      keyOf: () => profile.key,
      isAllowed: () async => settings.sharesDownloads && await device.isUnmetered(),
      isOnScreen: () => WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused,
      system: isTv
          ? Neighbourhood.tvSystem
          : Platform.isIOS
          ? 'iPhone'
          : 'Android',
      onOrder: isTv ? tvHost.obey : null,
    );
    void refresh() => unawaited(near.refresh());
    Listenable.merge([settings, profile]).addListener(refresh);
    refresh();
  }

  void _heard(String id) {
    if (settings.deletesWatched) saves.removeLocal(id);
  }

  /// YouTube не дал похожих роликов: ищем их по названию.
  Future<WatchPage> _pageOf(String id) async {
    if (isCinema(id)) return const WatchPage();
    final page = await watchPages.of(id), title = playback.current?.title ?? '';
    if (page.related.isNotEmpty || title.isEmpty || playback.current?.id != id) return page;
    try {
      final found = await feeds.search(title);
      return page.withRelated([...found.videos.where((video) => video.id != id).take(20)]);
    } on Exception {
      return page;
    }
  }

  late bool _wasCombat;

  /// Режим переключают из шапки, плеера и настроек, а сообщение о нём одно.
  void _modeChanged() {
    if (_wasCombat == settings.combatMode) return;
    _wasCombat = settings.combatMode;
    toasts.show(_wasCombat ? 'Боевой режим: только звук' : 'Боевой режим выключен');
  }

  /// Открытый ролик новым больше не считается, где бы он ни встретился.
  void _played() {
    if (playback.current?.id case final id?) news.markOpened(id);
  }
}

/// Раздаёт [Services] экранам.
class Scope extends InheritedWidget {
  const Scope({required this.services, required super.child, super.key});

  final Services services;

  static Services of(BuildContext context) => context.getInheritedWidgetOfExactType<Scope>()!.services;

  @override
  bool updateShouldNotify(Scope old) => old.services != services;
}
