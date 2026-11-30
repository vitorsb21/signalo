// Desenha o fundo da janela do instalador (.dmg) do Signalo.
// Uso: swift Ferramentas/gerar-fundo-dmg.swift saida.png [escala]
// A janela tem 680 x 510 pontos (sobra espaço embaixo pra barra do Finder). O ícone do app fica em (170, 140) e o atalho
// de Aplicativos em (510, 140); o empacotar.sh usa essas mesmas posições.
import AppKit

let largura: CGFloat = 680, altura: CGFloat = 510
let escala = CommandLine.arguments.count > 2 ? CGFloat(Double(CommandLine.arguments[2]) ?? 1) : 1

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(largura * escala), pixelsHigh: Int(altura * escala),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: largura, height: altura)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func cor(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(red: r/255, green: g/255, blue: b/255, alpha: a)
}
let azul = cor(10, 132, 255), noite = cor(14, 24, 52), cinza = cor(100, 106, 120)

// Coordenadas com origem no topo, como o Finder
func y(_ topo: CGFloat) -> CGFloat { altura - topo }

func texto(_ s: String, x: CGFloat, topo: CGFloat, tamanho: CGFloat, peso: NSFont.Weight = .regular,
           cor c: NSColor = noite, centro: Bool = false, largura l: CGFloat = 600) {
    let p = NSMutableParagraphStyle()
    p.alignment = centro ? .center : .left
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: tamanho, weight: peso),
                                                .foregroundColor: c, .paragraphStyle: p]
    let a = NSAttributedString(string: s, attributes: attrs)
    let h = a.boundingRect(with: NSSize(width: l, height: 200), options: .usesLineFragmentOrigin).height
    let ox = centro ? x - l / 2 : x
    a.draw(with: NSRect(x: ox, y: y(topo) - h, width: l, height: h), options: .usesLineFragmentOrigin)
}

// Fundo
cor(248, 249, 252).setFill()
NSRect(x: 0, y: 0, width: largura, height: altura).fill()

// Título
texto("Drag Signalo to Applications", x: largura / 2, topo: 26, tamanho: 18, peso: .semibold, centro: true)

// Seta entre os ícones
let seta = NSBezierPath()
seta.move(to: NSPoint(x: 262, y: y(140)))
seta.line(to: NSPoint(x: 410, y: y(140)))
seta.lineWidth = 5
seta.lineCapStyle = .round
azul.withAlphaComponent(0.85).setStroke()
seta.stroke()
let ponta = NSBezierPath()
ponta.move(to: NSPoint(x: 396, y: y(126)))
ponta.line(to: NSPoint(x: 414, y: y(140)))
ponta.line(to: NSPoint(x: 396, y: y(154)))
ponta.lineWidth = 5
ponta.lineCapStyle = .round
ponta.lineJoinStyle = .round
ponta.stroke()

// Cartão de instruções
let cartao = NSRect(x: 30, y: y(458), width: largura - 60, height: 200)
let formaCartao = NSBezierPath(roundedRect: cartao, xRadius: 14, yRadius: 14)
NSColor.white.setFill()
formaCartao.fill()
cor(220, 224, 232).setStroke()
formaCartao.lineWidth = 1
formaCartao.stroke()

texto("First time opening Signalo?", x: 54, topo: 278, tamanho: 15, peso: .semibold)
texto("Signalo is free and isn't registered with Apple, so macOS asks you to allow it once.",
      x: 54, topo: 300, tamanho: 12, cor: cinza, largura: 570)

let passos = [
    "Open Signalo from Applications. When macOS says it can't verify it, click Done.",
    "Open System Settings → Privacy & Security and scroll down.",
    "Click Open Anyway next to Signalo. From then on it opens normally.",
]
for (i, p) in passos.enumerated() {
    let topo: CGFloat = 334 + CGFloat(i) * 36
    let bolinha = NSRect(x: 54, y: y(topo + 20), width: 20, height: 20)
    azul.setFill()
    NSBezierPath(ovalIn: bolinha).fill()
    texto("\(i + 1)", x: 64, topo: topo + 2.5, tamanho: 12, peso: .bold, cor: .white, centro: true, largura: 20)
    texto(p, x: 86, topo: topo + 1.5, tamanho: 13, largura: 540)
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
