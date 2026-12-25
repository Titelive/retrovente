// L'icône de RetroRevente dessinée dans l'app : l'étiquette seule, sans carré de fond,
// avec sa ficelle et son soleil couchant ; elle se balance autour de son œillet.
// Mêmes formes que l'icône de l'app (gabarit 1024 × 1024 de macOS).
import SwiftUI

struct IconeEtiquette: View, Animatable {
    /// Angle de balancement de l'étiquette, en degrés, autour de l'œillet.
    var balancement: Double = 0
    var animatableData: Double {
        get { balancement }
        set { balancement = newValue }
    }

    private static func c(_ hex: UInt32) -> Color { Color(nsColor: NSColor(hex: hex)) }

    var body: some View {
        Canvas { ctx, taille in
            let s = min(taille.width, taille.height) / 1024
            ctx.scaleBy(x: s, y: s)
            // Étiquette seule, sans carré de fond : inclinée de 32°, agrandie pour remplir l'icône
            // (un peu de marge pour qu'elle puisse se balancer sans sortir du cadre).
            var e = ctx
            e.translateBy(x: 552.5, y: 532); e.rotate(by: .degrees(-32)); e.scaleBy(x: 1.4469, y: 1.4469); e.translateBy(x: -470, y: -512)
            // La ficelle ne bouge pas : l'étiquette pend à son bout.
            var ficelle = Path(); ficelle.move(to: CGPoint(x: 262, y: 512))
            ficelle.addCurve(to: CGPoint(x: 205, y: 335), control1: CGPoint(x: 150, y: 520), control2: CGPoint(x: 120, y: 400))
            // Liseré foncé sous la ficelle : elle reste visible sur un fond clair.
            e.stroke(ficelle, with: .color(Self.c(0x8A1450)), style: StrokeStyle(lineWidth: 22, lineCap: .round))
            e.stroke(ficelle, with: .color(Self.c(0xFFF4E2)), style: StrokeStyle(lineWidth: 13, lineCap: .round))
            // L'étiquette se balance autour de l'œillet.
            e.translateBy(x: 262, y: 512); e.rotate(by: .degrees(balancement)); e.translateBy(x: -262, y: -512)
            var forme = e
            forme.addFilter(.shadow(color: Self.c(0x8A1450).opacity(0.4), radius: 16, x: 0, y: 12))
            forme.fill(Self.etiquette, with: .linearGradient(Gradient(colors: [Self.c(0xFFFDF6), Self.c(0xFFEBCF)]),
                                                             startPoint: CGPoint(x: 470, y: 392), endPoint: CGPoint(x: 470, y: 632)))
            // Liseré orange et rose : sans lui, l'étiquette crème se perd sur un fond clair.
            e.stroke(Self.etiquette, with: .linearGradient(Gradient(colors: [Self.c(0xFF8A2B), Self.c(0xF23D84)]),
                                                           startPoint: CGPoint(x: 470, y: 392), endPoint: CGPoint(x: 470, y: 632)), lineWidth: 16)
            // Œillet
            let oeil = Path(ellipseIn: CGRect(x: 238, y: 488, width: 48, height: 48))
            e.fill(oeil, with: .color(Self.c(0x8A1450)))
            e.stroke(oeil, with: .color(Self.c(0xFFF3A3)), lineWidth: 7)
            // Soleil couchant jaune et rose : bandes crème horizontales (contre-rotation de l'inclinaison).
            let cx: CGFloat = 530, r: CGFloat = 92
            var sol = e
            sol.translateBy(x: cx, y: 512); sol.rotate(by: .degrees(32)); sol.translateBy(x: -cx, y: -512)
            let disque = Path(ellipseIn: CGRect(x: cx - r, y: 512 - r, width: 2 * r, height: 2 * r))
            sol.clip(to: disque)
            sol.fill(disque, with: .linearGradient(Gradient(colors: [Self.c(0xFFC928), Self.c(0xFF4F8B)]),
                                                   startPoint: CGPoint(x: cx, y: 512 - r), endPoint: CGPoint(x: cx, y: 512 + r)))
            var y = 512 + r * 0.12, h = r * 0.08
            for _ in 0..<4 {
                sol.fill(Path(CGRect(x: cx - r - 5, y: y, width: 2 * r + 10, height: h)), with: .color(Self.c(0xFFF4E2)))
                y += h + r * 0.11; h += r * 0.04
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// Contour de l'étiquette : rectangle arrondi, pointe à gauche.
    private static let etiquette: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 300, y: 392)); p.addLine(to: CGPoint(x: 704, y: 392))
        p.addQuadCurve(to: CGPoint(x: 744, y: 432), control: CGPoint(x: 744, y: 392)); p.addLine(to: CGPoint(x: 744, y: 592))
        p.addQuadCurve(to: CGPoint(x: 704, y: 632), control: CGPoint(x: 744, y: 632)); p.addLine(to: CGPoint(x: 300, y: 632))
        p.addQuadCurve(to: CGPoint(x: 272, y: 620), control: CGPoint(x: 284, y: 632)); p.addLine(to: CGPoint(x: 196, y: 532))
        p.addQuadCurve(to: CGPoint(x: 196, y: 492), control: CGPoint(x: 184, y: 512)); p.addLine(to: CGPoint(x: 272, y: 404))
        p.addQuadCurve(to: CGPoint(x: 300, y: 392), control: CGPoint(x: 284, y: 392)); p.closeSubpath()
        return p
    }()
}
