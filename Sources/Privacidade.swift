import SwiftUI

// Aviso de privacidade: aparece na primeira vez que o app abre,
// antes do macOS pedir a Localização, e pode ser reaberto pelo botão da mão.

@MainActor
final class EstadoPrivacidade: ObservableObject {
    @Published var mostrar: Bool
    init() { mostrar = !UserDefaults.standard.bool(forKey: "avisoPrivacidadeVisto") }
    func marcarVisto() {
        UserDefaults.standard.set(true, forKey: "avisoPrivacidadeVisto")
        mostrar = false
    }
}

struct AvisoPrivacidade: View {
    let continuar: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 26)).foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your privacy").font(.title2.bold())
                    Text("Signalo works entirely on your Mac.").foregroundStyle(.secondary)
                }
            }

            item("location.fill", "Why Location permission?",
                 "macOS requires it before any app can read your Wi‑Fi network's name and details. Signalo also counts the networks around you, but never shows or stores their names. It never reads or stores where you are.")
            item("dot.radiowaves.left.and.right", "How distance is measured",
                 "Distance to your router and its range are estimated only from Wi‑Fi signal strength. No GPS involved.")
            item("lock.fill", "Your data stays here",
                 "Your measurements and settings are saved only on this Mac. No account, no tracking, nothing is shared or uploaded.")
            item("network", "The only internet use",
                 "A small check to 1.1.1.1 to time your connection, and the speed test, which runs only when you press it.")

            HStack {
                Spacer()
                Button("Continue", action: continuar)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 480)
    }

    private func item(_ icone: String, _ titulo: String, _ texto: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icone)
                .font(.system(size: 16)).foregroundStyle(Color.accentColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.headline)
                Text(texto).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
