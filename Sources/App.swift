import AppKit
import SwiftUI
import Charts
import CoreWLAN
import CoreLocation

// MARK: - Leitura do Wi-Fi

struct Amostra: Identifiable {
    let id = UUID()
    let hora: Date
    let rssi: Int
}

@MainActor
final class MedidorWiFi: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var rssi: Int = 0
    @Published var ruido: Int = 0
    @Published var velocidade: Double = 0
    @Published var rede: String = "—"
    @Published var canal: String = "—"
    @Published var banda: String = "—"
    @Published var conectado = false
    @Published var historico: [Amostra] = []
    @Published var permissaoLocal: CLAuthorizationStatus = .notDetermined

    private let cliente = CWWiFiClient.shared()
    private let local = CLLocationManager()
    private var timer: Timer?
    private let janela: TimeInterval = 300 // o gráfico mostra só os últimos 5 minutos
    private var atividade: NSObjectProtocol?
    private var observadores: [NSObjectProtocol] = []

    override init() {
        super.init()
        local.delegate = self
        permissaoLocal = local.authorizationStatus
        // Só pede a Localização depois que a pessoa leu o aviso de privacidade
        if UserDefaults.standard.bool(forKey: "avisoPrivacidadeVisto") { pedirPermissao() }
        // Sem isso o macOS deixa o app "cochilando" (App Nap) quando a janela
        // fica escondida ou a tela bloqueia, e as leituras ficam lentas.
        atividade = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Live Wi-Fi meter")
        ler()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.ler() }
        }
        timer?.tolerance = 0.1

        // Quando o Mac acorda ou a tela é desbloqueada, recomeça na hora
        let ws = NSWorkspace.shared.notificationCenter
        for nome in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observadores.append(ws.addObserver(forName: nome, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.recomecar() }
            })
        }
        observadores.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.recomecar() }
            })
    }

    // Joga fora o que ficou velho durante o bloqueio e lê de novo na hora
    func recomecar() {
        historico.removeAll { Date().timeIntervalSince($0.hora) > 10 }
        ler()
        NotificationCenter.default.post(name: .signaloAcordou, object: nil)
    }

    func pedirPermissao() {
        if local.authorizationStatus == .notDetermined { local.requestWhenInUseAuthorization() }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.permissaoLocal = status; self.ler() }
    }

    func ler() {
        guard let wifi = cliente.interface(), wifi.powerOn(), wifi.rssiValue() != 0 else {
            conectado = false
            return
        }
        conectado = true
        rssi = wifi.rssiValue()
        ruido = wifi.noiseMeasurement()
        velocidade = wifi.transmitRate()
        rede = wifi.ssid() ?? "(hidden network)"
        if let c = wifi.wlanChannel() {
            canal = "\(c.channelNumber)"
            switch c.channelBand {
            case .band2GHz: banda = "2.4 GHz"
            case .band5GHz: banda = "5 GHz"
            case .band6GHz: banda = "6 GHz"
            default: banda = "—"
            }
        }
        let agora = Date()
        // Se passou muito tempo sem leitura (Mac dormindo), o gráfico recomeça
        if let ultima = historico.last, agora.timeIntervalSince(ultima.hora) > 10 { historico.removeAll() }
        historico.append(Amostra(hora: agora, rssi: rssi))
        historico.removeAll { agora.timeIntervalSince($0.hora) > janela }
    }

    // Diferença entre o sinal e o ruído: quanto maior, mais limpa a conexão
    var snr: Int { rssi - ruido }
}

/// Versão que está no Info.plist (definida no build.sh).
let versaoDoApp = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

extension Notification.Name {
    static let signaloAcordou = Notification.Name("signaloAcordou")
}

// MARK: - Textos simples

struct Qualidade {
    let nome: String
    let frase: String
    let cor: Color

    static func de(_ rssi: Int) -> Qualidade {
        switch rssi {
        case (-50)...: return .init(nome: "Excellent", frase: "Strong signal. Anything works: 4K video, calls, gaming.", cor: .green)
        case (-60)...: return .init(nome: "Good", frase: "Solid signal. Video and calls run smoothly.", cor: .mint)
        case (-67)...: return .init(nome: "Fair", frase: "Fine for most things, but it's starting to fade.", cor: .yellow)
        case (-75)...: return .init(nome: "Weak", frase: "Video calls may stutter. Move closer to the router.", cor: .orange)
        default: return .init(nome: "Very weak", frase: "You're almost out of the router's range.", cor: .red)
        }
    }
}

func textoRuido(_ snr: Int) -> String {
    switch snr {
    case 40...: return "Crystal clear"
    case 25...: return "Clean"
    case 15...: return "Some interference"
    default: return "Heavy interference"
    }
}

// MARK: - Ponteiro

struct Ponteiro: View {
    let rssi: Int
    let cor: Color

    // -90 dBm (péssimo) até -30 dBm (perfeito)
    var fracao: Double { min(max(Double(rssi + 90) / 60, 0), 1) }

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(Color.secondary.opacity(0.18), style: StrokeStyle(lineWidth: 22, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle()
                .trim(from: 0, to: 0.75 * fracao)
                .stroke(
                    AngularGradient(colors: [.red, .orange, .yellow, .mint, .green],
                                    center: .center, startAngle: .degrees(0), endAngle: .degrees(270)),
                    style: StrokeStyle(lineWidth: 22, lineCap: .round))
                .rotationEffect(.degrees(135))
                .animation(.easeOut(duration: 0.6), value: fracao)
            VStack(spacing: 2) {
                Text("\(Int(fracao * 100))%")
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .animation(.default, value: rssi)
                Text("\(rssi) dBm")
                    .font(.system(.title3, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 170, height: 170)
    }
}

// MARK: - Cartõezinhos

struct Cartao: View {
    let titulo: String
    let valor: String
    let detalhe: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(.caption).foregroundStyle(.secondary)
            Text(valor).font(.system(.title2, design: .rounded).weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(detalhe).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Tela principal

struct TelaPrincipal: View {
    @StateObject private var m = MedidorWiFi()
    @StateObject private var privacidade = EstadoPrivacidade()
    @AppStorage("aba") private var aba = "live"

    var body: some View {
        TabView(selection: $aba) {
            aoVivo
                .padding(24)
                .tabItem { Label("Live", systemImage: "waveform.path.ecg") }
                .tag("live")
            Group {
                if m.conectado { PainelAlcance(m: m) } else { semWiFi }
            }
            .padding(24)
            .tabItem { Label("Range", systemImage: "dot.radiowaves.left.and.right") }
            .tag("range")
            Group {
                if m.conectado { PainelVizinhos() } else { semWiFi }
            }
            .padding(24)
            .tabItem { Label("Neighbors", systemImage: "circle.dotted") }
            .tag("neighbors")
        }
        .modifier(BarraDeCima { privacidade.mostrar = true })
        .sheet(isPresented: $privacidade.mostrar, onDismiss: { privacidade.marcarVisto(); m.pedirPermissao() }) {
            AvisoPrivacidade { privacidade.marcarVisto(); m.pedirPermissao() }
        }
        .padding(.top, 8)
        .frame(minWidth: 880, minHeight: 600)
    }

    private var semWiFi: some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 48)).foregroundStyle(.secondary)
            Text("No Wi‑Fi").font(.title2.bold())
            Text("This Mac isn't connected to a Wi‑Fi network.").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var aoVivo: some View {
        let q = Qualidade.de(m.rssi)
        VStack(spacing: 14) {
            if !m.conectado {
                semWiFi
            } else {
                HStack(alignment: .center, spacing: 28) {
                    Ponteiro(rssi: m.rssi, cor: q.cor)
                    VStack(alignment: .leading, spacing: 8) {
                        Label(m.rede, systemImage: "wifi").font(.headline)
                        Text(q.nome)
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(q.cor)
                        Text(q.frase).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 10) {
                    Cartao(titulo: "Link speed", valor: "\(Int(m.velocidade)) Mbps",
                           detalhe: "How fast your Mac and router can talk right now")
                    Cartao(titulo: "Interference", valor: textoRuido(m.snr),
                           detalhe: "Noise \(m.ruido) dBm · margin \(m.snr) dB")
                    Cartao(titulo: "Band", valor: m.banda,
                           detalhe: m.banda == "2.4 GHz" ? "Reaches farther, but slower" : "Faster, but shorter range")
                    Cartao(titulo: "Channel", valor: m.canal, detalhe: "The \"lane\" your router is using")
                }
                .fixedSize(horizontal: false, vertical: true)

                SecaoConexao()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Signal · last 5 minutes").font(.headline)
                    Chart(m.historico) { a in
                        AreaMark(x: .value("Hora", a.hora), yStart: .value("Base", -95), yEnd: .value("Sinal", a.rssi))
                            .foregroundStyle(LinearGradient(colors: [q.cor.opacity(0.35), q.cor.opacity(0.02)],
                                                            startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Hora", a.hora), y: .value("Sinal", a.rssi))
                            .foregroundStyle(q.cor)
                            .interpolationMethod(.monotone)
                    }
                    .chartYScale(domain: -95 ... -25)
                    .chartYAxis {
                        AxisMarks(values: [-90, -75, -67, -50, -30]) { v in
                            AxisGridLine()
                            AxisValueLabel {
                                if let n = v.as(Int.self) {
                                    Text(n >= -30 ? "perfect" : n >= -50 ? "excellent" : n >= -67 ? "good" : n >= -75 ? "weak" : "poor")
                                }
                            }
                        }
                    }
                    .chartXScale(domain: Date().addingTimeInterval(-300) ... Date())
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .minute)) { _ in
                            AxisGridLine()
                            AxisValueLabel(format: .dateTime.hour().minute())
                        }
                    }
                    .frame(minHeight: 100)
                }

                if m.permissaoLocal == .denied || m.permissaoLocal == .restricted {
                    Text("To show the network name, allow Location in System Settings › Privacy & Security › Location Services.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

@main
struct SignaloApp: App {
    var body: some Scene {
        WindowGroup("Signalo") {
            TelaPrincipal()
        }
        .windowResizability(.contentMinSize)
    }
}

// MARK: - Barra de cima

/// Versão, café e privacidade. No macOS 26 os botões vizinhos viram uma bolha só,
/// então lá um espaço separa o café (apoio) da privacidade (configuração do app).
struct BarraDeCima: ViewModifier {
    let abrirPrivacidade: () -> Void

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.toolbar {
                ToolbarItem(placement: .navigation) { versao }
                ToolbarItem(placement: .primaryAction) { cafe }
                ToolbarSpacer(.fixed, placement: .primaryAction)
                ToolbarItem(placement: .primaryAction) { privacidade }
            }
        } else {
            content.toolbar {
                ToolbarItem(placement: .navigation) { versao }
                ToolbarItem(placement: .primaryAction) { cafe }
                ToolbarItem(placement: .primaryAction) { privacidade }
            }
        }
    }

    private var versao: some View {
        Text("v\(versaoDoApp)")
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .help("Signalo version")
    }

    // Café: só abre o navegador quando a pessoa clica
    private var cafe: some View {
        Link(destination: URL(string: "https://ko-fi.com/vitorsb")!) {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 13, weight: .medium))
                    .frame(height: 16, alignment: .center)
                Text("Buy me a coffee")
                    .font(.system(size: 13))
                    .frame(height: 16, alignment: .center)
            }
            .padding(.horizontal, 6)
            .fixedSize()
        }
        .help("Signalo is free. Opens ko-fi.com/vitorsb in your browser")
    }

    private var privacidade: some View {
        Button(action: abrirPrivacidade) { Image(systemName: "hand.raised") }
            .help("Privacy")
    }
}
