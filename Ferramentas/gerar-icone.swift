// Desenha o logotipo do Signalo (1024x1024).
// Uso: swift Ferramentas/gerar-icone.swift saida.png [A|B|C]
import AppKit

let tam: CGFloat = 1024
let variante = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "B"

func cor(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(red: r/255, green: g/255, blue: b/255, alpha: a)
}
let vermelho = cor(255, 69, 58), amarelo = cor(255, 204, 0), verde = cor(48, 209, 88)
let noite = cor(14, 24, 52)

// Arco com degradê feito de pedacinhos
func arcoDegrade(centro: NSPoint, raio: CGFloat, de: CGFloat, ate: CGFloat, largura: CGFloat, cores: [NSColor]) {
    let passos = 160
    func corNo(_ t: CGFloat) -> NSColor {
        let pos = t * CGFloat(cores.count - 1)
        let i = min(Int(pos), cores.count - 2)
        return cores[i].blended(withFraction: pos - CGFloat(i), of: cores[i + 1])!
    }
    for i in 0..<passos {
        let t0 = CGFloat(i) / CGFloat(passos), t1 = CGFloat(i + 1) / CGFloat(passos)
        let p = NSBezierPath()
        p.appendArc(withCenter: centro, radius: raio, startAngle: de + (ate - de) * t0,
                    endAngle: de + (ate - de) * t1 + (ate < de ? -0.5 : 0.5), clockwise: ate < de)
        p.lineWidth = largura
        p.lineCapStyle = .butt
        corNo(t0).setStroke(); p.stroke()
    }
    // pontas arredondadas
    for (ang, c) in [(de, cores.first!), (ate, cores.last!)] {
        let r = ang * .pi / 180
        let pt = NSPoint(x: centro.x + cos(r) * raio, y: centro.y + sin(r) * raio)
        c.setFill()
        NSBezierPath(ovalIn: NSRect(x: pt.x - largura/2, y: pt.y - largura/2, width: largura, height: largura)).fill()
    }
}

func ponteiro(centro: NSPoint, graus: CGFloat, comprimento: CGFloat, largura: CGFloat, cor c: NSColor) {
    let a = graus * .pi / 180
    let p = NSBezierPath()
    p.move(to: centro)
    p.line(to: NSPoint(x: centro.x + cos(a) * comprimento, y: centro.y + sin(a) * comprimento))
    p.lineWidth = largura
    p.lineCapStyle = .round
    c.setStroke(); p.stroke()
    c.setFill()
    let r = largura * 1.1
    NSBezierPath(ovalIn: NSRect(x: centro.x - r, y: centro.y - r, width: r*2, height: r*2)).fill()
}

let img = NSImage(size: NSSize(width: tam, height: tam))
img.lockFocus()
let caixa = NSRect(x: 100, y: 100, width: 824, height: 824)
let fundo = NSBezierPath(roundedRect: caixa, xRadius: 185, yRadius: 185)

switch variante {
case "B":
    // Símbolo de Wi-Fi: o arco de fora é o medidor colorido
    noite.setFill(); fundo.fill()
    let c = NSPoint(x: 512, y: 300)
    for (raio, cr) in [(165.0, NSColor.white), (290.0, NSColor.white)] {
        let p = NSBezierPath()
        p.appendArc(withCenter: c, radius: raio, startAngle: 45, endAngle: 135)
        p.lineWidth = 74; p.lineCapStyle = .round
        cr.setStroke(); p.stroke()
    }
    arcoDegrade(centro: c, raio: 415, de: 135, ate: 45, largura: 74, cores: [vermelho, amarelo, verde])
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: c.x - 56, y: c.y - 56, width: 112, height: 112)).fill()
case "C":
    // Fundo claro, só o arco e o ponteiro escuro
    cor(248, 249, 252).setFill(); fundo.fill()
    let c = NSPoint(x: 512, y: 430)
    arcoDegrade(centro: c, raio: 290, de: 200, ate: -20, largura: 96, cores: [vermelho, amarelo, verde])
    ponteiro(centro: c, graus: 40, comprimento: 220, largura: 44, cor: noite)
default:
    // A: fundo escuro, só o arco e o ponteiro branco
    noite.setFill(); fundo.fill()
    let c = NSPoint(x: 512, y: 430)
    arcoDegrade(centro: c, raio: 290, de: 200, ate: -20, largura: 96, cores: [vermelho, amarelo, verde])
    ponteiro(centro: c, graus: 40, comprimento: 220, largura: 44, cor: .white)
}

img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
