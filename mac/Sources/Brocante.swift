// Éléments aux couleurs Brocante, à la place des contrôles gris du système :
// boutons secondaires en verre teinté orange, sélecteurs en pastilles et confirmations en feuille.
import SwiftUI

// MARK: Bouton secondaire

/// Bouton secondaire, discret : capsule de verre neutre (macOS 26), texte prune (blanc cassé en sombre).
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
                .font(.system(size: grand ? 14 : 13, weight: .semibold))
                .foregroundStyle(Color.rrTexteFort)
                .padding(.horizontal, grand ? 16 : 12).padding(.vertical, grand ? 8 : 6)
                .modifier(FondDiscret(appui: configuration.isPressed, survol: survol))
                .opacity(actif ? 1 : 0.65)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.spring(response: 0.2, dampingFraction: 0.8), value: configuration.isPressed)
                .contentShape(Capsule())
                .onHover { survol = $0 }
        }
    }
    private struct FondDiscret: ViewModifier {
        let appui: Bool; let survol: Bool
        @Environment(\.colorScheme) private var mode
        /// Verre clair en mode clair ; en sombre, verre violet (neutre, il virait au gris foncé).
        private var teinte: Color {
            mode == .dark ? Color(nsColor: NSColor(hex: 0x5A5290)).opacity(appui ? 0.55 : survol ? 0.4 : 0.22)
                : Color.rrTexteFort.opacity(appui ? 0.14 : survol ? 0.08 : 0)
        }
        func body(content: Content) -> some View {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                content.glassEffect(.regular.tint(teinte).interactive(), in: Capsule())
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

// MARK: Champ de texte

/// Champ de texte à la place du cadre du système (presque noir en sombre, contour bleu) : fond doux, contour orange quand on écrit.
struct StyleChamp: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View { Corps(champ: configuration) }
    private struct Corps<C: View>: View {
        let champ: C
        @FocusState private var actif: Bool
        var body: some View {
            champ.textFieldStyle(.plain).focused($actif)
                .padding(.horizontal, 8).padding(.vertical, 3.5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.rrDyn(0xF8F7FD, 0x2B2549)))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(actif ? Color.rrAccent : Color.rrDyn(0xDDD8EF, 0x4A4378), lineWidth: actif ? 2 : 1))
        }
    }
}

/// Zone de texte à la taille de ce qu'elle contient : elle grandit pendant la saisie, avec une ligne libre d'avance.
/// Quand la place manque (ou au-delà de `plafond`), c'est le texte qui défile à l'intérieur. À utiliser à la place de TextEditor.
struct ZoneTexte: View {
    @Binding var texte: String
    var police: Font = .body
    var minimum: CGFloat = 44
    var plafond: CGFloat? = nil
    var body: some View {
        if let p = plafond { zone.frame(maxHeight: p).fixedSize(horizontal: false, vertical: true) } else { zone }
    }
    private var zone: some View {
        // Le même texte, invisible, donne la hauteur ; l'éditeur se pose dessus.
        Text(verbatim: texte + "\n ").font(police).padding(.horizontal, 5)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(minHeight: minimum, alignment: .top)
            .hidden().accessibilityHidden(true)
            .overlay { TextEditor(text: $texte).font(police).scrollContentBackground(.hidden) }
    }
}
extension View {
    /// Fond et contour des zones de texte, comme les champs d'une ligne.
    func fondZone(_ actif: Bool) -> some View {
        padding(.horizontal, 3).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.rrDyn(0xF8F7FD, 0x2B2549)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(actif ? Color.rrAccent : Color.rrDyn(0xDDD8EF, 0x4A4378), lineWidth: actif ? 2 : 1))
    }
}

extension TextField where Label == Text {
    /// Champ dont le texte d'invite est prune : celui du système est gris et trop pâle.
    init(invite: String, text: Binding<String>) { self.init(invite, text: text, prompt: Text(invite).foregroundColor(.rrDoux)) }
}

/// Champ de prix : la valeur est prise à chaque frappe. Celui du système attendait Entrée ou un clic dans un autre champ,
/// et « Déposer » partait avec l'ancien prix alors que le nouveau était affiché.
struct ChampNombre: View {
    @Binding var valeur: Double?
    var saisie: (Bool) -> Void = { _ in }
    @State private var texte = ""
    @FocusState private var actif: Bool
    static func ecrire(_ v: Double?) -> String { v.map { $0.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "fr_FR"))) } ?? "" }
    /// nil : ce n'est pas un nombre, on garde la valeur d'avant ; .some(nil) : champ vidé.
    static func lire(_ t: String) -> Double?? {
        let s = t.filter { !$0.isWhitespace && $0 != "€" }.replacingOccurrences(of: ",", with: ".")
        if s.isEmpty { return .some(nil) }
        guard s.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == "." }), let v = Double(s) else { return nil }
        return .some((v * 100).rounded() / 100)
    }
    var body: some View {
        TextField(invite: "—", text: $texte).focused($actif)
            .onAppear { texte = ChampNombre.ecrire(valeur) }
            .onChange(of: texte) { t in if let v = ChampNombre.lire(t), v != valeur { valeur = v } }
            .onChange(of: valeur) { v in if let lu = ChampNombre.lire(texte), lu == v { return }; texte = ChampNombre.ecrire(v) }
            .onChange(of: actif) { a in if !a { texte = ChampNombre.ecrire(valeur) }; saisie(a) }
            .onDisappear { if actif { saisie(false) } }
    }
}

// MARK: Sélecteur en pastilles

/// Sélecteur à la place du contrôle segmenté gris : l'option choisie sur une pastille blanche, en orange,
/// les autres en texte prune, le tout dans une capsule crème.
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
                        else { Text(o.titre ?? "").font(.system(size: 12, weight: .bold)) }
                    }
                    .foregroundStyle(choisi ? Color.rrTexteFort : Color.rrDoux)
                    .padding(.horizontal, o.symbole == nil ? 11 : 9).padding(.vertical, 5)
                    .background {
                        if choisi {
                            Capsule().fill(Color.rrCarte).shadow(color: Color.rrOmbre.opacity(0.14), radius: 3, y: 1)
                                .matchedGeometryEffect(id: "choix", in: espace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .auClavier().buttonStyle(.plain)
                .help(o.aide ?? o.titre ?? "")
                .accessibilityAddTraits(choisi ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.rrDyn(0xEAE6F7, 0x110E22)))
        .fixedSize()
    }
}

extension Color {
    /// Texte fort sans gris : prune très foncé en clair, blanc cassé en sombre.
    static let rrTexteFort = rrDyn(0x1F1235, 0xF9F5FF)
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
            Text(titre).font(.system(size: 17, weight: .bold)).foregroundStyle(Color.rrTexteFort)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let m = message {
                m.font(.system(size: 13.5)).foregroundStyle(Color.rrTexteFort).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 8) {
                ForEach(Array(choix.enumerated()), id: \.offset) { i, c in
                    Button { fermer(); c.action() } label: {
                        Text(c.titre).font(.system(size: 14, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 9)
                            .foregroundStyle(c.destructif ? Color.white : Color.rrTexteFort)
                            .background(Capsule().fill(c.destructif ? Color.rrDanger : Color.rrTrait.opacity(0.6)))
                            .contentShape(Capsule())
                    }.auClavier().buttonStyle(.plain)
                        // Au clavier : ⌘⌫ confirme une suppression (jamais Entrée, trop facile à presser), Échap annule.
                        .keyboardShortcut(i == 0 ? (c.destructif ? KeyboardShortcut(.delete) : .defaultAction) : nil)
                        .help(i > 0 ? "" : c.destructif ? "Confirmer (⌘⌫)" : "Confirmer (Entrée)")
                }
                Button(action: fermer) {
                    Text("Annuler").font(.system(size: 14, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 9)
                        .foregroundStyle(Color.rrTexteFort)
                        .background(Capsule().fill(Color.rrCarte)).overlay(Capsule().strokeBorder(Color.rrTrait, lineWidth: 1.5))
                        .contentShape(Capsule())
                }.auClavier().buttonStyle(.plain).keyboardShortcut(.cancelAction)
            }.padding(.top, 4)
        }
        .padding(24).frame(width: 360)
        .background(Color.rrFond)
    }
}

/// Interrupteur aux couleurs de l'app : celui du système est gris quand il est éteint.
struct InterrupteurCouleur: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { c.isOn.toggle() } } label: {
            HStack(spacing: 12) {
                c.label.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Capsule().fill(c.isOn ? Color.rrAccentFond : Color.rrDyn(0xCFC8E8, 0x4A4378))
                    .overlay(Capsule().strokeBorder(Color.rrDyn(0x7A70A8, 0x8F86C4).opacity(c.isOn ? 0 : 1), lineWidth: 1))
                    .overlay(alignment: c.isOn ? .trailing : .leading) {
                        Circle().fill(Color.white).frame(width: 16, height: 16).padding(3)
                    }
                    .frame(width: 40, height: 22)
            }.contentShape(Rectangle())
        }
        .auClavier().buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label }.toggleStyle(.switch) }
    }
}
