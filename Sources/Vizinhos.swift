import SwiftUI
import CoreWLAN

// MARK: - Canais vizinhos
//
// Conta as redes Wi‑Fi em volta que usam o mesmo pedaço do ar que a sua. Só a quantidade,
// o canal e a força de cada uma. O nome das redes dos vizinhos nunca aparece nem fica guardado:
// ele só é usado, na memória, pra não contar a sua própria rede como vizinha.
// Igual à aba Vizinhos do Signalo do Android.

/// Uma rede vista na busca, já sem nada que identifique o vizinho.
struct RedeVista: Sendable {
    let canal: Int
    let banda: String
    let largura: Int      // MHz
    let rssi: Int
    let minha: Bool       // é a sua rede (ou outra do seu modem, como a de convidados)
}

struct Vizinho: Identifiable {
    let id: Int           // só pra bolinha ficar sempre no mesmo lugar do radar
    let canal: Int
    let rssi: Int
    let divide: Bool
}

struct OpcaoCanal: Identifiable, Equatable {
    var id: Int { canal }
    let canal: Int
    let redes: Int
    let carga: Int
}

struct AnaliseVizinhos {
    var meuCanal = 0
    var banda = "—"
    var vizinhos: [Vizinho] = []
    var opcoes: [OpcaoCanal] = []
    var melhor: OpcaoCanal?
    var noMeuCanal: [Vizinho] { vizinhos.filter(\.divide) }
    var pertoNoMeuCanal: Int { noMeuCanal.filter { $0.rssi >= -60 }.count }
}

/// As fortes atrapalham mais: bem perto vale 3, médio 2, longe 1.
private func peso(_ rssi: Int) -> Int { rssi >= -60 ? 3 : rssi >= -75 ? 2 : 1 }

private func frequencia(_ canal: Int, _ banda: String) -> Int {
    switch banda {
    case "2.4 GHz": return canal == 14 ? 2484 : 2407 + canal * 5
    case "6 GHz": return 5950 + canal * 5
    default: return 5000 + canal * 5
    }
}

/// O pedaço do ar (em MHz) que a rede ocupa, pelo canal e pela largura.
private func faixa(canal: Int, banda: String, largura: Int) -> ClosedRange<Int> {
    let f = frequencia(canal, banda)
    if largura <= 20 || banda == "2.4 GHz" { return (f - 10)...(f + 10) }
    let inicio: Int
    if banda == "5 GHz" {
        let blocos: [Int] = largura == 40 ? [36, 44, 52, 60, 100, 108, 116, 124, 132, 140, 149, 157]
            : largura == 80 ? [36, 52, 100, 116, 132, 149] : [36, 100]
        inicio = blocos.last { $0 <= canal } ?? canal
    } else {
        let tam = largura / 5
        inicio = 1 + ((canal - 1) / tam) * tam
    }
    let fi = frequencia(inicio, banda) - 10
    return fi...(fi + largura)
}

private func cruza(_ a: ClosedRange<Int>, _ b: ClosedRange<Int>) -> Bool { a.lowerBound < b.upperBound && b.lowerBound < a.upperBound }

/// Canais que dá pra sugerir, do mesmo tamanho que o seu. Só os que todo modem aceita (sem DFS).
private func candidatos(_ banda: String, _ largura: Int) -> [Int] {
    switch banda {
    case "2.4 GHz": return [1, 6, 11]
    case "5 GHz":
        switch largura {
        case ...20: return [36, 40, 44, 48, 149, 153, 157, 161]
        case 40: return [36, 44, 149, 157]
        case 80: return [36, 149]
        default: return []
        }
    default: return []
    }
}

func analisar(_ redes: [RedeVista], meuCanal: Int, banda: String, minhaLargura: Int) -> AnaliseVizinhos {
    let minhaFaixa = faixa(canal: meuCanal, banda: banda, largura: minhaLargura)
    let vizinhos = redes.enumerated()
        .filter { !$0.element.minha && $0.element.banda == banda }
        .map { i, r in
            Vizinho(id: (r.canal * 131 + r.rssi * 17 + i * 53) & 0xffff, canal: r.canal, rssi: r.rssi,
                    divide: cruza(faixa(canal: r.canal, banda: banda, largura: r.largura), minhaFaixa))
        }
    func opcao(_ c: Int, _ f: ClosedRange<Int>) -> OpcaoCanal {
        let ali = redes.filter { !$0.minha && $0.banda == banda && cruza(faixa(canal: $0.canal, banda: banda, largura: $0.largura), f) }
        return OpcaoCanal(canal: c, redes: ali.count, carga: ali.reduce(0) { $0 + peso($1.rssi) })
    }
    let atual = opcao(meuCanal, minhaFaixa)
    let outras = candidatos(banda, minhaLargura)
        .map { ($0, faixa(canal: $0, banda: banda, largura: minhaLargura)) }
        .filter { !cruza($0.1, minhaFaixa) }
        .map { opcao($0.0, $0.1) }
    // Só sugere trocar quando a diferença é de verdade (pelo menos 2 "pesos" a menos)
    let melhor = outras.min { $0.carga < $1.carga }.flatMap { atual.carga - $0.carga >= 2 ? $0 : nil }
    return AnaliseVizinhos(meuCanal: meuCanal, banda: banda, vizinhos: vizinhos,
                           opcoes: ([atual] + outras).sorted { $0.canal < $1.canal }, melhor: melhor)
}

private func nomeBanda(_ b: CWChannelBand?) -> String {
    switch b {
    case .band2GHz: return "2.4 GHz"
    case .band5GHz: return "5 GHz"
    case .band6GHz: return "6 GHz"
    default: return "—"
    }
}

private func mhz(_ w: CWChannelWidth?) -> Int {
    switch w {
    case .width40MHz: return 40
    case .width80MHz: return 80
    case .width160MHz: return 160
    default: return 20
    }
}

/// Faz a busca (leva uns 3 s e corta o Wi‑Fi por um instante, então no máximo a cada 45 s).
@MainActor
final class ScannerVizinhos: ObservableObject {
    @Published var analise = AnaliseVizinhos()
    @Published var buscando = false
    @Published var ultimaBusca: Date?
    @Published var erro = false
    @Published var selecionado: Int?
    @Published var mostrarComo = false
    @Published var mostrarExplicacao = false
    @Published var antesDepois: (antes: (Int, Int), agora: (Int, Int))?
    private var tarefa: Task<Void, Never>?

    func comecar() {
        guard tarefa == nil else { return }
        tarefa = Task { [weak self] in
            while !Task.isCancelled {
                await self?.buscar()
                try? await Task.sleep(nanoseconds: 45_000_000_000)
            }
        }
    }

    func parar() { tarefa?.cancel(); tarefa = nil }

    func buscar() async {
        guard !buscando else { return }
        buscando = true
        let resultado: (redes: [RedeVista], canal: Int, banda: String, largura: Int)? = await Task.detached {
            guard let wifi = CWWiFiClient.shared().interface(), let meu = wifi.wlanChannel(),
                  let achadas = try? wifi.scanForNetworks(withSSID: nil) else { return nil }
            let meuNome = wifi.ssid()
            let meuModem = wifi.bssid()?.lowercased().prefix(14)
            let minhaBanda = nomeBanda(meu.channelBand)
            let lista = Array(achadas)
            var redes = lista.map { r -> RedeVista in
                let doMeuModem = (meuNome != nil && r.ssid == meuNome) ||
                    (meuModem != nil && r.bssid?.lowercased().prefix(14) == meuModem)
                return RedeVista(canal: r.wlanChannel?.channelNumber ?? 0, banda: nomeBanda(r.wlanChannel?.channelBand),
                                 largura: mhz(r.wlanChannel?.channelWidth), rssi: r.rssiValue, minha: doMeuModem)
            }
            // Rede que veio sem nome (sem a Localização, ou o macOS escondeu mesmo assim): conta como sua
            // se está no seu canal com o sinal quase igual ao seu. O mesmo modem costuma ter mais de um
            // nome (convidados, mesh), e todos chegam com a mesma força.
            for (i, r) in lista.enumerated() where r.ssid == nil
                && redes[i].canal == meu.channelNumber && redes[i].banda == minhaBanda
                && abs(redes[i].rssi - wifi.rssiValue()) <= 8 {
                let v = redes[i]
                redes[i] = RedeVista(canal: v.canal, banda: v.banda, largura: v.largura, rssi: v.rssi, minha: true)
            }
            return (redes, meu.channelNumber, minhaBanda, mhz(meu.channelWidth))
        }.value
        buscando = false
        guard var resultado else { erro = true; return }
        // Pra foto/teste: SIGNALO_TESTE=cheio finge um canal 6 lotado em 2.4 GHz
        if ProcessInfo.processInfo.environment["SIGNALO_TESTE"] == "cheio" {
            let r = { (c: Int, d: Int) in RedeVista(canal: c, banda: "2.4 GHz", largura: 20, rssi: d, minha: false) }
            resultado = ([r(6, -52), r(6, -57), r(6, -70), r(6, -80), r(6, -88), r(1, -72), r(1, -84), r(11, -86), r(3, -90)], 6, "2.4 GHz", 20)
        }
        erro = false
        ultimaBusca = Date()
        analise = analisar(resultado.redes, meuCanal: resultado.canal, banda: resultado.banda, minhaLargura: resultado.largura)
        lembrarCanal()
    }

    // Antes e depois: se o seu canal mudou desde a última busca, mostra a comparação
    private func lembrarCanal() {
        let chave = "vizinhos|\(analise.banda)"
        let hoje = (analise.meuCanal, analise.noMeuCanal.count)
        if let s = UserDefaults.standard.string(forKey: chave) {
            let p = s.split(separator: ";").compactMap { Int($0) }
            if p.count == 2, p[0] != hoje.0 { antesDepois = ((p[0], p[1]), hoje) }
        }
        UserDefaults.standard.set("\(hoje.0);\(hoje.1)", forKey: chave)
    }
}

// MARK: - Tela

private func redes(_ n: Int) -> String { n == 0 ? "no networks" : n == 1 ? "1 network" : "\(n) networks" }
private func vizinhosTexto(_ n: Int) -> String { n == 0 ? "no neighbors" : n == 1 ? "1 neighbor" : "\(n) neighbors" }

struct PainelVizinhos: View {
    @StateObject private var s = ScannerVizinhos()

    var body: some View {
        let a = s.analise
        HStack(alignment: .top, spacing: 28) {
            // Esquerda: o radar, com a legenda e a dica logo embaixo
            VStack(spacing: 10) {
                RadarVizinhos(analise: a, selecionado: s.selecionado) { s.selecionado = $0 }
                    .frame(width: 440, height: 440)
                HStack(spacing: 16) {
                    legenda(.red, "on your channel (\(a.noMeuCanal.count))")
                    legenda(.secondary.opacity(0.6), "other channels (\(a.vizinhos.count - a.noMeuCanal.count))")
                }
                Group {
                    if let v = a.vizinhos.first(where: { $0.id == s.selecionado }) {
                        Text("Channel \(v.canal) · \(v.rssi) dBm · \(v.rssi >= -60 ? "very close" : v.rssi >= -75 ? "medium" : "far"). ")
                        + Text(v.divide ? "It shares the air with your network." : "It's on another channel, so it doesn't get in the way.")
                    } else {
                        Text("Click a dot to see its channel.")
                    }
                }
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(width: 400)
            }
            .font(.system(size: 14))

            // Direita: só a resposta pra "preciso fazer alguma coisa?"
            VStack(alignment: .leading, spacing: 0) {
                Text("Neighbor channels").font(.system(size: 30, weight: .bold, design: .rounded))
                HStack(spacing: 4) {
                    Text(s.ultimaBusca == nil ? "Looking for networks…" : "\(redes(a.vizinhos.count).capitalizedFirst) around you ·")
                        .foregroundStyle(.secondary)
                    Button("What is this?") { s.mostrarExplicacao = true }.buttonStyle(.link)
                }
                .font(.system(size: 16))
                .padding(.top, 2)

                if s.ultimaBusca != nil {
                    veredito(a).padding(.top, 34)
                }

                if let ad = s.antesDepois {
                    Label("Before: channel \(ad.antes.0), \(vizinhosTexto(ad.antes.1)) sharing it. Now: channel \(ad.agora.0), \(vizinhosTexto(ad.agora.1)).",
                          systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 15)).foregroundStyle(.green)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 18)
                }

                HStack(spacing: 4) {
                    if s.erro {
                        Text("Couldn't search. Make sure Wi‑Fi is on ·").foregroundStyle(.orange)
                    } else if s.buscando {
                        Text("Searching…").foregroundStyle(.secondary)
                    } else if let u = s.ultimaBusca {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            let seg = Int(ctx.date.timeIntervalSince(u))
                            Text(seg < 5 ? "Checked just now ·" : seg < 60 ? "Checked \(seg) s ago ·" : "Checked \(seg / 60) min ago ·")
                        }
                        .foregroundStyle(.secondary)
                    }
                    if !s.buscando { Button("Search again") { Task { await s.buscar() } }.buttonStyle(.link) }
                }
                .font(.system(size: 14))
                .padding(.top, 28)
            }
            .frame(width: 360, alignment: .topLeading)
            .padding(.top, 20)
        }
        .onAppear {
            s.comecar()
            // Pra foto/teste: SIGNALO_TESTE=explicacao abre a explicação direto
            if ProcessInfo.processInfo.environment["SIGNALO_TESTE"] == "explicacao" { s.mostrarExplicacao = true }
        }
        .onDisappear { s.parar() }
        .sheet(isPresented: $s.mostrarExplicacao) { ExplicacaoVizinhos { s.mostrarExplicacao = false } }
        .sheet(isPresented: $s.mostrarComo) { ComoMudarCanal(sugerido: a.melhor?.canal) { s.mostrarComo = false } }
    }

    private func legenda(_ cor: Color, _ texto: String) -> some View {
        HStack(spacing: 6) { Circle().fill(cor).frame(width: 9, height: 9); Text(texto).foregroundStyle(.secondary) }
    }

    @ViewBuilder
    private func veredito(_ a: AnaliseVizinhos) -> some View {
        let n = a.noMeuCanal.count, perto = a.pertoNoMeuCanal, c = a.meuCanal
        let quem = perto > 0 ? (perto == 1 ? "1 neighbor very close also uses" : "\(perto) neighbors very close also use")
                             : (n == 1 ? "1 neighbor also uses" : "\(n) neighbors also use")
        let (icone, cor, titulo, frase): (String, Color, String, String) =
            n == 0 ? ("checkmark", .green, "Your channel is all yours", "No network nearby is using channel \(c).")
            : a.melhor != nil ? ("exclamationmark.triangle.fill", perto > 0 ? .red : .orange, "Your channel is crowded",
                                 "\(quem) channel \(c). Channel \(a.melhor!.canal) is much clearer.")
            : perto == 0 ? ("checkmark", .green, "You're fine",
                            "\(quem) channel \(c), but \(n == 1 ? "it's" : "they're") far away. No need to change anything.")
            : ("exclamationmark", .orange, "Your channel is busy",
               "\(quem) channel \(c), but the other channels aren't any clearer, so changing won't help.")
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icone)
                    .font(.system(size: 18, weight: .bold)).foregroundStyle(cor)
                    .frame(width: 40, height: 40)
                    .background(cor.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(titulo).font(.system(size: 26, weight: .semibold, design: .rounded)).foregroundStyle(cor)
                    Text(frase).font(.system(size: 17)).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let m = a.melhor, let atual = a.opcoes.first(where: { $0.canal == c }) {
                HStack(spacing: 10) {
                    canalTag(atual, destaque: .accentColor, fundo: false)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    canalTag(m, destaque: .green, fundo: true)
                }
                .padding(.leading, 52)
                Button("How do I change it?") { s.mostrarComo = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.leading, 52)
            }
        }
    }

    private func canalTag(_ o: OpcaoCanal, destaque: Color, fundo: Bool) -> some View {
        (Text("\(o.canal)").fontWeight(.semibold) + Text(" · \(redes(o.redes))").foregroundColor(fundo ? destaque : .secondary))
            .font(.system(size: 16))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(fundo ? destaque.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(destaque, lineWidth: 1.5))
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// O radar dos vizinhos: a sua rede no meio e as outras em volta. Mais perto do meio, sinal mais forte.
struct RadarVizinhos: View {
    let analise: AnaliseVizinhos
    let selecionado: Int?
    let tocar: (Int?) -> Void

    var body: some View {
        GeometryReader { g in
            let r = min(g.size.width, g.size.height) / 2 - 14
            let centro = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            ZStack {
                // Anéis: bem perto (até −60 dBm), médio (até −75) e longe (até −90)
                ForEach([(1.0, 0.04), (0.75, 0.07), (0.5, 0.11)], id: \.0) { frac, alfa in
                    Circle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .overlay(Circle().fill(Color.red.opacity(alfa)))
                        .overlay(Circle().stroke(Color.primary.opacity(0.15), lineWidth: 1.2))
                        .frame(width: r * 2 * frac, height: r * 2 * frac)
                        .position(centro)
                }
                .contentShape(Rectangle())
                .onTapGesture { tocar(nil) }

                ForEach(analise.vizinhos.sorted { !$0.divide && $1.divide }) { v in
                    let frac = min(max((-30 - Double(v.rssi)) / 60, 0.32), 1)
                    let ang = Double(v.id % 360) * .pi / 180
                    let tam: CGFloat = v.divide ? (v.rssi >= -60 ? 18 : v.rssi >= -75 ? 16 : 14) : 12
                    Circle()
                        .fill(v.divide ? Color.red.opacity(v.rssi >= -60 ? 1 : v.rssi >= -75 ? 0.8 : 0.55)
                                       : Color.secondary.opacity(0.45))
                        .frame(width: tam, height: tam)
                        .overlay(Circle().stroke(Color.accentColor, lineWidth: 2.5).padding(-5)
                            .opacity(v.id == selecionado ? 1 : 0))
                        .contentShape(Circle().inset(by: -8))
                        .onTapGesture { tocar(v.id) }
                        .position(x: centro.x + cos(ang) * r * frac, y: centro.y + sin(ang) * r * frac)
                        .transition(.scale)
                }

                ForEach(Array(zip([0.5, 0.75, 1.0], ["very close", "medium", "far"])), id: \.0) { frac, nome in
                    Text(nome)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary.opacity(0.75))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color(nsColor: .windowBackgroundColor), in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(0.2), lineWidth: 1))
                        .position(x: centro.x, y: centro.y - r * frac)
                        .allowsHitTesting(false)
                }

                // A sua rede no meio
                ZStack {
                    Circle().fill(Color.accentColor.opacity(0.25)).frame(width: 52, height: 52)
                    Circle().fill(Color.accentColor).frame(width: 40, height: 40)
                    Image(systemName: "wifi").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                }
                .position(centro)
                .allowsHitTesting(false)
                Text("Your network")
                    .font(.system(size: 14, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color(nsColor: .windowBackgroundColor), in: Capsule())
                    .position(x: centro.x, y: centro.y + 38)
                    .allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.5), value: analise.vizinhos.map(\.id))
        }
    }
}

/// Passo a passo pra trocar o canal no modem, com o botão que abre a página dele.
struct ComoMudarCanal: View {
    let sugerido: Int?
    let fechar: () -> Void
    @StateObject private var modem = EnderecoModem()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Changing your router's channel").font(.system(size: 22, weight: .bold))
            Text("1. Open your router's page (button below). It asks for the user and password on the label under the router.")
            Text("2. Find the Wi‑Fi settings (sometimes called Wireless).")
            Text(sugerido.map { "3. Change Channel from Auto to \($0) and save." } ?? "3. Change Channel from Auto to the clearest one and save.")
            Text("4. The Wi‑Fi drops for a few seconds. Then come back and press Search again to see the before and after.")
            HStack {
                Spacer()
                Button("Close", action: fechar).keyboardShortcut(.cancelAction)
                if let e = modem.endereco, let url = URL(string: "http://\(e)") {
                    Link("Open router page", destination: url).buttonStyle(.borderedProminent)
                }
            }
            .padding(.top, 6)
        }
        .font(.system(size: 15))
        .fixedSize(horizontal: false, vertical: true)
        .padding(28)
        .frame(width: 500)
    }
}

@MainActor
final class EnderecoModem: ObservableObject {
    @Published var endereco: String?
    init() { Task { self.endereco = await enderecoDoModem() } }
}

/// "What is this?": explica a aba pra quem não entende nada de tecnologia.
struct ExplicacaoVizinhos: View {
    let fechar: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What are neighbor channels?").font(.system(size: 22, weight: .bold))
            item("wifi", "Your Wi‑Fi uses a lane",
                 "Your router talks to your devices through the air, on a kind of lane called a channel.")
            item("person.3.fill", "Your neighbors use lanes too",
                 "When several routers share the same lane, it's like many people talking at once in the same room: everyone has to wait their turn, and the internet gets slower.")
            item("circle.dotted", "What the dots mean",
                 "Each dot is a network nearby. Red dots share your lane. The closer to the middle, the stronger that neighbor's signal, and the more it gets in the way.")
            item("arrow.triangle.swap", "What you can do",
                 "If your lane is crowded, Signalo shows you a clearer one and how to switch to it on your router. It never changes anything by itself.")
            item("lock.fill", "Your neighbors' privacy",
                 "Signalo only counts the networks around you. It never shows or saves their names.")
            HStack {
                Spacer()
                Button("Got it", action: fechar).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(30)
        .frame(width: 540)
    }

    private func item(_ icone: String, _ titulo: String, _ texto: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icone).font(.system(size: 16)).foregroundStyle(Color.accentColor).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.system(size: 15, weight: .semibold))
                Text(texto).font(.system(size: 15)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
