import SwiftUI

// « Mes articles » au niveau du site : lots, rareté, sites, colis, statut en un clic, tri, regroupement et lots à thème.

/// Une idée de lot à thème (POST /api/lots/suggestions).
struct IdeeLot: Identifiable, Equatable {
    let id: String
    let theme: String, type: String, raison: String
    let complet: Bool
    let articles: [String]
    let conseille: Double?, somme: Double?, ajust: Double?
    init(_ d: [String: Any]) {
        theme = d["theme"] as? String ?? ""; type = d["type"] as? String ?? ""; raison = d["raison"] as? String ?? ""
        complet = d["complet"] as? Bool ?? false
        articles = d["articles"] as? [String] ?? []
        let c = d["cote"] as? [String: Any] ?? [:]
        conseille = (c["conseille"] as? NSNumber)?.doubleValue; somme = (c["somme"] as? NSNumber)?.doubleValue; ajust = (c["ajust"] as? NSNumber)?.doubleValue
        id = articles.sorted().joined(separator: ",")
    }
    var themeEnvoi: [String: Any] { ["nom": theme, "type": type, "complet": complet] }
}

struct GroupeArticles: Identifiable { let nom: String; let articles: [Article]; var id: String { nom } }

/// « 12 nov. » : date courte d'un jour AAAA-MM-JJ.
func dateCourte(_ jour: String) -> String {
    guard let d = lectureJour.date(from: String(jour.prefix(10))) else { return jour }
    return ecritureJour.string(from: d)
}
private let lectureJour: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "fr_FR"); return f }()
private let ecritureJour: DateFormatter = { let s = DateFormatter(); s.locale = Locale(identifier: "fr_FR"); s.setLocalizedDateFormatFromTemplate("d MMM"); return s }()

extension Appli {
    func parId(_ id: String) -> Article? {
        if let i = index[id], i < articles.count, articles[i].id == id { return articles[i] }
        return articles.first { $0.id == id }
    }
    /// Les lots qui contiennent vraiment cet article.
    func lotsDe(_ a: Article) -> [Article] { a.lots.compactMap(parId).filter { $0.estLot && ($0.membres ?? []).contains(a.id) } }
    /// Lots où l'article est proposé en ce moment (pas ceux retirés) : ce que compte le badge de la carte.
    func lotsActifs(_ a: Article) -> [Article] { lotsDe(a).filter { $0.statut != "retire" } }
    /// Le lot d'un article : celui avec lequel il est parti s'il est vendu, sinon le premier.
    func lotDe(_ a: Article) -> Article? { let l = lotsDe(a); return l.first { $0.vendu } ?? l.first }
    func membres(_ lot: Article) -> [Article] { (lot.membres ?? []).compactMap(parId) }
    func libre(_ a: Article) -> Bool { !a.estLot && !a.vendu }
    /// Sous 5 €, un article se vend mieux en lot.
    func petitPrix(_ a: Article) -> Bool { a.coteLot || (a.valeur.map { $0 < 5 } ?? false) }

    /// Le calcul de `visibles` (Fluidite.swift), fait seulement quand les articles, le tri ou la recherche changent.
    func calculerVisibles(_ filtre: String?, _ recherche: String) -> [Article] {
        let l = articles.filter { a in
            let statutOk = filtre == nil || a.statut == filtre || (filtre == "vendu" && a.vendu)
            let place = choix != nil ? !a.estLot : !(lotDe(a)?.vendu ?? false)
            let cherche = recherche.isEmpty || (a.titre + " " + a.plateforme + " " + a.titreAnnonce + " " + a.themeNom + " " + a.rangement).localizedCaseInsensitiveContains(recherche)
            return statutOk && place && cherche
        }
        return trier(l)
    }
    func trier(_ l: [Article]) -> [Article] {
        l.sorted { a, b in
            switch tri {
            case "nom": return a.titre.localizedStandardCompare(b.titre) == .orderedAscending
            case "rarete" where a.rangRarete != b.rangRarete: return a.rangRarete > b.rangRarete
            case "prix_d", "prix_c":
                guard let x = a.prixAffiche else { return false }
                guard let y = b.prixAffiche else { return true }   // sans prix : à la fin
                return tri == "prix_d" ? x > y : x < y
            case "ancien": return a.cree < b.cree
            default: return a.cree > b.cree
            }
        }
    }
    static let tris: [(String, String)] = [("recent", "Plus récents"), ("ancien", "Plus anciens"), ("prix_d", "Prix décroissant"), ("prix_c", "Prix croissant"), ("nom", "Nom (A → Z)"), ("rarete", "Plus rares d'abord")]
    static let groupements: [(String, String)] = [("", "Sans groupe"), ("console", "Par support"), ("categorie", "Par catégorie"), ("statut", "Par statut"), ("rarete", "Par rareté")]
    /// Change de rubrique : la fiche, la composition d'un lot et la recherche en cours se ferment.
    func allerA(_ id: String?) {
        rubrique = id; selection = nil; choix = nil; curseur = nil
        if id?.hasPrefix("@") == true { recherche = "" }
    }
    /// La liste telle qu'elle est à l'écran, rangée par rangée : les flèches du clavier s'y déplacent.
    func noterRangees(_ groupes: [[Article]], _ colonnes: Int) {
        rangees = groupes.flatMap { l in Rangee.decouper(l, colonnes).map { $0.elements.map(\.id) } }
        self.colonnes = colonnes
    }
    static let groupesStatut = ["en_vente": "En vente", "reserve": "Réservés", "vendu": "Vendus", "envoye": "Envoyés", "recu": "Reçus", "retire": "Retirés"]
    func grouper(_ l: [Article]) -> [GroupeArticles] {
        guard !groupe.isEmpty else { return [GroupeArticles(nom: "", articles: l)] }
        func cle(_ o: Article) -> String {
            if o.estLot && groupe != "statut" { return groupe == "console" && !o.plateforme.isEmpty ? o.plateforme.trimmingCharacters(in: .whitespaces) : "Lots" }
            switch groupe {
            case "categorie": return Libelles.nomsCategories[o.categorie] ?? "Autres objets"
            case "statut": return Self.groupesStatut[o.statut] ?? "Autres"   // chaque statut a son groupe : vendu, envoyé et reçu sont différents
            case "rarete": return o.sansRarete ? Libelles.nomsCategories[o.categorie] ?? "Autres objets" : Libelles.rareteGroupe[o.rareteJeu] ?? "Rareté non indiquée"
            default:
                if o.categorie == "cartes" { return "Cartes Pokémon" }
                if o.categorie == "connectes" { return o.plateforme.trimmingCharacters(in: .whitespaces).isEmpty ? "Objets connectés" : o.plateforme.trimmingCharacters(in: .whitespaces) }   // un groupe par type : écouteurs, casques…
                if o.categorie == "autres" { return "Autres objets" }
                if o.categorie == "films" { return "Films " + (o.plateforme.range(of: "4K", options: .caseInsensitive) != nil ? "4K UHD" : o.plateforme.isEmpty ? "sans format" : o.plateforme) }
                return o.plateforme.trimmingCharacters(in: .whitespaces).isEmpty ? "Sans console" : o.plateforme.trimmingCharacters(in: .whitespaces)
            }
        }
        var ordre: [String] = [], par: [String: (String, [Article])] = [:]
        for o in l { let k = cle(o), kk = k.lowercased(); if par[kk] == nil { par[kk] = (k, []); ordre.append(kk) }; par[kk]!.1.append(o) }
        let fixe: [String]? = groupe == "categorie" ? ["Lots", "Jeux vidéo", "Consoles", "Accessoires", "Cartes Pokémon", "Films", "Objets connectés", "Autres objets"]
            : groupe == "statut" ? Libelles.ordreStatuts.compactMap { Self.groupesStatut[$0] }
            : groupe == "rarete" ? ["Lots", "Très rares", "Rares", "Peu communs", "Communs", "Rareté non indiquée", "Cartes Pokémon", "Films"] : nil
        let gs = ordre.map { par[$0]! }
        return gs.sorted { a, b in
            if let f = fixe { return (f.firstIndex(of: a.0) ?? 99) < (f.firstIndex(of: b.0) ?? 99) }
            func fin(_ n: String) -> Int { n == "Lots" ? -1 : n == "Sans console" ? 3 : n == "Cartes Pokémon" ? 2 : n.hasPrefix("Films ") ? 1 : 0 }
            if fin(a.0) != fin(b.0) { return fin(a.0) < fin(b.0) }
            if a.1.count != b.1.count { return a.1.count > b.1.count }
            return a.0.localizedStandardCompare(b.0) == .orderedAscending
        }.map { GroupeArticles(nom: $0.0, articles: $0.1) }
    }

    // MARK: Statut en un clic

    func changerStatut(_ a: Article, _ s: String) async {
        guard a.statut != s else { return }
        let vente = ["vendu", "envoye", "recu"].contains(s)
        var corps: [String: Any] = ["statut": s]
        if vente, a.prixVente == nil, let p = a.prixDemande { corps["prixVente"] = p }
        // De retour En vente : le lien d'une annonce supprimée est oublié, sinon le relevé suivant le repasserait en Retiré.
        if s == "en_vente", a.statut == "retire", a.annonceMorte(self) { corps["annonce"] = "" }
        do {
            let j = try await API.json("PUT", "/api/objets/\(a.id)", ["objet": corps])
            let n = Article(j["objet"] as? [String: Any] ?? [:])
            if a.estLot || j["lot"] != nil || lotDe(a) != nil { await recharger() }
            else if let i = articles.firstIndex(where: { $0.id == n.id }) { articles[i] = n }
            let prix = vente ? (n.prixVente.map { " à " + Libelles.prix($0) } ?? "") : ""
            message = "« \(n.titre) » : \(Libelles.statut(n.statut).lowercased())\(prix)." + (s == "vendu" ? rappelRangement([n]) : "")
            if vente && ["en_vente", "reserve"].contains(a.statut) { fete = n.titre; DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.fete = nil } }
        } catch { signaler(error) }
    }

    /// Dépose un article depuis la liste ; retiré, il repasse d'abord En vente.
    func republier(_ a: Article) async {
        if a.statut == "retire" { await changerStatut(a, "en_vente") }
        if let n = parId(a.id), n.statut == "en_vente" { deposer(n) }
    }

    // MARK: Prix modifié d'un double-clic

    /// Nouveau prix posé depuis la liste (le prix de vente pour un article vendu) ; `nil` retire le prix.
    /// Comme l'enregistrement de la fiche : rien ne part sur Le Bon Coin, la fiche garde son bouton de mise à jour.
    func changerPrix(_ a: Article, _ v: Double?) async {
        let k = a.vendu ? "prixVente" : "prixDemande", avant = a.prixAffiche
        guard v != avant else { return }
        do {
            let j = try await API.json("PUT", "/api/objets/\(a.id)", ["objet": [k: v.map { $0 as Any } ?? NSNull()]])
            let n = Article(j["objet"] as? [String: Any] ?? [:])
            if a.estLot || j["lot"] != nil || lotDe(a) != nil { await recharger() }
            else if let i = articles.firstIndex(where: { $0.id == n.id }) { articles[i] = n }
            message = "« \(n.titre) » : " + (avant.map { Libelles.prix($0) + " → " } ?? "") + (n.prixAffiche.map { Libelles.prix($0) } ?? "sans prix") + "."
        } catch { signaler(error) }
    }

    // MARK: Lots à thème

    /// Recharge les idées quand les articles libres changent (comme le site).
    func majIdees() {
        let lib = articles.filter { libre($0) && $0.statut != "retire" }
        let cle = lib.map { "\($0.id):\($0.valeur ?? -1)" }.sorted().joined(separator: ",")
        guard cle != ideesCle, lib.count >= 2 else { return }
        ideesCle = cle; ideesIA = false
        Task { await chargerIdees(ia: false) }
    }
    func chargerIdees(ia: Bool) async {
        ideesCharge = true; defer { ideesCharge = false }
        do {
            let j = try await API.json("POST", "/api/lots/suggestions", ia ? ["ia": true] : [:])
            let l = (j["suggestions"] as? [[String: Any]] ?? []).map(IdeeLot.init)
            if ia {
                var vus = Set<String>(), r: [IdeeLot] = []
                for x in l + idees where !vus.contains(x.id) { vus.insert(x.id); r.append(x) }
                idees = Array(r.prefix(10)); ideesIA = true
                message = l.isEmpty ? "Pas d'autre idée de lot pour le moment." : "L'IA a trouvé \(l.count) idée\(l.count > 1 ? "s" : "") de lot."
            } else { idees = l }
        } catch { if ia { signaler(error) } }
    }
    /// Idées encore valables : au moins 2 articles libres, et pas déjà un lot identique.
    var ideesAffichees: [IdeeLot] {
        let existe = Set(articles.filter { $0.estLot && !$0.vendu }.map { ($0.membres ?? []).sorted().joined(separator: ",") })
        return idees.filter { x in
            let ok = x.articles.filter { parId($0).map(libre) ?? false }
            return ok.count >= 2 && !existe.contains(ok.sorted().joined(separator: ","))
        }.sorted { ($0.complet ? 1 : 0) > ($1.complet ? 1 : 0) }
    }

    func commencerChoix(_ ids: [String] = [], theme: IdeeLot? = nil) {
        choix = ids.filter { parId($0).map(libre) ?? false }; choixTheme = theme; selection = nil
    }
    func basculerChoix(_ a: Article) {
        guard var c = choix else { return }
        guard libre(a) else { message = "Déjà vendu : il ne peut pas aller dans un lot."; return }
        if let i = c.firstIndex(of: a.id) { c.remove(at: i) } else { c.append(a.id) }
        choix = c
    }

    func creerLot(_ ids: [String], theme: IdeeLot?) async {
        guard ids.count >= 2 else { message = "Choisis au moins 2 articles."; return }
        let photo = await mosaique(ids.compactMap(parId))
        var corps: [String: Any] = ["articles": ids, "theme": theme?.themeEnvoi ?? NSNull()]
        if let p = photo { corps["photo"] = p }
        do {
            let j = try await API.json("POST", "/api/lots", corps)
            let id = (j["objet"] as? [String: Any])?["id"] as? String ?? ""
            choix = nil; choixTheme = nil; ideesCle = ""
            await recharger()
            if !id.isEmpty { selection = id }
            message = "Lot créé : prix conseillé, annonce et photos sont prêts. Vérifie-les avant de publier."
        } catch { signaler(error) }
    }

    /// Mosaïque des photos des articles (même mise en page que le site) : première photo du lot.
    func mosaique(_ l: [Article]) async -> String? {
        var im: [CGImage] = []
        for a in l.prefix(16) {
            guard let p = a.photos.first, let i = await Images.charger(API.urlPhoto(a.id, p.id, v: a.modifie)),
                  let cg = i.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
            im.append(cg)
        }
        guard im.count >= 2 else { return nil }
        let S: CGFloat = 1600, G: CGFloat = 10, n = im.count
        var cases: [CGRect] = []
        if n == 2 { cases = [CGRect(x: 0, y: 0, width: 0.5, height: 1), CGRect(x: 0.5, y: 0, width: 0.5, height: 1)] }
        else if n == 3 { cases = [CGRect(x: 0, y: 0, width: 0.6, height: 1), CGRect(x: 0.6, y: 0, width: 0.4, height: 0.5), CGRect(x: 0.6, y: 0.5, width: 0.4, height: 0.5)] }
        else {
            let c = Int(ceil(sqrt(Double(n)))), r = Int(ceil(Double(n) / Double(c)))
            for k in 0..<n { let y = k / c, ligne = y == r - 1 ? n - c * (r - 1) : c, x = k - y * c
                cases.append(CGRect(x: CGFloat(x) / CGFloat(ligne), y: CGFloat(y) / CGFloat(r), width: 1 / CGFloat(ligne), height: 1 / CGFloat(r))) }
        }
        guard let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
        ctx.interpolationQuality = .high
        for (k, q) in cases.enumerated() {
            // repère CoreGraphics : l'origine est en bas, on retourne l'axe vertical
            let X = q.minX * S + G, W = q.width * S - 2 * G, H = q.height * S - 2 * G, Y = S - (q.minY * S + G) - H
            let i = im[k], iw = CGFloat(i.width), ih = CGFloat(i.height), s = max(W / iw, H / ih), dw = iw * s, dh = ih * s
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: CGRect(x: X, y: Y, width: W, height: H), cornerWidth: 24, cornerHeight: 24, transform: nil)); ctx.clip()
            ctx.draw(i, in: CGRect(x: X + (W - dw) / 2, y: Y + (H - dh) / 2, width: dw, height: dh))
            ctx.restoreGState()
        }
        guard let r = ctx.makeImage() else { return nil }
        return jpegData(NSImage(cgImage: r, size: NSSize(width: S, height: S)), max: S)
    }

    /// Données à jour : au retour dans l'app, et de temps en temps (les changements faits sur le site s'y voient).
    func rafraichir(apres secondes: TimeInterval = 20) {
        guard etat == .connecte, Date().timeIntervalSince(dernierChargement) > secondes,
              ProcessInfo.processInfo.environment["RR_DEMO"] == nil else { return }
        Task { await recharger(); try? await chargerProfil() }
    }
}

extension Appli {
    /// Carte avec ce qu'elle affiche déjà calculé : elle n'observe plus toute l'app, et n'est redessinée que si
    /// son article, son lot ou la composition d'un lot changent (pas à chaque petit changement ailleurs).
    func carte(_ a: Article, hauteurPhoto: CGFloat? = nil, compacte: Bool = false, dense: Bool = false, hauteur: CGFloat = 104) -> CarteArticle {
        let m = a.estLot ? membres(a) : []
        return CarteArticle(appli: self, d: DonneesCarte(article: a, choix: choix, curseur: curseur == a.id, lotsActifs: lotsActifs(a).map(\.titre),
                            nbMembres: m.count, sommeMembres: m.reduce(0) { $0 + ($1.valeur ?? 0) }, etat: etatCarte(a), hauteurPhoto: hauteurPhoto, compacte: compacte, dense: dense, hauteur: hauteur))
    }
    func ligne(_ a: Article) -> LigneArticle { LigneArticle(appli: self, d: DonneesCarte(article: a, choix: choix, curseur: curseur == a.id, etat: etatCarte(a))) }
    func etatCarte(_ a: Article) -> EtatCarte { EtatCarte(attente: enAttente(a), pause: enPause(a), brouillon: aPublier(a), morte: a.annonceMorte(self)) }
}

// MARK: Vues

struct Grille: View {
    @ObservedObject var appli: Appli
    let articles: [Article]; let titre: String; let filtre: String?
    #if os(iOS)
    private let colonnes = [GridItem(.adaptive(minimum: 160, maximum: 270), spacing: 12, alignment: .top)]
    private let marge: CGFloat = 16
    #else
    private let colonnes = [GridItem(.adaptive(minimum: 200, maximum: 270), spacing: 20, alignment: .top)]
    private let marge: CGFloat = 28
    #endif

    var body: some View {
        VStack(spacing: 0) {
            #if os(iOS)
            VStack(alignment: .leading, spacing: 10) {
                EnTete(titre: titre, sousTitre: articles.isEmpty ? "" : "\(articles.count) article\(articles.count > 1 ? "s" : "")") {
                    Button { appli.nouveauOuvert = true } label: { Label("Nouveau", systemImage: "camera") }.boutonVerre(principal: true)
                }
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { commandes }.padding(.horizontal, 16).padding(.vertical, 2) }
            }
            #else
            EnTete(titre: titre, sousTitre: articles.isEmpty ? "" : "\(articles.count) article\(articles.count > 1 ? "s" : "")") {
                commandes
                Button { appli.nouveauOuvert = true } label: { Label("Nouvel article", systemImage: "plus") }.boutonVerre(principal: true).keyboardShortcut("n").help("Nouvel article (⌘N)")
            }
            #endif
            #if os(macOS)
            GeometryReader { g in listeMac(g.size) }
                .overlay(alignment: .bottom) { if appli.choix != nil { BarreLot(appli: appli).padding(18).transition(.move(edge: .bottom).combined(with: .opacity)) } }
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appli.choix != nil)
            #else
            ScrollView {
                // Pile simple : la grille (ou la liste) en dessous est paresseuse, seules les cartes visibles sont construites.
                VStack(alignment: .leading, spacing: 26) {
                    if appli.choix == nil, filtre == nil || filtre == "en_vente" { AccueilTableau(appli: appli); IdeesLots(appli: appli) }
                    if articles.isEmpty && appli.articles.isEmpty && appli.actualise > 0 {
                        EcranChargement(texte: "Chargement de **tes articles**…").frame(maxWidth: .infinity).padding(.top, 60)
                    } else if articles.isEmpty {
                        vide
                    } else {
                        // Une seule grille (ou une seule liste) paresseuse, les groupes en sections : avant, chaque groupe avait
                        // sa propre grille paresseuse DANS une pile paresseuse, et la hauteur estimée des groupes faisait sauter
                        // le défilement (la page repartait en arrière en faisant défiler).
                        let gs = appli.grouper(articles)
                        if appli.affichage == "liste" {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(gs) { g in
                                    Section { ForEach(g.articles) { a in appli.ligne(a).equatable() } }
                                    header: { enteteGroupe(g) }
                                }
                            }
                        } else {
                            LazyVGrid(columns: colonnes, alignment: .leading, spacing: 22) {
                                ForEach(gs) { g in
                                    Section { ForEach(g.articles) { a in carte(a) } }
                                    header: { enteteGroupe(g) }
                                }
                            }
                        }
                    }
                }.padding(.horizontal, marge).padding(.top, 14).padding(.bottom, appli.choix != nil ? 110 : 28)
            }
            .overlay(alignment: .bottom) { if appli.choix != nil { BarreLot(appli: appli).padding(18).transition(.move(edge: .bottom).combined(with: .opacity)) } }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appli.choix != nil)
            #endif
        }
        .onAppear { appli.majIdees() }
        .onChange(of: appli.articles) { _ in appli.majIdees() }
    }

    private var vide: some View {
        VStack(spacing: 12) {
            Image(systemName: "shippingbox").font(.system(size: 44, weight: .light)).foregroundStyle(Color.rrIcone)
            Text(appli.articles.isEmpty ? "Aucun article pour l'instant" : "Aucun article dans cette catégorie").font(.title3.weight(.semibold))
            if appli.articles.isEmpty {
                Text("Prends ton premier article **en photo** : l'annonce **se remplit toute seule**.").foregroundStyle(Color.rrDoux)
                Button { appli.nouveauOuvert = true } label: { Label("Nouvel article", systemImage: "plus") }.boutonVerre(principal: true).controlSize(.large)
            }
        }.frame(maxWidth: .infinity).padding(.top, 80)
    }

    #if os(macOS)
    /// Mac : la présentation s'adapte à la fenêtre pour tout montrer d'un coup (Presentation) ; elle ne défile
    /// que si même les cartes compactes ne tiennent pas.
    @ViewBuilder private func listeMac(_ t: CGSize) -> some View {
        if articles.isEmpty && appli.articles.isEmpty && appli.actualise > 0 {
            EcranChargement(texte: "Chargement de **tes articles**…").frame(maxWidth: .infinity).padding(.top, 60)
        } else if articles.isEmpty { let _ = appli.noterRangees([], 1); vide }
        else {
            let gs = appli.grouper(articles), enTetes = !appli.groupe.isEmpty
            let haut: CGFloat = 8, bas: CGFloat = appli.choix != nil ? 110 : 22
            let texte: CGFloat = 126
            let p = Presentation.choisir(gs.map(\.articles.count), enTetes: enTetes, t.width - 2 * marge, t.height - haut - bas, texte: texte)
            let _ = appli.noterRangees(gs.map(\.articles), appli.affichage == "liste" ? 1 : p.colonnes)
            ScrollViewReader { defile in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: appli.affichage == "liste" ? 8 : p.ecartRangees) {
                    ForEach(gs) { g in
                        Section {
                            if appli.affichage == "liste" {
                                ForEach(g.articles) { a in appli.ligne(a).equatable() }
                            } else { RangeesArticles(appli: appli, articles: g.articles, curseur: appli.curseur, presentation: p) }
                        } header: { enteteGroupe(g) }
                    }
                }
                // Tuiles ou liste : on repart de zéro. Une rangée et une ligne portent le même identifiant (celui du premier
                // article), et des tuiles restaient au milieu de la liste.
                .id(appli.affichage)
                .padding(.horizontal, marge).padding(.top, haut).padding(.bottom, bas)
            }.fonduHaut()
            // L'article choisi avec les flèches reste à l'écran (une rangée porte l'identifiant de sa première carte).
            .onChange(of: appli.curseur) { c in
                guard let c, let r = appli.rangees.first(where: { $0.contains(c) })?.first else { return }
                withAnimation(.easeOut(duration: 0.15)) { defile.scrollTo(r) }
            }
            .onAppear { if let c = appli.curseur, let r = appli.rangees.first(where: { $0.contains(c) })?.first { defile.scrollTo(r, anchor: .center) } }
            }
        }
    }
    #endif

    /// Trier, Grouper, la présentation, Composer un lot (en-tête du Mac, bande qui défile sur iPhone), et Actualiser sur iPhone.
    @ViewBuilder private var commandes: some View {
        #if os(macOS)
        // Mac : trier et grouper dans un seul menu.
        Menu {
            Picker("Trier", selection: $appli.tri) { ForEach(Appli.tris, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.inline)
            Picker("Grouper", selection: $appli.groupe) { ForEach(Appli.groupements, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.inline)
        } label: { Text("Trier") }
        .menuStyle(.button).buttonStyle(BoutonDiscret()).fixedSize().help("Trier ou grouper les articles (⌥⌘T : tri suivant)")
        #else
        Menu {
            Picker("Trier", selection: $appli.tri) {
                ForEach(Appli.tris, id: \.0) { Text($0.1).tag($0.0) }
            }.pickerStyle(.inline)
        } label: { Label("Trier", systemImage: "arrow.up.arrow.down") }
        .menuStyle(.button).buttonStyle(BoutonDiscret()).fixedSize().help("Trier les articles (⌥⌘T : tri suivant)")
        Menu {
            Picker("Grouper", selection: $appli.groupe) {
                ForEach(Appli.groupements, id: \.0) { Text($0.1).tag($0.0) }
            }.pickerStyle(.inline)
        } label: { Label(appli.groupe.isEmpty ? "Grouper" : "Groupés", systemImage: "square.stack.3d.up") }
        .menuStyle(.button).buttonStyle(BoutonDiscret()).fixedSize().help("Grouper les articles par support, catégorie, statut ou rareté")
        #endif
        Pastilles($appli.affichage, symboles: [("tuiles", "square.grid.2x2", "En tuiles"), ("liste", "list.bullet", "En liste")])
        #if os(macOS)
        Button { appli.commencerChoix() } label: { Text("Composer un lot") }.boutonVerre().disabled(appli.choix != nil).help("Composer un lot (⌘L)")
        #else
        if !(filtre == nil || filtre == "en_vente") || appli.articles.filter({ appli.libre($0) && $0.statut != "retire" }).count < 2 {
            Button { appli.commencerChoix() } label: { Label("Composer un lot", systemImage: "shippingbox") }.boutonVerre().disabled(appli.choix != nil)
        }
        #endif
        #if os(iOS)
        // Sur Mac, le ↻ de la barre de la fenêtre (⌘R) fait déjà tout actualiser et tourne pendant l'actualisation :
        // pas de second bouton ici. Sur iPhone, il n'y a pas cette barre, on le garde.
        Button { Task { await appli.toutActualiser() } } label: { BoutonActualiser(actif: appli.actualise > 0 || appli.releveEnCours) }
            .boutonVerre().help(appli.actualise > 0 ? "Actualisation en cours…" : appli.releveEnCours ? "Relecture de tes annonces Le Bon Coin et eBay…" : "Tout actualiser : articles, vues, favoris, prix, statuts et messages (⌘R)")
        #endif
    }

    private func carte(_ a: Article) -> some View { appli.carte(a).equatable() }
    @ViewBuilder private func enteteGroupe(_ g: GroupeArticles) -> some View {
        if !g.nom.isEmpty {
            let tot = g.articles.reduce(0) { $0 + ($1.prixAffiche ?? 0) }
            HStack(alignment: .center, spacing: 10) {
                // Groupé par statut : l'icône et la couleur du statut, comme dans le menu de statut.
                if appli.groupe == "statut", let st = Appli.groupesStatut.first(where: { $0.value == g.nom })?.key {
                    let c = Libelles.couleursStatut(st)
                    Image(systemName: Libelles.symboleStatut(st)).font(.system(size: 13, weight: .bold)).foregroundStyle(c.texte)
                        .frame(width: 28, height: 28).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(c.fond))
                }
                Text(g.nom).font(.system(size: 19, weight: .bold))
                (Text("\(g.articles.count) article\(g.articles.count > 1 ? "s" : "")") + Text(tot > 0 ? " · " : "") + Text(tot > 0 ? Libelles.prix(tot) : "").bold())
                    .font(.callout).foregroundStyle(Color.rrDoux)
                    
                Spacer(minLength: 0)
            }
            .padding(.top, 14).padding(.bottom, 2)
        }
    }
}

/// Où en est l'annonce d'un article, pour ses pastilles.
struct EtatCarte: Equatable { var attente = false, pause = false, brouillon = false, morte = false }

/// Tout ce qu'une carte ou une ligne affiche. Identique d'une fois à l'autre : elle n'est pas redessinée.
struct DonneesCarte: Equatable, @unchecked Sendable {
    let article: Article
    let choix: [String]?
    var curseur = false            // choisie avec les flèches du clavier
    var lotsActifs: [String] = []  // titres des lots où l'article est proposé
    var nbMembres = 0
    var sommeMembres = 0.0
    var etat = EtatCarte()
    /// Mac : hauteur de la photo calculée pour que tout tienne à l'écran (nil : photo carrée).
    var hauteurPhoto: CGFloat? = nil
    /// Carte compacte : petite photo à gauche, texte à droite (accueil et longues listes du Mac).
    var compacte = false
    /// Carte compacte plus basse, pour les très longues listes : titre, prix et statut.
    var dense = false
    var hauteur: CGFloat = 104     // carte compacte ou basse
}

/// Carte d'un article ou d'un lot, comme sur le site.
struct CarteArticle: View, Equatable {
    let appli: Appli   // pour les actions seulement : la carte n'observe pas l'app (voir Appli.carte)
    let d: DonneesCarte
    nonisolated static func == (a: CarteArticle, b: CarteArticle) -> Bool { a.d == b.d }
    @State private var survol = false
    @Environment(\.accessibilityReduceMotion) private var sansMouvement
    private static let forme = RoundedRectangle(cornerRadius: 24, style: .continuous)

    private var article: Article { d.article }
    private var choix: [String]? { d.choix }
    private var curseur: Bool { d.curseur }
    private var lotsActifs: [String] { d.lotsActifs }
    private var nbMembres: Int { d.nbMembres }
    private var sommeMembres: Double { d.sommeMembres }
    private var hauteurPhoto: CGFloat? { d.hauteurPhoto }
    private var compacte: Bool { d.compacte }
    private var dense: Bool { d.dense }
    private var choisi: Bool { choix?.contains(article.id) ?? false }
    private var grise: Bool { choix != nil && !appli.libre(article) }

    var body: some View {
        Group {
            if dense { corpsDense } else if compacte { corpsCompact } else { VStack(alignment: .leading, spacing: 0) { image; texte } }
        }
        .frame(maxHeight: hauteurPhoto == nil || compacte ? nil : .infinity, alignment: .top)   // toutes les cartes d'une rangée à la même hauteur
        .background(Color.rrCarte)
        .clipShape(Self.forme)
        // Pas de contour au repos : l'ombre suffit en clair, un fil discret détache la carte en sombre.
        .overlay(Self.forme.strokeBorder(curseur || choisi ? Color.rrAccent : Color.rrFil, lineWidth: curseur ? 3 : choisi ? 2 : 1))
        .background(pile)
        // Ombres portées par de simples formes derrière la carte : bien moins coûteuses pendant le défilement qu'une ombre
        // calculée sur la photo et les textes. La seconde n'existe qu'au survol.
        .background { if survol && !grise { Self.forme.fill(Color.rrCarte).shadow(color: Color.rrOmbre.opacity(0.16), radius: 18, y: 10).transition(.opacity) } }
        .background(Self.forme.fill(Color.rrCarte).shadow(color: Color.rrOmbre.opacity(0.07), radius: 7, y: 2))
        .offset(y: survol && !grise && !sansMouvement ? -4 : 0)   // la carte se soulève au survol
        .opacity(grise ? 0.45 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: survol)
        .contentShape(Self.forme)
        .survolPose($survol)
        .onTapGesture {
            if choix != nil { if !article.estLot { appli.basculerChoix(article) } }
            else { appli.selection = article.id }
        }
        .contextMenu {
            Button("Ouvrir la fiche") { appli.selection = article.id }
            Menu("Statut") { ForEach(Libelles.ordreStatuts, id: \.self) { s in Button(Libelles.statut(s)) { Task { await appli.changerStatut(article, s) } }.disabled(s == article.statut) } }
            if !article.estLot, !article.publiee { Button("Déposer sur Le Bon Coin") { Task { await appli.republier(article) } }.disabled(!["en_vente", "retire"].contains(article.statut)) }
            if article.publiee { Button("Voir l'annonce Le Bon Coin") { appli.fenetre?.voirAnnonce(article) } }
            if let u = URL(string: article.annonceEbay), !article.annonceEbay.isEmpty { Button("Voir l'annonce eBay") { NSWorkspace.shared.open(u) } }
        }
        .help([article.titre, dense ? sousTitre : "", lotsActifs.isEmpty ? "" : "Aussi dans " + lotsActifs.map { "« \($0) »" }.joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    /// Un lot : des cartes empilées derrière.
    @ViewBuilder private var pile: some View {
        if article.estLot {
            ZStack {
                Self.forme.fill(Color.rrCarte).overlay(Self.forme.strokeBorder(Color.rrTrait)).offset(x: 9, y: 9)
                Self.forme.fill(Color.rrCarte).overlay(Self.forme.strokeBorder(Color.rrTrait)).offset(x: 4.5, y: 4.5)
            }
        }
    }

    /// La photo des cartes compactes : toute la hauteur de la carte, arrondis concentriques.
    private var photoGauche: some View {
        Vignette(article: article, taille: .mini).scaleEffect(survol && !grise && !sansMouvement ? 1.05 : 1)
            .frame(width: d.hauteur - 12, height: d.hauteur - 12)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var corpsDense: some View {
        HStack(spacing: 11) {
            photoGauche
                .overlay(alignment: .topTrailing) { PastilleMessages(m: appli.messagerie, id: article.id).scaleEffect(0.85).padding(4) }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(article.titre).font(.system(size: 13, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if choix != nil, !article.estLot {
                        Image(systemName: choisi ? "checkmark.circle.fill" : "circle").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.rrIcone)
                    } else if article.estLot { Image(systemName: "shippingbox").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.rrIcone).accessibilityLabel("Lot de \(nbMembres)") }
                }
                HStack(spacing: 6) {
                    PrixEnPlace(appli: appli, article: article, actif: choix == nil, curseur: curseur, taille: 15)
                    Spacer(minLength: 4)
                    if choix == nil { BoutonStatut(appli: appli, article: article, etat: d.etat) }
                }
            }
        }
        .padding(.leading, 6).padding(.trailing, 12).frame(height: d.hauteur)
    }

    private var corpsCompact: some View {
        HStack(spacing: 14) {
            photoGauche
                .overlay(alignment: .bottomLeading) { Sites(article: article, appli: appli, morte: d.etat.morte).scaleEffect(0.82, anchor: .bottomLeading).padding(5) }
                .overlay(alignment: .topTrailing) { PastilleMessages(m: appli.messagerie, id: article.id).scaleEffect(0.9, anchor: .topTrailing).padding(6) }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 6) {
                    Text(article.titre).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if choix != nil, !article.estLot {
                        Image(systemName: choisi ? "checkmark.circle.fill" : "circle").font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.rrIcone)
                    }
                }
                HStack(spacing: 8) {
                    Text(sousTitre.isEmpty ? " " : sousTitre).font(.caption).foregroundStyle(Color.rrDoux).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    StatsCarte(article: article).lineLimit(1).fixedSize()
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    PrixEnPlace(appli: appli, article: article, actif: choix == nil, curseur: curseur, taille: 17)
                    Spacer(minLength: 4)
                    if choix == nil { BoutonStatut(appli: appli, article: article, etat: d.etat) }
                }
            }.padding(.vertical, 12)
        }
        .padding(.leading, 6).padding(.trailing, 14).frame(height: d.hauteur)
    }

    @ViewBuilder private var cadrePhoto: some View {
        if let h = hauteurPhoto { Color.clear.frame(maxWidth: .infinity).frame(height: h) }
        else { Color.clear.aspectRatio(1, contentMode: .fit) }
    }
    private var image: some View {
        // La photo est posée dans la carte avec un fin liseré, arrondis concentriques ; elle s'approche un peu au survol.
        cadrePhoto
            .overlay {
                Vignette(article: article, taille: (hauteurPhoto ?? 320) <= 280 ? .vignette : .carte)
                    .scaleEffect(survol && !grise && !sansMouvement ? 1.04 : 1)
                    .overlay { if choisi { Color.rrAccent.opacity(0.12) } }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding([.horizontal, .top], 6)
            }
            .overlay(alignment: .topLeading) { etiquetteHaut.padding(14) }
            .overlay(alignment: .topTrailing) { coinHaut.padding(14) }
            .overlay(alignment: .bottomLeading) { Sites(article: article, appli: appli, morte: d.etat.morte).padding(.horizontal, 14).padding(.vertical, 8) }
            .overlay(alignment: .bottomTrailing) { PastilleMessages(m: appli.messagerie, id: article.id).padding(.horizontal, 14).padding(.vertical, 8) }
            .overlay(alignment: .bottomTrailing) { BadgeRarete(article: article).padding(.horizontal, 14).padding(.vertical, 8) }
    }

    @ViewBuilder private var etiquetteHaut: some View {
        if article.estLot {
            Etiquette(texte: "Lot de \(nbMembres)", symbole: "shippingbox", fond: .rrCarte, texteCouleur: .rrTexteFort)
        }
    }
    @ViewBuilder private var coinHaut: some View {
        if choix != nil, !article.estLot {
            Image(systemName: choisi ? "checkmark.circle.fill" : "circle").font(.system(size: 24, weight: .semibold))
                .foregroundStyle(choisi ? Color.rrAccent : Color.white).shadow(radius: 3)
        } else if article.estLot, !article.vendu, article.alerteVendus > 0 {
            Etiquette(texte: "\(article.alerteVendus) vendu\(article.alerteVendus > 1 ? "s" : "") à part", symbole: nil, fond: .rrAccentFond, texteCouleur: .white)
        }
    }

    private var sousTitre: String {
        if article.estLot {
            let n = nbMembres
            let th = !article.themeNom.isEmpty && article.themeType != "support" && article.themeType != "petits prix" ? article.themeNom : ""
            return ["\(n) article\(n > 1 ? "s" : "")", article.plateforme, th].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return article.ligne
    }

    private var texte: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(article.titre).font(.system(size: 14, weight: .bold)).lineLimit(2, reservesSpace: true)
            // Une seule ligne (sous-titre, puis vues et favoris à droite) : toutes les cartes gardent la même mise en page.
            HStack(spacing: 8) {
                if let c = colis {   // vendu : où en est le colis compte plus que la console
                    Label(c, systemImage: article.livreLe.isEmpty ? "shippingbox" : "checkmark.circle").font(.caption.weight(.medium))
                        .foregroundStyle(article.livreLe.isEmpty ? Color.rrDoux : Libelles.couleursStatut("recu").texte).lineLimit(1)
                } else {
                    Text(sousTitre.isEmpty ? " " : sousTitre).font(.caption).foregroundStyle(Color.rrDoux).lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 0)
                if !article.vendu { StatsCarte(article: article).lineLimit(1).fixedSize() }
            }
            HStack(alignment: .center, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    PrixEnPlace(appli: appli, article: article, actif: choix == nil, curseur: curseur)
                    if article.estLot, !article.vendu, let px = article.prixAffiche {
                        let som = sommeMembres
                        // Prix barré : seulement s'il tient sans repousser la pastille de statut.
                        if som > px { Text(Libelles.prix(som.rounded())).font(.caption).strikethrough().foregroundStyle(Color.rrDoux).lineLimit(1).layoutPriority(-1) }
                    }
                }
                Spacer(minLength: 4)
                if choix == nil { BoutonStatut(appli: appli, article: article, etat: d.etat) }
            }
        }.padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 14)
    }

    private var colis: String? {
        guard article.vendu, article.remise != "main_propre", !(article.suivi.isEmpty && article.livreLe.isEmpty) else { return nil }
        let noms = ["colissimo": "Colissimo", "mondial_relay": "Mondial Relay", "relais_colis": "Relais Colis", "chronopost": "Chronopost", "dpd": "DPD", "ups": "UPS", "gls": "GLS", "lettre_suivie": "Lettre suivie"]
        let t = !article.livreLe.isEmpty ? "Livré le " + dateCourte(article.livreLe) : !article.suiviLibelle.isEmpty ? "En route" : article.statut == "envoye" ? "Suivi en cours" : "Numéro noté"
        return [noms[article.transporteur] ?? "", t].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Un article en liste : petite photo, titre, support, rareté, vues, prix et statut sur une seule ligne.
struct LigneArticle: View, Equatable {
    let appli: Appli   // pour les actions seulement : la ligne n'observe pas l'app
    let d: DonneesCarte
    nonisolated static func == (a: LigneArticle, b: LigneArticle) -> Bool { a.d == b.d }
    @State private var survol = false
    private var article: Article { d.article }
    private var choix: [String]? { d.choix }
    private var curseur: Bool { d.curseur }
    private var choisi: Bool { choix?.contains(article.id) ?? false }
    private var grise: Bool { choix != nil && !appli.libre(article) }

    var body: some View {
        HStack(spacing: 14) {
            if choix != nil, !article.estLot {
                Image(systemName: choisi ? "checkmark.circle.fill" : "circle").font(.system(size: 20, weight: .semibold)).foregroundStyle(choisi ? Color.rrAccent : Color.rrDoux)
            }
            Color.clear.frame(width: 60, height: 60).overlay { Vignette(article: article, taille: .mini) }
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.rrTrait, lineWidth: 1))
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(article.titre).font(.system(size: 14.5, weight: .bold)).lineLimit(1)
                    if article.estLot { PastilleLot(n: article.membres?.count ?? 0) }
                    PastilleMessages(m: appli.messagerie, id: article.id)
                }
                HStack(spacing: 8) {
                    Text(article.estLot ? "\((article.membres?.count ?? 0)) articles" + (article.plateforme.isEmpty ? "" : " · " + article.plateforme) : article.ligne)
                        .font(.caption).foregroundStyle(Color.rrDoux).lineLimit(1)
                    StatsCarte(article: article).lineLimit(1).fixedSize()
                }
            }
            Spacer(minLength: 8)
            BadgeRarete(article: article)
            PrixEnPlace(appli: appli, article: article, actif: choix == nil, curseur: curseur).frame(minWidth: 70, alignment: .trailing)
            if choix == nil { BoutonStatut(appli: appli, article: article, etat: d.etat).frame(minWidth: 120, alignment: .trailing) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        // Ligne blanche posée sur la page, ombre douce fixe (rien à recalculer pendant le défilement), contour bleu au survol.
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.rrCarte)
            .shadow(color: Color.rrOmbre.opacity(0.07), radius: 8, y: 3))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(choisi || curseur ? Color.rrAccent : Color.rrFil, lineWidth: curseur ? 3 : choisi ? 2 : 1))
        .background { if survol && !grise { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.rrCarte)
            .shadow(color: Color.rrOmbre.opacity(0.13), radius: 12, y: 6).transition(.opacity) } }
        .offset(y: survol && !grise ? -2 : 0)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: survol)
        .opacity(grise ? 0.45 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .survolPose($survol)
        .onTapGesture {
            if choix != nil { if !article.estLot { appli.basculerChoix(article) } }
            else { appli.selection = article.id }
        }
        .contextMenu {
            Button("Ouvrir la fiche") { appli.selection = article.id }
            Menu("Statut") { ForEach(Libelles.ordreStatuts, id: \.self) { s in Button(Libelles.statut(s)) { Task { await appli.changerStatut(article, s) } }.disabled(s == article.statut) } }
            if !article.estLot, !article.publiee { Button("Déposer sur Le Bon Coin") { Task { await appli.republier(article) } }.disabled(!["en_vente", "retire"].contains(article.statut)) }
            if article.publiee { Button("Voir l'annonce Le Bon Coin") { appli.fenetre?.voirAnnonce(article) } }
            if let u = URL(string: article.annonceEbay), !article.annonceEbay.isEmpty { Button("Voir l'annonce eBay") { NSWorkspace.shared.open(u) } }
        }
        .help(article.titre)
    }
}

/// Prix d'un article dans « Mes articles » : un double-clic le rend modifiable sur place.
/// Entrée enregistre, Échap annule, cliquer ailleurs enregistre aussi. Un champ vide retire le prix (tiret).
/// Un simple clic continue d'ouvrir la fiche (le geste de la ligne prend la main quand le double-clic n'a pas lieu).
struct PrixEnPlace: View {
    let appli: Appli
    let article: Article
    let actif: Bool
    var curseur = false   // article choisi avec les flèches : lui seul écoute le clavier
    var taille: CGFloat = 20
    @State private var edition = false
    @State private var texte = ""
    @State private var provisoire: Double?? = nil   // nouveau prix montré pendant l'enregistrement
    @FocusState private var focus: Bool

    private var police: Font { .system(size: taille, weight: .bold).monospacedDigit() }

    var body: some View {
        if edition {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                TextField("Prix", text: $texte)
                    .textFieldStyle(.plain).font(police).foregroundStyle(Color.rrTexteFort)
                    .multilineTextAlignment(.trailing)
                    .frame(width: max(40, CGFloat(texte.count + 1) * 12.5))
                    .focused($focus)
                    .onSubmit { valider() }
                    .onExitCommand { edition = false }
                Text("€").font(police).foregroundStyle(Color.rrTexteFort)
            }
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.rrCarte))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.rrAccent, lineWidth: 2))
            .fixedSize()
            .onAppear { DispatchQueue.main.async { focus = true } }
            .onChange(of: focus) { f in if !f && edition { valider() } }
            .help("Entrée pour enregistrer, Échap pour annuler")
        } else if actif {
            affiche
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { commencer() }
                .background { if curseur { Color.clear.onReceive(appli.commandes) { c in if c == .ecrire(.prix), appli.selection == nil, appli.curseur == article.id { commencer() } } } }
                .help("Double-clic pour modifier le prix (au clavier : flèches puis ⇧⌘M)")
        } else {
            affiche
        }
    }

    private var affiche: some View {
        let px = provisoire ?? article.prixAffiche
        return Text(Libelles.prix(px)).font(police).lineLimit(1).fixedSize()
            .onChange(of: article.prixAffiche) { _ in provisoire = nil }
    }

    private func commencer() {
        let v = article.prixAffiche
        texte = v.map { $0.rounded() == $0 ? String(Int($0)) : String(format: "%.2f", $0).replacingOccurrences(of: ".", with: ",") } ?? ""
        edition = true
    }

    private func valider() {
        guard edition else { return }
        let t = texte.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: "€", with: "").replacingOccurrences(of: ",", with: ".")
        var v: Double? = nil
        if !t.isEmpty {
            guard let d = Double(t), d.isFinite, d >= 0, d < 1_000_000 else {
                NSSound.beep(); appli.message = "Indique un prix en euros, par exemple 25."
                DispatchQueue.main.async { focus = true }
                return
            }
            v = (d * 100).rounded() / 100
        }
        edition = false
        guard v != article.prixAffiche else { return }
        provisoire = .some(v)
        let a = article
        Task { await appli.changerPrix(a, v); provisoire = nil }
    }
}

/// « Lot de 5 » : petite pastille, à côté du titre en liste.
struct PastilleLot: View {
    let n: Int
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "shippingbox.fill").font(.system(size: 9, weight: .bold))
            Text("Lot de \(n)").font(.system(size: 11, weight: .bold))
        }
        .foregroundStyle(Teinte.orange.vif).padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(Teinte.orange.pastel))
    }
}

/// Petite étiquette sur la photo (lot, vendu, envoyé…).
struct Etiquette: View {
    let texte: String; let symbole: String?; let fond: Color; let texteCouleur: Color
    var body: some View {
        HStack(spacing: 5) {
            if let s = symbole { Image(systemName: s).font(.system(size: 10, weight: .bold)) }
            Text(texte).font(.system(size: 11.5, weight: .bold))
        }
        .foregroundStyle(texteCouleur)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(fond).shadow(color: Color.rrOmbre.opacity(0.2), radius: 4, y: 2))
    }
}

/// Pastilles « LBC » et « eBay » : l'annonce est en ligne sur ces sites (clic : l'annonce).
struct Sites: View {
    let article: Article; let appli: Appli; let morte: Bool
    var body: some View {
        HStack(spacing: 4) {
            if morte {
                Button { appli.selection = article.id } label: {
                    HStack(spacing: 3) { Image(systemName: "xmark").font(.system(size: 8, weight: .black)); Text("LBC").strikethrough() }
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(Color.rrDanger)
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(Color.rrCarte, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.rrDanger, lineWidth: 1.5))
                }.auClavier().buttonStyle(.plain).help("Annonce désactivée sur Le Bon Coin : ouvre la fiche pour la redéposer")
            } else if !article.annonce.isEmpty {
                pastille(.lbc) { appli.fenetre?.voirAnnonce(article) }.help("Voir l'annonce sur Le Bon Coin")
            }
            if let u = URL(string: article.annonceEbay), !article.annonceEbay.isEmpty {
                pastille(.ebay) { NSWorkspace.shared.open(u) }.help("Voir l'annonce sur eBay")
            }
        }
    }
    private func pastille(_ p: Plateforme, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { PastillePlateforme(p: p, contour: true) }.auClavier().buttonStyle(.plain)
    }
}

/// Rareté du jeu : seulement « Rare » et « Très rare », le reste n'aide pas à vendre.
struct BadgeRarete: View {
    let article: Article
    var body: some View {
        let n = article.rangRarete
        if n >= 3, let nom = Libelles.rarete[article.rareteJeu] {
            HStack(spacing: 3) {
                Image(systemName: n == 4 ? "diamond.fill" : "diamond").font(.system(size: 8, weight: .bold))
                Text(nom).font(.system(size: 11, weight: .bold)).lineLimit(1)
            }
            .fixedSize().foregroundStyle(Color.rrTexteFort)
            .padding(.horizontal, 8).frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Teinte.jaune.pastel))
            .help("Rareté : " + nom)
        }
    }
}

/// Pastille de statut d'une carte : un clic ouvre le parcours de vente, le choix est enregistré tout de suite.
/// En vente et tout va bien : un simple point vert, le mot n'est écrit que si quelque chose change.
struct BoutonStatut: View {
    let appli: Appli
    let article: Article, etat: EtatCarte
    var body: some View {
        PastilleStatut(statut: article.statut, attente: etat.attente, pause: etat.pause, brouillon: etat.brouillon, titre: article.titre) { s in
            Task { await appli.changerStatut(article, s) }
        }
    }
}

/// Le statut dans une pastille : un clic ouvre les autres. Sur les cartes, un simple point vert quand tout va bien ; sur la fiche, toujours le nom.
struct PastilleStatut: View {
    let statut: String, attente: Bool, pause: Bool, brouillon: Bool, titre: String
    var grande = false
    let choisir: (String) -> Void
    @State private var ouvert = false
    var body: some View {
        let pause = pause && statut == "en_vente" && !attente
        let c = attente || pause || brouillon ? (fond: Teinte.jaune.pastel, texte: Teinte.jaune.vif) : Libelles.couleursStatut(statut)
        let calme = statut == "en_vente" && !attente && !pause && !brouillon, t: CGFloat = grande ? 13 : 11
        Button { ouvert.toggle() } label: {
            HStack(spacing: grande ? 6 : 4) {
                if attente { Image(systemName: "hourglass").font(.system(size: t - 2, weight: .bold)) }
                else if pause { Image(systemName: "pause.fill").font(.system(size: t - 2, weight: .bold)) }
                else if brouillon { Image(systemName: "paperplane").font(.system(size: t - 2, weight: .bold)) }
                else if statut == "en_vente" { Circle().fill(Teinte.vert.vif).frame(width: 7, height: 7) }
                else { Image(systemName: Libelles.symboleStatut(statut)).font(.system(size: t - 2, weight: .bold)) }
                if grande || !calme { Text(attente ? "En validation" : pause ? "En pause" : brouillon ? "À publier" : Libelles.statut(statut)).font(.system(size: t, weight: .bold)).lineLimit(1) }
                Image(systemName: "chevron.down").font(.system(size: t - 3, weight: .bold))
            }
            .fixedSize()   // la pastille reste sur une ligne, quelle que soit la largeur de la carte
            .foregroundStyle(c.texte).padding(.horizontal, grande ? 12 : 9).padding(.vertical, grande ? 7 : 5)
            .background(c.fond, in: Capsule()).contentShape(Capsule())
        }
        .auClavier().buttonStyle(.plain).help(attente ? "Déposée : Le Bon Coin ne l'a pas encore validée, elle n'est pas encore en ligne"
                       : pause ? "En pause sur Le Bon Coin : les acheteurs ne la voient plus" : brouillon ? "Pas encore publié : dépose-le sur Le Bon Coin pour le mettre en vente"  : calme ? "En vente : clique pour changer le statut" : "Changer le statut")
        // La bulle n'existe qu'une fois demandée : une par carte, préparée d'avance, pesait sur chaque changement de page.
        .background { if ouvert { Color.clear.popover(isPresented: $ouvert, arrowEdge: .bottom) { choixStatut } } }
    }
    private var choixStatut: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text("Statut de **\(titre)**").font(.caption).foregroundStyle(Color.rrDoux).lineLimit(1).padding(.horizontal, 10).padding(.bottom, 4)
                ForEach(Libelles.ordreStatuts, id: \.self) { s in
                    let cs = Libelles.couleursStatut(s)
                    Button { ouvert = false; choisir(s) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: Libelles.symboleStatut(s)).font(.system(size: 12, weight: .bold)).foregroundStyle(cs.texte)
                                .frame(width: 28, height: 28).background(cs.fond, in: RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(Libelles.statut(s)).font(.callout.weight(.semibold))
                                Text(Libelles.aideStatut(s)).font(.caption).foregroundStyle(Color.rrDoux)
                            }
                            Spacer(minLength: 10)
                            if s == statut { Image(systemName: "checkmark").font(.callout.weight(.bold)).foregroundStyle(Color.rrIcone) }
                        }.padding(.horizontal, 8).padding(.vertical, 5).contentShape(Rectangle())
                    }.auClavier().buttonStyle(.plain)
                }
            }.padding(10).frame(width: 330)
    }
}

/// « Ça se vendrait mieux ensemble » : idées de lots à thème.
struct IdeesLots: View {
    @ObservedObject var appli: Appli
    var body: some View {
        let libres = appli.articles.filter { appli.libre($0) && $0.statut != "retire" }
        if libres.count >= 2 {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("LOTS À THÈME", systemImage: "sparkles").font(.system(size: 10.5, weight: .bold)).tracking(1).foregroundStyle(Color.rrAccent)
                        Text("Ça se vendrait **mieux ensemble**").font(.system(size: 22, weight: .bold))
                    }
                    Spacer()
                    Button { Task { await appli.chargerIdees(ia: true) } } label: { Label(appli.ideesIA ? "Idées de l'IA ajoutées" : "Plus d'idées avec l'IA", systemImage: "sparkles") }
                        .boutonVerre().disabled(appli.ideesIA || appli.ideesCharge)
                    Button { appli.commencerChoix() } label: { Label("Composer un lot", systemImage: "shippingbox") }.boutonVerre()
                }
                let l = appli.ideesAffichees
                if l.isEmpty {
                    if appli.ideesCharge { ProgressView().controlSize(.small).padding(.vertical, 20) }
                    else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Pas encore d'idée de lot").font(.callout.weight(.bold))
                            Text("Quand tu auras plusieurs jeux d'une **même série**, d'un **même studio** ou à **petit prix**, je te proposerai de les réunir. Tu peux aussi **composer ton lot** toi-même.")
                                .font(.callout).foregroundStyle(Color.rrDoux).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14).frame(maxWidth: 360, alignment: .leading)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(Teinte.orange.vif.opacity(0.5)))
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 16) { ForEach(l) { x in CarteIdee(appli: appli, idee: x) } }.padding(.vertical, 10).padding(.horizontal, 4)
                    }
                }
            }
        }
    }
}

struct CarteIdee: View {
    @ObservedObject var appli: Appli
    let idee: IdeeLot
    @State private var enCours = false
    var body: some View {
        let m = idee.articles.compactMap(appli.parId)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ZStack {
                    ForEach(Array(m.prefix(3).enumerated()), id: \.offset) { i, a in
                        Vignette(article: a, taille: .mini).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.rrCarte, lineWidth: 2))
                            .rotationEffect(.degrees(Double(i - 1) * 7)).offset(x: CGFloat(i) * 14)
                    }
                }.frame(width: 76, height: 50, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text((idee.complet ? "Série complète" : Libelles.typesTheme[idee.type] ?? "Thème").uppercased())
                        .font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(Color.rrAccent)
                    Text(idee.theme).font(.system(size: 15, weight: .bold)).lineLimit(1)
                }
            }
            Text(m.map(\.titre).joined(separator: ", ")).font(.caption).foregroundStyle(Color.rrDoux).lineLimit(2)
            if !idee.raison.isEmpty { Text(idee.raison).font(.caption).lineLimit(2) }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let c = idee.conseille {
                    Text(Libelles.prix(c)).font(.system(size: 20, weight: .bold))
                    if let s = idee.somme, c < s.rounded() { Text(Libelles.prix(s.rounded()) + " à l'unité").font(.caption).strikethrough().foregroundStyle(Color.rrDoux) }
                    if let a = idee.ajust { let p = Int((a * 100).rounded()); Text(p > 0 ? "+\(p) %" : "−\(-p) %").font(.caption.weight(.bold)).foregroundStyle(p > 0 ? Teinte.vert.vif : Color.rrDoux) }
                } else { Text("Ajoute **un prix** à ces articles pour estimer le lot.").font(.caption).foregroundStyle(Color.rrDoux) }
            }
            Spacer(minLength: 0)
            HStack {
                Button { Task { enCours = true; await appli.creerLot(idee.articles.filter { appli.parId($0).map(appli.libre) ?? false }, theme: idee); enCours = false } } label: {
                    if enCours { ProgressView().controlSize(.small) } else { Text("Créer ce lot") }
                }.boutonVerre(principal: true).disabled(enCours)
                Button("Ajuster") { appli.commencerChoix(idee.articles, theme: idee) }.boutonVerre()
            }
        }
        .padding(16).frame(width: 300, height: 236, alignment: .topLeading)
        .fondCarte(22)
    }
}

/// Barre de composition d'un lot (en bas de la liste).
struct BarreLot: View {
    @ObservedObject var appli: Appli
    @State private var cote: (conseille: Double?, somme: Double?) = (nil, nil)
    @State private var enCours = false
    var body: some View {
        let n = appli.choix?.count ?? 0
        HStack(spacing: 14) {
            Image(systemName: "shippingbox.fill").font(.title2).foregroundStyle(Color.rrIcone)
            VStack(alignment: .leading, spacing: 2) {
                Text(n > 0 ? "\(n) article\(n > 1 ? "s" : "") dans ton lot" : "Choisis les articles").font(.headline)
                if let t = appli.choixTheme { Text(t.theme).font(.caption).foregroundStyle(Color.rrDoux) }
                else { Text("**Clique sur les cartes** pour les ajouter ou les retirer.").font(.caption).foregroundStyle(Color.rrDoux) }
            }
            if n >= 2, let c = cote.conseille {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Libelles.prix(c)).font(.system(size: 20, weight: .bold))
                    if let s = cote.somme, c < s.rounded() { Text(Libelles.prix(s.rounded())).font(.caption).strikethrough().foregroundStyle(Color.rrDoux) }
                }
            }
            Spacer()
            Button("Annuler") { appli.choix = nil; appli.choixTheme = nil }.boutonVerre().keyboardShortcut(.cancelAction)
            Button { Task { enCours = true; await appli.creerLot(appli.choix ?? [], theme: appli.choixTheme); enCours = false } } label: {
                if enCours { ProgressView().controlSize(.small) } else { Label("Créer le lot", systemImage: "checkmark") }
            }.boutonVerre(principal: true).disabled(n < 2 || enCours)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .verre(RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.15), radius: 18, y: 8)
        .task(id: appli.choix ?? []) {
            guard let ids = appli.choix, ids.count >= 2 else { cote = (nil, nil); return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let j = try? await API.json("POST", "/api/lots/cote", ["articles": ids, "theme": appli.choixTheme?.themeEnvoi ?? NSNull()]),
                  let c = j["cote"] as? [String: Any] else { return }
            cote = ((c["conseille"] as? NSNumber)?.doubleValue, (c["somme"] as? NSNumber)?.doubleValue)
        }
    }
}

/// Petit message de confirmation, en bas de la fenêtre.
struct Bandeau: View {
    let appli: Appli
    @ObservedObject var bandeau: TexteBandeau
    init(appli: Appli) { self.appli = appli; bandeau = appli.bandeau }
    var body: some View {
        contenu.animation(.spring(response: 0.35, dampingFraction: 0.85), value: bandeau.texte)
    }
    @ViewBuilder private var contenu: some View {
        if let m = bandeau.texte {
            let echec = m.hasPrefix("⚠️"), attente = m.hasSuffix("…")
            HStack(spacing: 8) {
                if attente { ProgressView().controlSize(.small) }
                else { Image(systemName: echec ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").foregroundStyle(echec ? Color.rrAlerte : Teinte.vert.vif) }
                Text(echec ? String(m.dropFirst(2)).trimmingCharacters(in: .whitespaces) : m).font(.callout.weight(.medium)).multilineTextAlignment(.leading)
            }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .verre(Capsule(), teinte: echec ? .rrAlerte : nil)   // l'icône dit le résultat, pas la couleur du fond
                .padding(.bottom, 22).padding(.horizontal, 40)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: m) { if attente { return }; try? await Task.sleep(nanoseconds: echec || m.count > 70 ? 7_000_000_000 : 3_800_000_000); if appli.message == m { appli.message = nil } }
                .onTapGesture { appli.message = nil }
        }
    }
}

/// Icône ↻ des en-têtes : elle tourne en bleu, avec « Actualisation… », tant que RetroRevente recharge.
struct BoutonActualiser: View {
    let actif: Bool
    var body: some View {
        HStack(spacing: 6) {
            TimelineView(.animation(minimumInterval: nil, paused: !actif)) { ctx in
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(actif ? ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360.0 : 0.0))
                    .foregroundColor(actif ? Color.rrAccent : nil)
            }
            if actif { Text("Actualisation…").bold().foregroundColor(Color.rrAccent).transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.2), value: actif)
    }
}

/// Attente d'un chargement : l'icône de l'app qui respire et trois points bleus qui sautent, avec un texte clair.
struct EcranChargement: View {
    let texte: String
    @Environment(\.accessibilityReduceMotion) private var reduireMouvement
    var body: some View {
        TimelineView(.animation) { ctx in
            let t: Double = ctx.date.timeIntervalSinceReferenceDate
            let souffle: Double = sin(t * 2 * Double.pi / 1.6)
            VStack(spacing: 18) {
                // L'étiquette se balance au bout de sa ficelle.
                IconeEtiquette(balancement: reduireMouvement ? 0 : 12 * souffle)
                    .frame(width: 72, height: 72)
                    .shadow(color: Color.rrOmbre.opacity(0.10), radius: 14)
                HStack(spacing: 7) {
                    ForEach(0..<3, id: \.self) { i in
                        let p: Double = max(0, sin((t - Double(i) * 0.15) * 2 * Double.pi / 1.05))
                        Circle().fill(Color.rrAccent).frame(width: 9, height: 9)
                            .offset(y: CGFloat(-7 * p)).opacity(0.45 + 0.55 * p)
                    }
                }
                Text(LocalizedStringKey(texte)).font(.title3)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(texte.replacingOccurrences(of: "**", with: ""))
    }
}
