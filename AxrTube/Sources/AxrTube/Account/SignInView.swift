#if os(iOS)
import CoreImage.CIFilterBuiltins
import SwiftUI
import AxrTubeCore

/// Вход по коду: подтвердить его можно на этом телефоне или на другом устройстве.
public struct SignInView: View {
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    public init() {}

    public var body: some View {
        NavigationStack {
            Group {
                if let activation = auth.activation {
                    ScrollView { steps(activation).padding(24) }
                } else if let error = auth.error {
                    ContentUnavailableView {
                        Label("Войти не удалось", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error.localizedDescription)
                    } actions: {
                        Button("Попробовать снова") { auth.beginSignIn() }.buttonStyle(.borderedProminent)
                    }
                } else {
                    ProgressView("Подключение к Google…").controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Вход")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") {
                        auth.cancelSignIn()
                        dismiss()
                    }
                }
            }
        }
        .axrScreenSurface()
        // Случайный свайп не должен прерывать вход: для этого есть «Отмена».
        .interactiveDismissDisabled()
        .task { auth.beginSignIn() }
        .onChange(of: auth.completedSignIns) {
            AxrHaptics.shared.perform(.operationSucceeded)
            dismiss()
        }
        .onChange(of: auth.error == nil) { _, isFine in
            if !isFine { AxrHaptics.shared.perform(.operationFailed) }
        }
    }

    private func steps(_ activation: AuthService.Activation) -> some View {
        VStack(spacing: 22) {
            Text("Откройте страницу Google и подтвердите вход. Код уже будет вписан.")
                .multilineTextAlignment(.center)
            Button {
                AxrHaptics.shared.perform(.safariOpen)
                openURL(activation.page)
            } label: {
                Label("Открыть страницу Google", systemImage: "arrow.up.right").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("signIn.open")

            Divider()
            Text("Или подтвердите на другом устройстве").font(.subheadline).foregroundStyle(.secondary)
            QRCode(text: activation.page.absoluteString)
                .frame(width: 180, height: 180)
                .padding(10)
                .background(.white, in: .rect(cornerRadius: 12))
            Button {
                AxrHaptics.shared.perform(.operationSucceeded)
                UIPasteboard.general.string = activation.userCode
            } label: {
                Label(activation.userCode, systemImage: "doc.on.doc")
                    .font(.system(size: 26, weight: .bold, design: .monospaced))
                    .padding(8)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Скопировать код \(activation.userCode)")
            .accessibilityIdentifier("signIn.code")

            HStack(spacing: 8) {
                ProgressView()
                Text("Ждём подтверждения. Код действует ещё \(Text(activation.expiresAt, style: .timer))")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
    }
}

private struct QRCode: View {
    let text: String

    var body: some View {
        if let picture {
            Image(decorative: picture, scale: 1).interpolation(.none).resizable()
        }
    }

    private var picture: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}
#endif
