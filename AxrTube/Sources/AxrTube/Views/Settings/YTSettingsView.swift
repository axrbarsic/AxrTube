#if os(iOS)
import SwiftUI
import AxrTubeCore

/// iPhone settings laid out like YouTube iOS: a plain grouped list. The
/// "AxrTube" section holds what YouTube does not have: ad blocking,
/// SponsorBlock and the Russian-only filter.
struct YTSettingsView: View {
    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @State private var showSignIn = false
    @State private var showSignOutFailure = false
    @State private var streamCacheBytes: Int64 = 0
    @State private var showWebSignIn = false
    @State private var commentAuth = WebCommentAuth.shared

    private func caption(_ title: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Text(note).font(.footnote).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        @Bindable var store = store
        List {
            accountSection

            Section("Общие") {
                Picker("Оформление", selection: Binding(
                    get: { store.settings.appearance.resolvedPhoneAppearance(systemScheme: colorScheme) },
                    set: { store.settings.appearance = $0 }
                )) {
                    ForEach(AppSettings.Appearance.phoneChoices, id: \.self) { choice in
                        Text(choice.displayName).tag(choice)
                    }
                }
                .accessibilityIdentifier("settings.appearance")
                if YTTheme.isMatrix {
                    Toggle(isOn: $store.settings.greenCovers) {
                        caption("Зелёные обложки", "Выключите, чтобы обложки роликов были в своих цветах.")
                    }
                    .accessibilityIdentifier("settings.greenCovers")
                }
                Toggle("Показывать Shorts", isOn: $store.settings.showShorts)
                Toggle(isOn: $store.settings.showMovies) {
                    caption("Показывать фильмы", "И из каталога YouTube, и целые фильмы от обычных каналов на Главной. Каналы из подписок видны всегда.")
                }
                .accessibilityIdentifier("settings.showMovies")
                Toggle(isOn: $store.settings.hideWatched) {
                    caption("Скрывать просмотренное", "Ролики, досмотренные до конца, исчезают с Главной и из подписок. В истории они остаются.")
                }
                .accessibilityIdentifier("settings.hideWatched")
                Toggle(isOn: $store.settings.spokenTranscript) {
                    caption("Бегущая стенограмма", "В боевом режиме текст под плеером идёт вместе со звуком. Расходует около 3 КБ в минуту.")
                }
                .accessibilityIdentifier("settings.spokenTranscript")
                if store.settings.spokenTranscript {
                    Picker("Вид стенограммы", selection: $store.settings.transcriptStyle) {
                        ForEach(AppSettings.TranscriptStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .accessibilityIdentifier("settings.transcriptStyle")
                }
                Toggle("Яркие эффекты", isOn: $store.settings.experimentalEDRPressGlowEnabled)
                    .accessibilityIdentifier("settings.edrEffects")
            }

            Section("Воспроизведение") {
                Toggle("Автовоспроизведение", isOn: $store.settings.autoplayEnabled)
                Picker("Качество видео", selection: $store.settings.preferredQuality) {
                    ForEach(AppSettings.VideoQuality.allCases, id: \.self) { quality in
                        Text(quality == .auto ? "Авто" : quality.rawValue).tag(quality)
                    }
                }
                Picker("Скорость по умолчанию", selection: $store.settings.playbackSpeed) {
                    ForEach(AppSettings.availableSpeeds, id: \.self) { speed in
                        Text(speed == 1.0 ? "Обычная" : "\(speed.formatted())×").tag(speed)
                    }
                }
                Toggle("Фоновое воспроизведение", isOn: $store.settings.backgroundPlaybackEnabled)
                Toggle(isOn: Binding(
                    get: { !store.settings.airPlayMixesWithOtherAudio },
                    set: { store.settings.airPlayMixesWithOtherAudio = !$0 }
                )) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Останавливать музыку других приложений при AirPlay")
                        Text("Если выключить, другие приложения смогут звучать одновременно с AirPlay. Звонки всё равно ставят ролик на паузу.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("settings.airPlayAutoPause")
                Toggle("Картинка в картинке", isOn: $store.settings.pipEnabled)
                Toggle("Осциллограф в сохранённом", isOn: $store.settings.oscilloscopeEnabled)
                    .accessibilityIdentifier("settings.oscilloscope")
            }

            Section {
                Toggle(isOn: $store.settings.combatMode) {
                    Label("Боевой режим", systemImage: "bolt.shield.fill")
                }
                .tint(YTColor.accent)
                .accessibilityIdentifier("settings.combat")
                Toggle(isOn: $store.settings.combatCovers) {
                    caption("Обложки в боевом режиме", "Мелкая картинка за текстом карточки, около 14 КБ на ролик.")
                }
                .accessibilityIdentifier("settings.combatCovers")
                Text("Только звук на любой сети. Без видеопотока, фоновых загрузок и предзагрузки следующих роликов. Если отдельного звука нет, ролик не запустится. После выключения вернутся обычные настройки.")
                    .font(.footnote).foregroundStyle(.secondary)
                Picker("Осциллограф боевого режима", selection: $store.settings.scopeStyle) {
                    ForEach(AppSettings.ScopeStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .accessibilityIdentifier("settings.scopeStyle")
                Picker("Экономия трафика", selection: $store.settings.dataSaver) {
                    ForEach(AppSettings.DataSaverMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .accessibilityIdentifier("settings.dataSaver")
                Toggle("Видео только по Wi-Fi", isOn: $store.settings.downloadsWiFiOnly)
                Toggle("Загружать следующее видео", isOn: $store.settings.prefetchUpNextEnabled)
                    .accessibilityIdentifier("settings.prefetchUpNext")
            } header: {
                Text("Сеть и трафик")
            } footer: {
                Text("Экономия трафика: ролики идут только звуком (около 1 МБ в минуту), картинку для отдельного ролика включает «Включить видео» в плеере. Видео только по Wi-Fi: на сотовой сети сохранённые ролики с видео ждут Wi-Fi, а «только звук» качаются сразу. Загружать следующее видео: когда текущий ролик уже в кэше, заранее качается первая минута следующего из «Далее».")
            }

            Section {
                Toggle("Скачивать «Смотреть позже»", isOn: $store.settings.watchLaterAutoDownload)
                Toggle("Удалять после просмотра", isOn: $store.settings.deleteSavedAfterWatching)
                Toggle("Новинки подписок по Wi-Fi", isOn: $store.settings.newsAutoDownload)
                    .accessibilityIdentifier("settings.newsAutoDownload")
                if store.settings.newsAutoDownload, !store.settings.newsSkippedChannels.isEmpty {
                    Button("Снова качать все каналы (пропускаются: \(store.settings.newsSkippedChannels.count))") {
                        store.settings.newsSkippedChannels = [:]
                    }
                }
                NavigationLink {
                    YTStorageSettingsView().scrollsUnderTabs()
                } label: {
                    LabeledContent("Хранилище", value: YTStorageSettingsView.format(PinnedStreamLibrary.shared.totalBytes + streamCacheBytes))
                }
                .accessibilityIdentifier("settings.storage")
            } header: {
                Text("Сохранённое")
            } footer: {
                Text("«Сохранить» кладёт ролик в «Смотреть позже» и на телефон. Новые ролики из «Смотреть позже» с других устройств скачиваются сами, последние \(SavedStreamService.autoDownloadLimit). Новинки подписок: на безлимитном Wi-Fi заранее качается только звук, около 10 МБ за полчаса. Он удаляется сам после прослушивания или через неделю.")
            }

            Section {
                Label("Реклама блокируется всегда", systemImage: "checkmark.shield.fill")
                    .foregroundStyle(.green)
                NavigationLink("SponsorBlock") { YTSponsorBlockSettingsView().scrollsUnderTabs() }
                    .accessibilityIdentifier("settings.sponsorBlock")
            } header: {
                Text("AxrTube")
            }

            Section("Конфиденциальность") {
                Picker("История просмотра", selection: $store.settings.historyState) {
                    Text("Сохранять").tag(AppSettings.HistoryState.enabled)
                    Text("Не сохранять").tag(AppSettings.HistoryState.disabled)
                }
            }

            Section("О приложении") {
                LabeledContent("Версия", value: AppVersion.current)
                NavigationLink("Журнал") { JournalView().scrollsUnderTabs() }
                if let reportURL = AudioDiagnostics.shared.exportURL {
                    ShareLink("Экспорт журнала воспроизведения", item: reportURL)
                }
                Link("Лицензии", destination: URL(string: "https://github.com/axrbarsic/AxrTube/blob/alex-personal/LICENSE")!)
            }
        }
        .foregroundColor(store.settings.appearance == .matrix ? YTColor.matrixBodyText : nil)
        .navigationTitle("Настройки")
        .navigationBarTitleDisplayMode(.inline)
        .task { streamCacheBytes = await StreamSegmentCache.shared.totalBytes() }
        .toolbar(.visible, for: .navigationBar)
        .sheet(isPresented: $showSignIn) { SignInView() }
        .sheet(isPresented: $showWebSignIn) { YTWebSignInView() }
        .alert("Не удалось выйти", isPresented: $showSignOutFailure) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Данные входа не удалось удалить.")
        }
    }

    @ViewBuilder private var accountSection: some View {
        Section("Аккаунт") {
            if auth.isSignedIn {
                HStack(spacing: 12) {
                    CachedRemoteImage(url: auth.accountAvatarURL) { image in
                        Image(uiImage: image).resizable().scaledToFill()
                    } placeholder: {
                            YTChannelAvatar(title: auth.accountName ?? "?", size: 40)
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                    Text(auth.accountName ?? "Аккаунт")
                }
                Button("Выйти", role: .destructive) {
                    Task { if !(await auth.signOut()) { showSignOutFailure = true } }
                }
            } else {
                Button("Войти в аккаунт") { showSignIn = true }
            }
            commentSignInRow
        }
    }

    /// Separate web sign-in that allows writing comments.
    @ViewBuilder private var commentSignInRow: some View {
        switch commentAuth.status {
        case .signedOut:
            Button("Вход для комментариев") { showWebSignIn = true }
                .accessibilityIdentifier("settings.commentSignIn")
        case .checking:
            LabeledContent("Комментарии") { ProgressView() }
        case .ready(let account):
            LabeledContent("Комментарии", value: account.map { "Можно писать · \($0)" } ?? "Можно писать")
            Button("Выйти из входа для комментариев", role: .destructive) {
                Task { await commentAuth.signOut() }
            }
        case .limited(let reason):
            VStack(alignment: .leading, spacing: 4) {
                Text("Комментарии недоступны")
                Text(reason).font(.footnote).foregroundStyle(.secondary)
            }
            Button("Войти заново") { showWebSignIn = true }
            Button("Выйти из входа для комментариев", role: .destructive) {
                Task { await commentAuth.signOut() }
            }
        }
    }
}

/// SponsorBlock categories, now reachable on iPhone.
struct YTSponsorBlockSettingsView: View {
    @Environment(SettingsStore.self) private var store

    var body: some View {
        @Bindable var store = store
        List {
            Section {
                Toggle("SponsorBlock", isOn: $store.settings.sponsorBlockEnabled)
                    .accessibilityIdentifier("settings.sponsorBlockToggle")
            } footer: {
                Text("Пропускает спонсорские вставки и другие сегменты, отмеченные сообществом.")
            }
            if store.settings.sponsorBlockEnabled {
                Section("Категории") {
                    ForEach(SponsorSegment.Category.allCases, id: \.self) { category in
                        Picker(selection: Binding(
                            get: { store.settings.sponsorBlockActions[category] ?? .nothing },
                            set: { store.settings.sponsorBlockActions[category] = $0 }
                        )) {
                            Text("Пропускать").tag(AppSettings.SponsorBlockAction.skip)
                            Text("Предлагать").tag(AppSettings.SponsorBlockAction.showToast)
                            Text("Не трогать").tag(AppSettings.SponsorBlockAction.nothing)
                        } label: {
                            HStack(spacing: 8) {
                                Circle().fill(category.color).frame(width: 10, height: 10)
                                Text(category.title)
                            }
                        }
                    }
                }
                Section {
                    Picker("Минимальная длина", selection: $store.settings.sponsorBlockMinSegmentDuration) {
                        Text("Любая").tag(0.0)
                        ForEach([1.0, 2.0, 5.0, 10.0], id: \.self) { Text("\(Int($0)) с").tag($0) }
                    }
                    NavigationLink("Исключённые каналы (\(store.settings.sponsorBlockExcludedChannels.count))") {
                        SponsorBlockExcludedChannelsView().scrollsUnderTabs()
                    }
                }
            }
        }
        .navigationTitle("SponsorBlock")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}
#endif
