// Éléments aux couleurs Brocante, à la place des contrôles gris du système :
// boutons secondaires en verre teinté orange, sélecteurs en pastilles et confirmations en feuille.
import SwiftUI

// MARK: Bouton secondaire

/// Bouton secondaire, discret : capsule de verre neutre (macOS 26), texte vert sapin (blanc cassé en sombre).
/// L'orange est réservé à l'action principale de l'écran. Avant macOS 26 : capsule claire avec un liseré vert d'eau.
struct BoutonDiscret: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Corps(configuration: configuration)
    }
    private struct Corps: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var actif
        @Environment(\.controlSize) private var taille
        @State private var survol = false
        var body: some View {
            let grand = taille == .large
            configuration.label
                .font(.system(size: grand ? 14 : 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.rrTexteFort)
                .padding(.horizontal, grand ? 16 : 12).padding(.vertical, grand ? 8 : 6)
                .modifier(FondDiscret(appui: configuration.isPressed, survol: survol))
                .opacity(actif ? 1 : 0.45)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.spring(response: 0.2, dampingFraction: 0.8), value: configuration.isPressed)
                .contentShape(Capsule())
                .onHover { survol = $0 }
        }
    }
    private struct FondDiscret: ViewModifier {
        let appui: Bool; let survol: Bool
        func body(content: Content) -> some View {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                content.glassEffect(.regular.tint(Color.rrTexteFort.opacity(appui ? 0.14 : survol ? 0.08 : 0)).interactive(), in: Capsule())
            } else { repli(content) }
            #else
            repli(content)
            #endif
        }
        private func repli(_ c: Content) -> some View {
            c.background(Capsule().fill(Color.rrCarte)).background(Capsule().fill(Color.rrTexteFort.opacity(appui ? 0.12 : survol ? 0.06 : 0)))
                .overlay(Capsule().strokeBorder(Color.rrTrait, lineWidth: 1))
        }
    }
}

// MARK: Sélecteur en pastilles

/// Sélecteur à la place du contrôle segmenté gris : l'option choisie en pastille vert sapin (blanc cassé en sombre),
/// les autres en texte vert sapin, le tout dans une capsule vert d'eau. Pas d'orange : il reste à l'action principale.
struct Pastilles<Valeur: Hashable>: View {
    @Binding var selection: Valeur
    let options: [(valeur: Valeur, titre: String?, symbole: String?, aide: String?)]
    @Namespace private var espace

    init(_ selection: Binding<Valeur>, _ options: [(Valeur, String)]) {
        _selection = selection
        self.options = options.map { ($0.0, $0.1, nil, nil) }
    }
    init(_ selection: Binding<Valeur>, symboles: [(Valeur, String, String)]) {
        _selection = selection
        self.options = symboles.map { ($0.0, nil, $0.1, $0.2) }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, o in
                let choisi = o.valeur == selection
                Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = o.valeur } } label: {
                    Group {
                        if let s = o.symbole { Image(systemName: s).font(.system(size: 12, weight: .bold)) }
                        else { Text(o.titre ?? "").font(.system(size: 12, weight: .bold, design: .rounded)) }
                    }
                    .foregroundStyle(choisi ? Color.rrFond : Color.rrTexteFort)
                    .padding(.horizontal, o.symbole == nil ? 11 : 9).padding(.vertical, 5)
                    .background {
                        if choisi { Capsule().fill(Color.rrTexteFort).matchedGeometryEffect(id: "choix", in: espace) }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(o.aide ?? o.titre ?? "")
                .accessibilityAddTraits(choisi ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.rrTrait.opacity(0.5)))
        .overlay(Capsule().strokeBorder(Color.rrTrait, lineWidth: 1))
        .fixedSize()
    }
}

extension Color {
    /// Texte fort sans gris : vert sapin très foncé en clair, blanc cassé en sombre.
    static let rrTexteFort = rrDyn(0x0C1512, 0xF4FBF8)
    /// Rouge, réservé à « Supprimer » : brique foncée en clair (≥ 4,5:1 sur blanc), corail en sombre.
    static let rrDanger = rrDyn(0xB3261E, 0xFF7A6E)
}

// MARK: Confirmation

/// Un bouton de la feuille de confirmation.
struct ChoixConfirmation {
    let titre: String
    var destructif = false
    let action: () -> Void
}

extension View {
    /// Confirmation aux couleurs Brocante (feuille), à la place de la boîte grise du système.
    func confirmationBrocante(_ titre: String, isPresented: Binding<Bool>, symbole: String = "exclamationmark.triangle.fill",
                              message: Text? = nil, choix: [ChoixConfirmation]) -> some View {
        sheet(isPresented: isPresented) {
            FeuilleConfirmation(titre: titre, symbole: symbole, message: message, choix: choix) { isPresented.wrappedValue = false }
        }
    }
}

struct FeuilleConfirmation: View {
    let titre: String; let symbole: String; let message: Text?; let choix: [ChoixConfirmation]
    let fermer: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            let danger = choix.contains { $0.destructif }
            Image(systemName: symbole).font(.system(size: 22, weight: .bold)).foregroundStyle(danger ? Color.rrDanger : Color.rrAccent)
                .frame(width: 52, height: 52).background(Circle().fill((danger ? Color.rrDanger : Color.rrAccent).opacity(0.13)))
            Text(titre).font(.system(size: 17, weight: .heavy, design: .rounded)).foregroundStyle(Color.rrTexteFort)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let m = message {
                m.font(.system(size: 13.5)).foregroundStyle(Color.rrTexteFort).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 8) {
                ForEach(Array(choix.enumerated()), id: \.offset) { _, c in
                    Button { fermer(); c.action() } label: {
                        Text(c.titre).font(.system(size: 14, weight: .bold, design: .rounded)).frame(maxWidth: .infinity).padding(.vertical, 9)
                            .foregroundStyle(c.destructif ? Color.white : Color.rrTexteFort)
                            .background(Capsule().fill(c.destructif ? Color.rrDanger : Color.rrTrait.opacity(0.6)))
                            .contentShape(Capsule())
                    }.buttonStyle(.plain)
                }
                Button(action: fermer) {
                    Text("Annuler").font(.system(size: 14, weight: .bold, design: .rounded)).frame(maxWidth: .infinity).padding(.vertical, 9)
                        .foregroundStyle(Color.rrTexteFort)
                        .background(Capsule().fill(Color.rrCarte)).overlay(Capsule().strokeBorder(Color.rrTrait, lineWidth: 1.5))
                        .contentShape(Capsule())
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
            }.padding(.top, 4)
        }
        .padding(24).frame(width: 360)
        .background(Color.rrFond)
    }
}
