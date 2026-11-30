import SwiftUI

// MARK: - Conta da distância
//
// O sinal perde força de um jeito previsível conforme se afasta do modem:
//   sinal = sinalA1Metro - 10 × perda × log10(distância)
// "perda" vale ~2 no ar livre e ~3 dentro de casa (paredes, móveis).
// Invertendo a conta, dá pra estimar a distância a partir do sinal.

struct ModeloAlcance {
    var sinalA1Metro: Double       // dBm medidos a 1 metro do modem
    var perda: Double = 3.0        // dentro de casa

    func distancia(_ rssi: Double, perda p: Double? = nil) -> Double {
        pow(10, (sinalA1Metro - rssi) / (10 * (p ?? perda)))
    }

    // Zonas: até onde cada nível de sinal chega
    static let zonas: [(limite: Double, nome: String, cor: Color)] = [
        (-60, "Excellent", .green),
        (-67, "Good", .mint),
        (-75, "Weak", .orange),
        (-82, "Edge", .red),
    ]
}

func sinalPadraoA1Metro(banda: String) -> Double {
    switch banda {
    case "2.4 GHz": return -30
    case "6 GHz": return -40
    default: return -36
    }
}

// Metros ou pés (EUA e Reino Unido usam pés pra distância)
func usarPes() -> Bool {
    if let u = UserDefaults.standard.string(forKey: "unidade") { return u == "ft" }
    let sistema = Locale.current.measurementSystem
    return sistema == .us || sistema == .uk
}

func metros(_ d: Double) -> String {
    if usarPes() {
        let ft = d * 3.28084
        return ft < 10 ? String(format: "%.1f ft", ft) : "\(Int(ft.rounded())) ft"
    }
    return d < 10 ? String(format: "%.1f m", d) : "\(Int(d.rounded())) m"
}

// MARK: - Tela

struct PainelAlcance: View {
    @ObservedObject var m: MedidorWiFi
    @AppStorage("calibracoes") private var calibracoesTexto = "{}"
    @AppStorage("unidade") private var unidade = usarPes() ? "ft" : "m"

    // Média dos últimos 5 segundos, pra a bolinha não ficar pulando
    private var sinalSuave: Double {
        let ultimos = m.historico.suffix(5).map { Double($0.rssi) }
        return ultimos.isEmpty ? Double(m.rssi) : ultimos.reduce(0, +) / Double(ultimos.count)
    }

    private var chave: String { "\(m.rede)|\(m.banda)" }

    private var calibracoes: [String: Double] {
        (try? JSONDecoder().decode([String: Double].self, from: Data(calibracoesTexto.utf8))) ?? [:]
    }

    private var calibrado: Bool { calibracoes[chave] != nil }

    private var modelo: ModeloAlcance {
        ModeloAlcance(sinalA1Metro: calibracoes[chave] ?? sinalPadraoA1Metro(banda: m.banda))
    }

    private func salvarCalibracao(_ valor: Double?) {
        var c = calibracoes
        c[chave] = valor
        if let d = try? JSONEncoder().encode(c) { calibracoesTexto = String(decoding: d, as: UTF8.self) }
    }

    var body: some View {
        let mod = modelo
        let raioTotal = mod.distancia(ModeloAlcance.zonas.last!.limite)
        let raioBom = mod.distancia(-67)
        let voce = min(mod.distancia(sinalSuave), raioTotal)
        let perto = mod.distancia(sinalSuave, perda: 3.5)
        let longe = mod.distancia(sinalSuave, perda: 2.6)
        let fracao = voce / raioTotal

        HStack(alignment: .top, spacing: 28) {
            Radar(modelo: mod, raioTotal: raioTotal, voce: voce, unidade: unidade)
                .frame(width: 480, height: 480)

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("You're about").font(.headline).foregroundStyle(.secondary)
                        Spacer()
                        Picker("Units", selection: $unidade) {
                            Text("Meters").tag("m")
                            Text("Feet").tag("ft")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 130)
                    }
                    Text("\(metros(perto)) – \(metros(longe))")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("from your router (in a straight line). Each wall makes it look farther than it is.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Router range").font(.headline)
                    ForEach(Array(ModeloAlcance.zonas.enumerated()), id: \.offset) { i, z in
                        HStack {
                            Circle().fill(z.cor).frame(width: 10, height: 10)
                            Text(z.nome).frame(width: 80, alignment: .leading)
                            Text(i == 0 ? "up to \(metros(mod.distancia(z.limite)))"
                                        : "\(metros(mod.distancia(ModeloAlcance.zonas[i-1].limite))) – \(metros(mod.distancia(z.limite)))")
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))

                Text(resumo(fracao: fracao, raioBom: raioBom))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)

                if m.banda == "5 GHz" || m.banda == "6 GHz" {
                    let mod24 = ModeloAlcance(sinalA1Metro: mod.sinalA1Metro + (m.banda == "5 GHz" ? 6 : 10))
                    Label("On 2.4 GHz this router would reach about \(metros(mod24.distancia(-67))) with good signal, but slower.",
                          systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(calibrado ? "Calibrated for this network ✓" : "Want it more accurate?")
                        .font(.caption.weight(.semibold))
                    Text("Stand right next to the router (about \(usarPes() ? "3 ft" : "1 m") away) and press the button. Signalo will learn how strong your router is.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("I'm next to the router") { salvarCalibracao(sinalSuave) }
                        if calibrado {
                            Button("Reset") { salvarCalibracao(nil) }
                        }
                    }
                    .controlSize(.small)
                }
            }
            .frame(width: 330)
        }
    }

    private func resumo(fracao: Double, raioBom: Double) -> String {
        switch fracao {
        case ..<0.35: return "You're well inside the strong zone. Good signal covers roughly \(metros(raioBom)) around the router."
        case ..<0.6: return "You're comfortably in range. Good signal reaches about \(metros(raioBom)) from the router."
        case ..<0.8: return "You're getting toward the edge. Past ~\(metros(raioBom)) things start to slow down."
        default: return "You're near the edge of the range. Moving closer, or adding a mesh/extender, would help."
        }
    }
}

// MARK: - Radar

struct Radar: View {
    let modelo: ModeloAlcance
    let raioTotal: Double
    let voce: Double
    let unidade: String   // só pra redesenhar quando a unidade muda

    var body: some View {
        GeometryReader { g in
            let tam = min(g.size.width, g.size.height)
            let r = tam / 2 - 14
            // Escala de raiz: a parte perto do modem fica maior, onde a gente mais anda
            let px: (Double) -> Double = { d in sqrt(max(d, 0) / raioTotal) * r }
            let centro = CGPoint(x: g.size.width / 2, y: g.size.height / 2)

            ZStack {
                // Zonas, da maior pra menor
                ForEach(Array(ModeloAlcance.zonas.enumerated().reversed()), id: \.offset) { _, z in
                    let raio = px(modelo.distancia(z.limite))
                    Circle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .overlay(Circle().fill(z.cor.opacity(0.2)))
                        .overlay(Circle().stroke(z.cor.opacity(0.55), lineWidth: 1.5))
                        .frame(width: raio * 2, height: raio * 2)
                        .position(centro)
                }

                // A distância de cada zona, em cima da própria borda
                ForEach(Array(ModeloAlcance.zonas.enumerated()), id: \.offset) { _, z in
                    let raio = px(modelo.distancia(z.limite))
                    Text(metros(modelo.distancia(z.limite)))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.75))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color(nsColor: .windowBackgroundColor), in: Capsule())
                        .overlay(Capsule().stroke(z.cor.opacity(0.7), lineWidth: 1.2))
                        .position(x: centro.x, y: centro.y - raio)
                }

                // Modem no centro
                ZStack {
                    Circle().fill(.background).frame(width: 40, height: 40)
                        .shadow(color: .black.opacity(0.15), radius: 4)
                    Image(systemName: "wifi.router.fill").font(.system(size: 18)).foregroundStyle(Color.accentColor)
                }
                .position(centro)

                // Você
                let angulo = -Double.pi / 4
                let pos = CGPoint(x: centro.x + cos(angulo) * max(px(voce), 34),
                                  y: centro.y + sin(angulo) * max(px(voce), 34))
                Path { p in p.move(to: centro); p.addLine(to: pos) }
                    .stroke(Color.primary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                ZStack {
                    Circle().fill(Color.accentColor.opacity(0.25)).frame(width: 34, height: 34)
                    Circle().fill(Color.accentColor).frame(width: 16, height: 16)
                        .overlay(Circle().stroke(.white, lineWidth: 2.5))
                }
                .position(pos)
                .animation(.easeInOut(duration: 0.8), value: voce)
                Text("You")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.background, in: Capsule())
                    .position(x: pos.x + 26, y: pos.y - 18)
                    .animation(.easeInOut(duration: 0.8), value: voce)
            }
        }
    }
}
