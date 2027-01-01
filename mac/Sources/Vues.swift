// Les écrans natifs de RetroRevente (SwiftUI) : connexion, mes articles, fiche, nouvel article, compte.
// Liquid Glass sur macOS 26 (barre latérale, capsules, boutons de verre), à la charte : or et anis sur nuit.
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

extension Color {
    /// Accent de toute l'app : orange vif, lisible sur fond clair (≥ 4,5:1 avec du blanc) comme en sombre.
    static let rrAccent = rrDyn(0xCC3A00, 0xEB5518)
    /// Une couleur pour le mode clair, une pour le mode sombre (bascule seule avec l'apparence).
    static func rrDyn(_ clair: UInt32, _ sombre: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: sombre) : NSColor(hex: clair) })
    }
    /// Fond de la page : crème chaud en clair, nuit violette en sombre (jamais de gris). Un aplat, sans dégradé.
    static let rrFond = rrDyn(0xF8F7FD, 0x15122A)
    /// Fond de la barre latérale, un cran plus soutenu que la page.
    static let rrSurface = rrDyn(0xF0EEF9, 0x1B1732)
    /// Cartes et lignes : blanc franc posé sur la page, violet profond en sombre.
    static let rrCarte = rrDyn(0xFFFFFF, 0x231E3D)
    /// Texte secondaire : prune (contraste ≥ 7:1 sur blanc), lavande en sombre, à la place du gris.
    static let rrDoux = rrDyn(0x3F3A5E, 0xC4BEEA)
    /// Icônes : encre, comme le texte. L'orange est réservé à ce qui se clique en premier et à ce qui est choisi.
    static let rrIcone = rrDyn(0x2B2350, 0xE9E4FF)
    /// Creux discret : champ, option choisie, pastille, à la place des pastels.
    static let rrCreux = rrDyn(0xEFECFA, 0x2E2750)
    /// Traits et contours discrets : pêche en clair, violet en sombre, jamais gris.
    static let rrTrait = rrDyn(0xE5E1F3, 0x353057)
    /// Bord d'une carte : invisible sur la page claire, un fil violet en sombre où l'ombre ne se voit pas.
    static let rrFil = rrDyn(0xFFFFFF, 0x352E58)
    /// Barre d'un mois passé dans un petit graphique.
    static let rrBarre = rrDyn(0xC9BFEC, 0x6A5FA6)
    /// Ombre douce des cartes, teintée de prune.
    static let rrOmbre = rrDyn(0x4A2080, 0x000000)
    /// Dégradé des boutons et pastilles d'accent (orange vif → orange profond).
    static let rrDegrade = LinearGradient(colors: [Color(nsColor: NSColor(hex: 0xCC3A00)), Color(nsColor: NSColor(hex: 0xCC3A00))], startPoint: .topLeading, endPoint: .bottomTrailing)
    /// Attention, à faire : orange brûlé lisible en texte (celui du système ne l'était pas en clair).
    static let rrAlerte = rrDyn(0x9A4500, 0xFFB070)
    /// Fond des boutons principaux du Mac, texte blanc dessus (≥ 4,5:1 dans les deux modes).
    static let rrAccentFond = rrDyn(0xCC3A00, 0xC93F06)
    /// Teinte des menus et du texte sélectionné : l'encre donnait une sélection grise.
    static let rrPrune = rrDyn(0x4B2E83, 0xC9B6FF)
    static let rrNuit = Color(nsColor: NSColor(hex: 0x150F26))
}

/// Trois couleurs, chacune avec un sens : l'orange pour ce qui se clique ou se choisit, le vert pour ce qui va bien
/// (en ligne, bénéfice, colis reçu), le jaune pour ce qui attend. Tout le reste est crème, blanc et prune.
/// `vif` pour les icônes et les textes (≥ 4,5:1 sur son pastel et sur une carte), `pastel` pour les fonds, `surVif` pour ce qui est posé sur `vif`.
enum Teinte: CaseIterable {
    case orange, vert, jaune
    // Gardées (voir Libelles.couleurs) : sinon chaque carte se croit changée.
    private static let vifs: [Teinte: Color] = [.orange: .rrDyn(0xB23300, 0xFF9466), .vert: .rrDyn(0x1F7318, 0x9BEB7A), .jaune: .rrDyn(0x8A5000, 0xFFCF4A)]
    private static let pastels: [Teinte: Color] = [.orange: .rrDyn(0xEFECFA, 0x2E2750), .vert: .rrDyn(0xE6F6D2, 0x24401A), .jaune: .rrDyn(0xFFF0B8, 0x4A3806)]
    var vif: Color { Teinte.vifs[self]! }
    var pastel: Color { Teinte.pastels[self]! }
    static let surVif = Color.rrDyn(0xFFFFFF, 0x1F1235)
}

/// Fond de la page : une seule couleur, unie.
struct FondPage: View {
    var body: some View { Color.rrFond }
}

/// Trait de séparation à la couleur de l'app (celui du système est gris).
struct TraitFin: View {
    var body: some View { Rectangle().fill(Color.rrTrait).frame(height: 1) }
}

#if os(macOS) && compiler(>=6.2)
/// Bouton principal en verre orange. Désactivé, il prend le style secondaire : le système le passait au gris.
@available(macOS 26.0, *)
struct BoutonPrincipalMac: ViewModifier {
    @Environment(\.isEnabled) private var actif
    @ViewBuilder func body(content: Content) -> some View {
        if actif { content.auClavier().buttonStyle(.glassProminent).buttonBorderShape(.capsule).tint(.rrAccentFond) }
        else { content.auClavier().buttonStyle(BoutonDiscret()) }
    }
}
#endif

// MARK: Verre (macOS 26), avec repli sur un matériau flou ailleurs

extension View {
    @ViewBuilder func verre<S: Shape>(_ forme: S, teinte: Color? = nil, interactif: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.glassEffect(verreDe(teinte, interactif), in: forme)
        } else { self.background(.regularMaterial, in: forme) }
        #else
        self.background(.regularMaterial, in: forme)
        #endif
    }
    /// À mettre juste avant le style d'un bouton : Tab s'y arrête (contour visible), Espace ou Entrée appuie dessus.
    /// Jamais sur un Menu : il y perd son aspect.
    /// macOS 14 et plus ; SwiftUI ne regarde que le réglage « Navigation au clavier » de macOS, pas celui de l'app.
    @ViewBuilder func auClavier() -> some View {
        #if os(macOS)
        if #available(macOS 14.0, *) { self.buttonStyle(StyleAuClavier()) } else { self }
        #else
        self
        #endif
    }
    @ViewBuilder func boutonVerre(principal: Bool = false) -> some View {
        #if os(iOS)
        if principal { self.auClavier().buttonStyle(BoutonPrincipalIOS()) } else { self.auClavier().buttonStyle(BoutonDiscret()) }
        #elseif compiler(>=6.2)
        if #available(macOS 26.0, *) {
            // Boutons ronds uniquement (pilule), comme sur le site.
            if principal { self.modifier(BoutonPrincipalMac()) } else { self.auClavier().buttonStyle(BoutonDiscret()) }
        } else {
            if principal { self.auClavier().buttonStyle(.borderedProminent).pilule().tint(.rrAccent) } else { self.auClavier().buttonStyle(BoutonDiscret()) }
        }
        #else
        if principal { self.auClavier().buttonStyle(.borderedProminent).pilule().tint(.rrAccent) } else { self.auClavier().buttonStyle(BoutonDiscret()) }
        #endif
    }
    /// Forme pilule des boutons du système (macOS 14 et plus ; avant, la forme par défaut).
    @ViewBuilder func pilule() -> some View {
        if #available(macOS 14.0, *) { self.buttonBorderShape(.capsule) } else { self }
    }
}

#if os(macOS)
/// Vrai dès que la touche Tab sert, faux au premier clic : sans Tab, aucun bouton ne garde le contour ni ne prend Espace.
@MainActor
final class NavigationTab: ObservableObject {
    static let partage = NavigationTab()
    @Published var active = false { didSet { if active, !servie { servie = true } } }
    /// Tab a servi au moins une fois. Avant, chaque bouton reste un simple bouton : bien plus rapide à construire.
    /// Ne revient jamais à faux : changer de forme au milieu d'un clic le ferait perdre.
    private(set) var servie = false
}
@available(macOS 14.0, *)
private struct StyleAuClavier: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Bouton(configuration: configuration) }
    private struct Bouton: View {
        let configuration: PrimitiveButtonStyleConfiguration
        @ObservedObject private var tab = NavigationTab.partage
        @Environment(\.isEnabled) private var actif
        var body: some View {
            if tab.servie || tab.active { complet } else { Button(configuration) }   // dessiné par le style posé juste après
        }
        private var complet: some View {
            Button(configuration)
                .focusable(actif && tab.active)
                .onKeyPress(keys: [.space, .return], phases: .down) { t in
                    guard tab.active, t.modifiers.isEmpty else { return .ignored }
                    configuration.trigger(); return .handled
                }
        }
    }
}
#endif

#if compiler(>=6.2)
@available(macOS 26.0, *)
func verreDe(_ teinte: Color?, _ interactif: Bool) -> Glass {
    var g = Glass.regular
    if let t = teinte { g = g.tint(t.opacity(0.35)) }
    if interactif { g = g.interactive() }
    return g
}
#endif

extension View {
    /// Ce qui défile s'efface en fondu sous l'en-tête, au lieu d'être coupé net.
    func fonduHaut() -> some View {
        overlay(alignment: .top) {
            LinearGradient(colors: [Color.rrFond, Color.rrFond.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 10).allowsHitTesting(false)
        }
    }
    /// Une page qui tient entière ne bouge pas quand on fait défiler.
    @ViewBuilder func sansRebond() -> some View {
        if #available(macOS 13.3, iOS 16.4, *) { self.scrollBounceBehavior(.basedOnSize) } else { self }
    }
}

/// Action « cacher / montrer la barre latérale », transmise aux en-têtes de la partie détail.
struct CleBarre: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
extension EnvironmentValues {
    var basculerBarre: (() -> Void)? { get { self[CleBarre.self] } set { self[CleBarre.self] = newValue } }
}

/// En-tête d'écran (titre, sous-titre, boutons), à la place d'une barre d'outils.
/// Une rangée de cartes : côte à côte sur le Mac (HStack), en grille sur iPhone (`colonnes` par ligne, 1 = l'une sous l'autre).
struct RangeeAdaptee<Contenu: View>: View {
    var alignement: VerticalAlignment = .center
    var espacement: CGFloat? = 16
    var colonnes = 1
    @ViewBuilder var contenu: () -> Contenu
    var body: some View {
        #if os(iOS)
        if colonnes > 1 {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: colonnes), spacing: 12) { contenu() }
        } else {
            VStack(spacing: espacement) { contenu() }
        }
        #else
        HStack(alignment: alignement, spacing: espacement) { contenu() }
        #endif
    }
}

struct EnTete<Boutons: View>: View {
    #if os(iOS)
    static var taille: CGFloat { 26 }
    #else
    static var taille: CGFloat { 30 }
    #endif
    let titre: String; var sousTitre: String = ""
    @ViewBuilder var boutons: () -> Boutons
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            // Titre et sous-titre sur une ligne chacun (tronqués si la fenêtre est étroite), boutons jamais repliés :
            // un texte écrasé qui passe à la ligne à chaque lettre agrandissait toute la vue au-delà de la fenêtre.
            VStack(alignment: .leading, spacing: 2) {
                Text(titre).font(.system(size: EnTete.taille, weight: .bold)).tracking(-0.4).lineLimit(1).minimumScaleFactor(0.65).truncationMode(.tail)
                if !sousTitre.isEmpty { Text(sousTitre).font(.callout).foregroundStyle(Color.rrDoux).lineLimit(1) }
            }.frame(minWidth: 80, alignment: .leading)
            Spacer(minLength: 8)
            HStack(spacing: 8) { boutons() }.lineLimit(1).fixedSize()
        }
        #if os(iOS)
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
        #else
        .padding(.horizontal, 28).padding(.top, 6).padding(.bottom, 8)
        #endif
    }
}

struct Racine: View {
    @ObservedObject var appli: Appli
    var body: some View {
        ZStack {
            switch appli.etat {
            case .chargement: EcranChargement(texte: "Ouverture de **RetroRevente**…")
            case .deconnecte: Connexion(appli: appli)
            case .connecte:
                #if os(iOS)
                AccueilTelephone(appli: appli)
                #else
                Accueil(appli: appli)
                #endif
            }
            if let t = appli.fete { Fete(titre: t).allowsHitTesting(false).transition(.opacity) }
        }
        // Au-dessus de tout (aussi de la messagerie) : le résultat d'une action se voit toujours.
        .overlay(alignment: .bottom) { Bandeau(appli: appli) }
        // Nouveau message, nouvelle offre : la grande alerte en haut, par-dessus tout, jusqu'à ton clic.
        .overlay(alignment: .top) { if appli.etat == .connecte { AlertesMessages(appli: appli) } }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: appli.etat == .connecte)
        .animation(.easeInOut, value: appli.fete)
        .alert("RetroRevente", isPresented: Binding(get: { appli.erreur != nil }, set: { if !$0 { appli.erreur = nil } })) {
            Button("OK") { appli.erreur = nil }
        } message: { Text(appli.erreur ?? "") }
        #if os(macOS)
        .overlay { if appli.panneauActions { PanneauActions(appli: appli, etat: .partage) } }
        #endif
        .tint(Color.rrAccent)
        .task { await appli.demarrer() }
    }
}

// MARK: Connexion

struct Connexion: View {
    @ObservedObject var appli: Appli
    @State private var email = ""
    @State private var mdp = ""
    @State private var message = ""
    @State private var enCours = false
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.rrNuit, Color(nsColor: NSColor(hex: 0x2A1A4A))], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            Circle().fill(Color.rrAccent.opacity(0.35)).frame(width: 420).blur(radius: 120).offset(x: 220, y: -160)
            VStack(spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                (Text("Retro").foregroundColor(.white) + Text("Revente").foregroundColor(.rrAccent)).font(.system(size: 30, weight: .bold))
                Text("Content de te revoir").font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                VStack(spacing: 10) {
                    TextField(invite: "E-mail", text: $email).textContentType(.username)
                        #if os(iOS)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        #endif
                    SecureField("Mot de passe", text: $mdp).textContentType(.password).onSubmit(entrer)
                }
                .textFieldStyle(.plain).font(.system(size: 15))
                .padding(14).verre(RoundedRectangle(cornerRadius: 16))
                if !message.isEmpty { Text(message).font(.callout).foregroundStyle(Color.rrAccent).multilineTextAlignment(.center) }
                Button(action: entrer) {
                    HStack { if enCours { ProgressView().controlSize(.small) }; Text("Me connecter").bold() }.frame(maxWidth: .infinity).padding(.vertical, 6)
                }.boutonVerre(principal: true).controlSize(.large).keyboardShortcut(.defaultAction).disabled(enCours || email.isEmpty || mdp.isEmpty)
                HStack(spacing: 18) {
                    Button("Mot de passe oublié ?") { Task { do { try await appli.oubli(email: email); message = "Si un compte existe pour cette adresse, un e-mail vient de partir." } catch { message = (error as? ErreurRR)?.message ?? "" } } }
                        .disabled(email.isEmpty)
                    Button("Créer un compte") { appli.ouvrirSurLeWeb("/app/?inscription") }
                }.auClavier().buttonStyle(.link).foregroundStyle(.white.opacity(0.75)).font(.callout)
            }
            #if os(iOS)
            .frame(maxWidth: 340).padding(26)
            .verre(RoundedRectangle(cornerRadius: 30))
            .padding(.horizontal, 18)
            #else
            .frame(width: 340).padding(32)
            .verre(RoundedRectangle(cornerRadius: 30))
            #endif
            .environment(\.colorScheme, .dark)
        }
    }
    private func entrer() {
        guard !email.isEmpty, !mdp.isEmpty else { return }
        enCours = true; message = ""
        Task { do { try await appli.connecter(email: email, motdepasse: mdp) } catch { message = (error as? ErreurRR)?.message ?? "Connexion impossible." }; enCours = false }
    }
}

// MARK: Mes articles

struct Accueil: View {
    @ObservedObject var appli: Appli
    private var filtre: String? { get { appli.rubrique } nonmutating set { appli.rubrique = newValue } }
    private var visibilite: Binding<NavigationSplitViewVisibility> {
        // Barre masquée mais montrée au survol : la vraie colonne s'ouvre et la page se décale (rien n'est recouvert).
        Binding(get: { appli.barreCachee && !appli.barreSurvol ? .detailOnly : .all },
                set: { v in
                    if v == .detailOnly { appli.barreSurvol = false; appli.barreCachee = true }
                    else if !appli.barreSurvol { appli.barreCachee = false }
                })
    }

    /// Barre latérale masquée : elle glisse par-dessus la page quand la souris touche le bord gauche, et se recache quand elle s'en va.
    @State private var recacher: DispatchWorkItem?
    @State private var dansPanneau = false

    @Environment(\.accessibilityReduceMotion) private var sansMouvement
    @ViewBuilder private var page: some View {
        // La fiche d'abord : ouverte depuis l'accueil ou une liste, « Retour » y ramène.
        if let id = appli.selection, let a = appli.articles.first(where: { $0.id == id }) {
            Fiche(appli: appli, article: a, fermer: { appli.selection = nil }).id(id)
        }
        else if filtre == "@accueil" { vitrine }
        else if filtre == "@trophees" { Trophees(appli: appli) }
        else if filtre == "@bilan" { Bilan(appli: appli) }
        else if filtre == "@compte" { MonCompte(appli: appli) }
        else { Grille(appli: appli, articles: appli.visibles(filtre, appli.recherche), titre: titre, filtre: filtre) }
    }

    @ViewBuilder private var barreLaterale: some View {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ligne("@accueil", "Accueil", "house", nil)
                    rayon("Mes articles")
                    ligne(nil, "Tous", "square.grid.2x2", appli.visibles(nil).count)
                    ForEach(Libelles.statuts, id: \.0) { s in
                        ligne(s.0, s.1, s.2, appli.visibles(s.0).count)
                    }
                    rayon("Mon espace")
                    ligne("@bilan", "Bilan des ventes", "chart.bar", nil)
                    ligne("@trophees", "Trophées", "trophy", nil)
                }
                // La pastille glisse d'une rubrique à l'autre. Elle est seule à bouger : animer aussi les textes les faisait
                // redessiner à chaque image, et toute l'app attendait.
                .background(alignment: .top) { pastilleRubrique }
                .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 24)
            }
            .sansRebond()
            // En bas : la carte du compte, puis la signature en verre (icône, « par Titelive », café),
            // comme dans toutes les apps de Titelive. La liste s'efface en fondu au-dessus, rien n'est recouvert.
            .titeliveSignature(appName: "RetroRevente", appSite: URL(string: "https://retrorevente.fr")) {
                CarteCompte(appli: appli, actif: filtre == "@compte" && appli.selection == nil).padding([.horizontal, .top], 10)
            }
            .background(Color.rrSurface.ignoresSafeArea())
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            .onHover { dedans in
                // Ouverte au survol : elle se referme quand la souris la quitte.
                dansPanneau = dedans
                recacher?.cancel()
                guard !dedans, appli.barreSurvol else { return }
                let w = DispatchWorkItem { withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { appli.barreSurvol = false } }
                recacher = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
            }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: visibilite) {
            barreLaterale
        } detail: {
            // La nouvelle page remplace l'ancienne tout de suite, puis arrive en fondu (ArriveePage, Fluidite.swift).
            page.arriveePage(appli.selection ?? "rubrique " + (appli.rubrique ?? ""), avance: appli.selection != nil, active: !sansMouvement)
        }
        .overlay(alignment: .leading) {
            // Barre masquée : la souris sur le bord gauche (ou sur le bouton du haut) l'ouvre, la page se décale.
            if appli.barreCachee && !appli.barreSurvol {
                Color.clear.frame(width: 6).frame(maxHeight: .infinity).contentShape(Rectangle()).ignoresSafeArea()
                    .onHover { if $0 { withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { appli.barreSurvol = true } } }
            }
        }
        .onChange(of: appli.barreCachee) { c in if !c { appli.barreSurvol = false } }
        .onChange(of: appli.barreSurvol) { montre in
            // Montrée depuis le bouton du haut sans que la souris entre dans le panneau : il se retire tout seul.
            guard montre else { dansPanneau = false; return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if appli.barreSurvol, !dansPanneau { withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { appli.barreSurvol = false } }
            }
        }
        .overlay {
            if let v = appli.visionneuse, let a = appli.articles.first(where: { $0.id == v.article }) {
                Visionneuse(article: a, index: Binding(get: { appli.visionneuse?.photo }, set: { n in appli.visionneuse = n.map { (v.article, $0) } }))
                    .transition(.opacity)
            }
        }
        // Recherche (en haut de la fenêtre) : les résultats remplacent l'écran affiché.
        .onChange(of: appli.recherche) { t in
            guard !t.isEmpty else { return }
            if filtre?.hasPrefix("@") == true { filtre = nil }
            if appli.selection != nil { appli.selection = nil }
        }
        .onChange(of: appli.choix != nil) { c in if c { appli.selection = nil; if filtre != nil, filtre != "en_vente" { filtre = nil } } }
        .environment(\.basculerBarre, { withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { appli.barreCachee.toggle() } })
        .background(FondPage().ignoresSafeArea())
        .sheet(isPresented: $appli.nouveauOuvert) { Nouveau(appli: appli).fondFeuille() }
        .sheet(isPresented: $appli.cartesOuvert) { CartesPhoto(appli: appli).fondFeuille() }
        .sheet(isPresented: $appli.achatOuvert) { AchatOuPas(appli: appli).fondFeuille() }
        .sheet(item: $appli.depot) { d in FeuilleDepot(appli: appli, depot: d).fondFeuille() }
        .sheet(item: $appli.gestion) { g in FeuilleGestion(appli: appli, gestion: g).fondFeuille() }
        .sheet(isPresented: $appli.choixDepot) { ChoixDepot(appli: appli).fondFeuille() }
        .onChange(of: appli.compteOuvert) { o in if o { aller("@compte"); appli.compteOuvert = false } }
        .onAppear { if let p = appli.page { filtre = p == "tous" ? nil : Libelles.statuts.contains { $0.0 == p } ? p : "@" + p } }
    }
    /// L'accueil façon vitrine n'existe que sur Mac (Explorer.swift) ; l'iPhone a ses propres écrans (Telephone.swift).
    @ViewBuilder private var vitrine: some View {
        #if os(macOS)
        AccueilExplorer(appli: appli, messagerie: appli.messagerie, ouvrir: aller)
        #else
        EmptyView()
        #endif
    }
    /// Change de rubrique : la fiche, la composition d'un lot et la recherche en cours se ferment.
    private func aller(_ id: String?) { appli.allerA(id) }
    private var titre: String { filtre.flatMap { f in Libelles.statuts.first { $0.0 == f }?.1 } ?? "Tous mes articles" }
    /// Une ligne de la barre latérale : un vrai bouton (la sélection de List ne prenait pas « Tous » ni « Mon espace »).
    private static let hauteurLigne: CGFloat = 32, hauteurRayon: CGFloat = 36
    /// Les lignes de la barre, de haut en bas (une ligne vide : le titre d'un rayon). Même ordre que dans `barreLaterale`.
    private static let lignes: [String] = ["@accueil", "", "tous"] + Libelles.statuts.map { $0.0 } + ["", "@bilan", "@trophees"]
    @ViewBuilder private var pastilleRubrique: some View {
        let i = Self.lignes.firstIndex(of: filtre ?? "tous")
        let y = Self.lignes.prefix(i ?? 0).reduce(0) { $0 + ($1.isEmpty ? Self.hauteurRayon : Self.hauteurLigne) + 2 }
        RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.rrAccentFond).frame(height: Self.hauteurLigne)
            .offset(y: y).opacity(i == nil ? 0 : 1)
            .animation(sansMouvement ? nil : .spring(response: 0.32, dampingFraction: 0.82), value: y)
    }
    /// La rubrique reste marquée quand une fiche est ouverte : « Retour » (ou un clic) y ramène.
    private func ligne(_ id: String?, _ nom: String, _ symbole: String, _ n: Int?) -> some View {
        let actif = filtre == id
        return Button { aller(id) } label: {
            HStack {
                Label { Text(nom) } icon: { Image(systemName: symbole).foregroundStyle(actif ? Color.white : Color.rrIcone).frame(width: 20) }
                Spacer()
                // Un compteur seulement quand il y a quelque chose à compter.
                if let n, n > 0 {
                    Text("\(n)").font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(actif ? Color.white : Color.rrDoux)
                }
            }
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(actif ? Color.white : Color.rrTexteFort)
            .padding(.horizontal, 10).frame(height: Self.hauteurLigne)
            .contentShape(Rectangle())
        }
        .auClavier().buttonStyle(StyleRubrique(actif: actif))
    }
    private func rayon(_ nom: String) -> some View {
        Text(nom).font(.system(size: 11.5, weight: .bold)).foregroundStyle(Color.rrDoux).padding(.leading, 10).padding(.bottom, 4)
            .frame(height: Self.hauteurRayon, alignment: .bottomLeading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Une rubrique : un voile au survol, un léger enfoncement au clic.
private struct StyleRubrique: ButtonStyle {
    let actif: Bool
    func makeBody(configuration: Configuration) -> some View { Corps(c: configuration, actif: actif) }
    private struct Corps: View {
        let c: ButtonStyleConfiguration, actif: Bool
        @State private var survol = false
        var body: some View {
            c.label
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.rrTrait.opacity(survol && !actif ? 0.7 : 0)))
                .scaleEffect(c.isPressed ? 0.98 : 1)
                .animation(.easeOut(duration: 0.12), value: survol).animation(.easeOut(duration: 0.12), value: c.isPressed)
                .onHover { survol = $0 }
        }
    }
}

/// Le membre, en bas de la barre latérale, sur une ligne : photo, pseudo, niveau. Le détail (XP, formule) est en bulle d'aide et dans Mon compte.
struct CarteCompte: View {
    @ObservedObject var appli: Appli
    var actif = false
    @State private var survol = false
    var body: some View {
        let n = Niveau(appli, trophees: Trophees.liste(appli))
        Button { appli.compteOuvert = true } label: {
            HStack(spacing: 10) {
                Avatar(profil: appli.profil, taille: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(appli.profil.nom).font(.system(size: 13, weight: .bold)).foregroundStyle(actif ? Color.white : Color.rrTexteFort).lineLimit(1)
                    Text("Niveau \(n.niv)").font(.system(size: 11, weight: .medium)).foregroundStyle(actif ? Color.white : Color.rrDoux).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "gearshape").font(.system(size: 13, weight: .semibold)).foregroundStyle(actif ? Color.white : Color.rrIcone)
            }
            .padding(.horizontal, 9).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(actif ? Color.rrAccentFond : Color.rrTrait.opacity(survol ? 0.7 : 0)))
            .contentShape(Rectangle())
        }
        .auClavier().buttonStyle(.plain).onHover { survol = $0 }
        .help("Mon compte (⇧⌘K) · formule \(appli.profil.formule) · \(n.nom), \(n.xp) XP")
    }
}

/// Niveau et XP du vendeur, comme sur le site (rien n'est stocké) : chaque étape de la vente rapporte, la vente le plus,
/// chaque trophée un gros bonus. Niveau n atteint à 50 × n × (n − 1) XP : 100, 300, 600, 1 000…
struct Niveau {
    static let noms = ["Joueur du dimanche", "Chineur", "Fouineur", "Brocanteur", "Marchand de pixels", "Négociant", "Expert rétro", "Chasseur de pépites", "Maître du grenier", "Légende 8 bits", "Légende 16 bits", "Légende 64 bits"]
    static func seuil(_ n: Int) -> Int { 50 * n * (n - 1) }
    static func nom(_ n: Int) -> String { n <= noms.count ? noms[n - 1] : "Boss final" }
    let xp: Int, niv: Int, de: Int, a: Int
    var nom: String { Niveau.nom(niv) }
    var part: CGFloat { a > de ? CGFloat(xp - de) / CGFloat(a - de) : 0 }
    @MainActor init(_ appli: Appli, trophees: [Trophees.T]) {
        let l = appli.articles.filter { !$0.estLot }, v = l.filter(\.vendu)   // comme le site : les lots ne comptent qu'à part
        let eur = v.reduce(0) { $0 + min(100, max(0, Int(($1.prixVente ?? 0).rounded()))) }
        var x = l.count * 10 + l.filter { !$0.photos.isEmpty }.count * 5 + l.filter { $0.statut != "retire" }.count * 10
        x += v.count * 40 + appli.articles.filter { $0.estLot && $0.vendu }.count * 20 + eur + trophees.filter(\.ok).count * 100
        var n = 1; while x >= Niveau.seuil(n + 1) { n += 1 }
        xp = x; niv = n; de = Niveau.seuil(n); a = Niveau.seuil(n + 1)
    }
}

extension Color {
    /// Derrière une icône blanche posée sur une photo : prune foncé, jamais de gris.
    static let rrVoile = Color(nsColor: NSColor(hex: 0x1F1238)).opacity(0.62)
    /// Couleur du statut du membre : orange (Découverte), menthe (Vendeur), or (Collectionneur), bleu ciel (Pass), avec du texte prune dessus.
    static func statut(_ id: String) -> Color {
        switch id {
        case "vendeur": return Color(nsColor: NSColor(hex: 0x3ECF9A))
        case "collectionneur": return Color(nsColor: NSColor(hex: 0xFFBE1A))
        case "pass": return Color(nsColor: NSColor(hex: 0x5CAEFF))
        default: return Color(nsColor: NSColor(hex: 0xFF7F45))   // Découverte : orange, jamais de gris
        }
    }
}

extension View {
    /// Fond d'une feuille : celui de la page (celui du système virait au vert olive en sombre selon le fond d'écran).
    func fondFeuille() -> some View { tint(Color.rrAccent).background(Color.rrFond.ignoresSafeArea()) }
}

struct Avatar: View {
    let profil: Profil; let taille: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(Color.rrDyn(0xDCD5F5, 0x40376B))
            if let i = image { Image(nsImage: i).resizable().scaledToFill() }
            else { Text(String(profil.nom.prefix(1)).uppercased()).font(.system(size: taille * 0.45, weight: .bold)).foregroundColor(.rrTexteFort) }
        }
        .frame(width: taille, height: taille).clipShape(Circle())
        .overlay(Circle().stroke(Color.rrTrait, lineWidth: 1))
    }
    private var image: NSImage? {
        if let d = Avatar.derniere, d.source == profil.avatar { return d.image }   // décodée une fois, pas à chaque affichage
        let i = lire(); Avatar.derniere = (profil.avatar, i); return i
    }
    @MainActor private static var derniere: (source: String, image: NSImage?)?
    private func lire() -> NSImage? {
        guard profil.avatar.hasPrefix("data:image"), let v = profil.avatar.split(separator: ",").last, let d = Data(base64Encoded: String(v)) else { return nil }
        return NSImage(data: d)
    }
}

struct Vignette: View {
    let article: Article; var photo: Photo? = nil; var taille: Images.Taille = .carte
    @State private var image: NSImage?
    init(article: Article, photo: Photo? = nil, taille: Images.Taille = .carte) {
        self.article = article; self.photo = photo; self.taille = taille
        // Déjà en mémoire : affichée dès le premier rendu (pas de case vide en revenant dans la grille).
        _image = State(initialValue: Vignette.url(article, photo).flatMap { Images.enCache($0, taille) })
    }
    static func url(_ a: Article, _ photo: Photo?) -> URL? { (photo ?? a.photos.first).map { API.urlPhoto(a.id, $0.id, v: a.modifie) } }
    var body: some View {
        // La photo remplit le cadre sans jamais en sortir (le cadre fixe la taille, la photo est rognée).
        Rectangle().fill(Color.rrCreux)
        .overlay {
            if let i = image { Image(nsImage: i).resizable().interpolation(.medium).scaledToFill().transition(.opacity) }
            else {
                // L'icône suit la taille de la case : elle ne touche jamais les bords d'une miniature.
                GeometryReader { g in
                    Image(systemName: Libelles.symboleCategorie(article.categorie)).font(.system(size: min(38, min(g.size.width, g.size.height) * 0.4), weight: .light))
                        .foregroundStyle(Color.rrDoux).frame(width: g.size.width, height: g.size.height)
                }
            }
        }
        .clipped()
        .task(id: Vignette.url(article, photo)?.absoluteString ?? "") {
            guard let u = Vignette.url(article, photo) else { image = nil; return }
            if let i = Images.enCache(u, taille) { if image !== i { image = i }; return }
            let debut = ProcessInfo.processInfo.systemUptime, i = await Images.charger(u, taille)
            // Une photo qui s'est fait attendre se pose en fondu. Les autres, tout de suite : pendant un défilement, des dizaines
            // de petits fondus le faisaient saccader.
            if !Task.isCancelled { withAnimation(ProcessInfo.processInfo.systemUptime - debut > 0.25 ? .easeOut(duration: 0.2) : nil) { image = i } }
        }
    }
}

// MARK: Fiche

struct Fiche: View {
    @ObservedObject var appli: Appli
    @State var article: Article
    let fermer: () -> Void
    @State private var photo: Photo? = nil
    @State private var enCours = false
    #if os(macOS)
    @State private var prete = false   // faux le temps de la toute première image
    #else
    private let prete = true
    #endif
    @State private var confirmer = false
    @State private var retirer = false
    @State private var relance: PrixRelance? = nil   // « 🚀 Remettre en ligne moins cher » : le prix proposé (Relance.swift)
    @State private var nouveauPrix: PrixRelance? = nil   // conseil de prix suivi : à confirmer ou à modifier (FeuillePrix)
    private struct PrixRelance: Identifiable { let prix: Double; var id: Double { prix } }
    @State private var original: Article? = nil
    @State private var photosOuvert = false
    @State private var choixPhotos: [PhotosPickerItem] = []
    @State private var ajoutEnCours = 0
    @State private var cibleGalerie = false
    @State private var redaction = false
    @State private var saisiePrix = false      // on tape le prix : l'annonce suit une fois le champ quitté
    @State private var prixTexte: Double?      // prix cité par le texte de l'annonce
    @State private var clavier: Any?
    @State private var cameraOuverte = false   // iPhone : photo prise avec l'appareil
    @State private var glissee: Photo?   // vignette qu'on fait glisser pour changer l'ordre des photos
    /// Photos venues de l'app Photos : notées une fois la fiche enregistrée, retirées de Photos une fois l'annonce publiée.
    @State private var aRetirerDePhotos: [String] = []
    /// « Déjà en ligne ? » : site dont on colle le lien, et le lien tapé.
    @State private var aLier: Plateforme? = nil
    @State private var lienSaisi = ""
    /// Suivi des conversations de l'article (la fiche n'observe pas la messagerie) : la mise en page en dépend.
    @State private var aConversations = false
    /// Conversations de l'article pas encore lues : leur nombre est sur l'onglet « Messages ».
    @State private var nonLus = 0
    @State private var demandePreuve = 0       // « Ajouter une preuve d'envoi » (menu, clavier)
    /// Fenêtre trop petite pour tout montrer : la fiche se range en onglets au lieu de défiler.
    private enum Onglet: String { case prix = "Prix", vendre = "Vente", evolution = "Évolution", article = "Détails", annonce = "Annonce", cote = "Cote", messages = "Messages", photos = "Photos" }
    @State private var onglet: Onglet = .vendre
    @State private var ongletsVus = OngletsVus()
    /// Les onglets proposés en ce moment, notés à l'affichage pour ⌃⇥ (sans redessiner la fiche).
    private final class OngletsVus { var liste: [Onglet] = [] }
    @FocusState private var champActif: CommandeClavier.Champ?
    private var aEnregistrer: Bool { article != original || !aRetirerDePhotos.isEmpty }

    private func oublierLien() async {
        var n = article; n.annonce = ""
        enCours = true; defer { enCours = false }
        if let r = await appli.enregistrer(n) { article = r; original = r; appli.message = "Lien Le Bon Coin oublié." }
    }
    /// Redépose : lot = titre et annonce refaits d'abord ; puis le lien mort est oublié et le dépôt part en coulisses.
    private func redeposer() async {
        accorder()
        if article.estLot { await refaireAnnonceLot() }
        var n = article; n.annonce = ""
        if n.statut == "retire" { n.statut = "en_vente" }
        enCours = true
        let r = await appli.enregistrer(n)
        enCours = false
        guard let r = r else { return }
        article = r; original = r
        appli.deposer(r)
    }

    /// En vente, ou retiré : un article retiré se republie d'un clic, il repasse En vente tout seul.
    private var publiable: Bool { ["en_vente", "retire"].contains(article.statut) }
    /// Change le statut. De retour En vente, le lien d'une annonce supprimée est oublié : sinon le relevé suivant le repasserait en Retiré.
    private func mettreStatut(_ s: String) {
        if s == "en_vente", article.statut == "retire", article.annonceMorte(appli) { article.annonce = "" }
        article.statut = s
        if s == "vendu" { let r = appli.rappelRangement([article]); if !r.isEmpty { appli.message = "Vendu !" + r } }
    }
    /// Avant de publier : l'article retiré repasse En vente et la fiche est enregistrée. Faux si l'enregistrement a échoué.
    private func preparerPublication() async -> Bool {
        guard publiable, !enCours else { return false }
        if article.statut == "retire" { mettreStatut("en_vente") }
        await enregistrer()
        return !aEnregistrer
    }
    private func deposerArticle() async { if await preparerPublication() { appli.deposer(article) } }

    /// Titre et texte de l'annonce par l'IA. Sans `forcer`, seulement si l'annonce est vide (et pas pour un lot, refait par le serveur).
    private func rediger(forcer: Bool) async {
        guard !redaction, !article.estLot, !article.titre.isEmpty, ProcessInfo.processInfo.environment["RR_DEMO"] == nil else { return }   // démo : pas de réseau
        guard forcer || article.texteAnnonce.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        redaction = true; defer { redaction = false }
        let avant = article
        let r = await appli.rediger(article)
        guard article.id == avant.id, article.texteAnnonce == avant.texteAnnonce || forcer else { return }   // tapé entre-temps : on ne l'écrase pas
        if forcer || article.titreAnnonce.isEmpty { article.titreAnnonce = r.titre }
        article.texteAnnonce = r.texte
        if let e = r.etat { article.etat = e }
        // Chaque photo garde sa légende (même ordre que les photos envoyées).
        for (i, l) in r.legendes.enumerated() where i < article.photos.count && !l.isEmpty { article.photos[i].legende = l }
        // Défauts vus sur les photos : la cote est refaite en en tenant compte, et un prix demandé égal à l'ancien
        // prix conseillé suit le nouveau (un prix tapé à la main n'est jamais touché).
        if let d = r.defauts, d != article.defauts {
            let anciens = article.defauts
            article.defauts = d
            article.notes = Appli.notesAvecDefauts(article.notes, d, anciens: anciens)
            if article.cote != nil {
                let suit = article.prixDemande == nil || article.prixDemande == article.cote?.conseille
                var b = article; if suit { b.prixDemande = nil }
                if let n = await appli.estimerCote(b, discret: true), article.id == avant.id {
                    article.cote = n.cote; if suit { article.prixDemande = n.prixDemande }
                    original = n
                    if !d.isEmpty { appli.message = "Défaut vu sur les photos : \(d.map(\.texte).joined(separator: ", ")). État, cote et prix ajustés." }
                    return
                }
                // Cote non refaite : l'ancienne reste, et l'annonce réécrite est bien là.
                if article.id == avant.id { appli.message = "⚠️ Annonce réécrite. La cote n'a pas pu être refaite : l'ancienne est gardée." }
            }
        }
        // Rédaction automatique d'une fiche sans autre modification en cours : enregistrée tout de suite.
        if !forcer, avant == original, let n = await appli.enregistrer(article) { article = n; original = n }
    }

    /// Lot : titre accrocheur et annonce refaits par le serveur avec les articles du lot (comme « Mettre à jour l'annonce » du site).
    private func refaireAnnonceLot() async {
        enCours = true; defer { enCours = false }
        do {
            let j = try await API.json("POST", "/api/lots/\(article.id)/annonce", ["simple": true, "prixDemande": article.prixDemande.map { $0 as Any } ?? NSNull()])
            if let t = j["titre"] as? String, !t.isEmpty { article.titre = t; article.titreAnnonce = t }
            if let d = j["description"] as? String, !d.isEmpty { article.texteAnnonce = d }
            appli.message = "Titre et annonce refaits avec les \(appli.membres(article).count) articles du lot. Enregistre, puis mets à jour l'annonce sur Le Bon Coin."
        } catch { appli.signaler(error) }
    }

    /// Enregistre la fiche si besoin, puis reporte titre, description et prix sur l'annonce Le Bon Coin.
    private func mettreAJour() async {
        accorder()
        if article != original {
            enCours = true; defer { enCours = false }
            guard let n = await appli.enregistrer(article) else { return }
            article = n; original = n
        }
        await apresEnregistrement()
        appli.fenetre?.modifierEnCoulisses(article)
    }
    /// Prix d'un conseil validé (tel quel ou modifié) : enregistré, et reporté sur Le Bon Coin si l'annonce est en ligne.
    private func prendrePrix(_ p: Double) async {
        guard !enCours, !article.vendu else { return }
        article.prixDemande = p; accorder()
        let ebay = surEbay
        if etatLbc == .enLigne { await mettreAJour() } else { await enregistrer() }
        if ebay { appli.message = "Prix enregistré : \(Libelles.prix(p)). Sur eBay, change-le aussi sur l'annonce." }
    }
    /// L'annonce en ligne avec le prix d'avant : c'est elle qu'on supprime. Un prix plus bas déjà tapé dans la fiche sert de proposition.
    private var peutRelancer: Bool { !enCours && etatLbc == .enLigne && article.statut == "en_vente" && original.map { appli.relancable($0) && ($0.prixDemande ?? 0) >= 2 } ?? false }
    private var prixBaisse: Bool { if let p = article.prixDemande, let o = original?.prixDemande { return p >= 1 && p < o }; return false }
    private func proposerRelance(_ prix: Double? = nil) {
        guard peutRelancer, let o = original?.prixDemande else { return }
        // Le même prix que le conseil de baisse affiché, s'il y en a un.
        let conseille = appli.conseils(pour: original ?? article).compactMap { $0.relance?.prix }.first { $0 < o }
        guard let p = prix ?? (prixBaisse ? article.prixDemande : conseille ?? ReglesConseils.prixRelance(o, conseille: article.cote?.conseille, rapide: article.cote?.rapide)) else { return }
        relance = PrixRelance(prix: p)
    }
    /// Enregistre le reste de la fiche avec le prix actuel ; le nouveau n'est enregistré qu'une fois l'annonce supprimée,
    /// pour que rien ne change si tout s'arrête avant.
    private func relancer(_ p: Double) async {
        guard peutRelancer, let ancien = original?.prixDemande, p < ancien else { return }
        let somme = article.estLot ? appli.membres(article).compactMap(\.valeur).reduce(0, +) : nil
        article.texteAnnonce = Article.avecNouveauPrix(article.texteAnnonce, ancien: prixTexte, nouveau: ancien, sommeLot: somme)
        article.prixDemande = ancien; prixTexte = ancien
        await enregistrer()
        guard !aEnregistrer else { return }
        appli.fenetre?.relancerEnCoulisses(article, prix: p, texte: Article.avecNouveauPrix(article.texteAnnonce, ancien: ancien, nouveau: p, sommeLot: somme))
    }
    /// Bouton « Enregistrer », ⌘S ou ⌘↩ (menu Fichier) : rien à faire si tout est déjà enregistré.
    private func enregistrer() async {
        accorder()
        guard aEnregistrer, !enCours else { return }
        enCours = true; defer { enCours = false }
        if let n = await appli.enregistrer(article) { article = n; original = n; await apresEnregistrement() }
    }
    /// Fiche enregistrée : les photos ajoutées depuis Photos sont notées ; elles n'en seront retirées qu'une fois l'annonce publiée.
    private func apresEnregistrement() async {
        let l = aRetirerDePhotos; aRetirerDePhotos = []
        Phototheque.noter(l, pour: article.id)
    }

    #if os(iOS)
    /// Titre, statut et sous-titre de la fiche (en-tête du Mac, haut de la fiche sur iPhone).
    private var sousTitreFiche: String {
        [appli.enAttente(article) ? "En attente de validation par Le Bon Coin" : appli.enPause(article) ? "En pause sur Le Bon Coin" : appli.aPublier(article) ? "À publier : pas encore sur Le Bon Coin" : Libelles.statut(article.statut), article.sousTitre].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    /// Boutons de l'en-tête : Refaire l'annonce (lot) et Enregistrer. Le Bon Coin et eBay sont ensemble dans « Où c'est en vente ».
    @ViewBuilder private var actionsFiche: some View {
        if article.estLot {
            Button { Task { await refaireAnnonceLot() } } label: { Label("Refaire l'annonce", systemImage: "sparkles") }.boutonVerre()
                .help("Nouveau titre accrocheur et annonce à jour avec les articles du lot").disabled(enCours)
        }
        Button { Task { await enregistrer() } } label: { Label(aEnregistrer ? "Enregistrer" : "Enregistré", systemImage: aEnregistrer ? "square.and.arrow.down" : "checkmark") }
            .boutonVerre(principal: true).keyboardShortcut("s").disabled(enCours || !aEnregistrer)
            .help(aEnregistrer ? "Enregistrer les modifications (⌘↩ ou ⌘S, depuis n'importe quel champ)" : "Tout est déjà enregistré : modifie un champ pour réactiver le bouton")
    }
    #endif

    var body: some View {
        Group {
        #if os(iOS)
        ficheTelephone
        #else
        VStack(spacing: 0) {
            bandeau
            // Un seul conseil à la fois, le plus utile, calculé sur la fiche enregistrée.
            if !enCours, let c = appli.parId(article.id).flatMap(appli.conseilFiche) {
                BandeConseil(appli: appli, conseil: c).padding(.horizontal, 28).padding(.top, 14)
            }
            // Toujours la même place pour chaque chose : les photos à gauche, un onglet à la fois au milieu,
            // les messages à droite quand un acheteur a écrit.
            GeometryReader { geo in
                let l = geo.size.width - 56, basse = geo.size.height < 580, espace: CGFloat = 18
                let messages = aConversations, largeurMessages = min(500, max(360, l * 0.3))
                let aCote = messages && l >= 260 + espace + 470 + espace + largeurMessages
                // Grande fenêtre : la photo prend la place, tant que les deux colonnes de la fiche tiennent.
                let photos: CGFloat = messages ? 260 : min(420, max(260, l - espace - 880))
                let photosACote = l >= photos + espace + 430
                let centre = l - (photosACote ? photos + espace : 0) - (aCote ? largeurMessages + espace : 0)
                // La courbe des vues, favoris et prix : sous « Où c'est en vente » s'il y a la place, sinon dans son onglet.
                let enchere = article.formatEbay == "enchere" && !surEbay && !article.vendu   // ses réglages prennent plus de hauteur
                let courbeDessous = geo.size.height >= (centre >= 852 ? 590 : enchere ? 900 : 810)
                let vente: [Onglet] = article.aEvolution && !courbeDessous ? [.vendre, .evolution] : [.vendre]
                HStack(alignment: .top, spacing: espace) {
                    if photosACote { ScrollView(showsIndicators: false) { galerieDeposable }.frame(width: photos) }
                    enOnglets((photosACote ? [] : [.photos]) + vente + [.annonce, .article, .cote] + (messages && !aCote ? [.messages] : []), centre, basse: basse)
                        .frame(width: max(1, centre)).frame(maxHeight: .infinity, alignment: .top)
                    // Messages des acheteurs : la colonne n'existe que si quelqu'un a écrit.
                    if aCote { MessagesFiche(appli: appli, m: appli.messagerie, article: article, pleineLargeur: true, basse: basse).frame(width: largeurMessages) }
                }
                .padding(.horizontal, 28).padding(.top, 16).padding(.bottom, 18)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            .clipped()
        }
        #endif
        }
        // Fiches rechargées (site, autre Mac, lot refait) : la fiche ouverte suit, sauf si elle a des modifications en cours.
        .onReceive(appli.$articles) { l in
            guard let n = l.first(where: { $0.id == article.id }), n != original, article == original else { return }
            article = n; original = n
        }
        .onAppear {
            if appli.conversationAOuvrir != nil || ProcessInfo.processInfo.environment["RR_DEMO"]?.hasPrefix("messages") == true { onglet = .messages }
            if ProcessInfo.processInfo.environment["RR_DEMO"] == "relance" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { proposerRelance() } }
            if ProcessInfo.processInfo.environment["RR_DEMO"] == "conseilprix" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { nouveauPrix = PrixRelance(prix: 43) } }
            #if os(macOS)
            DispatchQueue.main.async { DispatchQueue.main.async { prete = true } }
            #endif
            original = article; prixTexte = article.prixDemande; photo = article.photos.first; appli.verif.appli = appli; appli.verif.verifierMaintenant(article)
            #if os(macOS)
            // Clavier : ← → passent d'une photo à l'autre, sauf pendant la saisie d'un texte ou quand la visionneuse est ouverte (elle gère ses flèches).
            clavier = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                guard e.keyCode == 123 || e.keyCode == 124,
                      e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                      appli.visionneuse == nil,
                      !(e.window?.firstResponder is NSText), article.photos.count > 1 else { return e }
                allerPhoto(e.keyCode == 123 ? -1 : 1)
                return nil
            }
            #endif
        }
        #if os(macOS)
        .onDisappear { if let c = clavier { NSEvent.removeMonitor(c); clavier = nil } }
        #endif
        .onChange(of: appli.conversationAOuvrir) { c in if c != nil { onglet = .messages } }
        .onChange(of: appli.enregistrerFiche) { _ in Task { await enregistrer() } }
        .onReceive(appli.commandes) { executer($0) }
        .onReceive(appli.conseilASuivre) { suivreConseil($0) }
        // L'annonce suit le prix tout de suite (phrase du lot, prix cité d'un article seul), d'où que vienne le changement.
        .onChange(of: article.prixDemande) { _ in if !saisiePrix, article != original { accorder() } }
        .onChange(of: original?.prixDemande) { p in prixTexte = p }
        .onAppear { aConversations = conversationsMaintenant; nonLus = nonLusMaintenant; if nonLus > 0 { onglet = .messages } }
        .onReceive(appli.messagerie.objectWillChange) { _ in
            DispatchQueue.main.async { let v = conversationsMaintenant; if v != aConversations { aConversations = v }; let n = nonLusMaintenant; if n != nonLus { nonLus = n } }
        }
        // Annonce vide : l'IA la rédige tout de suite (il reste à enregistrer).
        .task(id: article.id) { await rediger(forcer: false) }
        .confirmationBrocante("Supprimer « \(article.titre) » ?", isPresented: $confirmer, symbole: "trash.fill",
                              message: Text("La fiche et ses photos seront **effacées**."),
                              choix: [ChoixConfirmation(titre: "Supprimer", destructif: true) { Task { await appli.supprimer(article) } }])
        .confirmationBrocante("Supprimer l'annonce du Bon Coin ?", isPresented: $retirer, symbole: "trash.fill",
                              message: Text("L'annonce « \(article.titreAnnonce.isEmpty ? article.titre : article.titreAnnonce) » sera **retirée du Bon Coin**. Ta fiche RetroRevente **est gardée**."),
                              choix: [ChoixConfirmation(titre: "Supprimer du Bon Coin", destructif: true) { appli.fenetre?.supprimerEnCoulisses(article) }])
        .sheet(item: $nouveauPrix) { r in
            FeuillePrix(article: article, prix: r.prix, valider: { p in Task { await prendrePrix(p) } }, fermer: { nouveauPrix = nil })
        }
        .sheet(item: $relance) { r in
            FeuilleRelance(article: original ?? article, conversations: appli.messagerie.conversationsDe(article.id).count, prix: r.prix,
                           relancer: { p in Task { await relancer(p) } }, fermer: { relance = nil })
        }
    }

    #if os(macOS)
    /// En haut de la fiche, une seule ligne : retour, titre, statut, prix, Enregistrer, et le reste dans « … ».
    private var bandeau: some View {
        HStack(spacing: 14) {
            // Une alerte est affichée : Échap la ferme d'abord, puis revient en arrière.
            Button(action: fermer) { Image(systemName: "chevron.left").font(.system(size: 14, weight: .bold)).frame(width: 16, height: 18) }
                .boutonVerre().keyboardShortcut(appli.alertes.isEmpty ? KeyboardShortcut.cancelAction : nil).help("Retour (Échap)")
            VStack(alignment: .leading, spacing: 2) {
                Text(article.titre.isEmpty ? "Article" : article.titre).font(.system(size: 22, weight: .bold)).foregroundStyle(Color.rrTexteFort)
                    .lineLimit(1).minimumScaleFactor(0.75).truncationMode(.tail).help(article.titre)
                if !article.sousTitre.isEmpty { Text(article.sousTitre).font(.callout).foregroundStyle(Color.rrDoux).lineLimit(1) }
            }.layoutPriority(-1)
            PastilleStatut(statut: article.statut, attente: appli.enAttente(article), pause: appli.enPause(article), brouillon: appli.aPublier(article), titre: article.titre, grande: true) { s in
                withAnimation { mettreStatut(s) }
            }
            Spacer(minLength: 8)
            prixEntete.fixedSize()
            // Rien à enregistrer : un simple mot. Le bouton orange n'arrive que s'il sert.
            if aEnregistrer {
                Button { Task { await enregistrer() } } label: { Label("Enregistrer", systemImage: "square.and.arrow.down") }
                    .boutonVerre(principal: true).keyboardShortcut("s").disabled(enCours).fixedSize()
                    .help("Enregistrer les modifications (⌘↩ ou ⌘S, depuis n'importe quel champ)")
            } else {
                Label("Enregistré", systemImage: "checkmark").font(.callout).foregroundStyle(Color.rrDoux).fixedSize()
            }
            Menu {
                if article.estLot {
                    Button { Task { await refaireAnnonceLot() } } label: { Label("Refaire l'annonce du lot", systemImage: "sparkles") }.disabled(enCours)
                    Divider().overlay(Color.rrTrait)
                }
                Button(role: .destructive) { confirmer = true } label: { Label("Supprimer l'article…", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis.circle").font(.system(size: 18, weight: .semibold)) }
            .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.borderless).foregroundStyle(Color.rrIcone).tint(Color.rrIcone).fixedSize()
            .help("Autres actions sur l'article")
        }
        .padding(.horizontal, 28).padding(.top, 4).padding(.bottom, 12)
        .background { Color.rrFond.ignoresSafeArea(edges: .top) }
    }
    /// Le prix, et dessous ce que l'article rapporte (marge prévue, ou bénéfice une fois vendu).
    @ViewBuilder private var prixEntete: some View {
        let vendu = article.vendu && article.prixVente != nil
        let gain: Double? = vendu ? article.prixVente.map { $0 - (article.prixAchat ?? 0) - (article.frais ?? 0) }
                                  : article.prixDemande.flatMap { p in article.prixAchat.map { p - $0 } }
        if let p = vendu ? article.prixVente : article.prixDemande {
            VStack(alignment: .trailing, spacing: 1) {
                Text(Libelles.prix(p)).font(.system(size: 22, weight: .bold)).foregroundStyle(Color.rrTexteFort)
                if let g = gain {
                    Text("\(vendu ? "Bénéfice" : "Marge") \(g >= 0 ? "+" : "")\(Libelles.prix(g))").font(.caption.weight(.semibold))
                        .foregroundStyle(g >= 0 ? Teinte.vert.vif : Color.rrDanger)
                }
            }
        }
    }

    /// La fiche en onglets : un seul groupe de cartes à la fois.
    private func enOnglets(_ l: [Onglet], _ largeur: CGFloat, basse: Bool) -> some View {
        // Une seule colonne : le prix a son propre onglet, pour que Le Bon Coin et eBay tiennent sans défiler.
        let l = largeur >= 852 ? l : l.flatMap { $0 == .vendre ? [.prix, .vendre] : [$0] }
        let choisi = l.contains(onglet) ? onglet : .vendre
        let courbe = !l.contains(.evolution)
        ongletsVus.liste = l
        return VStack(alignment: .leading, spacing: 12) {
            Pastilles(Binding(get: { choisi }, set: { onglet = $0 }), l.map { ($0, $0 == .messages && nonLus > 0 ? "Messages (\(nonLus))" : $0.rawValue) })
            if choisi == .messages {
                MessagesFiche(appli: appli, m: appli.messagerie, article: article, pleineLargeur: true, basse: basse).frame(maxHeight: .infinity, alignment: .top)
            } else if choisi == .annonce {
                // Le texte prend sa hauteur, puis défile dans sa zone. Pas de ViewThatFits : il changerait de vue en pleine frappe.
                blocAnnonce.id(choisi).transition(.opacity)
            } else {
                // Une seule fois : ViewThatFits construisait et mesurait tout le contenu en double, à chaque lettre tapée.
                // À l'ouverture, l'en-tête et la photo d'abord ; ces cartes (les plus longues à préparer) juste après.
                ScrollView(showsIndicators: false) { if prete { contenu(choisi, largeur, courbe: courbe, basse: basse) } }
                .sansRebond()
                .id(choisi).transition(.opacity)   // d'un onglet à l'autre : un fondu, rien ne glisse
            }
        }
        .textFieldStyle(StyleChamp()).tint(Color.rrPrune)   // menus et texte sélectionné en prune : l'orange reste à l'action principale
        .frame(maxHeight: .infinity, alignment: .top)
    }
    @ViewBuilder private func contenu(_ o: Onglet, _ largeur: CGFloat, courbe: Bool, basse: Bool) -> some View {
        let deux = largeur >= 852
        switch o {
        case .photos: galerieDeposable.frame(maxWidth: 340).frame(maxWidth: .infinity)
        case .prix: blocPrix
        case .vendre:
            if deux { coteACote(true) { VStack(spacing: 12) { blocPrix; if courbe { blocEvolution() } } } _: { VStack(spacing: 12) { blocPreuves; blocVente } } }
            else { VStack(spacing: 12) { blocPreuves; blocVente; if courbe { blocEvolution() } } }
        case .evolution: blocEvolution(basse ? 72 : 96)
        case .article: coteACote(deux) { blocArticle } _: { blocNotes }
        case .annonce: blocAnnonce
        case .cote: BlocCote(appli: appli, article: $article, original: $original, compact: true)
        case .messages: EmptyView()
        }
    }
    /// Une colonne calée sur son bord haut. Un champ à l'intérieur impose son propre repère d'alignement :
    /// sans le remettre au bord, la carte « Prix » descendait de 5 points par rapport à sa voisine.
    private func colonneHaute<V: View>(_ v: V) -> some View {
        v.alignmentGuide(VerticalAlignment.top) { _ in 0 }.alignmentGuide(VerticalAlignment.center) { $0.height / 2 }
            .frame(maxWidth: .infinity, alignment: .top).alignmentGuide(VerticalAlignment.top) { _ in 0 }
    }
    @ViewBuilder private func coteACote<A: View, B: View>(_ deux: Bool, @ViewBuilder _ a: () -> A, @ViewBuilder _ b: () -> B) -> some View {
        if deux { HStack(alignment: .top, spacing: 12) {
                colonneHaute(a()); colonneHaute(b())
            }
         }
        else { VStack(spacing: 12) { a(); b() } }
    }
    #endif

    // MARK: Conseils

    /// L'annonce reprend le prix affiché. Pendant la frappe on attend : « 1 », puis « 10 », puis « 105 » abîmeraient le texte.
    private func accorder() {
        guard article.prixDemande != prixTexte else { return }
        accorderTexte(ancien: prixTexte, nouveau: article.prixDemande)
        prixTexte = article.prixDemande
    }
    private func accorderTexte(ancien: Double?, nouveau: Double?) {
        let somme = article.estLot ? appli.membres(article).compactMap(\.valeur).reduce(0, +) : nil
        let t = Article.avecNouveauPrix(article.texteAnnonce, ancien: ancien, nouveau: nouveau, sommeLot: somme)
        if t != article.texteAnnonce { article.texteAnnonce = t }
    }
    /// Suit un conseil. Un nouveau prix est enregistré ; si l'annonce est en ligne, Le Bon Coin s'ouvre pour la valider comme d'habitude.
    private func suivreConseil(_ r: RegleConseil) {
        guard !enCours else { return }
        switch r.genre {
        case .fixerPrix, .monter, .baisser:
            guard let p = r.prix, !article.vendu else { return }
            onglet = .prix; nouveauPrix = PrixRelance(prix: p)   // modifiable avant de valider
        case .redeposer: Task { await redeposer() }
        case .relancer: proposerRelance(r.prix)
        case .deposer: executer(.deposer)
        case .coter: executer(.coter)
        case .photos: executer(.photosApp)
        case .rediger: executer(.rediger)
        case .ebay: executer(.vendreEbay)
        case .envoyer, .lot: break   // suivis sans ouvrir la fiche (Conseils.swift)
        }
    }

    // MARK: Actions au clavier (menus et panneau « Toutes les actions »), partagées avec les boutons des photos

    private func executer(_ c: CommandeClavier) {
        let p = photo ?? article.photos.first
        switch c {
        case .statut(let s): withAnimation { mettreStatut(s) }
        case .ecrire(let champ):
            onglet = champ == .prix ? .prix : champ == .annonce ? .annonce : .article
            // Le temps que l'onglet s'affiche (petite fenêtre).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { champActif = champ }
        case .categorie(let x): onglet = .article; article.categorie = x
        case .etat(let x): onglet = .article; article.etat = x
        case .contenu(let x): onglet = .article; article.contenu = x
        case .formatEbay(let x): onglet = .vendre; article.formatEbay = x
        case .dureeEbay(let j): onglet = .vendre; article.dureeEbay = j
        case .prixFerme: if !article.vendu { basculerPrixFerme(!article.prixFerme); appli.message = article.prixFerme ? "Prix ferme : enregistre la fiche pour le garder." : "Prix négociable : enregistre la fiche pour le garder." }
        case .voisin(let d):
            guard !aEnregistrer else { appli.message = "Enregistre d'abord cette fiche (⌘↩), elle a été modifiée."; return }
            let l = appli.rangees.flatMap { $0 }
            guard let i = l.firstIndex(of: article.id), l.indices.contains(i + d) else { appli.message = d > 0 ? "C'est le dernier article de la liste." : "C'est le premier article de la liste."; return }
            appli.curseur = l[i + d]; appli.selection = l[i + d]
        case .onglet(let d):
            let l = ongletsVus.liste
            guard l.count > 1 else { return }
            let i = l.firstIndex(of: onglet) ?? l.firstIndex(of: .vendre) ?? 0
            onglet = l[(i + d + l.count) % l.count]
        case .rediger:
            onglet = .annonce
            Task { if article.estLot { if !enCours { await refaireAnnonceLot() } } else { await rediger(forcer: true) } }
        case .coter:
            guard !enCours, !article.titre.isEmpty else { return }
            onglet = .cote; enCours = true; appli.message = "Je cherche la cote…"
            Task {
                let n = await appli.estimerCote(article)
                if let n { article.cote = n.cote; original?.cote = n.cote }
                // Échec : estimerCote a déjà écrit la raison dans le bandeau.
                if let n { appli.message = n.cote?.conseille.map { "Cote à jour : \(Libelles.prix($0)) conseillés." } }
                enCours = false
            }
        case .prendreCote:
            guard let x = article.cote?.conseille else { return }
            article.prixDemande = x; appli.message = "Prix demandé : \(Libelles.prix(x)). Enregistre la fiche pour le garder."
        case .supprimer: confirmer = true
        case .preuves:
            onglet = .vendre
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { demandePreuve += 1 }
        case .deposer:
            guard publiable, !enCours else { return }
            if etatLbc == .plusEnLigne { Task { await redeposer() } } else if etatLbc == .pasEncore { Task { await deposerArticle() } }
        case .mettreAJour: if !enCours { Task { await mettreAJour() } }
        case .voirLbc: appli.fenetre?.voirAnnonce(article)
        case .oublierLbc: Task { await oublierLien() }
        case .retirerLbc: retirer = true
        case .relancerLbc: proposerRelance()
        case .relierLbc, .relierEbay:
            onglet = .vendre; lienSaisi = ""
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { aLier = c == .relierLbc ? .lbc : .ebay }
        case .voirEbay: if let u = URL(string: article.annonceEbay) { NSWorkspace.shared.open(u) }
        case .vendreEbay:
            #if os(macOS)
            guard !enCours, !surEbay, publiable else { return }
            guard ebayPossible else { onglet = .prix; appli.message = "Indique d'abord le prix demandé."; return }
            Task { await mettreSurEbay() }
            #endif
        case .agrandir: ouvrirVisionneuse(p)
        case .photosApp: photosOuvert = true
        case .photosFichier: choisirPhoto()
        case .retoucher:
            guard let p, !appli.retoucheEnCours.contains(Appli.cle(article, p)) else { return }
            Task { await appli.retoucher(article, p); rafraichirPhotos(garder: p) }
        case .retoucherTout:
            guard article.photos.count > 1, appli.retoucheTout == nil else { return }
            Task { await appli.retoucherTout(article); if let p { rafraichirPhotos(garder: p) } }
        case .pivoter: if let p { Task { await appli.pivoter(article, p); rafraichirPhotos(garder: p) } }
        case .original:
            guard let p else { return }
            guard appli.retouches[Appli.cle(article, p)] != nil else { appli.message = "Cette photo n'a pas été retouchée."; return }
            Task { await appli.basculerOriginal(article, p); rafraichirPhotos(garder: p) }
        case .exporter: if p != nil { Task { await appli.exporterPhotos(article) } }
        case .photoEnPremier: if let p { deplacer(p, vers: 0) }
        case .deplacerPhoto(let d): if let p { deplacer(p, vers: indexPhoto + d) }
        case .retirerPhoto: if let p { Task { await appli.retirerPhoto(article, p); recharger() } }
        case .conversation, .proposition, .autresIdees, .consigne, .ecrireMessage, .envoyer, .fermerConversation, .masquer, .bloquer, .supprimerConversation:
            let change = onglet != .messages
            onglet = .messages
            DispatchQueue.main.asyncAfter(deadline: .now() + (change ? 0.25 : 0)) { appli.commandesMessages.send(c) }
        default: break
        }
    }
    /// La phrase suit l'interrupteur dans le texte de l'annonce, tout de suite (ajoutée ou retirée).
    private func basculerPrixFerme(_ ferme: Bool) {
        article.prixFerme = ferme
        if !article.texteAnnonce.isEmpty { article.texteAnnonce = Article.avecPrixFerme(article.texteAnnonce, ferme) }
    }
    private var ebayPossible: Bool { (article.formatEbay == "fixe" ? article.prixDemande : article.departEbay ?? article.prixDemande) != nil }

    private func ouvrirVisionneuse(_ p: Photo?) {
        guard !article.photos.isEmpty else { return }
        let n = p.flatMap { x in article.photos.firstIndex(where: { $0.id == x.id }) } ?? 0
        withAnimation(.easeOut(duration: 0.2)) { appli.visionneuse = (article.id, n) }
    }

    private func deplacer(_ p: Photo, vers n: Int) {
        guard let i = article.photos.firstIndex(of: p), n >= 0, n < article.photos.count, n != i else { return }
        withAnimation(.easeOut(duration: 0.2)) { article.photos.move(fromOffsets: IndexSet(integer: i), toOffset: n > i ? n + 1 : n) }
        ordreChange()
    }
    /// Nouvel ordre des photos : la liste « Photos : » de l'annonce suit, et il est enregistré tout de suite
    /// si rien d'autre n'est en cours de modification sur la fiche.
    private func ordreChange() {
        if article.texteAnnonce.range(of: "Photos :") != nil {
            article.texteAnnonce = Article.avecPhotos(article.texteAnnonce, article.photos.map(\.legende))
        }
        guard var o = original else { return }
        o.photos = article.photos; o.texteAnnonce = article.texteAnnonce
        guard o == article else { appli.message = "Nouvel ordre des photos : enregistre la fiche pour le garder."; return }
        Task { if let n = await appli.enregistrer(article) { article = n; original = n; appli.message = "Ordre des photos enregistré." } }
    }
    private var indexPhoto: Int { photo.flatMap { x in article.photos.firstIndex(where: { $0.id == x.id }) } ?? 0 }
    private func allerPhoto(_ d: Int) {
        guard !article.photos.isEmpty else { return }
        let n = indexPhoto + d
        guard n >= 0, n < article.photos.count else { return }
        withAnimation(.easeOut(duration: 0.15)) { photo = article.photos[n] }
    }
    private func flechePhoto(_ symbole: String, _ d: Int, aide: String) -> some View {
        let n = indexPhoto + d
        let possible = n >= 0 && n < article.photos.count
        return Button { allerPhoto(d) } label: {
            Image(systemName: symbole).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(Color.rrVoile, in: Circle()).contentShape(Circle())
        }.auClavier().buttonStyle(.plain).opacity(possible ? 1 : 0.3).disabled(!possible).help(aide)
    }

    /// Photos de la fiche, qui acceptent les photos glissées depuis Photos, le Finder ou le web.
    private var galerieDeposable: some View {
        galerie
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.rrAccent, lineWidth: cibleGalerie ? 3 : 0))
            .onDrop(of: [.image, .fileURL], isTargeted: $cibleGalerie) { p in deposerPhotos(p) }
    }
    /// L'article a des conversations (actives ou écartées) avec des acheteurs.
    private var conversationsMaintenant: Bool {
        !appli.messagerie.conversationsDe(article.id).isEmpty || !appli.messagerie.ecarteesDe(article.id).isEmpty
    }

    private var nonLusMaintenant: Int { appli.messagerie.conversationsDe(article.id).filter(\.nonLu).count }

    private var galerie: some View {
        VStack(spacing: 12) {
            Color.clear.aspectRatio(1, contentMode: .fit).overlay { Vignette(article: article, photo: photo, taille: .grande) }.clipShape(RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.rrTrait))
                .overlay(alignment: .bottomTrailing) {
                    if !article.photos.isEmpty {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption.weight(.bold)).foregroundStyle(.white)
                            .padding(7).background(Color.rrVoile, in: Circle()).padding(10).allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { ouvrirVisionneuse(photo) }
                .help("Cliquer pour voir la photo en grand (← → pour passer d'une photo à l'autre)")
                // Flèches de navigation et position de la photo (au-dessus du clic qui ouvre la visionneuse).
                .overlay {
                    if article.photos.count > 1 {
                        HStack {
                            flechePhoto("chevron.left", -1, aide: "Photo précédente (←)")
                            Spacer()
                            flechePhoto("chevron.right", 1, aide: "Photo suivante (→)")
                        }.padding(.horizontal, 10)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if article.photos.count > 1 {
                        Text("\(indexPhoto + 1) / \(article.photos.count)").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                            .padding(.horizontal, 9).padding(.vertical, 5).background(Color.rrVoile, in: Capsule()).padding(10).allowsHitTesting(false)
                    }
                }
            ScrollViewReader { defile in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(article.photos) { p in
                        Vignette(article: article, photo: p, taille: .mini).frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 12))
                            .id(p.id)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(p == photo ? Color.rrAccent : .clear, lineWidth: 2))
                            .onTapGesture(count: 2) { ouvrirVisionneuse(p) }
                            .onTapGesture { photo = p }
                            .opacity(glissee == p ? 0.4 : 1)
                            // Glisser une vignette sur une autre pour changer l'ordre (la 1re photo est la photo principale).
                            .onDrag { glissee = p; return NSItemProvider(object: p.id as NSString) }
                            .onDrop(of: [.text], delegate: OrdrePhotos(cible: p, photos: $article.photos, glissee: $glissee) { fin in if fin { ordreChange() } })
                            .contextMenu {
                                let i = article.photos.firstIndex(of: p) ?? 0
                                Button("Mettre en premier") { deplacer(p, vers: 0) }.disabled(i == 0)
                                Button("Déplacer à gauche") { deplacer(p, vers: i - 1) }.disabled(i == 0)
                                Button("Déplacer à droite") { deplacer(p, vers: i + 1) }.disabled(i >= article.photos.count - 1)
                                Divider().overlay(Color.rrTrait)
                                Button("Retirer la photo", role: .destructive) { Task { await appli.retirerPhoto(article, p); recharger() } }
                            }
                    }
                    if ajoutEnCours > 0 { ProgressView().controlSize(.small).frame(width: 58, height: 58) }
                    Button { photosOuvert = true } label: { Image(systemName: "photo.on.rectangle.angled").font(.title3).frame(width: 58, height: 58) }
                        .auClavier().buttonStyle(.plain).foregroundStyle(Color.rrIcone).background(Color.rrCreux, in: RoundedRectangle(cornerRadius: 12)).help("Ajouter des photos depuis l'app Photos")
                    #if os(iOS)
                    Button { cameraOuverte = true } label: { Image(systemName: "camera").font(.title3).frame(width: 58, height: 58) }
                        .auClavier().buttonStyle(.plain).foregroundStyle(Color.rrIcone).background(Color.rrCreux, in: RoundedRectangle(cornerRadius: 12))
                    Button { choisirPhoto() } label: { Image(systemName: "folder").font(.title3).frame(width: 58, height: 58) }
                        .auClavier().buttonStyle(.plain).foregroundStyle(Color.rrIcone).background(Color.rrCreux, in: RoundedRectangle(cornerRadius: 12)).help("Ajouter des photos depuis un dossier")
                    #endif
                }.padding(2)
                // Vignette lâchée à côté des autres (entre deux, au bout de la bande) : l'ordre déjà pris est gardé.
                .onDrop(of: [.text], isTargeted: nil) { _ in
                    guard glissee != nil else { return false }
                    glissee = nil; ordreChange(); return true
                }
            }
            // La vignette choisie (flèches, clavier) reste visible dans la bande.
            .onChange(of: photo?.id) { id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.2)) { defile.scrollTo(id, anchor: .center) }
            }
            }
            .photosPicker(isPresented: $photosOuvert, selection: $choixPhotos, maxSelectionCount: 20, selectionBehavior: .ordered,
                          matching: .images, preferredItemEncoding: .automatic, photoLibrary: .shared())
            .onChange(of: choixPhotos) { l in
                guard !l.isEmpty else { return }
                choixPhotos = []
                ajoutEnCours += l.count
                Task {
                    var envoyees: [String] = []
                    for it in l {
                        if let d = try? await it.loadTransferable(type: Data.self), let i = NSImage(data: d), let j = jpegData(i),
                           await appli.ajouterPhoto(article, j), let id = it.itemIdentifier { envoyees.append(id) }
                        ajoutEnCours -= 1
                    }
                    recharger()
                    // Notées tout de suite (elles sont déjà sur la fiche) : avant, elles n'étaient notées qu'au clic sur
                    // « Enregistrer », et une seule photo du Zelda sur huit avait été retirée de Photos après la publication.
                    Phototheque.noter(envoyees, pour: article.id)
                }
            }
            #if os(macOS)
            outilsMac
            #else
            if !article.photos.isEmpty { outilsPhoto }
            // Seul rouge de la fiche : un simple lien, sans fond, sous les autres actions.
            Button(role: .destructive) { confirmer = true } label: {
                Label("Supprimer l'article", systemImage: "trash").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.rrDanger).frame(maxWidth: .infinity).padding(.vertical, 6).contentShape(Rectangle())
            }.auClavier().buttonStyle(.plain).padding(.top, 4)
            #endif
        }
    }

    #if os(macOS)
    /// Sous les photos : ajouter et retoucher, tout le reste dans « … ».
    private var outilsMac: some View {
        let p = photo ?? article.photos.first
        let k = p.map { Appli.cle(article, $0) } ?? ""
        let r = appli.retouches[k], occupe = appli.retoucheEnCours.contains(k) || appli.retoucheTout == article.id
        let e = appli.etatRetouches(article), versOriginal = e.originaux < e.retouchees
        return HStack(spacing: 8) {
            if article.photos.isEmpty {
                Button { executer(.photosApp) } label: { Label("Ajouter des photos", systemImage: "photo.badge.plus").frame(maxWidth: .infinity) }
                    .boutonVerre(principal: true).help("Ajouter des photos depuis l'app Photos (⇧⌘O)")
            } else {
                Button { executer(.retoucher) } label: {
                    HStack(spacing: 6) {
                        if occupe { ProgressView().controlSize(.small) } else { Image(systemName: "sparkles") }
                        Text(occupe ? "Retouche…" : "Retoucher")
                    }.frame(maxWidth: .infinity)
                }
                .boutonVerre().disabled(occupe).help("Retoucher la photo : fond, lumière, cadrage. L'original est gardé. (⌥⌘I)")
            }
            Menu {
                Button { executer(.photosApp) } label: { Label("Ajouter depuis Photos", systemImage: "photo.badge.plus") }
                Button { executer(.photosFichier) } label: { Label("Ajouter depuis un dossier", systemImage: "folder") }
                if p != nil {
                    Divider().overlay(Color.rrTrait)
                    if article.photos.count > 1 {
                        Button { executer(.retoucherTout) } label: { Label("Retoucher les \(article.photos.count) photos", systemImage: "sparkles.rectangle.stack") }.disabled(appli.retoucheTout != nil)
                    }
                    if let r { Button { executer(.original) } label: { Label(r.voitOriginal ? "Revenir à la retouche" : "Revoir l'original", systemImage: "rectangle.split.2x1") } }
                    if e.retouchees > 1 {
                        Button { Task { await appli.originalTout(article, original: versOriginal); if let p { rafraichirPhotos(garder: p) } } } label: {
                            Label(versOriginal ? "Original pour les \(e.retouchees) photos" : "Retouches pour les \(e.retouchees) photos", systemImage: "arrow.uturn.backward")
                        }.disabled(appli.retoucheTout != nil)
                    }
                    Button { executer(.pivoter) } label: { Label("Pivoter", systemImage: "rotate.right") }
                    Button { executer(.exporter) } label: { Label("Exporter les photos", systemImage: "square.and.arrow.down") }
                    Divider().overlay(Color.rrTrait)
                    Button(role: .destructive) { executer(.retirerPhoto) } label: { Label("Retirer cette photo", systemImage: "trash") }
                }
            } label: { Image(systemName: "ellipsis.circle").font(.system(size: 18, weight: .semibold)) }
            .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.borderless).foregroundStyle(Color.rrIcone).tint(Color.rrIcone).fixedSize()
            .help("Ajouter, pivoter, exporter ou retirer des photos")
        }
    }
    #endif

    #if os(iOS)
    /// Outils de la photo affichée, comme sur le site : Ajouter, Retoucher, Pivoter, Original, Exporter, Retirer.
    private var outilsPhoto: some View {
        let p = photo ?? article.photos.first
        let k = p.map { Appli.cle(article, $0) } ?? ""
        let r = appli.retouches[k], occupe = appli.retoucheEnCours.contains(k)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            outil("Ajouter", "photo.badge.plus") { executer(.photosApp) }.help("Ajouter des photos depuis l'app Photos (⇧⌘O)")
            outil(occupe ? "Retouche…" : "Retoucher", "sparkles", ia: true, enCours: occupe) { executer(.retoucher) }
                .help("Retoucher la photo : fond, lumière, cadrage. L'original est gardé. (⌥⌘I)")
            outil("Pivoter", "rotate.right") { executer(.pivoter) }.help("Tourner d'un quart de tour (⇧⌘T)")
            outil(r?.voitOriginal == true ? "Retouchée" : "Original", "rectangle.split.2x1") { executer(.original) }.disabled(r == nil).help(r == nil ? "Retouche d'abord la photo : l'original restera à un clic" : r!.voitOriginal ? "Revenir à la photo retouchée" : "Revoir l'original")
            outil("Exporter", "square.and.arrow.down") { executer(.exporter) }
                .help("Enregistrer les \(article.photos.count) photos dans un dossier (⇧⌘S)")
            outil("Retirer", "trash") { executer(.retirerPhoto) }.help("Retirer cette photo de la fiche")
        }
        .disabled(p == nil)
        .safeAreaInset(edge: .bottom, spacing: 8) {
          VStack(spacing: 8) {
            if article.photos.count > 1 {
                let enCours = appli.retoucheTout == article.id
                Button { Task { await appli.retoucherTout(article); if let p = p { rafraichirPhotos(garder: p) } } } label: {
                    HStack(spacing: 6) {
                        if enCours { ProgressView().controlSize(.small) } else { Image(systemName: "sparkles.rectangle.stack") }
                        Text(enCours ? "Retouche des photos…" : "Retoucher les \(article.photos.count) photos")
                    }.frame(maxWidth: .infinity)
                }
                .boutonVerre().disabled(enCours || appli.retoucheTout != nil)
                .help("Retouche toutes les photos de la fiche : recadrage, lumière, objets à côté effacés. Les originaux sont gardés.")
                // Toutes les photos d'un coup : originaux ⇄ retouches.
                let e = appli.etatRetouches(article)
                if e.retouchees > 0 {
                    let versOriginal = e.originaux < e.retouchees
                    Button { Task { await appli.originalTout(article, original: versOriginal); if let p = p { rafraichirPhotos(garder: p) } } } label: {
                        Label(versOriginal ? "Original pour les \(e.retouchees) photos" : "Retouches pour les \(e.retouchees) photos",
                              systemImage: versOriginal ? "arrow.uturn.backward" : "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .boutonVerre().disabled(appli.retoucheTout != nil)
                    .help(versOriginal ? "Remet toutes les photos retouchées à leur original (les retouches restent à un clic)" : "Remet les retouches sur toutes les photos")
                }
            }
          }
        }
    }
    /// Outil photo : tuile neutre (une seule teinte pour toutes), l'icône de l'IA seule en orange.
    private func outil(_ nom: String, _ symbole: String, ia: Bool = false, enCours: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    if enCours { ProgressView().controlSize(.small) } else { Image(systemName: symbole).font(.system(size: 15, weight: .semibold)) }
                }
                .frame(width: 30, height: 30).foregroundStyle(ia ? Color.rrAccent : Color.rrTexteFort)
                Text(nom).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).foregroundStyle(Color.rrTexteFort)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(Color.rrCarte, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.rrTrait, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }.auClavier().buttonStyle(.plain).disabled(enCours)
    }
    #endif
    /// Après une retouche : la fiche reprend les photos et la date de modification (le lien des photos en dépend).
    private func rafraichirPhotos(garder p: Photo) {
        guard let n = appli.articles.first(where: { $0.id == article.id }) else { return }
        article.photos = n.photos; article.modifie = n.modifie
        original?.photos = n.photos; original?.modifie = n.modifie
        photo = n.photos.first { $0.id == p.id } ?? n.photos.first
    }

    #if os(iOS)
    /// iPhone : toutes les cartes de la fiche, l'une sous l'autre.
    private var champs: some View {
        VStack(alignment: .leading, spacing: 12) {
            ParcoursStatut(statut: $article.statut, enValidation: appli.enAttente(article), aPublier: appli.aPublier(article))
            blocArticle
            blocPreuves
            blocPrix
            // Juste sous le prix : où l'article est en vente, Le Bon Coin et eBay.
            blocVente
            blocEvolution()
            BlocCote(appli: appli, article: $article, original: $original, compact: true)
            blocAnnonce
            blocNotes
        }
        .textFieldStyle(StyleChamp())
        .tint(Teinte.orange.vif)   // menus et liens lisibles sur les cartes, en clair comme en sombre
    }
    #endif

    private var blocNotes: some View {
        bloc("Pour toi", "note.text") {
            Text("**Jamais dans l'annonce.**").explication()
            champ("Il est rangé où ?") { ChampRangement(appli: appli, texte: $article.rangement).focused($champActif, equals: .rangement) }
            champ("Notes") { ZoneTexte(texte: $article.notes, plafond: 180).focused($champActif, equals: .notes).fondZone(champActif == .notes) }
        }
    }

    private var blocArticle: some View {
            bloc("Article", "gamecontroller") {
                champ("Titre") { TextField(invite: "Nom du jeu, de la console…", text: $article.titre).focused($champActif, equals: .titre) }
                RangeeAdaptee(espacement: nil, colonnes: 2) {
                    champ("Catégorie") { Picker("", selection: $article.categorie) { ForEach(Libelles.categories, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden() }
                    champ(article.estObjet ? "Type" : "Plateforme") { TextField(invite: article.categorie == "connectes" ? "Écouteurs sans fil…" : article.estObjet ? "Livre, figurine…" : "Nintendo 64…", text: $article.plateforme) }
                    champ(article.categorie == "connectes" ? "Couleur" : "Région") { TextField(invite: article.categorie == "connectes" ? "Blanc…" : "PAL EUR…", text: $article.region) }
                }
                RangeeAdaptee(espacement: nil, colonnes: 2) {
                    champ("État") { Picker("", selection: $article.etat) { ForEach(Libelles.etats, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden() }
                    if !article.sansRarete {
                        champ("Contenu") { Picker("", selection: $article.contenu) { ForEach(Libelles.contenus(pour: article.plateforme), id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden() }
                            .layoutPriority(1)   // « Complet (boîte et notice) » se lit en entier
                            .onAppear { if Libelles.sansNotice(article.plateforme), article.contenu == "boite" { article.contenu = "complet" } }
                            .onChange(of: article.plateforme) { p in if Libelles.sansNotice(p), article.contenu == "boite" { article.contenu = "complet" } }
                        // Rareté sur le marché de l'occasion, comme sur le site : établie par l'IA, pas modifiable à la main.
                        if !article.estLot {
                            champ("Rareté") {
                                HStack(spacing: 8) {
                                    if article.rangRarete >= 3 { BadgeRarete(article: article) }
                                    else if article.rangRarete >= 1 {
                                        Text(Libelles.rarete[article.rareteJeu] ?? "Commun").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.rrDoux)
                                            .padding(.horizontal, 8).frame(height: 22).background(RoundedRectangle(cornerRadius: 7).fill(Color.rrTrait))
                                    }
                                    if article.rangRarete < 2 { Text(article.rareteJeu.isEmpty ? "Établie par l'IA à l'enregistrement" : "établie par l'IA").font(.caption).foregroundStyle(Color.rrDoux).lineLimit(1) }
                                }
                                .frame(height: 24)
                                .help("Rareté du jeu sur le marché de l'occasion, estimée par l'IA puis précisée par la cote")
                            }
                        }
                    }
                }
            }
    }

    private var blocPrix: some View {
            bloc("Prix", "eurosign") {
                RangeeAdaptee(alignement: .bottom, espacement: 14, colonnes: 2) {
                    champ("Prix demandé") { prix($article.prixDemande) { saisiePrix = $0; if !$0 { accorder() } }.focused($champActif, equals: .prix) }
                    champ("Prix d'achat") { prix($article.prixAchat) }
                    if article.vendu {
                        champ("Vendu à") { prix($article.prixVente) }
                        champ("Frais") { prix($article.frais) }
                    }
                    #if os(macOS)
                    Spacer(minLength: 0)   // le prix en grand et la marge sont dans le bandeau
                    #else
                    resultatPrix
                    #endif
                }
                if !article.vendu {
                    Toggle(isOn: Binding(get: { article.prixFerme }, set: { basculerPrixFerme($0) })) {
                        Text("**Prix non négociable** : « Prix ferme, non négociable » dans l'annonce, et chaque offre reçoit une **réponse automatique polie**.")
                    }.toggleStyle(InterrupteurCouleur())
                }
            }
    }

    /// Vendu : où il est rangé et les photos de preuve. Elles restent visibles si la vente est annulée.
    @ViewBuilder private var blocPreuves: some View {
        if article.vendu || !(appli.parId(article.id)?.preuves.isEmpty ?? true) { CartePreuves(appli: appli, id: article.id, demande: demandePreuve) }
    }

    // MARK: Où c'est en vente : Le Bon Coin et eBay côte à côte, même forme, mêmes gestes

    private var surLbc: Bool { article.publiee }
    private var surEbay: Bool { !article.annonceEbay.isEmpty }
    private var etatLbc: EtatVente {
        if article.vendu { return .vendu }
        if article.annonceMorte(appli) { return .plusEnLigne }
        if appli.enAttente(article) { return .validation }
        if appli.enPause(article) { return .pause }
        return surLbc ? .enLigne : .pasEncore
    }
    private var etatEbay: EtatVente { article.vendu ? .vendu : surEbay ? .enLigne : .pasEncore }

    /// Une carte pour les deux sites : une tuile chacun, avec son état, son audience et ses boutons, au même endroit.
    /// Avant, Le Bon Coin était éparpillé (bouton en haut, lien à gauche, audience et annonce en bas) et eBay à part.
    @ViewBuilder private var blocVente: some View {
        if !article.vendu || surLbc || surEbay {
            carteFiche("Où c'est en vente", "storefront", droite: {
                if !article.vendu, surLbc || surEbay { BoutonReleve(releve: appli.releve) }
            }) {
                Text(resumeVente).explication()
                if !article.vendu || surLbc { tuileLbc }
                if !article.vendu || surEbay { tuileEbay }
            }
        }
    }
    /// Les vues, les favoris et le prix au fil des jours, dès qu'une annonce a été relevée.
    @ViewBuilder private func blocEvolution(_ hauteur: CGFloat = 58) -> some View {
        if article.aEvolution { CarteEvolution(article: article, hauteur: hauteur) }
    }
    private var resumeVente: AttributedString {
        let lbc = etatLbc == .enLigne, ebay = etatEbay == .enLigne
        let t: String
        if article.vendu { t = "**Vendu**. Les annonces restent à portée de clic." }
        else if lbc && ebay { t = "En ligne sur **les deux sites** : **Le Bon Coin** et **eBay**." }
        else if etatLbc == .plusEnLigne { t = ebay ? "En ligne sur **eBay**, mais l'annonce **Le Bon Coin** n'est **plus en ligne**." : "**Plus en ligne nulle part** : redépose sur **Le Bon Coin**, ou mets-le en vente sur **eBay**." }
        else if etatLbc == .pause { t = ebay ? "En ligne sur **eBay**, **en pause** sur **Le Bon Coin**." : "**En pause** sur **Le Bon Coin** : les acheteurs ne la voient plus." }
        else if etatLbc == .validation { t = ebay ? "En ligne sur **eBay**, **en validation** sur **Le Bon Coin**." : "**En validation** sur **Le Bon Coin** : il sera en ligne dès qu'elle est acceptée." }
        else if lbc { t = "En ligne sur **Le Bon Coin**. Mets-le aussi sur **eBay** pour toucher **plus d'acheteurs**." }
        else if ebay { t = "En ligne sur **eBay**. Dépose-le aussi sur **Le Bon Coin** pour toucher **plus d'acheteurs**." }
        else if article.statut == "retire" { t = "**Retiré de la vente**. Publie-le à nouveau : il repasse **En vente** tout seul." }
        else if article.statut != "en_vente" { t = "L'article n'est pas **en vente** : passe-le **En vente** pour le publier." }
        else { t = "Pas encore en ligne. **Le Bon Coin**, **eBay** ou **les deux** : même annonce, mêmes photos." }
        return (try? AttributedString(markdown: t)) ?? AttributedString(t)
    }

    private var tuileLbc: some View {
        tuileVente(.lbc, etat: etatLbc, menu: {
            if surLbc && !article.vendu { menuLbc } else if !article.vendu { boutonLier(.lbc) }
        }) {
            switch etatLbc {
            case .enLigne:
                AudienceSite(releve: appli.releve, article: article, site: "lbc")
                rangeeBoutons {
                    Button { appli.fenetre?.voirAnnonce(article) } label: { Label("Voir", systemImage: "arrow.up.right.square") }.boutonVerre()
                    // Prix baissé dans la fiche : l'autre façon de faire, sans montrer la baisse. Sinon, dans « … ».
                    if prixBaisse, peutRelancer {
                        Button("🚀 Remettre en ligne") { proposerRelance() }.boutonVerre()
                            .help("Supprime l'annonce et la remet en ligne à \(Libelles.prix(article.prixDemande)) : les acheteurs vautours, qui guettent les baisses, ne voient pas le prix descendre")
                            .accessibilityLabel("Supprimer et remettre en ligne moins cher")
                    }
                    Button { Task { await mettreAJour() } } label: { Label("Mettre à jour", systemImage: "arrow.triangle.2.circlepath") }
                        .boutonVerre(principal: aEnregistrer).disabled(enCours)
                        .help("Enregistre la fiche, puis reporte titre, texte et prix sur l'annonce Le Bon Coin")
                }
            case .pause:
                AudienceSite(releve: appli.releve, article: article, site: "lbc")
                Text("**Rien n'est supprimé**. Pour la modifier ou la remettre en ligne, **réactive-la** dans « Mes annonces ».").explication()
                rangeeBoutons {
                    Button { appli.fenetre?.voirAnnonce(article) } label: { Label("Voir", systemImage: "arrow.up.right.square") }.boutonVerre()
                    Button { appli.fenetre?.allerSurLeSite(.annonces) } label: { Label("Ouvrir « Mes annonces »", systemImage: "list.bullet") }.boutonVerre()
                }
            case .validation:
                Text("Déposée : Le Bon Coin la **vérifie** avant de la mettre **en ligne**.").explication()
                rangeeBoutons {
                    Button { appli.fenetre?.voirAnnonce(article) } label: { Label("Voir", systemImage: "arrow.up.right.square") }.boutonVerre()
                }
            case .plusEnLigne:
                Text(article.estLot ? LocalizedStringKey("Elle est **désactivée, supprimée ou expirée**. **Redépose le lot** : son titre accrocheur et son annonce sont refaits avec ses articles.")
                                    : "Elle est **désactivée, supprimée ou expirée**. **Redépose-la**, ou retrouve-la si tu l'as republiée sous un autre lien.").explication()
                rangeeBoutons {
                    Menu {
                        Button("Retrouver dans Mes annonces") { Task { await oublierLien(); appli.fenetre?.aller(.annonces) } }
                        Button("Oublier le lien") { Task { await oublierLien() } }
                    } label: { Text("Autres choix") }.menuStyle(.button).buttonStyle(BoutonDiscret()).fixedSize()
                    Button { Task { await redeposer() } } label: { Label("Redéposer", systemImage: "paperplane.fill") }
                        .boutonVerre(principal: true).disabled(enCours || !publiable).fixedSize()
                }
            case .pasEncore:
                Text("RetroRevente remplit l'annonce **en coulisses** : tu la **relis** et tu **publies** dans l'app.").explication()
                rangeeBoutons {
                    Button { Task { await deposerArticle() } } label: { Label("Déposer sur Le Bon Coin", systemImage: "paperplane") }
                        .boutonVerre(principal: true).disabled(enCours || !publiable)
                        .help(publiable ? "Remplit l'annonce Le Bon Coin en coulisses : tu la relis et tu publies dans l'app" : "Passe l'article En vente pour le déposer")
                }
            case .vendu:
                rangeeBoutons {
                    Button { appli.fenetre?.voirAnnonce(article) } label: { Label("Voir l'annonce", systemImage: "arrow.up.right.square") }.boutonVerre()
                }
            }
        }
    }
    private var menuLbc: some View {
        Menu {
            Button { appli.fenetre?.voirAnnonce(article) } label: { Label("Voir l'annonce", systemImage: "eye") }
            Button { Task { await mettreAJour() } } label: { Label("Mettre à jour l'annonce", systemImage: "arrow.triangle.2.circlepath") }.disabled(etatLbc == .pause)
            Button("🚀 Supprimer et remettre en ligne moins cher…") { proposerRelance() }.disabled(!peutRelancer)
            Divider().overlay(Color.rrTrait)
            Button { Task { await oublierLien() } } label: { Label("Oublier le lien", systemImage: "link.badge.plus") }
            Button(role: .destructive) { retirer = true } label: { Label("Supprimer du Bon Coin…", systemImage: "trash") }
        } label: { Image(systemName: "ellipsis.circle").font(.system(size: 16, weight: .semibold)) }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.borderless).foregroundStyle(Color.rrIcone).tint(Color.rrIcone).fixedSize()
        .help("Voir, mettre à jour ou supprimer l'annonce Le Bon Coin")
    }

    private var tuileEbay: some View {
        tuileVente(.ebay, etat: etatEbay, menu: {
            if surEbay && !article.vendu { menuEbay } else if !article.vendu { boutonLier(.ebay) }
        }) {
            switch etatEbay {
            case .enLigne:
                AudienceSite(releve: appli.releve, article: article, site: "ebay")
                Text(article.formatEbay == "enchere" ? texteEnchere : texteImmediat).explication()
                rangeeBoutons {
                    Button { if let u = URL(string: article.annonceEbay) { NSWorkspace.shared.open(u) } } label: { Label("Voir", systemImage: "arrow.up.right.square") }.boutonVerre()
                }
            case .vendu:
                rangeeBoutons {
                    Button { if let u = URL(string: article.annonceEbay) { NSWorkspace.shared.open(u) } } label: { Label("Voir l'annonce", systemImage: "arrow.up.right.square") }.boutonVerre()
                }
            default:
                formatEbay
                #if os(macOS)
                rangeeBoutons {
                    Button { Task { await mettreSurEbay() } } label: { Label(article.formatEbay == "enchere" ? "Lancer l'enchère sur eBay" : "Mettre en vente sur eBay", systemImage: "paperplane") }
                        .boutonVerre(principal: true)
                        .disabled(enCours || !publiable || !ebayPossible)
                        .help("Enregistre la fiche, puis ouvre eBay dans l'app : titre, état, format, prix, description et photos se remplissent. Tu relis et tu cliques toi-même « Mettre en vente ».")
                }
                #else
                Text("La mise en vente eBay se fait depuis **l'app Mac**.").explication()
                #endif
            }
        }
    }
    private var menuEbay: some View {
        Menu {
            Button { if let u = URL(string: article.annonceEbay) { NSWorkspace.shared.open(u) } } label: { Label("Voir l'annonce", systemImage: "eye") }
            Divider().overlay(Color.rrTrait)
            Button { Task { await lier(.ebay, "") } } label: { Label("Oublier le lien", systemImage: "link.badge.plus") }
        } label: { Image(systemName: "ellipsis.circle").font(.system(size: 16, weight: .semibold)) }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.borderless).foregroundStyle(Color.rrIcone).tint(Color.rrIcone).fixedSize()
        .help("Voir l'annonce eBay ou oublier son lien")
    }
    /// Achat immédiat (au prix demandé) ou enchère (prix de départ, durée, achat immédiat facultatif).
    @ViewBuilder private var formatEbay: some View {
        Pastilles($article.formatEbay, [("fixe", "Achat immédiat"), ("enchere", "Enchère")])
        if article.formatEbay == "enchere" {
            RangeeAdaptee(alignement: .bottom, espacement: 14, colonnes: 3) {
                champ("Prix de départ") { prix($article.departEbay) }
                champ("Durée") {
                    Picker("", selection: $article.dureeEbay) { ForEach([1, 3, 5, 7, 10], id: \.self) { Text("\($0) jour\($0 > 1 ? "s" : "")").tag($0) } }
                        .labelsHidden().frame(maxWidth: 110)
                }
                champ("Achat immédiat (facultatif)") { prix($article.immediatEbay) }
            }
            Text(texteEnchere).explication()
            if let d = article.departEbay ?? article.prixDemande, let i = article.immediatEbay, i < d * 1.3 {
                Label { Text("eBay demande un **prix d'achat immédiat** au moins **30 % au-dessus** du prix de départ (ici **\(Libelles.prix((d * 1.3).rounded(.up)))** ou plus).") } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                    .font(.callout).foregroundStyle(Color.rrAlerte).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(texteImmediat).explication()
        }
    }
    private var texteImmediat: AttributedString {
        let t: String
        if article.prixDemande == nil { t = "**Achat immédiat** au **prix demandé** : indique-le dans **Prix**." }
        else if article.prixFerme { t = "**Achat immédiat** à **\(Libelles.prix(article.prixDemande))**, **prix ferme**." }
        else { t = "**Achat immédiat** à **\(Libelles.prix(article.prixDemande))** ; les offres trop basses (sous **85 %**) sont **refusées toutes seules**." }
        return (try? AttributedString(markdown: t)) ?? AttributedString(t)
    }

    /// « Déjà en ligne ? » : coller le lien d'une annonce publiée hors de l'app pour la relier à la fiche.
    private func boutonLier(_ p: Plateforme) -> some View {
        Button { lienSaisi = ""; aLier = p } label: { Label("Déjà en ligne ?", systemImage: "link").font(.caption.weight(.semibold)) }
            .auClavier().buttonStyle(.borderless).foregroundStyle(Color.rrDoux)
            .help("Tu l'as déjà publiée sur \(p.nom) ? Colle son lien pour la relier à la fiche")
            .popover(isPresented: Binding(get: { aLier == p }, set: { if !$0 { aLier = nil } }), arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) { PastillePlateforme(p: p); Text("Relier une annonce \(p.nom)").font(.headline) }
                    Text("Colle le **lien de l'annonce** : ses **vues**, ses **messages** et son **statut** seront suivis ici.").explication()
                    TextField(p == .lbc ? "https://www.leboncoin.fr/…" : "https://www.ebay.fr/itm/…", text: $lienSaisi)
                        .textFieldStyle(StyleChamp()).frame(width: 340)
                        .onSubmit { Task { await lier(p, lienSaisi) } }
                    rangeeBoutons {
                        Button("Annuler") { aLier = nil }.boutonVerre()
                        Button { Task { await lier(p, lienSaisi) } } label: { Label("Relier", systemImage: "link") }
                            .boutonVerre(principal: true).disabled(enCours || lienSaisi.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }.padding(16)
            }
    }
    /// Relie (ou oublie, lien vide) l'annonce d'un site. Le Bon Coin part avec la fiche ; eBay seul, sans toucher au reste.
    private func lier(_ p: Plateforme, _ lien: String) async {
        let l = lien.trimmingCharacters(in: .whitespacesAndNewlines)
        enCours = true; defer { enCours = false }
        if p == .lbc {
            var n = article; n.annonce = l
            guard let r = await appli.enregistrer(n) else { return }
            article = r; original = r
        } else {
            guard let r = await appli.lierEbay(article, l) else { return }
            article.annonceEbay = r.annonceEbay; article.stats = r.stats
            original?.annonceEbay = r.annonceEbay; original?.stats = r.stats
        }
        aLier = nil; lienSaisi = ""
        appli.message = l.isEmpty ? "Lien \(p.nom) oublié." : "Annonce \(p.nom) reliée à la fiche."
    }
    private var texteEnchere: AttributedString {
        let d = article.departEbay ?? article.prixDemande
        var t = "Enchère de **\(article.dureeEbay) jour\(article.dureeEbay > 1 ? "s" : "")**"
        t += d.map { " à partir de **\(Libelles.prix($0))**" } ?? ""
        if article.departEbay == nil, d != nil { t += " (le prix demandé)" }
        if let i = article.immediatEbay { t += ", ou **\(Libelles.prix(i))** tout de suite avec l'**achat immédiat**" }
        return (try? AttributedString(markdown: t + ".")) ?? AttributedString(t)
    }
    #if os(macOS)
    /// Enregistre la fiche si besoin, dit à ebay.js quel article mettre en vente, puis ouvre « Commencer votre annonce ».
    private func mettreSurEbay() async {
        guard await preparerPublication() else { return }
        Stockage.partage.ecrire(["aDeposerEbay": ["id": article.id, "at": (Date().timeIntervalSince1970 * 1000).rounded()]])
        let t = String((article.titreAnnonce.isEmpty ? article.titre : article.titreAnnonce).prefix(80))
        var c = URLComponents(string: "https://www.ebay.fr/sl/prelist/suggest")!
        c.queryItems = [URLQueryItem(name: "title", value: t)]
        if let u = c.url { appli.fenetre?.ouvrir(u) }
    }
    #endif

    private var blocAnnonce: some View {
            carteFiche("Annonce", "text.alignleft", droite: {
                    Button { Task { await rediger(forcer: true) } } label: {
                        Label(article.texteAnnonce.isEmpty ? "Rédiger avec l'IA" : "Réécrire avec l'IA", systemImage: "sparkles")
                    }
                    .boutonVerre(principal: article.texteAnnonce.isEmpty)   // déjà rédigée : l'orange reste à « Enregistrer »
                    .disabled(redaction || article.estLot).help("Titre et texte de l'annonce rédigés par l'IA RetroRevente, qui regarde chaque photo")
            }) {
                HStack(spacing: 8) {
                    if redaction { ProgressView().controlSize(.small) }
                    Text(redaction ? LocalizedStringKey("L'IA **regarde chaque photo** et **rédige ton annonce**…")
                                   : "**Un seul texte** pour **Le Bon Coin** et **eBay** (sur eBay, la remise en main propre devient un **envoi suivi**).").explication()
                }
                champ("Titre de l'annonce") { TextField(invite: "Repris du titre si vide", text: $article.titreAnnonce) }
                champ("Texte de l'annonce") {
                    ZoneTexte(texte: $article.texteAnnonce, minimum: 80).focused($champActif, equals: .annonce).fondZone(champActif == .annonce)
                }
            }
    }
    private func bloc<C: View>(_ titre: String, _ symbole: String, etire: Bool = false, @ViewBuilder _ c: () -> C) -> some View {
        carteFiche(titre, symbole, etire: etire, c)
    }
    private func champ<C: View>(_ nom: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) { Text(nom).font(.caption.weight(.semibold)).foregroundStyle(Color.rrDoux); c() }
    }
    #if os(iOS)
    /// Ce que rapporte l'article, en grand : marge prévue (en vente) ou bénéfice réel (vendu).
    @ViewBuilder private var resultatPrix: some View {
        let vendu = article.vendu && article.prixVente != nil
        let gain: Double? = vendu ? article.prixVente.map { $0 - (article.prixAchat ?? 0) - (article.frais ?? 0) }
                                  : article.prixDemande.flatMap { p in article.prixAchat.map { p - $0 } }
        if let g = gain {
            let c: Color = g >= 0 ? Teinte.vert.vif : Color.rrDanger
            VStack(alignment: .trailing, spacing: 2) {
                Text((g >= 0 ? "+" : "") + Libelles.prix(g)).font(.system(size: 26, weight: .bold)).foregroundStyle(c)
                Text(vendu ? "Bénéfice" : "Marge prévue").font(.caption.weight(.semibold)).foregroundStyle(Color.rrDoux)
            }
            .padding(.horizontal, 14).padding(.vertical, 8).background(c.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        } else if let p = article.prixDemande {
            VStack(alignment: .trailing, spacing: 2) {
                Text(Libelles.prix(p)).font(.system(size: 26, weight: .bold)).foregroundStyle(Color.rrAccent)
                Text("Prix demandé").font(.caption.weight(.semibold)).foregroundStyle(Color.rrDoux)
            }
            .fixedSize()
            .padding(.horizontal, 14).padding(.vertical, 8).background(Color.rrCreux, in: RoundedRectangle(cornerRadius: 14))
        }
    }
    #endif
    private func prix(_ b: Binding<Double?>, saisie: @escaping (Bool) -> Void = { _ in }) -> some View {
        ChampNombre(valeur: b, saisie: saisie).frame(maxWidth: 110)
            .overlay(alignment: .trailing) { Text("€").foregroundStyle(Color.rrDoux).padding(.trailing, 8) }
    }
    private func recharger() { if let n = appli.articles.first(where: { $0.id == article.id }) { article.photos = n.photos; original?.photos = n.photos; photo = n.photos.last } }
    /// Photos glissées depuis l'app Photos, le Finder ou une page web.
    private func deposerPhotos(_ fournis: [NSItemProvider]) -> Bool {
        guard !fournis.isEmpty else { return false }
        ajoutEnCours += fournis.count
        Task {
            for f in fournis {
                if let i = await imageDe(f), let j = jpegData(i) { await appli.ajouterPhoto(article, j) }
                ajoutEnCours -= 1
            }
            recharger()
        }
        return true
    }
    private func choisirPhoto() {
        let o = NSOpenPanel(); o.allowedContentTypes = [.image]; o.allowsMultipleSelection = true
        guard o.runModal() == .OK else { return }
        Task {
            for u in o.urls { if let i = NSImage(contentsOf: u), let d = jpegData(i) { await appli.ajouterPhoto(article, d) } }
            recharger()
        }
    }
}

// MARK: Nouvel article

struct Nouveau: View {
    @ObservedObject var appli: Appli
    @Environment(\.dismiss) private var fermer
    @State private var image: NSImage? = nil
    @State private var article = Article()
    @State private var etape = 0   // 0 : photo, 1 : reconnaissance, 2 : fiche
    @State private var message = ""
    @State private var cible = false
    @State private var photosOuvert = false
    @State private var choixPhoto: PhotosPickerItem? = nil
    @State private var idPhotos = ""   // photo venue de l'app Photos : retirée de la photothèque une fois l'annonce publiée
    @State private var film = false    // ouvert depuis « Un film » : l'IA cherche un film sur la jaquette
    @State private var cameraOuverte = false   // iPhone : la photo prise avec l'appareil

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text(etape == 2 ? "Vérifie la fiche" : film ? "Un film" : "Nouvel article").font(.title2.weight(.bold))
                Spacer()
                Button("Annuler") { fermer() }.keyboardShortcut(.cancelAction)
            }
            if etape < 2 {
                ZStack {
                    RoundedRectangle(cornerRadius: 26).strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6])).foregroundStyle(cible ? Color.rrAccent : Color.rrPrune.opacity(0.5))
                    if let i = image { Image(nsImage: i).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 18)).padding(14) }
                    else {
                        VStack(spacing: 12) {
                            Image(systemName: film ? "film" : "camera.viewfinder").font(.system(size: 52, weight: .light)).foregroundStyle(Color.rrIcone)
                            #if os(iOS)
                            Text(film ? "Prends la jaquette en photo" : "Prends l'article en photo").font(.title3.weight(.semibold))
                            #else
                            Text(film ? "Glisse la photo de la jaquette ici" : "Glisse une photo ici").font(.title3.weight(.semibold))
                            #endif
                            Text(film ? LocalizedStringKey("Blu-Ray, Blu-Ray 4K UHD ou DVD : l'IA **reconnaît le film** et **remplit la fiche**.") : "L'IA **reconnaît le jeu, la console ou la carte** et **remplit la fiche**.").foregroundStyle(Color.rrDoux)
                            #if os(iOS)
                            VStack(spacing: 10) {
                                Button { cameraOuverte = true } label: { Label("Prendre une photo", systemImage: "camera") }.boutonVerre(principal: true).controlSize(.large)
                                Button { photosOuvert = true } label: { Label("Depuis Photos", systemImage: "photo.on.rectangle.angled") }.boutonVerre().controlSize(.large)
                            }
                            #else
                            HStack(spacing: 10) {
                                Button { photosOuvert = true } label: { Label("Depuis Photos…", systemImage: "photo.on.rectangle.angled") }.boutonVerre(principal: true).controlSize(.large)
                                    .keyboardShortcut(.defaultAction).help("Choisir dans l'app Photos (Entrée)")
                                Button { choisir() } label: { Label("Un fichier…", systemImage: "folder") }.boutonVerre().controlSize(.large)
                                    .keyboardShortcut("o").help("Choisir un fichier (⌘O)")
                            }
                            #endif
                        }
                    }
                    if etape == 1 {
                        VStack(spacing: 10) { ProgressView().controlSize(.large); Text(film ? "Je lis la jaquette…" : "Reconnaissance en cours…").font(.headline) }
                            .padding(24).verre(RoundedRectangle(cornerRadius: 22))
                    }
                }
                .frame(height: 360)
                .onDrop(of: [.fileURL, .image], isTargeted: $cible) { p in deposer(p) }
                .photosPicker(isPresented: $photosOuvert, selection: $choixPhoto, matching: .images, preferredItemEncoding: .automatic, photoLibrary: .shared())
                .onChange(of: choixPhoto) { it in
                    guard let it = it else { return }
                    choixPhoto = nil
                    Task { if let d = try? await it.loadTransferable(type: Data.self), let i = NSImage(data: d) { idPhotos = it.itemIdentifier ?? ""; reconnaitre(i) } else { message = "Photo illisible." } }
                }
                if !message.isEmpty { Text(message).foregroundStyle(Color.rrAccent).multilineTextAlignment(.center) }
                HStack {
                    Button("Remplir à la main") { etape = 2 }.auClavier().buttonStyle(.plain).foregroundStyle(Color.rrAccent).keyboardShortcut("e").help("Sans photo (⌘E)")
                    Spacer()
                }
            } else {
                Form {
                    TextField(invite: "Titre", text: $article.titre)
                    Picker("Catégorie", selection: $article.categorie) { ForEach(Libelles.categories, id: \.0) { Text($0.1).tag($0.0) } }
                    TextField(invite: article.estObjet ? "Type" : "Plateforme", text: $article.plateforme)
                    TextField(invite: article.categorie == "connectes" ? "Couleur" : "Région", text: $article.region)
                    Picker("État", selection: $article.etat) { ForEach(Libelles.etats, id: \.0) { Text($0.1).tag($0.0) } }
                    if !article.sansRarete {
                        Picker("Contenu", selection: $article.contenu) { ForEach(Libelles.contenus(pour: article.plateforme), id: \.0) { Text($0.1).tag($0.0) } }
                    }
                    TextField("Prix demandé (€)", value: $article.prixDemande, format: .number)
                }.formStyle(.grouped)
                HStack {
                    Spacer()
                    Button {
                        Task {
                            etape = 3
                            if let n = await appli.creer(article, photo: image.flatMap { jpegData($0) }) {
                                let id = idPhotos; fermer(); appli.selection = n.id
                                if !n.photos.isEmpty { Phototheque.noter([id], pour: n.id) }   // retirée de Photos une fois l'annonce publiée
                            } else { etape = 2 }
                        }
                    } label: { Label("Créer l'article", systemImage: "checkmark") }
                    .boutonVerre(principal: true).controlSize(.large).keyboardShortcut(.defaultAction).disabled(article.titre.isEmpty || etape == 3)
                }
            }
        }
        #if os(iOS)
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.rrFond.ignoresSafeArea())
        .fullScreenCover(isPresented: $cameraOuverte) { Camera { i in idPhotos = ""; reconnaitre(i) }.ignoresSafeArea() }
        #else
        .padding(26).frame(width: 560)
        #endif
        .onAppear {
            film = appli.nouveauMode == "film"
            if film { article.categorie = "films" }
            if appli.nouveauMode == "main" { etape = 2 }
            appli.nouveauMode = ""
        }
    }
    private func choisir() {
        let o = NSOpenPanel(); o.allowedContentTypes = [.image]
        if o.runModal() == .OK, let u = o.url, let i = NSImage(contentsOf: u) { idPhotos = ""; reconnaitre(i) }
    }
    private func deposer(_ fournis: [NSItemProvider]) -> Bool {
        guard let f = fournis.first else { return false }
        Task { if let i = await imageDe(f) { idPhotos = ""; reconnaitre(i) } }
        return true
    }
    private func reconnaitre(_ i: NSImage) {
        image = i; etape = 1; message = ""
        Task {
            guard let d = jpegData(i, max: 1000, poids: 650_000) else { message = "Photo illisible."; etape = 0; return }
            do { article = try await appli.identifier(d, indice: film ? "films" : ""); if film && article.categorie.isEmpty { article.categorie = "films" }; etape = 2 }
            catch { message = (error as? ErreurRR)?.message ?? "Reconnaissance impossible."; etape = 0 }
        }
    }
}

// MARK: Confettis (annonce publiée)

struct Fete: View {
    let titre: String
    @State private var debut = Date()
    private let couleurs: [Color] = Teinte.allCases.map(\.vif) + [.white]
    var body: some View {
        ZStack {
            TimelineView(.animation) { tl in
                Canvas { ctx, taille in
                    let t = tl.date.timeIntervalSince(debut)
                    for i in 0..<160 {
                        let g = Double(i) * 12.9898, x0 = (sin(g) * 43758.5453).truncatingRemainder(dividingBy: 1)
                        let x = abs(x0) * taille.width + sin(t * 2 + Double(i)) * 20
                        let v = 180 + Double(i % 7) * 40
                        let y = -20 + (t - Double(i % 20) * 0.04) * v
                        guard y > -20, y < taille.height + 20 else { continue }
                        var c = ctx; c.translateBy(x: x, y: y); c.rotate(by: .radians(t * 4 + Double(i)))
                        c.fill(Path(CGRect(x: -4, y: -2, width: 8, height: 4)), with: .color(couleurs[i % couleurs.count]))
                    }
                }
            }
            VStack(spacing: 8) {
                Text("🎉").font(.system(size: 56))
                Text("Annonce publiée !").font(.system(size: 28, weight: .bold))
                Text("« \(titre) » est **en ligne** sur Le Bon Coin.").foregroundStyle(Color.rrDoux)
            }.padding(30).verre(RoundedRectangle(cornerRadius: 28))
        }.onAppear { debut = Date() }
    }
}

/// Image d'un glisser-déposer : l'app Photos donne l'image elle-même (ou un fichier promis), le Finder une URL.
func imageDe(_ f: NSItemProvider) async -> NSImage? {
    if f.canLoadObject(ofClass: NSImage.self) {
        let i: NSImage? = await withCheckedContinuation { c in _ = f.loadObject(ofClass: NSImage.self) { o, _ in c.resume(returning: o as? NSImage) } }
        if let i = i { return i }
    }
    if f.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
        let d: Data? = await withCheckedContinuation { c in _ = f.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { d, _ in c.resume(returning: d) } }
        if let d = d, let i = NSImage(data: d) { return i }
    }
    let u: URL? = await withCheckedContinuation { c in _ = f.loadObject(ofClass: URL.self) { u, _ in c.resume(returning: u) } }
    return u.flatMap { NSImage(contentsOf: $0) }
}


// MARK: Parcours de vente (haut de la fiche)

#if os(iOS)
/// Le statut de l'article en grand : les étapes de la vente reliées, l'étape actuelle mise en avant, « Retiré » à part.
struct ParcoursStatut: View {
    @Binding var statut: String
    var enValidation = false
    var aPublier = false
    private let etapes = ["en_vente", "reserve", "vendu", "envoye", "recu"]
    private var rang: Int? { etapes.firstIndex(of: statut) }

    private var titre: String { enValidation ? "En validation" : aPublier ? "À publier" : Libelles.statut(statut) }
    private var boutonRetirer: some View {
        Button { choisir(statut == "retire" ? "en_vente" : "retire") } label: {
            Label(statut == "retire" ? "Remettre en vente" : "Retirer", systemImage: statut == "retire" ? "arrow.uturn.backward" : "archivebox")
        }.boutonVerre().help(statut == "retire" ? "Remettre l'article en vente" : "Plus en vente : l'article reste dans ta liste")
    }

    /// iPhone : le statut et le bouton en haut, les étapes en dessous (une seule ligne ne tient pas dans la largeur).
    var body: some View {
        let cs = Libelles.couleursStatut(statut)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: enValidation ? "hourglass" : aPublier ? "paperplane" : Libelles.symboleStatut(statut)).font(.system(size: 17, weight: .bold))
                    .foregroundStyle(enValidation ? Color.rrAlerte : aPublier ? Color.rrDoux : cs.texte)
                    .frame(width: 38, height: 38).background(enValidation ? Color.rrAlerte.opacity(0.15) : aPublier ? Color.rrTrait : cs.fond, in: RoundedRectangle(cornerRadius: 11))
                Text(titre).font(.system(size: 18, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                boutonRetirer.controlSize(.small)
            }
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(etapes.enumerated()), id: \.offset) { i, e in
                    if i > 0 {
                        Capsule().fill(rang.map { i <= $0 } == true ? Color.rrAccent : Color.rrTrait)
                            .frame(height: 3).padding(.top, 17).frame(maxWidth: .infinity)
                    }
                    etape(e, i, taille: 36)
                }
            }
            .opacity(statut == "retire" ? 0.45 : 1)
        }
        .padding(.horizontal, Carte.marge).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).fondCarte()
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: statut)
    }
    private func etape(_ e: String, _ i: Int, taille: CGFloat = 56) -> some View {
        let fait = rang.map { i < $0 } ?? false, actuel = rang == i && !(aPublier && i == 0)
        let petit = taille < 56
        return Button { choisir(e) } label: {
            VStack(spacing: petit ? 3 : 6) {
                // Le halo de l'étape actuelle tient DANS le cadre (56 pt) : rien ne déborde sur le libellé ni sur le bord de la carte.
                ZStack {
                    if actuel { Circle().fill(Color.rrAccent.opacity(0.22)) }
                    Circle().fill(actuel || fait ? Color.rrAccent : Color.rrTrait).padding(actuel ? (petit ? 3 : 5) : (petit ? 4 : 6))
                    Image(systemName: fait ? "checkmark" : Libelles.symboleStatut(e)).font(.system(size: petit ? (actuel ? 13 : 12) : (actuel ? 18 : 16), weight: .bold))
                        .foregroundStyle(actuel || fait ? Color.white : Color.rrDoux)
                }
                .frame(width: taille, height: taille)
                Text(Libelles.statut(e)).font((petit ? Font.caption2 : Font.caption).weight(actuel ? .heavy : .semibold)).foregroundStyle(actuel ? Color.rrTexteFort : Color.rrDoux).fixedSize()
            }.contentShape(Rectangle())
        }.auClavier().buttonStyle(.plain).help(Libelles.aideStatut(e))
    }
    private func choisir(_ e: String) { withAnimation { statut = e } }
}
#endif

/// Glisser-déposer des vignettes de la fiche : la photo glissée prend la place de celle survolée.
struct OrdrePhotos: DropDelegate {
    let cible: Photo
    @Binding var photos: [Photo]
    @Binding var glissee: Photo?
    let fini: (Bool) -> Void
    func validateDrop(info: DropInfo) -> Bool { glissee != nil }
    func dropEntered(info: DropInfo) {
        guard let g = glissee, g != cible, let de = photos.firstIndex(of: g), let a = photos.firstIndex(of: cible) else { return }
        withAnimation(.easeOut(duration: 0.15)) { photos.move(fromOffsets: IndexSet(integer: de), toOffset: a > de ? a + 1 : a) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        let bouge = glissee != nil
        glissee = nil
        fini(bouge)
        return true
    }
}

#if os(iOS)
// MARK: Fiche sur iPhone : tout sur un seul écran qui défile (titre, boutons, photos, fiche, messages)
extension Fiche {
    var ficheTelephone: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(article.titre.isEmpty ? "Article" : article.titre)
                        .font(.system(size: 26, weight: .bold)).tracking(-0.3).fixedSize(horizontal: false, vertical: true)
                    if !sousTitreFiche.isEmpty { Text(sousTitreFiche).font(.callout).foregroundStyle(Color.rrDoux) }
                }
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { actionsFiche }.padding(.vertical, 2) }
                galerie
                champs
                MessagesFiche(appli: appli, m: appli.messagerie, article: article)
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 30)
            // Jamais plus large que l'écran (sinon tout est décalé et coupé à gauche).
            .containerRelativeFrame(.horizontal)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.rrFond.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $cameraOuverte) {
            Camera { i in ajouterDepuisCamera(i) }.ignoresSafeArea()
        }
    }
    /// Photo prise avec l'appareil : ajoutée à la fiche tout de suite.
    func ajouterDepuisCamera(_ i: UIImage) {
        guard let j = jpegData(i) else { appli.message = "Photo illisible."; return }
        ajoutEnCours += 1
        Task {
            _ = await appli.ajouterPhoto(article, j)
            ajoutEnCours -= 1
            recharger()
        }
    }
}
#endif
