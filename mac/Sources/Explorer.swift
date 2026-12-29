// L'accueil de l'app Mac, façon vitrine : une bannière, les chiffres, les articles en vente et les lots à thème,
// calculés pour tenir dans la fenêtre sans défiler. Et les grilles équilibrées, communes à tous les écrans.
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
    static func rangees(_ groupes: [Int], _ colonnes: Int) -> Int { groupes.reduce(0) { $0 + ($1 + colonnes - 1) / max(1, colonnes) } }
    /// Places vides sur les dernières rangées.
    static func vides(_ groupes: [Int], _ colonnes: Int) -> Int { groupes.reduce(0) { $0 + (colonnes - $1 % colonnes) % colonnes } }
    /// Le nombre de colonnes qui laisse le moins de places vides, sans trop élargir les cartes.
    static func colonnes(_ n: Int, _ largeur: CGFloat, mini: CGFloat, espace: CGFloat) -> Int {
        let m = maximum(largeur, mini: mini, espace: espace)
        guard n > m else { return max(1, n) }
        return (max(2, m - 2)...max(2, m)).min { a, b in
            let x = vides([n], a), y = vides([n], b)
            return x != y ? x < y : a > b
        } ?? m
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
        let c = max(1, colonnes)
        return stride(from: 0, to: l.count, by: c).map { Rangee(elements: Array(l[$0..<min($0 + c, l.count)])) }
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
            let l = min(340, Equilibre.largeur(w, c, espace: espace))
            let photo = min(l, (h - titres - (r - 1) * espace) / r - texte)
            guard photo >= 130 else { continue }
            // Photo presque carrée, peu de places vides, et la largeur bien remplie.
            let forme = abs(Double(photo / l) - 0.85)
            let vides = Double(Equilibre.vides(groupes, c)) / Double(c)
            let perdu = Double(1 - (l * CGFloat(c) + CGFloat(c - 1) * espace) / w)
            let note = forme + vides * 0.5 + perdu * 1.2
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
            return Presentation(compacte: true, colonnes: d, largeur: Equilibre.largeur(w, d, espace: espace), photo: 0, dense: true)
        }
        let c = tient.min { Equilibre.vides(groupes, $0) < Equilibre.vides(groupes, $1) } ?? m
        return Presentation(compacte: true, colonnes: c, largeur: Equilibre.largeur(w, c, espace: espace), photo: 0)
    }
}

// MARK: Accueil

struct AccueilExplorer: View {
    @ObservedObject var appli: Appli
    @ObservedObject var messagerie: Messagerie
    /// Ouvre une rubrique de la barre latérale (« en_vente », « @bilan »…).
    let ouvrir: (String?) -> Void

    private static let marge: CGFloat = 28, espace: CGFloat = 18, titre: CGFloat = 40, carte = Presentation.hauteurCompacte

    private struct Plan { var heros: CGFloat = 200, colonnes = 3, nombre = 0, idees = false, colonnesIdees = 1 }

    /// Tout l'écran se partage la hauteur de la fenêtre : on montre autant de rangées d'articles que la place le permet.
    private func plan(_ t: CGSize, _ n: Int, idees: Bool) -> Plan {
        let w = t.width - 2 * Self.marge, h = t.height - 26
        var p = Plan()
        let maxi = Equilibre.maximum(w, mini: 292, espace: Presentation.espace)
        let fixe = ChiffresFins.hauteur + Self.espace * 2 + Self.titre
        let blocIdees = Self.titre + IdeeFine.hauteur + Self.espace
        p.idees = idees && h - 150 - fixe - blocIdees >= Self.carte
        let place = h - 150 - fixe - (p.idees ? blocIdees : 0)
        let rangees = max(1, Int((place + Presentation.espace) / (Self.carte + Presentation.espace)))
        // Rangées pleines : on préfère un nombre de colonnes qui tombe juste.
        p.colonnes = n <= maxi ? max(1, n) : Equilibre.colonnes(n, w, mini: 292, espace: Presentation.espace)
        p.nombre = min(n, rangees * p.colonnes)
        let vues = CGFloat(max(1, Equilibre.rangees([p.nombre], p.colonnes)))
        p.heros = min(300, max(150, h - fixe - (p.idees ? blocIdees : 0) - vues * (Self.carte + Presentation.espace) + Presentation.espace))
        p.colonnesIdees = Equilibre.maximum(w, mini: 330, espace: Presentation.espace)
        return p
    }

    var body: some View {
        let vente = appli.visibles("en_vente")
        let libres = appli.articles.filter { appli.libre($0) && $0.statut != "retire" }.count
        GeometryReader { g in
            let p = plan(g.size, vente.count, idees: libres >= 2)
            let w = g.size.width - 2 * Self.marge
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Self.espace) {
                    Heros(appli: appli, messagerie: messagerie, avecIdee: !p.idees, marge: Self.marge, ouvrir: ouvrir).frame(height: p.heros)
                    ChiffresFins(appli: appli, ouvrir: ouvrir).padding(.horizontal, Self.marge)
                    enVente(vente, p, w).padding(.horizontal, Self.marge)
                    if p.idees { lots(p, w).padding(.horizontal, Self.marge) }
                }
                .padding(.top, 6).padding(.bottom, 20)
                .frame(width: g.size.width, alignment: .leading)
            }
        }
        .onAppear { appli.majIdees() }
        .onChange(of: appli.articles) { _ in appli.majIdees() }
    }

    private func enVente(_ l: [Article], _ p: Plan, _ w: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TitreRayon(titre: "En vente", detail: compte(l), lien: l.isEmpty ? nil : "Tout afficher") { ouvrir("en_vente") }
            if l.isEmpty {
                let _ = appli.noterRangees([], 1)
                HStack(spacing: 12) {
                    if appli.articles.isEmpty && appli.actualise > 0 { ProgressView().controlSize(.small); Text("Chargement de **tes articles**…") }
                    else {
                        Image(systemName: "shippingbox").font(.system(size: 22)).foregroundStyle(Color.rrAccent)
                        Text("**Rien en vente** pour l'instant : prends un article **en photo**, l'annonce se remplit toute seule.")
                    }
                    Spacer(minLength: 0)
                }
                .padding(20).frame(height: Self.carte).fondCarte()
            } else {
                let _ = appli.noterRangees([Array(l.prefix(p.nombre))], p.colonnes)
                RangeesArticles(appli: appli, articles: Array(l.prefix(p.nombre)), curseur: appli.curseur,
                                presentation: Presentation(compacte: true, colonnes: p.colonnes, largeur: Equilibre.largeur(w, p.colonnes, espace: Presentation.espace), photo: 0))
            }
        }
    }

    /// « 5 articles et 1 lot » : le même compte que la tuile « En vente ».
    private func compte(_ l: [Article]) -> String {
        let lots = l.filter(\.estLot).count, seuls = l.count - lots
        let a = "\(seuls) article\(seuls > 1 ? "s" : "")", b = "\(lots) lot\(lots > 1 ? "s" : "")"
        return lots == 0 ? a : seuls == 0 ? b : a + " et " + b
    }

    private func lots(_ p: Plan, _ w: CGFloat) -> some View {
        // La dernière place est toujours pour « Composer un lot ».
        let l = Array(appli.ideesAffichees.prefix(max(1, p.colonnesIdees - 1)))
        let largeur = Equilibre.largeur(w, l.count + 1, espace: Presentation.espace)
        return VStack(alignment: .leading, spacing: 12) {
            TitreRayon(titre: "Ça se vendrait mieux ensemble", detail: "", lien: appli.ideesIA || appli.ideesCharge ? nil : "Plus d'idées avec l'IA") {
                Task { await appli.chargerIdees(ia: true) }
            }
            HStack(spacing: Presentation.espace) {
                ForEach(Array(l.enumerated()), id: \.element.id) { i, x in
                    IdeeFine(appli: appli, idee: x, teinte: CarteIdee.teintes[i % CarteIdee.teintes.count]).frame(width: largeur)
                }
                Button { ouvrir("en_vente"); appli.commencerChoix() } label: {
                    HStack(spacing: 12) {
                        if appli.ideesCharge { ProgressView().controlSize(.small) }
                        else { Image(systemName: "shippingbox.fill").font(.system(size: 22, weight: .semibold)).foregroundStyle(Teinte.violet.vif) }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Composer un lot").font(.system(size: 14.5, weight: .bold, design: .rounded)).foregroundStyle(Color.rrTexteFort)
                            Text("Choisis tes articles, le prix se calcule.").font(.caption).foregroundStyle(Color.rrDoux).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(16).frame(width: largeur, height: IdeeFine.hauteur)
                    .background(Teinte.violet.pastel.opacity(0.35), in: RoundedRectangle(cornerRadius: Carte.arrondi, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Carte.arrondi, style: .continuous).strokeBorder(Teinte.violet.vif.opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
                    .contentShape(RoundedRectangle(cornerRadius: Carte.arrondi))
                }.auClavier().buttonStyle(.plain)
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
            Text(titre).font(.system(size: 20, weight: .bold, design: .rounded)).lineLimit(1)
            if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(Color.rrDoux) }
            Spacer(minLength: 8)
            if let l = lien {
                Button(action: action) { Text(l).font(.callout.weight(.semibold)).foregroundStyle(Color.rrAccent).contentShape(Rectangle()) }.auClavier().buttonStyle(.plain)
            }
        }.frame(height: 28)
    }
}

/// Les cartes d'articles rangée par rangée ; une dernière rangée incomplète est centrée.
struct RangeesArticles: View {
    let appli: Appli
    let articles: [Article]
    var curseur: String? = nil   // article choisi au clavier : sa carte est redessinée
    let presentation: Presentation
    var body: some View {
        ForEach(Rangee.decouper(articles, presentation.colonnes)) { r in
            HStack(alignment: .top, spacing: Presentation.espace) {
                ForEach(r.elements) { a in
                    appli.carte(a, hauteurPhoto: presentation.photo, compacte: presentation.compacte, dense: presentation.dense).frame(width: presentation.largeur)
                }
            }.frame(maxWidth: .infinity)
        }
    }
}

// MARK: Idée de lot, en une carte basse

struct IdeeFine: View {
    static let hauteur: CGFloat = 96
    @ObservedObject var appli: Appli
    let idee: IdeeLot
    let teinte: Teinte
    @State private var enCours = false
    var body: some View {
        let m = idee.articles.compactMap(appli.parId)
        HStack(spacing: 14) {
            ZStack(alignment: .leading) {
                ForEach(Array(m.prefix(3).enumerated()), id: \.offset) { i, a in
                    Vignette(article: a, taille: .mini).frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.rrCarte, lineWidth: 2))
                        .rotationEffect(.degrees(Double(i - 1) * 7)).offset(x: CGFloat(i) * 14)
                }
            }.frame(width: 76, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text((idee.complet ? "Série complète" : Libelles.typesTheme[idee.type] ?? "Thème")).font(.caption.weight(.bold)).foregroundStyle(teinte.vif)
                Text(idee.theme).font(.system(size: 15, weight: .bold, design: .rounded)).lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let c = idee.conseille { Text(Libelles.prix(c)).font(.system(size: 15, weight: .heavy, design: .rounded)) }
                    Text("\(m.count) articles").font(.caption).foregroundStyle(Color.rrDoux)
                }.lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { Task { enCours = true; await appli.creerLot(idee.articles.filter { appli.parId($0).map(appli.libre) ?? false }, theme: idee); enCours = false } } label: {
                if enCours { ProgressView().controlSize(.small) } else { Text("Créer") }
            }.boutonVerre(principal: true).disabled(enCours).fixedSize()
        }
        .padding(.horizontal, 16).frame(height: Self.hauteur).fondTeinte(teinte)
        .contentShape(RoundedRectangle(cornerRadius: Carte.arrondi))
        .contextMenu { Button("Ajuster ce lot") { appli.commencerChoix(idee.articles, theme: idee) } }
        .help(([m.map(\.titre).joined(separator: ", "), idee.raison].filter { !$0.isEmpty }).joined(separator: "\n"))
    }
}

// MARK: Bannière

/// Une diapositive de la bannière.
private struct Diapo: Identifiable {
    let id: String
    let couleurs: [UInt32]          // dégradé foncé : texte blanc lisible dessus (≥ 4,5:1)
    let titre: String, texte: String
    let symbole: String
    var photos: [Article] = []
    var boutons: [(nom: String, symbole: String, action: () -> Void)] = []
}

/// La grande bannière qui défile toute seule : ce qu'il y a à faire d'abord, puis l'ajout en photo et les ventes.
struct Heros: View {
    @ObservedObject var appli: Appli
    @ObservedObject var messagerie: Messagerie
    let avecIdee: Bool
    let marge: CGFloat
    let ouvrir: (String?) -> Void
    /// Les flèches près du bord, puis de l'air avant le texte : jamais collées l'une à l'autre.
    private static let bordFleche: CGFloat = 12, tailleFleche: CGFloat = 30, retrait: CGFloat = bordFleche + tailleFleche + 24
    @State private var courante: String? = nil
    @State private var survol = false
    @State private var lotsAEffacer = false
    /// Gardé sans être observé : suivre les doigts ne recalcule que le décalage, pas toute la bannière.
    @State private var glissement = Glissement()
    @Environment(\.accessibilityReduceMotion) private var sansMouvement

    private var diapos: [Diapo] {
        var l: [Diapo] = []
        let aEffacer = appli.articles.reduce(0) { $0 + $1.lotsAEffacer.count }
        if aEffacer > 0 {
            l.append(Diapo(id: "effacer", couleurs: [0xB81A5E, 0x8E1247], titre: aEffacer > 1 ? "\(aEffacer) annonces de lots à effacer" : "Une annonce de lot à effacer",
                           texte: "Un article du lot est **déjà vendu** : supprime l'annonce pour ne pas le vendre **deux fois**.", symbole: "trash",
                           boutons: [("Voir", "arrow.right", { lotsAEffacer = true })]))
        }
        let nonLus = messagerie.conversations.filter { $0.nonLu && messagerie.rattachees[$0.cle] != nil }
        if let c = nonLus.first {
            let qui = c.acheteur.isEmpty ? "Un acheteur" : c.acheteur
            l.append(Diapo(id: "messages", couleurs: [0x1457C4, 0x4A2BC0], titre: nonLus.count > 1 ? "\(nonLus.count) acheteurs t'attendent" : "\(qui) t'a écrit",
                           texte: nonLus.count > 1 ? "**\(qui)** en premier : l'IA t'a préparé des **réponses**." : "L'IA t'a préparé des **réponses**, il reste à choisir.", symbole: "bubble.left.and.bubble.right",
                           photos: Array(nonLus.compactMap { messagerie.rattachees[$0.cle].flatMap(appli.parId) }.prefix(3)),
                           boutons: [("Répondre", "arrowshape.turn.up.left", { appli.ouvrirConversation(c.cle, article: messagerie.rattachees[c.cle]) })]))
        }
        l.append(Diapo(id: "photo", couleurs: [0xC93F06, 0xB0215A], titre: "On vend quoi aujourd'hui ?",
                       texte: "Prends-le **en photo** : l'annonce et le prix **se remplissent tout seuls**.", symbole: "camera.viewfinder",
                       boutons: [("Ajouter en photo", "camera", { appli.nouveauMode = ""; appli.nouveauOuvert = true }),
                                 ("Cartes Pokémon", "rectangle.stack", { appli.cartesOuvert = true }),
                                 ("Un film", "film", { appli.nouveauMode = "film"; appli.nouveauOuvert = true }),
                                 ("À la main", "square.and.pencil", { appli.nouveauMode = "main"; appli.nouveauOuvert = true })]))
        if avecIdee, let x = appli.ideesAffichees.first {
            l.append(Diapo(id: "idee", couleurs: [0x1F7318, 0x0B5A4E], titre: "\(x.theme) : à vendre ensemble",
                           texte: "**\(x.articles.count) articles**" + (x.conseille.map { " pour **\(Libelles.prix($0))**" } ?? "") + ", prix et annonce calculés.", symbole: "shippingbox",
                           photos: Array(x.articles.compactMap(appli.parId).prefix(3)),
                           boutons: [("Voir le lot", "arrow.right", { ouvrir("en_vente"); appli.commencerChoix(x.articles, theme: x) })]))
        }
        let v = appli.articles.filter { !$0.estLot && $0.vendu }
        if !v.isEmpty {
            let enc = v.reduce(0) { $0 + ($1.prixVente ?? 0) }
            l.append(Diapo(id: "ventes", couleurs: [0x5A2BD0, 0x8A2BB0], titre: "\(Libelles.prix(enc.rounded())) encaissés",
                           texte: "**\(v.count) vente\(v.count > 1 ? "s" : "")** et **\(TempsGagne.hm(TempsGagne.total(appli)))** gagnées sur tes annonces.", symbole: "chart.bar",
                           photos: Array(v.sorted { $0.dateVente > $1.dateVente }.prefix(3)),
                           boutons: [("Voir mon bilan", "arrow.right", { ouvrir("@bilan") })]))
        }
        return l
    }

    var body: some View {
        let l = diapos
        let i = l.firstIndex { $0.id == courante } ?? 0
        let ecart: CGFloat = 14
        GeometryReader { g in
            // Les voisines dépassent sur les bords, comme une vitrine qu'on fait glisser.
            let largeur = max(1, g.size.width - 2 * marge)
            HStack(spacing: ecart) {
                ForEach(l) { d in
                    diapo(d, g.size.height, largeur).frame(width: largeur, height: g.size.height)
                        .disabled(d.id != l[i].id).allowsHitTesting(d.id == l[i].id).accessibilityHidden(d.id != l[i].id)
                }
            }
            .modifier(Defile(glissement: glissement, base: marge - CGFloat(i) * (largeur + ecart), page: i, sansMouvement: sansMouvement))
            .frame(width: g.size.width, alignment: .leading)
            .background {
                // Deux doigts sur le trackpad (ou un doigt sur la Magic Mouse) : la bannière suit, puis se cale.
                CapteurTrackpad(actif: l.count > 1 && appli.visionneuse == nil, avant: i > 0, apres: i < l.count - 1, largeur: largeur + ecart,
                                suivre: { glissement.x = $0 },
                                lacher: { d in
                                    withAnimation(sansMouvement ? nil : Defile.ressort) {
                                        if d != 0 { aller(l, i + d) }
                                        glissement.x = 0
                                    }
                                })
            }
        }
        .clipped()
        .overlay(alignment: .bottom) { if l.count > 1 { points(l, i).padding(.bottom, 12) } }
        .overlay {
            if survol && l.count > 1 {
                HStack {
                    fleche("chevron.left", "Précédent") { aller(l, i - 1) }
                    Spacer()
                    fleche("chevron.right", "Suivant") { aller(l, i + 1) }
                }.padding(.horizontal, marge + Self.bordFleche).transition(.opacity)
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { survol = h } }
        // Une diapositive toutes les 9 secondes, sauf souris dessus ou mouvements réduits.
        .task(id: "\(l[i].id)/\(survol)/\(l.count)") {
            guard !survol, !sansMouvement, l.count > 1, ProcessInfo.processInfo.environment["RR_DEMO"] == nil else { return }
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            if !Task.isCancelled { aller(l, i + 1) }
        }
        .popover(isPresented: $lotsAEffacer, arrowEdge: .bottom) {
            ScrollView { LotsAEffacer(appli: appli).padding(14) }.frame(width: 680).frame(maxHeight: 460)
        }
    }

    private func aller(_ l: [Diapo], _ i: Int) { courante = l[(i + l.count) % l.count].id }

    private func diapo(_ d: Diapo, _ h: CGFloat, _ largeur: CGFloat) -> some View {
        let grand = h >= 190
        // Fenêtre étroite : le décor s'efface plutôt que de passer sous la flèche.
        let boutons = d.boutons.reduce(CGFloat(8 * (d.boutons.count - 1))) { $0 + CGFloat($1.nom.count) * 7.6 + 54 }
        let decorVisible = largeur - 2 * Self.retrait + 10 >= max(300, boutons) + 24 + largeurDecor(d, h)
        // Le contenu est posé par-dessus le dégradé : il ne peut jamais élargir la bannière.
        return LinearGradient(colors: d.couleurs.map { Color(nsColor: NSColor(hex: $0)) }, startPoint: .topLeading, endPoint: .bottomTrailing)
        .overlay(alignment: .leading) {
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: grand ? 10 : 7) {
                    Text(d.titre).font(.system(size: grand ? 32 : 25, weight: .heavy, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(LocalizedStringKey(d.texte)).font(.system(size: grand ? 16 : 14)).lineLimit(2)
                    ViewThatFits(in: .horizontal) { boutonsDiapo(d, noms: true); boutonsDiapo(d, noms: false) }.padding(.top, 4)
                }
                .foregroundStyle(.white).fixedSize(horizontal: false, vertical: true).layoutPriority(1)
                Spacer(minLength: 0)
                if decorVisible { decor(d, h) }
            }
            .padding(.leading, Self.retrait).padding(.trailing, Self.retrait - 10).frame(maxWidth: .infinity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// Sans la place pour tous les noms, les boutons secondaires gardent leur icône (nom au survol).
    private func boutonsDiapo(_ d: Diapo, noms: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(d.boutons.enumerated()), id: \.offset) { n, b in
                Button(action: b.action) {
                    if noms || n == 0 { Label(b.nom, systemImage: b.symbole) } else { Image(systemName: b.symbole).accessibilityLabel(b.nom) }
                }.auClavier().buttonStyle(BoutonHeros(plein: n == 0)).help(b.nom)
            }
        }
    }
    private func largeurDecor(_ d: Diapo, _ h: CGFloat) -> CGFloat { d.photos.isEmpty ? min(130, h * 0.56) + 24 : h * 1.35 }

    /// À droite : des cercles, et les photos des articles concernés en éventail (sinon l'icône).
    private func decor(_ d: Diapo, _ h: CGFloat) -> some View {
        let c = min(130, h * 0.56)
        return ZStack {
            if d.photos.isEmpty {
                Image(systemName: d.symbole).font(.system(size: c * 0.56, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: c, height: c).background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: c * 0.26, style: .continuous))
            } else {
                ForEach(Array(d.photos.enumerated().reversed()), id: \.offset) { k, a in
                    let place = CGFloat(k) - CGFloat(d.photos.count - 1) / 2
                    Vignette(article: a).frame(width: c, height: c).background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: c * 0.18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: c * 0.18, style: .continuous).strokeBorder(.white, lineWidth: 3))
                        .shadow(color: Color.rrOmbre.opacity(0.35), radius: 10, y: 5)
                        .rotationEffect(.degrees(Double(place) * 9)).offset(x: place * c * 0.62, y: abs(place) * 8)
                }
            }
        }
        .frame(width: largeurDecor(d, h), height: h)
        // Les cercles sont en fond : ils débordent autour sans prendre de place au texte.
        .background {
            ZStack {
                ForEach(0..<3, id: \.self) { k in
                    let t = h * (0.85 + CGFloat(k) * 0.4)
                    Circle().strokeBorder(Color.white.opacity(0.28 - Double(k) * 0.07), lineWidth: 1.2).frame(width: t, height: t)
                }
            }.fixedSize().allowsHitTesting(false)
        }
    }

    private func points(_ l: [Diapo], _ i: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(l.enumerated()), id: \.element.id) { n, d in
                Button { courante = d.id } label: {
                    Capsule().fill(Color.white.opacity(n == i ? 1 : 0.5)).frame(width: n == i ? 20 : 7, height: 7).padding(.vertical, 5).contentShape(Rectangle())
                }.auClavier().buttonStyle(.plain).accessibilityLabel(d.titre)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: i)
    }
    private func fleche(_ symbole: String, _ aide: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbole).font(.system(size: 13, weight: .bold)).foregroundStyle(Color(nsColor: NSColor(hex: 0x1F1235)))
                .frame(width: Self.tailleFleche, height: Self.tailleFleche).background(Color.white.opacity(0.92), in: Circle()).contentShape(Circle())
        }.auClavier().buttonStyle(.plain).help(aide)
    }
}

/// Le décalage de la bannière pendant qu'on la fait glisser au trackpad.
private final class Glissement: ObservableObject { @Published var x: CGFloat = 0 }

private struct Defile: ViewModifier {
    @ObservedObject var glissement: Glissement
    let base: CGFloat, page: Int, sansMouvement: Bool
    static let ressort = Animation.spring(response: 0.55, dampingFraction: 0.86)
    func body(content: Content) -> some View {
        content.offset(x: base + glissement.x).animation(sansMouvement ? nil : Self.ressort, value: page)
    }
}

/// Lit les gestes de défilement au-dessus de la bannière. Un geste horizontal fait glisser les diapositives (une par geste) ;
/// un geste vertical reste au défilement de la page.
private struct CapteurTrackpad: NSViewRepresentable {
    let actif: Bool, avant: Bool, apres: Bool, largeur: CGFloat
    let suivre: (CGFloat) -> Void
    /// -1 : diapositive précédente, 1 : suivante, 0 : on revient en place.
    let lacher: (Int) -> Void

    func makeNSView(context: Context) -> Vue { let v = Vue(); v.reglages = self; return v }
    func updateNSView(_ v: Vue, context: Context) { v.reglages = self }

    final class Vue: NSView {
        var reglages: CapteurTrackpad?
        private enum Geste { case repos, hesite, horizontal, autre }
        private var geste = Geste.repos
        private var retenus: [NSEvent] = []
        private var x: CGFloat = 0, y: CGFloat = 0, vitesse: CGFloat = 0
        private var dernier: TimeInterval = 0, dernierCran: TimeInterval = 0
        private var ecoute: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }   // les clics vont aux boutons
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            arreter()
            guard window != nil else { return }
            ecoute = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
                guard let vue = self else { return e }
                return vue.lire(e)
            }
        }
        private func arreter() {
            if let e = ecoute { NSEvent.removeMonitor(e); ecoute = nil }
            geste = .repos; retenus = []
        }

        private func dessus(_ e: NSEvent) -> Bool {
            guard reglages?.actif == true, let f = window, e.window === f, !isHiddenOrHasHiddenAncestor else { return false }
            return visibleRect.contains(convert(e.locationInWindow, from: nil))
        }

        /// Rend l'événement à laisser passer, ou `nil` s'il est pour la bannière.
        private func lire(_ e: NSEvent) -> NSEvent? {
            // Souris à molette (sans phases) : un cran horizontal, ou ⇧ + molette, change de diapositive.
            if e.phase.isEmpty && e.momentumPhase.isEmpty {
                guard dessus(e), abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) else { return e }
                if e.timestamp - dernierCran > 0.35 { dernierCran = e.timestamp; reglages?.lacher(sens(e.scrollingDeltaX)) }
                return nil
            }
            if e.phase.contains(.mayBegin) || e.phase.contains(.began) {
                if geste == .horizontal { reglages?.lacher(0) }
                if geste != .hesite || !dessus(e) { retenus = [] }
                x = 0; y = 0; vitesse = 0; dernier = e.timestamp
                geste = dessus(e) ? .hesite : .autre
            }
            switch geste {
            case .repos, .autre: return e
            case .hesite:
                x += e.scrollingDeltaX; y += e.scrollingDeltaY
                let fini = e.phase.contains(.ended) || e.phase.contains(.cancelled)
                if !fini && hypot(x, y) < 3 { retenus.append(e); return nil }
                if !fini && abs(x) > abs(y) {
                    geste = .horizontal; retenus = []; x = 0
                    avancer(e)
                    return nil
                }
                // Geste vertical : la page reçoit d'abord le début du geste, retenu le temps de choisir.
                geste = .autre
                let debut = retenus; retenus = []
                debut.forEach { window?.sendEvent($0) }
                return e
            case .horizontal:
                if !e.momentumPhase.isEmpty {                         // l'élan : déjà compté au lâcher
                    if e.momentumPhase.contains(.ended) { geste = .repos }
                } else if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
                    // Doigts arrêtés avant d'être levés : seule la distance compte.
                    if e.phase.contains(.cancelled) || e.timestamp - dernier > 0.1 { vitesse = 0 }
                    let l = reglages?.largeur ?? 1, vise = x + vitesse * 0.25
                    let change = !e.phase.contains(.cancelled) && abs(vise) > min(l * 0.3, 260) && vise * x > 0
                    reglages?.lacher(change ? sens(x) : 0)
                    x = 0
                } else { avancer(e) }
                return nil
            }
        }

        private func avancer(_ e: NSEvent) {
            let dt = max(0.004, e.timestamp - dernier)
            dernier = e.timestamp
            vitesse = vitesse * 0.5 + e.scrollingDeltaX / CGFloat(dt) * 0.5
            guard let r = reglages else { return }
            x = max(-r.largeur, min(r.largeur, x + e.scrollingDeltaX))
            // Au bout, la bannière résiste comme un élastique.
            let libre = x > 0 ? r.avant : r.apres
            r.suivre(libre ? x : x / (1 + abs(x) / 90) * 0.6)
        }
        private func sens(_ d: CGFloat) -> Int {
            guard let r = reglages, d != 0 else { return 0 }
            return d > 0 ? (r.avant ? -1 : 0) : (r.apres ? 1 : 0)
        }
    }
}

/// Boutons de la bannière : blanc plein pour l'action principale, contour blanc pour les autres.
private struct BoutonHeros: ButtonStyle {
    let plein: Bool
    func makeBody(configuration c: Configuration) -> some View { Corps(plein: plein, appuye: c.isPressed, label: c.label) }
    private struct Corps<L: View>: View {
        let plein: Bool, appuye: Bool
        let label: L
        @State private var survol = false
        var body: some View {
            label.font(.system(size: 13, weight: .bold, design: .rounded)).lineLimit(1).fixedSize()
                .foregroundStyle(plein ? Color(nsColor: NSColor(hex: 0x1F1235)) : Color.white)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(Color.white.opacity(plein ? (survol ? 0.88 : 1) : (survol ? 0.26 : 0.14))))
                .overlay(Capsule().strokeBorder(Color.white.opacity(plein ? 0 : 0.55), lineWidth: 1))
                .opacity(appuye ? 0.75 : 1).contentShape(Capsule())
                .onHover { survol = $0 }
        }
    }
}
#endif
