import SwiftUI
import Foundation

// MARK: - Ping (o "tempo de resposta")

// Roda um comando do sistema e devolve o texto que ele imprimiu
private func rodar(_ caminho: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: caminho)
    p.arguments = args
    let saida = Pipe()
    p.standardOutput = saida
    p.standardError = Pipe()
    do { try p.run() } catch { return "" }
    let dados = saida.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: dados, as: UTF8.self)
}

// Um ping: devolve o tempo em milissegundos, ou nil se não voltou resposta
private func pingar(_ endereco: String) async -> Double? {
    await Task.detached {
        let texto = rodar("/sbin/ping", ["-c", "1", "-W", "2000", "-n", endereco])
        guard let r = texto.range(of: #"time=([0-9.]+)"#, options: .regularExpression) else { return nil }
        return Double(texto[r].dropFirst(5))
    }.value
}

func enderecoDoModem() async -> String? {
    await Task.detached {
        let texto = rodar("/sbin/route", ["-n", "get", "default"])
        for linha in texto.split(separator: "\n") {
            let partes = linha.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if partes.count == 2, partes[0] == "gateway" { return partes[1] }
        }
        return nil
    }.value
}

struct HistoricoPing {
    var respostas: [Double?] = []   // últimas 30 tentativas
    var ultimo: Double? { respostas.last ?? nil }

    mutating func adicionar(_ v: Double?) {
        respostas.append(v)
        if respostas.count > 30 { respostas.removeFirst() }
    }
    var perda: Int {
        guard !respostas.isEmpty else { return 0 }
        return Int((Double(respostas.filter { $0 == nil }.count) / Double(respostas.count) * 100).rounded())
    }
    var media: Double? {
        let ok = respostas.compactMap { $0 }
        return ok.isEmpty ? nil : ok.reduce(0, +) / Double(ok.count)
    }
    // Oscilação: o quanto o tempo de resposta fica pulando
    var oscilacao: Double? {
        let ok = respostas.compactMap { $0 }
        guard ok.count > 2 else { return nil }
        return zip(ok, ok.dropFirst()).map { abs($1 - $0) }.reduce(0, +) / Double(ok.count - 1)
    }
}

@MainActor
final class MedidorConexao: ObservableObject {
    @Published var modem: String?
    @Published var pingModem = HistoricoPing()
    @Published var pingInternet = HistoricoPing()

    private var tarefa: Task<Void, Never>?
    private var observador: NSObjectProtocol?
    private var acordou = false
    private var ultimaVolta = Date()

    init() {
        // O MedidorWiFi avisa quando o Mac acorda ou a tela desbloqueia
        observador = NotificationCenter.default.addObserver(forName: .signaloAcordou, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.acordou = true }
        }
        tarefa = Task { [weak self] in
            var voltas = 0
            while !Task.isCancelled {
                guard let self else { return }
                // Depois de dormir, as respostas antigas não valem mais e o modem pode ter mudado
                if self.acordou || Date().timeIntervalSince(self.ultimaVolta) > 10 {
                    self.acordou = false
                    self.pingModem = HistoricoPing()
                    self.pingInternet = HistoricoPing()
                    voltas = 0
                }
                self.ultimaVolta = Date()
                if voltas % 15 == 0 { self.modem = await enderecoDoModem() }
                async let a: Double? = self.modem == nil ? nil : pingar(self.modem!)
                async let b: Double? = pingar("1.1.1.1")
                let (rm, ri) = await (a, b)
                if self.modem != nil { self.pingModem.adicionar(rm) }
                self.pingInternet.adicionar(ri)
                voltas += 1
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }
    deinit { tarefa?.cancel() }
}

// MARK: - Histórico dos testes de velocidade (guardado só neste Mac)

struct TesteFeito: Codable, Identifiable {
    var id: Date { hora }
    let hora: Date
    let download: Double
    let upload: Double
}

@MainActor
final class HistoricoVelocidade: ObservableObject {
    static let shared = HistoricoVelocidade()
    @Published private(set) var testes: [TesteFeito] = []
    @Published var mostrar = false
    private let chave = "historicoVelocidade"

    init() {
        if let d = UserDefaults.standard.data(forKey: chave),
           let t = try? JSONDecoder().decode([TesteFeito].self, from: d) { testes = t }
        // Pra foto/teste: SIGNALO_TESTE=historico abre a lista direto
        if ProcessInfo.processInfo.environment["SIGNALO_TESTE"] == "historico" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.mostrar = true }
        }
    }
    func adicionar(_ t: TesteFeito) {
        testes = Array(([t] + testes).prefix(50))   // os 50 mais recentes, do mais novo pro mais velho
        salvar()
    }
    func apagar() { testes = []; salvar() }
    private func salvar() { UserDefaults.standard.set(try? JSONEncoder().encode(testes), forKey: chave) }
}

// MARK: - Teste de velocidade

@MainActor
final class TesteVelocidade: ObservableObject {
    enum Fase: Equatable { case parado, baixando, enviando, pronto, erro(String) }

    @Published var fase: Fase = .parado
    @Published var download: Double?   // Mbps
    @Published var upload: Double?     // Mbps
    @Published var aoVivo: Double = 0  // velocidade no momento, pra animação

    private let servidor = "https://speed.cloudflare.com"

    private func novaSessao() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }

    func iniciar() {
        guard fase != .baixando && fase != .enviando else { return }
        download = nil; upload = nil; aoVivo = 0
        Task {
            do {
                fase = .baixando
                download = try await medirDownload(segundos: 8)
                aoVivo = 0
                fase = .enviando
                upload = try await medirUpload(segundos: 6)
                aoVivo = 0
                fase = .pronto
                if let d = download, let u = upload {
                    HistoricoVelocidade.shared.adicionar(TesteFeito(hora: Date(), download: d, upload: u))
                }
            } catch {
                aoVivo = 0
                fase = .erro("Couldn't reach the test server. Check your internet and try again.")
            }
        }
    }

    // Baixa por 4 "canos" ao mesmo tempo (como os sites de teste fazem) e conta os bytes que chegam
    private func medirDownload(segundos: Double) async throws -> Double {
        let contador = ContadorBytes(url: URL(string: "\(servidor)/__down?bytes=25000000")!, canos: 4)
        contador.comecar()
        defer { contador.parar() }
        let inicio = Date()
        // O primeiro segundo é só aquecimento e não entra na conta
        try await Task.sleep(nanoseconds: 1_000_000_000)
        let base = contador.bytes
        let inicioConta = Date()
        while Date().timeIntervalSince(inicio) < segundos {
            try await Task.sleep(nanoseconds: 250_000_000)
            if contador.falhou && contador.bytes == 0 { throw URLError(.cannotConnectToHost) }
            aoVivo = Double(contador.bytes - base) * 8 / Date().timeIntervalSince(inicioConta) / 1_000_000
        }
        return Double(contador.bytes - base) * 8 / Date().timeIntervalSince(inicioConta) / 1_000_000
    }

    private func medirUpload(segundos: Double) async throws -> Double {
        let sessao = novaSessao()
        let pacote = Data(count: 5_000_000)
        let inicio = Date()
        var bytes = 0
        while Date().timeIntervalSince(inicio) < segundos {
            var pedido = URLRequest(url: URL(string: "\(servidor)/__up")!)
            pedido.httpMethod = "POST"
            pedido.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            _ = try await sessao.upload(for: pedido, from: pacote)
            bytes += pacote.count
            aoVivo = Double(bytes) * 8 / Date().timeIntervalSince(inicio) / 1_000_000
        }
        return Double(bytes) * 8 / Date().timeIntervalSince(inicio) / 1_000_000
    }
}

final class ContadorBytes: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let url: URL
    private let canos: Int
    private let trava = NSLock()
    private var _bytes = 0
    private var _falhou = false
    private var parado = false
    private var sessao: URLSession!

    init(url: URL, canos: Int) {
        self.url = url
        self.canos = canos
        super.init()
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        c.httpMaximumConnectionsPerHost = canos
        sessao = URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }

    var bytes: Int { trava.lock(); defer { trava.unlock() }; return _bytes }
    var falhou: Bool { trava.lock(); defer { trava.unlock() }; return _falhou }

    func comecar() { for _ in 0..<canos { sessao.dataTask(with: url).resume() } }

    func parar() {
        trava.lock(); parado = true; trava.unlock()
        sessao.invalidateAndCancel()
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let r = response as? HTTPURLResponse, r.statusCode != 200 {
            trava.lock(); _falhou = true; parado = true; trava.unlock()
            completionHandler(.cancel)
        } else {
            completionHandler(.allow)
        }
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        trava.lock(); _bytes += data.count; trava.unlock()
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        trava.lock()
        let fim = parado
        if error != nil && !fim { _falhou = true }
        trava.unlock()
        // Se um cano terminou antes da hora, abre outro
        if !fim && error == nil { s.dataTask(with: url).resume() }
    }
}

// MARK: - Textos simples

func notaPingModem(_ ms: Double?) -> (String, Color) {
    guard let ms else { return ("No reply", .red) }
    switch ms {
    case ..<5: return ("Instant", .green)
    case ..<20: return ("Quick", .mint)
    case ..<60: return ("Slow", .orange)
    default: return ("Very slow", .red)
    }
}

func notaPingInternet(_ ms: Double?) -> (String, Color) {
    guard let ms else { return ("Offline", .red) }
    switch ms {
    case ..<30: return ("Fast", .green)
    case ..<60: return ("Good", .mint)
    case ..<120: return ("Sluggish", .orange)
    default: return ("Laggy", .red)
    }
}

func notaVelocidade(_ mbps: Double) -> String {
    switch mbps {
    case 200...: return "Blazing. Multiple 4K streams and big downloads at once."
    case 50...: return "Fast. 4K video and calls for the whole house."
    case 20...: return "Good. HD video and calls work fine."
    case 5...: return "Basic. One HD video at a time; calls may struggle."
    default: return "Slow. Even video calls will have trouble."
    }
}

private func ms(_ v: Double?) -> String {
    guard let v else { return "—" }
    return v < 10 ? String(format: "%.1f ms", v) : "\(Int(v.rounded())) ms"
}

private func mbps(_ v: Double) -> String {
    v < 10 ? String(format: "%.1f", v) : "\(Int(v.rounded()))"
}

// MARK: - Tela

struct SecaoConexao: View {
    @StateObject private var c = MedidorConexao()
    @StateObject private var t = TesteVelocidade()
    @ObservedObject private var h = HistoricoVelocidade.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connection").font(.headline)
            HStack(alignment: .top, spacing: 10) {
                cartaoPing(titulo: "Router response",
                           h: c.pingModem, nota: notaPingModem(c.pingModem.ultimo),
                           explicacao: c.modem == nil ? "Router not found" : "Mac ↔ router (\(c.modem!))")
                cartaoPing(titulo: "Internet response",
                           h: c.pingInternet, nota: notaPingInternet(c.pingInternet.ultimo),
                           explicacao: "Mac ↔ the internet")
                cartaoVelocidade
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func cartaoPing(titulo: String, h: HistoricoPing, nota: (String, Color), explicacao: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(ms(h.ultimo)).font(.system(.title2, design: .rounded).weight(.semibold))
                Text(nota.0).font(.callout.weight(.semibold)).foregroundStyle(nota.1)
            }
            Text(explicacao).font(.caption2).foregroundStyle(.secondary)
            Divider().padding(.vertical, 2)
            Text("Lost: \(h.perda)%  ·  Wobble: \(ms(h.oscilacao))")
                .font(.caption2)
                .foregroundStyle(h.perda > 2 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    private var testando: Bool { t.fase == .baixando || t.fase == .enviando }

    private var cartaoVelocidade: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Internet speed").font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 24) {
                valorVelocidade(icone: "arrow.down.circle.fill", nome: "Download",
                                valor: t.fase == .baixando ? t.aoVivo : t.download, ativo: t.fase == .baixando)
                valorVelocidade(icone: "arrow.up.circle.fill", nome: "Upload",
                                valor: t.fase == .enviando ? t.aoVivo : t.upload, ativo: t.fase == .enviando)
            }
            Group {
                switch t.fase {
                case .parado: Text("Takes about 15 seconds. Uses more data on fast connections.")
                case .baixando: Text("Measuring download…")
                case .enviando: Text("Measuring upload…")
                case .pronto: Text(notaVelocidade(t.download ?? 0))
                case .erro(let msg): Text(msg).foregroundStyle(.red)
                }
            }
            .font(.caption2).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if !h.testes.isEmpty {
                Button { h.mostrar = true } label: {
                    Label("History (\(h.testes.count))", systemImage: "clock.arrow.circlepath").font(.caption2.weight(.semibold))
                }
                .buttonStyle(.link)
                .popover(isPresented: $h.mostrar, arrowEdge: .bottom) { ListaHistorico(h: h) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // O botão fica no canto, sem empurrar o título pra baixo
        .overlay(alignment: .topTrailing) {
            Button(testando ? "Testing…" : (t.fase == .pronto ? "Test again" : "Run test")) { t.iniciar() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(testando)
                .offset(y: -3)
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    private func valorVelocidade(icone: String, nome: String, valor: Double?, ativo: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(nome, systemImage: icone)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ativo ? Color.accentColor : .secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(valor.map(mbps) ?? "—")
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                Text("Mbps").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Lista dos testes já feitos, do mais novo pro mais velho.
struct ListaHistorico: View {
    @ObservedObject var h: HistoricoVelocidade

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Speed test history").font(.headline)
            if h.testes.count > 1 {
                let media = h.testes.map(\.download).reduce(0, +) / Double(h.testes.count)
                Text("Average download \(mbps(media)) Mbps · best \(mbps(h.testes.map(\.download).max() ?? 0)) Mbps")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(h.testes) { t in
                        HStack {
                            Text(t.hora.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Label("\(mbps(t.download))", systemImage: "arrow.down").frame(width: 80, alignment: .leading)
                            Label("\(mbps(t.upload))", systemImage: "arrow.up").frame(width: 70, alignment: .leading)
                        }
                        .font(.callout.monospacedDigit())
                        .padding(.vertical, 5)
                        Divider()
                    }
                }
            }
            .frame(height: min(CGFloat(h.testes.count) * 30 + 4, 300))
            HStack {
                Text("Mbps · saved only on this Mac").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button("Clear history", role: .destructive) { h.apagar(); h.mostrar = false }.controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 340)
    }
}
