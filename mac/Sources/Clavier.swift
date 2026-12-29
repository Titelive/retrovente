// Tout au clavier : les actions des menus, les flèches dans la liste, et le panneau « Toutes les actions » (⇧⌘P ou ?)
// qui montre chaque raccourci, cherche une action et la lance. Les menus (main.swift) sont la seule liste des raccourcis.
#if os(macOS)
import AppKit
import SwiftUI

@MainActor
final class Clavier {
    private unowned let fenetre: Fenetre
    private var m: Appli { fenetre.modele }
    private var ecoute: Any?
    /// La touche Tab a servi en dernier : Entrée et Espace appuient sur le bouton entouré, pas sur l'article choisi.
    private var parTab: Bool {
        get { NavigationTab.partage.active }
        set { if NavigationTab.partage.active != newValue { NavigationTab.partage.active = newValue } }
    }
    /// Chiffres par leur place sur le clavier : sur un clavier français, ils demandent sinon la touche Majuscule.
    private static let chiffres: [UInt16: String] = [18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0"]

    init(fenetre: Fenetre) { self.fenetre = fenetre }
    static func fleche(_ code: Int) -> String { UnicodeScalar(code).map { String(Character($0)) } ?? "" }

    func demarrer() {
        guard ecoute == nil else { return }
        ecoute = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            return self.touche(e) ? nil : e
        }
    }
    /// Un clic : la souris reprend la main, le contour du clavier s'efface.
    func souris() {
        // Le bouton entouré garderait le focus (dans une feuille surtout), et Espace appuierait encore dessus.
        if parTab, let w = NSApp.keyWindow, !(w.firstResponder is NSText) { w.makeFirstResponder(nil) }
        parTab = false
        if m.curseur != nil { m.curseur = nil }
    }

    // MARK: Touches

    /// Vrai si la touche est prise ici ; sinon elle suit son chemin (champ de texte, bouton, menu).
    private func touche(_ e: NSEvent) -> Bool {
        let mod = e.modifierFlags.intersection([.command, .option, .control, .shift])
        if m.panneauActions { return toucheDuPanneau(e.keyCode, mod) }
        if mod.contains(.command), !mod.contains(.shift), let c = Self.chiffres[e.keyCode], let menu = NSApp.mainMenu,
           let i = Self.chercher(c, mod, menu) {
            if fenetre.validateMenuItem(i), let a = i.action { NSApp.sendAction(a, to: i.target, from: i) }
            return true
        }
        // Premier Tab, feuilles comprises : les boutons deviennent atteignables, puis la touche est rejouée.
        if e.keyCode == 48, mod.subtracting(.shift).isEmpty, !parTab, fenetre.visible == .appli {
            parTab = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { NSApp.postEvent(e, atStart: false) }
            return true
        }
        guard e.window === fenetre.fenetre, fenetre.fenetre.attachedSheet == nil, fenetre.visible == .appli,
              m.etat == .connecte, m.visionneuse == nil else { return false }
        if fenetre.fenetre.firstResponder is NSText {
            // Échap dans un champ de la fiche : on quitte le champ, un second Échap quitte la fiche.
            guard e.keyCode == 53, mod.isEmpty, m.selection != nil, m.alertes.isEmpty else { return false }
            fenetre.fenetre.makeFirstResponder(nil); return true
        }
        if e.characters == "?", mod.subtracting(.shift).isEmpty { basculerPanneau(); return true }
        guard mod.isEmpty else { return false }
        switch e.keyCode {
        case 123 where listeVisible: deplacer(-1, 0); return true
        case 124 where listeVisible: deplacer(1, 0); return true
        case 126 where listeVisible: deplacer(0, -1); return true
        case 125 where listeVisible: deplacer(0, 1); return true
        case 36, 76:
            guard listeVisible, !parTab, let a = choisi else { return false }
            if m.choix != nil { m.basculerChoix(a) } else { m.selection = a.id }
            return true
        case 49:
            guard !parTab, let a = cible else { return false }
            if m.choix != nil { m.basculerChoix(a) } else if a.photos.isEmpty { return false } else { executer(.agrandir) }
            return true
        case 53:
            guard listeVisible, m.choix == nil, m.curseur != nil, m.alertes.isEmpty else { return false }
            m.curseur = nil; return true
        default: return false
        }
    }
    private static func chercher(_ touche: String, _ mod: NSEvent.ModifierFlags, _ menu: NSMenu) -> NSMenuItem? {
        for i in menu.items {
            if let s = i.submenu { if let r = chercher(touche, mod, s) { return r } }
            else if i.keyEquivalent == touche, i.keyEquivalentModifierMask == mod, i.target is Fenetre { return i }
        }
        return nil
    }

    // MARK: Se déplacer dans la liste

    private var listeVisible: Bool { m.selection == nil && (m.rubrique == "@accueil" || m.rubrique?.hasPrefix("@") != true) }
    private var choisi: Article? { listeVisible ? m.curseur.flatMap(m.parId) : nil }
    /// L'article dont parlent les menus : la fiche ouverte, sinon celui choisi avec les flèches.
    private var cible: Article? { m.selection.flatMap(m.parId) ?? choisi }

    private func deplacer(_ dx: Int, _ dy: Int) {
        parTab = false
        let r = m.rangees
        guard let premier = r.first?.first else { return }
        guard let c = m.curseur, let y = r.firstIndex(where: { $0.contains(c) }), let x = r[y].firstIndex(of: c) else { m.curseur = premier; return }
        if dx != 0 {
            let l = r.flatMap { $0 }, i = l.firstIndex(of: c)! + dx
            if l.indices.contains(i) { m.curseur = l[i] }
            return
        }
        guard r.indices.contains(y + dy) else { return }
        // Chaque rangée va d'un bord à l'autre, sauf un petit groupe, calé à gauche avec des cartes de taille normale :
        // on va à la carte placée juste en dessous ou au-dessus du milieu de la carte choisie.
        func places(_ l: [String]) -> Double { Double(l.count * 2 <= m.colonnes ? m.colonnes : l.count) }
        let autre = r[y + dy], milieu = (Double(x) + 0.5) / places(r[y])
        m.curseur = autre[min(max(Int(milieu * places(autre)), 0), autre.count - 1)]
    }

    // MARK: Actions des menus

    /// Actions qui n'ont de sens qu'une fiche ouverte (les autres ouvrent d'abord la fiche de l'article choisi).
    private func ficheSeule(_ c: CommandeClavier) -> Bool {
        switch c {
        case .voisin, .categorie, .etat, .contenu, .formatEbay, .dureeEbay, .prixFerme, .prendreCote, .retoucher, .original, .pivoter, .photoEnPremier, .deplacerPhoto, .retirerPhoto: return true
        default: return false
        }
    }
    func possible(_ c: CommandeClavier) -> Bool {
        guard m.etat == .connecte, m.visionneuse == nil else { return false }
        switch c {
        case .rubrique, .relireMessages, .vacances: return true
        case .repondreAlerte, .alertePlusTard: return !m.alertes.isEmpty
        default: break
        }
        guard fenetre.visible == .appli else { return false }
        let fiche = m.selection != nil
        if ficheSeule(c), !fiche { return false }
        switch c {
        case .tri, .groupe, .affichage, .triSuivant, .groupeSuivant, .affichageSuivant: return true
        case .composerLot: return m.choix == nil
        case .ideesIA: return !m.ideesCharge
        case .suivreConseil: return conseilAffiche != nil
        case .ecarterConseil: return conseilAffiche?.ecartable ?? false
        case .onglet: return fiche || m.rubrique == "@trophees" || m.rubrique == "@compte"
        case .conversation: return m.selection.map { !m.messagerie.conversationsDe($0).isEmpty } ?? false
        case .proposition(let n): return conversationOuverte && m.messagerie.reponses.count >= n
        case .envoyer: return conversationOuverte && !m.messagerie.envoi && !m.messagerie.brouillon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .autresIdees, .consigne, .ecrireMessage: return conversationOuverte && !m.messagerie.ouverteBloquee
        case .fermerConversation, .masquer, .bloquer, .supprimerConversation: return conversationOuverte
        default: break
        }
        guard m.choix == nil, let a = cible else { return false }
        let enLigne = a.publiee && !a.vendu && !a.annonceMorte(m) && !m.enAttente(a)
        switch c {
        case .ouvrir: return !fiche
        case .statut(let s): return fiche || s != a.statut
        case .prixFerme: return !a.vendu
        case .preuves: return a.vendu && !(m.lotDe(a)?.vendu ?? false)
        case .contenu(let x): return !a.sansRarete && Libelles.contenus(pour: a.plateforme).contains { $0.0 == x }
        case .formatEbay, .dureeEbay: return a.annonceEbay.isEmpty && !a.vendu
        case .prendreCote: return a.cote?.conseille != nil
        case .deposer: return ["en_vente", "retire"].contains(a.statut) && !m.enAttente(a) && (!a.publiee || a.annonceMorte(m))
        case .mettreAJour: return enLigne && !m.enPause(a)
        case .voirLbc: return a.publiee || m.enAttente(a)
        case .relierLbc: return !a.publiee && !a.vendu
        case .oublierLbc: return a.publiee
        case .retirerLbc: return a.publiee && !a.vendu
        case .relancerLbc: return m.relancable(a) && (a.prixDemande ?? 0) >= 2
        case .vendreEbay: return a.annonceEbay.isEmpty && ["en_vente", "retire"].contains(a.statut)
        case .relierEbay: return a.annonceEbay.isEmpty && !a.vendu
        case .voirEbay: return !a.annonceEbay.isEmpty
        case .agrandir, .exporter, .retoucher, .pivoter, .original, .retirerPhoto: return !a.photos.isEmpty
        case .retoucherTout, .photoEnPremier, .deplacerPhoto: return a.photos.count > 1
        default: return true
        }
    }
    /// Le conseil de la fiche ouverte (ou de l'article choisi), sinon le premier de l'Accueil.
    private var conseilAffiche: Conseil? {
        if let a = cible { return m.conseilFiche(a) }
        return m.rubrique == "@accueil" && m.selection == nil ? m.conseilsDuJour.first : nil
    }
    private var conversationOuverte: Bool {
        guard let o = m.messagerie.ouverte, let s = m.selection else { return false }
        return m.messagerie.rattachees[o] == s
    }
    func coche(_ c: CommandeClavier) -> Bool {
        switch c {
        case .rubrique(let r): return m.etat == .connecte && m.selection == nil && m.rubrique == r
        case .tri(let t): return m.tri == t
        case .groupe(let g): return m.groupe == g
        case .statut(let s): return cible?.statut == s
        default: return false
        }
    }

    func executer(_ c: CommandeClavier) {
        guard possible(c) else { return }
        switch c {
        case .rubrique(let r): fenetre.aller(.appli); m.allerA(r); return
        case .vacances: fenetre.aller(.appli); m.ouvrirVacances(); return
        case .tri(let t): m.tri = t; return
        case .groupe(let g): m.groupe = g; return
        case .affichage(let v): m.affichage = v; return
        case .affichageSuivant:
            m.affichage = m.affichage == "liste" ? "tuiles" : "liste"
            m.message = m.affichage == "liste" ? "Articles en liste." : "Articles en tuiles."; return
        case .triSuivant: let s = Self.suivant(Appli.tris, m.tri); m.tri = s.0; m.message = "Tri : \(s.1.lowercased())."; return
        case .groupeSuivant: let s = Self.suivant(Appli.groupements, m.groupe); m.groupe = s.0; m.message = "Articles : \(s.1.lowercased())."; return
        case .composerLot:
            m.allerA("en_vente"); m.commencerChoix()
            m.message = "Flèches pour choisir, Espace pour ajouter au lot, ⌘↩ pour le créer."; return
        case .ideesIA: m.allerA("@accueil"); Task { await m.chargerIdees(ia: true) }; return
        case .suivreConseil: if let c = conseilAffiche { m.suivre(c) }; return
        case .ecarterConseil: if let c = conseilAffiche { m.ecarter(c) }; return
        case .relireMessages: m.messagerie.recharger(); m.message = "Messagerie relue."; return
        case .repondreAlerte: if let a = m.alertes.first { m.ouvrirConversation(a.cle, article: a.article) }; return
        case .alertePlusTard: if let a = m.alertes.first { m.oublierAlerte(a.cle) }; return
        case .onglet: m.commandes.send(c); return
        default: break
        }
        guard m.selection == nil, let a = cible else { m.commandes.send(c); return }
        // Depuis la liste, sans ouvrir la fiche quand ce n'est pas utile.
        switch c {
        case .ouvrir: m.selection = a.id
        case .statut(let s): Task { await m.changerStatut(a, s) }
        case .ecrire(.prix): m.commandes.send(c)   // le prix se modifie sur la carte
        case .deposer where !a.publiee: Task { await m.republier(a) }
        case .voirLbc: fenetre.voirAnnonce(a)
        case .voirEbay: if let u = URL(string: a.annonceEbay) { NSWorkspace.shared.open(u) }
        case .agrandir: m.visionneuse = (a.id, 0)
        case .exporter: Task { await m.exporterPhotos(a) }
        default:
            m.selection = a.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                if self?.m.selection == a.id { self?.m.commandes.send(c) }
            }
        }
    }
    private static func suivant(_ l: [(String, String)], _ x: String) -> (String, String) {
        l[((l.firstIndex { $0.0 == x } ?? -1) + 1) % l.count]
    }

    // MARK: Panneau « Toutes les actions »

    func basculerPanneau() {
        if m.panneauActions { fermerPanneau(); return }
        guard m.etat == .connecte, m.visionneuse == nil, fenetre.fenetre.attachedSheet == nil, let menu = NSApp.mainMenu else { return }
        let l = releverActions(menu)   // avant de changer d'écran : ce qui est possible maintenant
        if fenetre.visible != .appli { fenetre.aller(.appli) }
        EtatPanneau.partage.ouvrir(l) { [weak self] a in self?.lancer(a) }
        m.panneauActions = true
    }
    func fermerPanneau() {
        m.panneauActions = false
        fenetre.montrer(fenetre.visible)   // le clavier revient à l'écran
    }
    private func lancer(_ a: EtatPanneau.Action?) {
        fermerPanneau()
        guard let i = a?.item, let action = i.action else { return }
        // Le temps que le panneau s'efface (certaines actions placent le curseur dans un champ).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { NSApp.sendAction(action, to: i.target, from: i) }
    }
    private func toucheDuPanneau(_ code: UInt16, _ mod: NSEvent.ModifierFlags) -> Bool {
        let p = EtatPanneau.partage
        if code == 53 { lancer(nil); return true }
        guard mod.isEmpty else { return false }
        switch code {
        case 125: p.deplacer(1); return true
        case 126: p.deplacer(-1); return true
        case 36, 76: p.valider(); return true
        case 48: return true   // rien d'autre à atteindre dans le panneau
        default: return false
        }
    }
    /// Toutes les actions des menus, sauf Édition et Fenêtre (celles de macOS).
    private func releverActions(_ menu: NSMenu) -> [EtatPanneau.Action] {
        var l: [EtatPanneau.Action] = []
        func ajouter(_ s: NSMenu, _ groupe: String, _ avant: String) {
            for i in s.items where !i.isSeparatorItem {
                if let ss = i.submenu { if i.action == nil || !avant.isEmpty || ss.items.contains(where: { $0.target is Fenetre }) { ajouter(ss, groupe, avant + i.title + " : ") }; continue }
                guard let a = i.action, a != #selector(Fenetre.toutesLesActions(_:)) else { continue }
                let possible: Bool
                if i.target is Fenetre { possible = fenetre.validateMenuItem(i) }
                else if let d = i.target as? Delegue { possible = d.validateMenuItem(i) }
                else { possible = true }
                l.append(.init(id: l.count, groupe: groupe, titre: avant + i.title, touches: Self.touches(i), possible: possible, item: i))
            }
        }
        for i in menu.items { if let s = i.submenu, !["Édition", "Fenêtre"].contains(s.title) { ajouter(s, s.title, "") } }
        return l
    }
    /// « ⇧ ⌘ P » : une touche par case.
    static func touches(_ i: NSMenuItem) -> [String] {
        guard let u = i.keyEquivalent.unicodeScalars.first else { return [] }
        let mod = i.keyEquivalentModifierMask
        var t: [String] = []
        if mod.contains(.control) { t.append("⌃") }
        if mod.contains(.option) { t.append("⌥") }
        if mod.contains(.shift) { t.append("⇧") }
        if mod.contains(.command) { t.append("⌘") }
        let noms = [NSUpArrowFunctionKey: "↑", NSDownArrowFunctionKey: "↓", NSLeftArrowFunctionKey: "←", NSRightArrowFunctionKey: "→", 13: "↩", 8: "⌫", 9: "⇥"]
        t.append(noms[Int(u.value)] ?? i.keyEquivalent.uppercased())
        return t
    }
}

/// Ce que montre le panneau : les actions relevées à l'ouverture, la recherche et la ligne choisie.
@MainActor
final class EtatPanneau: ObservableObject {
    static let partage = EtatPanneau()
    struct Action: Identifiable { let id: Int; let groupe, titre: String; let touches: [String]; let possible: Bool; let item: NSMenuItem? }
    @Published var texte = "" { didSet { if texte != oldValue { choisie = visibles.first(where: \.possible)?.id } } }
    @Published private(set) var choisie: Int?
    private(set) var actions: [Action] = []
    private var lancer: (Action?) -> Void = { _ in }

    /// Les touches seules, sans ⌘ : elles s'apprennent ici, elles ne se lancent pas.
    static let simples: [(String, [String])] = [
        ("Choisir un article dans la liste", ["←", "↑", "↓", "→"]), ("Ouvrir l'article choisi", ["↩"]),
        ("Voir ses photos en grand, ou l'ajouter au lot", ["Espace"]), ("Photo précédente ou suivante, dans la fiche", ["←", "→"]),
        ("Passer d'un bouton ou d'un champ à l'autre", ["⇥"]), ("Appuyer sur le bouton entouré", ["Espace"]),
        ("Confirmer une suppression", ["⌘", "⌫"]), ("Revenir, fermer ou annuler", ["Échap"]), ("Ouvrir ce panneau", ["?"]),
    ]
    func ouvrir(_ l: [Action], _ f: @escaping (Action?) -> Void) {
        actions = l; lancer = f; texte = ""; choisie = l.first(where: \.possible)?.id
    }
    var visibles: [Action] {
        func mots(_ s: String) -> [String] {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        }
        let cherches = mots(texte)
        guard !cherches.isEmpty else { return actions }
        // Le début d'un mot d'abord : « tro » trouve Trophées, pas « RetroRevente » ; sinon, n'importe où dans le titre.
        let debut = actions.filter { a in
            let t = mots((a.groupe == "RetroRevente" ? "" : a.groupe + " ") + a.titre)
            return cherches.allSatisfy { c in t.contains { $0.hasPrefix(c) } }
        }
        guard debut.isEmpty else { return debut }
        return actions.filter { a in let t = mots(a.titre).joined(separator: " "); return cherches.allSatisfy { t.contains($0) } }
    }
    func deplacer(_ d: Int) {
        let l = visibles.filter(\.possible)
        guard !l.isEmpty else { return }
        let i = l.firstIndex { $0.id == choisie } ?? (d > 0 ? -1 : 0)
        choisie = l[(i + d + l.count) % l.count].id
    }
    func valider() { if let a = visibles.first(where: { $0.id == choisie }), a.possible { lancer(a) } }
    func cliquer(_ a: Action) { if a.possible { lancer(a) } }
    func fermer() { lancer(nil) }
}

/// Le panneau, par-dessus la fenêtre : une recherche, puis chaque action avec son raccourci.
struct PanneauActions: View {
    @ObservedObject var appli: Appli
    @ObservedObject var etat: EtatPanneau
    @FocusState private var focus: Bool

    var body: some View {
        let l = etat.visibles
        let groupes = l.reduce(into: [String]()) { if !$0.contains($1.groupe) { $0.append($1.groupe) } }
        ZStack {
            Color.rrNuit.opacity(0.45).ignoresSafeArea().onTapGesture { etat.fermer() }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "keyboard").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.rrIcone)
                    TextField("Que veux-tu faire ?", text: $etat.texte).textFieldStyle(.plain).font(.system(size: 18, weight: .semibold)).focused($focus)
                    Touches(["Échap"])
                }.padding(.horizontal, 18).padding(.vertical, 15)
                TraitFin()
                ScrollViewReader { p in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            if l.isEmpty {
                                Text("**Aucune action** ne correspond.").foregroundStyle(Color.rrDoux).frame(maxWidth: .infinity).padding(.vertical, 30)
                            }
                            ForEach(groupes, id: \.self) { g in
                                titre(g)
                                ForEach(l.filter { $0.groupe == g }) { a in ligne(a).id(a.id) }
                            }
                            if etat.texte.isEmpty {
                                titre("Touches seules")
                                ForEach(EtatPanneau.simples, id: \.0) { s in
                                    HStack { Text(s.0); Spacer(minLength: 12); Touches(s.1) }.padding(.horizontal, 10).padding(.vertical, 6)
                                }
                            }
                        }.font(.system(size: 13.5, weight: .medium)).foregroundStyle(Color.rrTexteFort).padding(10)
                    }
                    .onChange(of: etat.choisie) { c in if let c { p.scrollTo(c) } }
                }
                TraitFin()
                Text("**↑ ↓** pour choisir, **Entrée** pour lancer. Les actions pâles ne servent pas sur cet écran.")
                    .font(.caption).foregroundStyle(Color.rrDoux).padding(.vertical, 9)
            }
            .frame(maxWidth: 640, maxHeight: 580)
            .background(Color.rrCarte, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.rrTrait, lineWidth: 1))
            .shadow(color: Color.rrOmbre.opacity(0.35), radius: 30, y: 12)
            .padding(30)
        }
        .onAppear { DispatchQueue.main.async { focus = true } }
        .accessibilityAddTraits(.isModal)
    }
    private func titre(_ t: String) -> some View {
        Text(t).font(.system(size: 12, weight: .bold)).foregroundStyle(Color.rrDoux).padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 2)
    }
    private func ligne(_ a: EtatPanneau.Action) -> some View {
        let choisie = etat.choisie == a.id
        return Button { etat.cliquer(a) } label: {
            HStack {
                Text(a.titre).lineLimit(1)
                Spacer(minLength: 12)
                if !a.touches.isEmpty { Touches(a.touches, clair: choisie) }
            }
            .foregroundStyle(choisie ? Color.white : Color.rrTexteFort)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background { if choisie { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.rrAccentFond) } }
            .contentShape(Rectangle())
        }.auClavier().buttonStyle(.plain).opacity(a.possible ? 1 : 0.5)
    }
}

/// Les touches d'un raccourci, une case chacune.
private struct Touches: View {
    let l: [String]; let clair: Bool
    init(_ l: [String], clair: Bool = false) { self.l = l; self.clair = clair }
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(l.enumerated()), id: \.offset) { _, t in
                Text(t).font(.system(size: 12, weight: .bold)).foregroundStyle(clair ? Color.white : Teinte.orange.vif)
                    .padding(.horizontal, 5).frame(minWidth: 22, minHeight: 22)
                    .background(clair ? Color.white.opacity(0.22) : Teinte.orange.pastel, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }.fixedSize()
    }
}
#endif
