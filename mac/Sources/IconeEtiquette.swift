// L'icône de RetroRevente dessinée dans l'app : le carré vert sapin reste immobile,
// seule l'étiquette (avec sa ficelle et son soleil couchant) se balance autour de son œillet.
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
            // Le carré : immobile.
            let fond = Path(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerRadius: 185, style: .continuous)
            ctx.fill(fond, with: .linearGradient(Gradient(colors: [Self.c(0x1A2C25), Self.c(0x0C1512)]),
                                                 startPoint: CGPoint(x: 512, y: 100), endPoint: CGPoint(x: 512, y: 924)))
            // Repère de l'étiquette (comme dans l'icône) : inclinée de 24°, agrandie de 20 %.
            var e = ctx
            e.translateBy(x: 512, y: 520); e.rotate(by: .degrees(-24)); e.scaleBy(x: 1.2, y: 1.2); e.translateBy(x: -470, y: -512)
            // La ficelle ne bouge pas : l'étiquette pend à son bout.
            var ficelle = Path(); ficelle.move(to: CGPoint(x: 262, y: 512))
            ficelle.addCurve(to: CGPoint(x: 205, y: 335), control1: CGPoint(x: 150, y: 520), control2: CGPoint(x: 120, y: 400))
            e.stroke(ficelle, with: .color(Self.c(0xF4FBF8)), style: StrokeStyle(lineWidth: 12, lineCap: .round))
            // L'étiquette se balance autour de l'œillet.
            e.translateBy(x: 262, y: 512); e.rotate(by: .degrees(balancement)); e.translateBy(x: -262, y: -512)
            var forme = e
            forme.addFilter(.shadow(color: .black.opacity(0.4), radius: 16, x: 0, y: 12))
            forme.fill(Self.etiquette, with: .linearGradient(Gradient(colors: [Self.c(0xFF8F5E), Self.c(0xF2672F)]),
                                                             startPoint: CGPoint(x: 470, y: 392), endPoint: CGPoint(x: 470, y: 632)))
            // Œillet
            let oeil = Path(ellipseIn: CGRect(x: 238, y: 488, width: 48, height: 48))
            e.fill(oeil, with: .color(Self.c(0x0C1512)))
            e.stroke(oeil, with: .color(Self.c(0xFFD9C7)), lineWidth: 6)
            // Soleil couchant : bandes horizontales (contre-rotation de l'inclinaison).
            let cx: CGFloat = 530, r: CGFloat = 86
            var sol = e
            sol.translateBy(x: cx, y: 512); sol.rotate(by: .degrees(24)); sol.translateBy(x: -cx, y: -512)
            let disque = Path(ellipseIn: CGRect(x: cx - r, y: 512 - r, width: 2 * r, height: 2 * r))
            sol.clip(to: disque)
            sol.fill(disque, with: .color(.white))
            var y = 512 + r * 0.12, h = r * 0.08
            for _ in 0..<4 {
                sol.fill(Path(CGRect(x: cx - r - 5, y: y, width: 2 * r + 10, height: h)), with: .color(Self.c(0x0C1512)))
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
