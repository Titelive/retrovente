// L'accueil de l'app Mac : les chiffres, les conseils du moment et les articles en vente, calculés pour tenir dans la
// fenêtre sans défiler. Et les grilles équilibrées, communes à tous les écrans.
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

// MARK: Grilles équilibrées (jamais une carte seule collée à gauche sur la dernière rangée)

enum Equilibre {
    /// Combien de colonnes d'au moins `mini` tiennent dans `largeur`.
    static func maximum(_ largeur: CGFloat, mini: CGFloat, espace: CGFloat) -> Int {
        max(1, Int((largeur + espace) / (mini + espace)))
    }
    /// Combien d'éléments par rangée : autant partout, à un près, pour que chaque rangée remplisse la largeur
    /// (13 sur 7 colonnes : 7 et 6 ; 9 sur 4 : 3, 3 et 3). Jamais de carte seule sous les autres, jamais de rangée centrée.
    static func parRangee(_ n: Int, _ colonnes: Int) -> [Int] {
        guard n > 0 else { return [] }
        let r = rangees([n], colonnes)
        return (0..<r).map { n / r + ($0 < n % r ? 1 : 0) }
    }
    static func rangees(_ groupes: [Int], _ colonnes: Int) -> Int { groupes.reduce(0) { $0 + ($1 + colonnes - 1) / max(1, colonnes) } }
    /// Places vides sur les dernières rangées.
    static func vides(_ groupes: [Int], _ colonnes: Int) -> Int { groupes.reduce(0) { $0 + (colonnes - $1 % colonnes) % colonnes } }
    /// Une carte finirait seule sous les autres : cela n'arrive que sur deux colonnes, avec un nombre impair.
    static func seule(_ groupes: [Int], _ colonnes: Int) -> Bool { colonnes == 2 && groupes.contains { $0 > 2 && $0 % 2 == 1 } }
    /// Autant de colonnes que la largeur le permet : les rangées sont pleines de toute façon.
    /// Trois cartes un peu plus étroites (`serre`) plutôt qu'une carte seule en bas.
    static func colonnes(_ n: Int, _ largeur: CGFloat, mini: CGFloat, serre: CGFloat? = nil, espace: CGFloat) -> Int {
        let m = maximum(largeur, mini: mini, espace: espace)
        guard n > m else { return max(1, n) }
        return seule([n], m) && maximum(largeur, mini: serre ?? mini * 0.85, espace: espace) >= 3 ? 3 : m
    }
    static func largeur(_ total: CGFloat, _ colonnes: Int, espace: CGFloat) -> CGFloat {
        max(1, (total - CGFloat(colonnes - 1) * espace) / CGFloat(max(1, colonnes)))
    }
}

/// Une rangée de cartes : son identité est celle de sa première carte.
struct Rangee<T: Identifiable>: Identifiable {
    let elements: [T]
    var id: T.ID { elements[0].id }
    static func decouper(_ l: [T], _ colonnes: Int) -> [Rangee<T>] {
        var i = 0
        return Equilibre.parRangee(l.count, colonnes).map { k -> Rangee<T> in defer { i += k }; return Rangee(elements: Array(l[i..<(i + k)])) }
    }
}

#if os(macOS)

// MARK: Présentation d'une liste : la plus grande carte qui évite de défiler

/// Choisie selon la place : grandes cartes avec photo si tout tient, sinon cartes compactes (petite photo à gauche).
struct Presentation: Equatable {
    var compacte = true, colonnes = 1
    var largeur: CGFloat = 300, photo: CGFloat = 160
    /// Très longues listes : cartes compactes plus basses (titre, prix et statut), pour en voir le plus possible.
    var dense = false
    /// Hauteur d'une carte compacte ou basse : elles grandissent pour occuper la place libre en bas de la fenêtre.
    var hauteur: CGFloat = hauteurCompacte
    /// Un ou deux articles seulement : la carte ne s'étire pas au-delà.
    static let largeurMax: CGFloat = 460
    var ecartRangees: CGFloat { dense ? 10 : Self.espace }
    static let espace: CGFloat = 14, hauteurCompacte: CGFloat = 104, hauteurDense: CGFloat = 72, entete: CGFloat = 52

    /// `texte` : hauteur du texte sous la photo d'une grande carte ; `w` et `h` : la place disponible.
    static func choisir(_ groupes: [Int], enTetes: Bool, _ w: CGFloat, _ h: CGFloat, texte: CGFloat) -> Presentation {
        let n = groupes.reduce(0, +), plusGrand = groupes.max() ?? 1
        guard n > 0, w > 0 else { return Presentation() }
        let titres = enTetes ? CGFloat(groupes.count) * entete : 0
        var mieux: (note: Double, p: Presentation)? = nil
        let maxi = min(Equilibre.maximum(w, mini: 200, espace: espace), max(1, plusGrand))
        for c in 1...maxi {
            let r = CGFloat(Equilibre.rangees(groupes, c))
            let l = min(Self.largeurMax, Equilibre.largeur(w, c, espace: espace))
            let photo = min(l, (h - titres - (r - 1) * espace) / r - texte)
            guard photo >= 130 else { continue }
            // Photo presque carrée, peu de places vides, et la largeur bien remplie.
            let forme = abs(Double(photo / l) - 0.85)
            let vides = Double(Equilibre.vides(groupes, c)) / Double(c)
            let perdu = Double(1 - (l * CGFloat(c) + CGFloat(c - 1) * espace) / w)
            let note = forme + vides * 0.5 + perdu * 1.2 + (Equilibre.seule(groupes, c) ? 1 : 0)
            if note < (mieux?.note ?? .infinity) { mieux = (note, Presentation(compacte: false, colonnes: c, largeur: l, photo: photo)) }
        }
        if let m = mieux { return m.p }
        // Trop d'articles pour de grandes cartes : cartes compactes, autant de colonnes que possible.
        let m = Equilibre.maximum(w, mini: 292, espace: espace)
        let tient = (max(1, m - 1)...m).filter { c in
            titres + CGFloat(Equilibre.rangees(groupes, c)) * (hauteurCompacte + espace) <= h
        }
        if tient.isEmpty {
            // Même les cartes compactes débordent : cartes basses, plus de colonnes.
            let d = Equilibre.maximum(w, mini: 250, espace: espace)
            return Presentation(compacte: true, colonnes: d, largeur: Equilibre.largeur(w, d, espace: espace), photo: 0, dense: true,
                                hauteur: etirer(h - titres, CGFloat(Equilibre.rangees(groupes, d)), 10, hauteurDense, 92))
        }
        var c = tient.max() ?? m
        if Equilibre.seule(groupes, c), Equilibre.maximum(w, mini: 250, espace: espace) >= 3 { c = 3 }
        return Presentation(compacte: true, colonnes: c, largeur: Equilibre.largeur(w, c, espace: espace), photo: 0,
                            hauteur: etirer(h - titres, CGFloat(Equilibre.rangees(groupes, c)), espace, hauteurCompacte, 132))
    }
    /// La hauteur qui remplit `h` avec `rangees` rangées, entre `mini` et `maxi`.
    static func etirer(_ h: CGFloat, _ rangees: CGFloat, _ ecart: CGFloat, _ mini: CGFloat, _ maxi: CGFloat) -> CGFloat {
        max(mini, min(maxi, ((h + ecart) / max(1, rangees) - ecart).rounded(.down)))
    }
}

// MARK: Accueil

/// L'accueil, de haut en bas : les chiffres, quoi faire maintenant, puis les articles en vente. Rien d'autre.
struct AccueilExplorer: View {
    @ObservedObject var appli: Appli
    @ObservedObject var messagerie: Messagerie
    /// Ouvre une rubrique de la barre latérale (« en_vente », « @bilan »…).
    let ouvrir: (String?) -> Void
    @State private var tous = false

    private static let marge: CGFloat = 28, espace: CGFloat = 20, titre: CGFloat = 40

    /// La place qui reste sous les chiffres et les conseils : grandes cartes si tout tient, sinon des cartes compactes,
    /// autant de rangées pleines que possible.
    private func presentation(_ n: Int, _ w: CGFloat, _ h: CGFloat) -> (p: Presentation, nombre: Int) {
        let e = Presentation.espace
        let p = Presentation.choisir([n], enTetes: false, w, h, texte: 126)
        if !p.compacte { return (p, n) }
        let m = Equilibre.maximum(w, mini: 292, espace: e), rangees = max(1, Int((h + e) / (Presentation.hauteurCompacte + e)))
        // Tout ne tient pas : des rangées pleines, le plus de colonnes possible.
        let c = n > rangees * m ? m : Equilibre.colonnes(n, w, mini: 292, serre: 250, espace: e)
        let montres = min(n, rangees * c)
        return (Presentation(compacte: true, colonnes: c, largeur: Equilibre.largeur(w, c, espace: e), photo: 0,
                             hauteur: Presentation.etirer(h, CGFloat(Equilibre.rangees([montres], c)), e, Presentation.hauteurCompacte, 132)), montres)
    }

    var body: some View {
        let vente = appli.visibles("en_vente"), conseils = appli.conseilsDuJour
        VStack(spacing: 0) {
            EnTete(titre: appli.profil.pseudo.isEmpty ? "Bonjour" : "Bonjour \(appli.profil.pseudo)") {
                Menu {
                    Button { appli.cartesOuvert = true } label: { Label("Plusieurs cartes Pokémon", systemImage: "rectangle.stack") }
                    Button { appli.nouveauMode = "film"; appli.nouveauOuvert = true } label: { Label("Un film", systemImage: "film") }
                    Button { appli.nouveauMode = "main"; appli.nouveauOuvert = true } label: { Label("Saisir à la main", systemImage: "square.and.pencil") }
                } label: { Image(systemName: "ellipsis").frame(height: 16).accessibilityLabel("Autres façons d'ajouter") }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(BoutonDiscret()).fixedSize().help("Cartes Pokémon, film ou saisie à la main")
                Button { appli.achatOuvert = true } label: { Text("Je l'achète ou pas ?") }
                    .boutonVerre().help("Colle le lien d'une annonce : la cote, le bénéfice probable et le prix à ne pas dépasser (⌘J)")
                Button { appli.nouveauMode = ""; appli.nouveauOuvert = true } label: { Label("Ajouter en photo", systemImage: "camera") }
                    .boutonVerre(principal: true).keyboardShortcut("n").help("Une photo : l'annonce et le prix se remplissent tout seuls (⌘N)")
            }
            GeometryReader { g in
                let w = g.size.width - 2 * Self.marge
                let colonnes = min(3, Equilibre.maximum(w, mini: 330, espace: Presentation.espace))
                let montres = Array(conseils.prefix(colonnes))
                let blocConseils = montres.isEmpty ? 0 : Self.titre + CarteConseil.hauteur + Self.espace
                let reste = g.size.height - 6 - 20 - ChiffresFins.hauteur - Self.espace - blocConseils - Self.titre
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: Self.espace) {
                        ChiffresFins(appli: appli, ouvrir: ouvrir)
                        if !montres.isEmpty { aFaire(montres, conseils.count) }
                        enVente(vente, w, reste)
                    }
                    .padding(.horizontal, Self.marge).padding(.top, 6).padding(.bottom, 20)
                    .frame(width: g.size.width, alignment: .leading)
                }.sansRebond().fonduHaut()
            }
        }
        .onAppear { appli.majIdees() }
        .onChange(of: appli.articles) { _ in appli.majIdees() }
    }

    private func aFaire(_ l: [Conseil], _ total: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TitreRayon(titre: "À faire", detail: "", lien: total > l.count ? "Tout voir (\(total))" : nil) { tous = true }
                .popover(isPresented: $tous, attachmentAnchor: .point(.trailing), arrowEdge: .bottom) { TousLesConseils(appli: appli, messagerie: messagerie) }
            HStack(spacing: Presentation.espace) {
                ForEach(l) { c in CarteConseil(appli: appli, conseil: c).transition(.opacity) }
            }
        }
    }

    /// L'accueil qui s'efface est encore dessiné un instant : il ne doit pas remplacer les rangées de la page qui arrive.
    private func noter(_ groupes: [[Article]], _ colonnes: Int) { if appli.rubrique == "@accueil" { appli.noterRangees(groupes, colonnes) } }

    private func enVente(_ l: [Article], _ w: CGFloat, _ h: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if l.isEmpty {
                let _ = noter([], 1)
                TitreRayon(titre: "En vente", detail: "")
                HStack(spacing: 12) {
                    if appli.articles.isEmpty && appli.actualise > 0 { ProgressView().controlSize(.small); Text("Chargement de **tes articles**…") }
                    else {
                        Image(systemName: "shippingbox").font(.system(size: 22)).foregroundStyle(Color.rrIcone)
                        Text("**Rien en vente** pour l'instant : prends un article **en photo**, l'annonce se remplit toute seule.")
                    }
                    Spacer(minLength: 0)
                }
                .padding(20).frame(height: Presentation.hauteurCompacte).fondCarte()
            } else {
                let (p, nombre) = presentation(l.count, w, h)
                let montres = Array(l.prefix(nombre))
                let _ = noter([montres], p.colonnes)
                TitreRayon(titre: "En vente", detail: "", lien: nombre < l.count ? "Tout voir (\(l.count))" : nil) { ouvrir("en_vente") }
                RangeesArticles(appli: appli, articles: montres, curseur: appli.curseur, presentation: p)
            }
        }
    }
}

/// Titre d'un rayon : le nom, un détail, et « Tout afficher » à droite.
struct TitreRayon: View {
    let titre: String, detail: String
    var lien: String? = nil
    var action: () -> Void = {}
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(titre).font(.system(size: 20, weight: .bold)).lineLimit(1)
            if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(Color.rrDoux) }
            Spacer(minLength: 8)
            if let l = lien {
                Button(action: action) { Text(l).font(.callout.weight(.semibold)).foregroundStyle(Color.rrDoux).contentShape(Rectangle()) }.auClavier().buttonStyle(.plain)
            }
        }.frame(height: 28)
    }
}

/// Les cartes d'articles rangée par rangée : chaque rangée va d'un bord à l'autre.
struct RangeesArticles: View {
    let appli: Appli
    let articles: [Article]
    var curseur: String? = nil   // article choisi au clavier : sa carte est redessinée
    let presentation: Presentation
    var body: some View {
        // Un petit groupe à côté de grands (« Retirés » : 1 article) garde des cartes de la même taille que les autres.
        // Un seul article en tout : sa carte ne s'étire pas sur toute la fenêtre.
        let maxi = articles.count * 2 <= presentation.colonnes ? presentation.largeur : articles.count == 1 ? Presentation.largeurMax : .infinity
        ForEach(Rangee.decouper(articles, presentation.colonnes)) { r in
            HStack(alignment: .top, spacing: Presentation.espace) {
                ForEach(r.elements) { a in
                    appli.carte(a, hauteurPhoto: presentation.photo, compacte: presentation.compacte, dense: presentation.dense, hauteur: presentation.hauteur).equatable()
                        .frame(minWidth: 0, maxWidth: maxi)
                }
            }
            // Cartes compactes : hauteur connue d'avance, rien à mesurer.
            .frame(height: presentation.compacte ? presentation.hauteur : nil).fixedSize(horizontal: false, vertical: !presentation.compacte)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
#endif
