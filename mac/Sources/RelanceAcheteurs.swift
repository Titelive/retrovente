import SwiftUI

// Relancer un acheteur, toujours d'un clic et jamais tout seul :
// - après une vente, tant que le colis n'est pas parti : ses autres jeux de la même console, dans le même colis ;
// - une vente tombée à l'eau : ceux qui avaient écrit pour cet article apprennent qu'il est de nouveau disponible.
// Les textes sont dans ReglesAcheteurs.swift ; ici, à qui les proposer et où les montrer.

/// Ce que l'app retient, sur cet appareil : l'acheteur de chaque vente, les ventes tombées à l'eau, les propositions faites.
struct MemoireRelances: Codable, Equatable {
    var ventes = SuiviVentes()
    var acheteurs: [String: String] = [:]    // article → conversation de son acheteur (clé stable)
    var faites: [String: Double] = [:]       // proposition envoyée ou passée → quand

    private static let cle = "relancesAcheteurs"
    private static var demo: Bool { ProcessInfo.processInfo.environment["RR_DEMO"] != nil }
    static func charger() -> MemoireRelances {
        demo ? MemoireRelances() : UserDefaults.standard.data(forKey: cle).flatMap { try? JSONDecoder().decode(MemoireRelances.self, from: $0) } ?? MemoireRelances()
    }
    func enregistrer() {
        guard !MemoireRelances.demo, let d = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(d, forKey: MemoireRelances.cle)
    }
}

extension Appli {
    private func retenir(_ change: (inout MemoireRelances) -> Void) {
        var m = relances; change(&m)
        guard m != relances else { return }
        relances = m; m.enregistrer()
    }

    /// À chaque lecture des articles : un article réservé ou vendu qui repasse En vente est une vente tombée à l'eau.
    func suivreVentes() {
        guard !articles.isEmpty else { return }
        let l = articles.map { (id: $0.id, statut: $0.statut) }
        retenir { $0.ventes.relire(l) }
    }

    /// Le Bon Coin dit que cette conversation est celle de l'acheteur (offre acceptée, vendu).
    func noterAcheteur(_ c: ConversationLbc) {
        guard let id = messagerie.rattachees[c.cle], let a = parId(id), ["en_vente", "reserve", "vendu"].contains(a.statut) else { return }
        let k = messagerie.cleStable(c)
        // Une vieille conversation peut parler d'un autre exemplaire : elle ne remplace pas l'acheteur déjà connu.
        guard relances.acheteurs[id] == nil || c.recent else { return }
        retenir { $0.acheteurs[id] = k }
    }

    // MARK: Autres jeux, même colis

    struct PropositionColis { let console: String, jeux: [Article] }

    /// Les autres jeux à proposer à l'acheteur de cet article, tant que le colis n'est pas parti.
    func propositionColis(_ a: Article, _ c: ConversationLbc) -> PropositionColis? {
        // En vacances, aucun colis ne part.
        guard !vacances.absent, a.statut == "vendu", a.remise != "main_propre", a.suivi.isEmpty, let j = Appli.joursDepuis(a.dateVente), j <= 10,
              messagerie.rattachees[c.cle] == a.id, relances.acheteurs[a.id] == messagerie.cleStable(c), !messagerie.bloques.contains(c.cle),
              relances.faites[cleColis(a, c)] == nil else { return nil }
        let membres = (a.membres ?? []).compactMap(parId)
        // Un lot de plusieurs consoles n'en désigne aucune.
        let consoles = Set((a.estLot ? membres : [a]).map(\.plateforme).filter { !$0.isEmpty })
        guard consoles.count == 1, let console = consoles.first else { return nil }
        guard a.estLot ? membres.contains(where: { $0.categorie == "jeux" }) : ["jeux", "consoles", "accessoires"].contains(a.categorie) else { return nil }
        // Seulement ce qu'il peut voir en ligne, à son prix affiché ; jamais un deuxième exemplaire de ce qu'il vient d'acheter.
        var vus = Set(([a] + membres).map { $0.titre.lowercased() })
        let jeux = articles.filter { x in
            x.statut == "en_vente" && !x.estLot && x.categorie == "jeux" && x.plateforme == console && (x.prixDemande ?? 0) > 0
                && x.publiee && !x.annonceMorte(self) && !enAttente(x) && !enPause(x)
        }.sorted { ($0.prixDemande ?? 0) > ($1.prixDemande ?? 0) }.filter { vus.insert($0.titre.lowercased()).inserted }
        return jeux.isEmpty ? nil : PropositionColis(console: console, jeux: Array(jeux.prefix(12)))
    }
    func texteColis(_ p: PropositionColis, _ jeux: [Article], _ c: ConversationLbc) -> String? {
        MessagesAcheteurs.memeColis(acheteur: c.acheteur, console: p.console, jeux: jeux.map { ($0.titre, Libelles.prix($0.prixDemande)) })
    }
    private func cleColis(_ a: Article, _ c: ConversationLbc) -> String { "colis/\(a.id)/" + messagerie.cleStable(c) }

    // MARK: De nouveau disponible

    /// Ceux qui avaient écrit pour cet article avant que sa vente tombe à l'eau, le plus récent d'abord.
    /// Ni l'acheteur qui s'est désisté, ni un compte bloqué, ni un profil que la règle décline, ni quelqu'un à qui répondre d'abord.
    /// Les offres écartées (trop basses) ne sont pas dans la liste des conversations.
    func acheteursAPrevenir(_ a: Article) -> [ConversationLbc] {
        guard a.statut == "en_vente", a.publiee, !a.annonceMorte(self), !enAttente(a), !enPause(a), !vacances.absent, relances.ventes.tombees[a.id] != nil else { return [] }
        return messagerie.conversationsDe(a.id).filter { c in
            !c.acheteur.isEmpty && !c.nonLu && !messagerie.bloques.contains(c.cle) && messagerie.profil(c)?.niveau == nil
                && relances.acheteurs[a.id] != messagerie.cleStable(c) && relances.faites[cleDispo(a, c)] == nil
        }
    }
    func texteDispo(_ a: Article, _ c: ConversationLbc) -> String { MessagesAcheteurs.deNouveauDisponible(acheteur: c.acheteur, titre: a.titre) }
    /// La date de la vente ratée en fait partie : une deuxième vente ratée peut être annoncée à son tour.
    private func cleDispo(_ a: Article, _ c: ConversationLbc) -> String { "dispo/\(a.id)/\(Int(relances.ventes.tombees[a.id] ?? 0))/" + messagerie.cleStable(c) }

    // MARK: Fait

    /// Message parti : la proposition qu'il contenait n'est plus à faire.
    func relanceEnvoyee(_ texte: String, _ c: ConversationLbc) {
        guard let a = messagerie.rattachees[c.cle].flatMap({ parId($0) }) else { return }
        if MessagesAcheteurs.parleDuColis(texte) { passerColis(a, c) }
        if MessagesAcheteurs.parleDispo(texte) { passerDispo(a, c) }
    }
    func passerColis(_ a: Article, _ c: ConversationLbc) { passer(cleColis(a, c)) }
    func passerDispo(_ a: Article, _ c: ConversationLbc) { passer(cleDispo(a, c)) }
    private func passer(_ k: String) {
        let t = Date().timeIntervalSince1970
        retenir { $0.faites = $0.faites.filter { t - $0.value < 60 * 86400 }; $0.faites[k] = t }
    }

    // MARK: Conseils

    /// « Préviens Paul » : le message est prêt dans sa conversation, il reste à l'envoyer.
    func conseilDispo(_ a: Article) -> Conseil? {
        let l = acheteursAPrevenir(a)
        guard let c = l.first else { return nil }
        let autres = l.count == 1 ? "" : l.count == 2 ? " Un autre acheteur suivra." : " \(l.count - 1) autres suivront."
        return Conseil(id: cleDispo(a, c), force: 94, symbole: "arrow.uturn.backward.circle", titre: "Préviens \(c.acheteur)",
                       raison: "**Vente tombée à l'eau** : \(c.acheteur) avait écrit pour lui." + autres, bouton: "Voir le message", article: a.id,
                       action: .message(c.cle, texteDispo(a, c)))
    }
    /// Après une vente : le message pour l'acheteur, avec les trois premiers jeux (le choix se change dans la conversation).
    func conseilColis(_ a: Article) -> Conseil? {
        guard a.statut == "vendu", let k = relances.acheteurs[a.id], let c = messagerie.conversationsDe(a.id).first(where: { messagerie.cleStable($0) == k }), !c.nonLu,
              let p = propositionColis(a, c), let t = texteColis(p, Array(p.jeux.prefix(3)), c) else { return nil }
        let n = p.jeux.count
        return Conseil(id: cleColis(a, c), force: 93, symbole: "shippingbox.and.arrow.backward", titre: "Propose-lui \(n == 1 ? "un autre jeu" : "d'autres jeux")",
                       raison: "\(c.acheteur.isEmpty ? "L'acheteur" : c.acheteur) peut aimer \(n == 1 ? "ton autre jeu" : "tes **\(n) autres jeux**") **\(p.console)**, dans le **même colis**.",
                       bouton: "Voir le message", article: a.id, action: .message(c.cle, t))
    }
}

extension Appli {
    /// Captures (RR_DEMO) : acheteurs fictifs, sans Le Bon Coin.
    func demoRelance(_ d: String) {
        messagerie.demo(); messagerie.reponses = []; messagerie.resume = ""; annoncesMortes = [:]
        var l = articles
        for i in l.indices where ["a2", "a9"].contains(l[i].id) { l[i].annonce = "https://www.leboncoin.fr/ad/jeux_video/300000010\(i)" }
        if let i = l.firstIndex(where: { $0.id == "a5" }) { l[i].dateVente = demoJour(0) }
        articles = l
        func ouvrir(_ cle: String, _ nom: String, _ titre: String, _ prix: String, _ messages: [[String: Any]]) {
            messagerie.ouverte = cle
            messagerie.fil = FilLbc(["cle": cle, "acheteur": nom, "annonce": [titre, prix], "messages": [["cote": "centre", "texte": "Aujourd'hui"]] + messages])
        }
        switch d {
        case "messagescolis":
            messagerie.conversations.insert(ConversationLbc(["cle": "c5", "lignes": ["Kirby 64: The Crystal Shards", "Lucas_R12 - 14:40", "Vendu !"]]), at: 0)
            messagerie.rattacher(self); relances.acheteurs["a5"] = "c5"; selection = "a5"
            ouvrir("c5", "Lucas_R12", "Kirby 64: The Crystal Shards", "55 €", [["cote": "lui", "texte": "Bonjour, je vous le prends !", "meta": "14:35"], ["cote": "centre", "texte": "Vendu !\nPréparez le colis."]])
        case "messagesdispo":
            for i in messagerie.conversations.indices { messagerie.conversations[i].nonLu = false }
            relances.ventes.tombees["a1"] = Date().timeIntervalSince1970; relances.acheteurs["a1"] = "c1"; selection = "a1"
            ouvrir("c2", "EM54Retro", "Super Mario 64", "45 €", [["cote": "lui", "texte": "Bonjour, il est toujours disponible ?", "meta": "hier"], ["cote": "moi", "texte": "Bonjour ! Il vient d'être réservé, désolé 🙂", "meta": "hier"]])
        default:
            messagerie.profils["c3"] = ProfilAcheteur(["nom": "Evelyne", "avis": 0, "inscription": "décembre 2026", "verdict": ["niveau": "douteux", "texte": "Profil douteux : aucune note et inscrit depuis décembre 2026"]])
            selection = "a4"
            ouvrir("c3", "Evelyne", "Dracaufeu holo 4/102", "180 €", [["cote": "lui", "texte": "Bonjour, il est toujours disponible ?", "meta": "14:30"]])
            messagerie.resume = "Profil douteux : aucune note et inscrit depuis décembre 2026. D'après ta règle, je te propose de décliner poliment."
            messagerie.reponses = [ReponseIA(approche: "couper_court", titre: "Refus poli", texte: "Après réflexion, je préfère réserver cette carte à un acheteur ayant déjà des avis sur Le Bon Coin. Rien de personnel, c'est une règle que je m'impose pour mes ventes. Je vous souhaite de trouver votre bonheur, bonne journée ! 🙂"),
                                   ReponseIA(approche: "couper_court", titre: "Court", texte: "Désolé, je vends uniquement à des acheteurs qui ont déjà des avis sur Le Bon Coin, rien de personnel. Bonne recherche à vous 🙂")]
        }
    }
}

/// Dans la conversation, au-dessus des réponses de l'IA : la relance à faire à cet acheteur, s'il y en a une.
struct CarteRelance: View {
    @ObservedObject var appli: Appli
    let article: Article, conversation: ConversationLbc
    @Binding var brouillon: String
    /// Jeux choisis pour le colis ; nil : les trois premiers.
    @State private var choix: Set<String>? = nil

    var body: some View {
        if let p = appli.propositionColis(article, conversation) { colis(p) }
        else if appli.acheteursAPrevenir(article).contains(where: { $0.cle == conversation.cle }) { dispo }
    }

    private func choisis(_ p: Appli.PropositionColis) -> [Article] { p.jeux.filter { (choix ?? Set(p.jeux.prefix(3).map(\.id))).contains($0.id) } }

    private func colis(_ p: Appli.PropositionColis) -> some View {
        let l = choisis(p), texte = appli.texteColis(p, l, conversation)
        return carte("Tes autres jeux \(p.console), dans le même colis", "shippingbox.fill", texte: texte, passer: { appli.passerColis(article, conversation) }) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(p.jeux) { a in
                        let pris = l.contains(a)
                        Button {
                            var s = Set(l.map(\.id)); if pris { s.remove(a.id) } else { s.insert(a.id) }
                            // Le message déjà posé suit le choix ; retouché à la main, il ne bouge plus.
                            let suit = texte != nil && brouillon == texte
                            choix = s
                            if suit { brouillon = appli.texteColis(p, p.jeux.filter { s.contains($0.id) }, conversation) ?? "" }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: pris ? "checkmark.circle.fill" : "circle").foregroundStyle(pris ? Color.rrAccent : Color.rrDoux)
                                Text(a.titre).lineLimit(1)
                                Text(Libelles.prix(a.prixDemande)).fontWeight(.bold)
                            }
                            .font(.caption).foregroundStyle(Color.rrTexteFort).padding(.horizontal, 9).frame(height: 26)
                            .background(Capsule().fill(Color.rrCarte)).overlay(Capsule().strokeBorder(pris ? Color.rrAccent.opacity(0.6) : Color.rrTrait))
                            .contentShape(Capsule())
                        }.auClavier().buttonStyle(.plain).accessibilityAddTraits(pris ? .isSelected : [])
                    }
                }.padding(.vertical, 1)
            }
        }
    }

    private var dispo: some View {
        carte("La vente est tombée à l'eau", "arrow.uturn.backward.circle.fill", texte: appli.texteDispo(article, conversation), passer: { appli.passerDispo(article, conversation) }) {
            Text("\(conversation.acheteur) avait écrit pour lui : dis-lui qu'il est **de nouveau disponible**.").font(.callout).foregroundStyle(Color.rrDoux)
        }
    }

    private func carte<C: View>(_ titre: String, _ symbole: String, texte: String?, passer: @escaping () -> Void, @ViewBuilder _ contenu: () -> C) -> some View {
        let place = texte != nil && brouillon == texte
        return VStack(alignment: .leading, spacing: 7) {
            Label { Text(titre).font(.callout.weight(.bold)).lineLimit(2) } icon: { Image(systemName: symbole).foregroundStyle(Color.rrIcone) }
            contenu()
            HStack(spacing: 14) {
                Button { if let t = texte { withAnimation(.easeOut(duration: 0.15)) { brouillon = t } } } label: {
                    Label(place ? "Message placé" : "Préparer le message", systemImage: place ? "checkmark" : "text.bubble.fill")
                }
                .auClavier().buttonStyle(.borderless).foregroundStyle(Color.rrAccent).font(.callout.weight(.bold)).disabled(texte == nil)
                .help("Place ce message dans la zone de réponse (rien ne part sans ton clic sur Envoyer)")
                Spacer(minLength: 0)
                Button("Pas cette fois") { if place { brouillon = "" }; withAnimation(.easeOut(duration: 0.2)) { passer() } }
                    .auClavier().buttonStyle(.borderless).foregroundStyle(Color.rrDoux).font(.callout).help("Ne plus proposer ce message à cet acheteur")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.rrCreux))
    }
}
