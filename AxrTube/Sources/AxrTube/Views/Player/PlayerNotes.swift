#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Крутилка и пояснение, если ролик открывается долго.
struct LoadingNote: View {
    let text: String?

    var body: some View {
        VStack(spacing: 12) {
            ProgressView().tint(.white).scaleEffect(1.5)
            if let text {
                Text(text).font(.caption).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 16)
        .animation(.easeInOut(duration: 0.3), value: text)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text ?? "Загрузка")
        .accessibilityIdentifier("player.loading")
    }
}

/// Пока палец на экране, ролик идёт вдвое быстрее.
struct HoldSpeedBadge: View {
    var body: some View {
        Label("2×", systemImage: "forward.fill")
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.vertical, 8)
            .padding(.horizontal, 14)
            .background(.ultraThinMaterial, in: .capsule)
            .padding(.top, 24)
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
    }
}

/// Почему ролик не играет и что с этим можно сделать.
struct PlaybackErrorNote: View {
    let error: any Error
    let retry: () -> Void
    @State private var isSigningIn = false

    private enum Remedy { case retry, signIn, none }

    private var remedy: Remedy {
        switch error as? APIError {
        case .signInRequired: .signIn
        // Повтор с заблокированного адреса только продлевает блокировку.
        case .ipBlocked: .none
        default: .retry
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .symbolRenderingMode(.multicolor)
                .foregroundStyle(.white)
            switch remedy {
            case .retry:
                button("Попробовать снова") {
                    AxrHaptics.shared.perform(.downloadRetry)
                    retry()
                }
                .accessibilityIdentifier("player.retry")
            case .signIn:
                button("Войти") {
                    AxrHaptics.shared.perform(.signIn)
                    isSigningIn = true
                }
            case .none: EmptyView()
            }
        }
        .padding()
        .background(.black.opacity(0.75), in: .rect(cornerRadius: 10))
        .padding()
        .accessibilityIdentifier("player.error")
        .sheet(isPresented: $isSigningIn) { SignInView() }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.callout.weight(.semibold))
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(.white)
            .foregroundStyle(.black)
    }
}

/// Вместо картинки, когда играет только звук.
struct AudioOnlyCover: View {
    let vm: PlaybackViewModel
    let isCombat: Bool

    var body: some View {
        ZStack {
            // Цифры боевого режима лежат выше, над слоем жестов.
            if isCombat {
                YTColor.background
            } else {
                Color.black
                GatedAsyncImage(url: vm.playerInfo?.video.thumbnailURL ?? vm.currentVideo?.thumbnailURL) { phase in
                    if let picture = phase.image {
                        picture.resizable().axrVideoPreviewAppearance().scaledToFit()
                            .frame(maxWidth: 280)
                            .clipShape(.rect(cornerRadius: 12))
                    } else if !vm.isLoading {
                        Image(systemName: "music.note").font(.system(size: 48)).foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Играет только звук")
        .accessibilityHidden(isCombat)
        .accessibilityIdentifier("player.audioOnly")
    }
}
#endif
