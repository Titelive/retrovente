import Foundation

// MARK: Statuts mis à jour tout seuls, d'après la messagerie Le Bon Coin

/// La messagerie Le Bon Coin, relue en arrière-plan, dit où en est chaque vente : « Offre acceptée » (l'acheteur doit
/// encore payer), « Vendu ! » ou « Paiement effectué » (vente conclue), « Offre expirée » ou « refusée ». L'app en déduit
/// le statut de l'article (ou du lot) dont le titre correspond, sans rien demander :
///   offre acceptée → Réservé ; vente conclue → Vendu (au prix de l'offre) ; offre expirée/refusée → de nouveau En vente
///   (seulement un article que l'app avait elle-même passé en Réservé) ; colis livré ou réception confirmée → Reçu.
/// Un statut n'est jamais « reculé » à la main de la personne : Envoyé, Reçu ou Retiré ne bougent pas.
enum SignalVente: String { case accepte, vendu, annule, livre }

extension Appli {
    private static let cleSignaux = "signauxVente", cleAutoReserves = "reservesAuto"

    /// Signal le plus récent d'un texte de messagerie (aperçu de la conversation ou message automatique).
    static func signal(_ texte: String) -> SignalVente? {
        let t = texte.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        if t.range(of: #"colis (a ete |est )?livre|a confirme la reception|reception (du colis )?confirmee|commande (a ete )?livree|objet (a ete )?livre"#, options: .regularExpression) != nil { return .livre }
        if t.range(of: #"offre (a ete )?(refusee|expiree|annulee)|transaction annulee|vente (a ete |est )?annulee|achat annule|(l'acheteur|commande) a (ete )?annule"#, options: .regularExpression) != nil { return .annule }
        if t.range(of: #"^\s*vendu\b|vous avez vendu|(a ete|est) vendue?\b|article vendu|objet vendu|paiement (a ete )?(effectue|recu|valide|confirme)|vous avez recu (un|le) paiement|achat (a ete )?confirme|transaction (confirmee|terminee)|vente (confirmee|conclue)"#, options: .regularExpression) != nil { return .vendu }
        if t.range(of: #"offre (a ete )?acceptee|vous avez accepte (l'|son |cette )?offre"#, options: .regularExpression) != nil { return .accepte }
        return nil
    }

    /// Mots qui comptent dans un titre (comme le serveur et l'extension).
    static func motsTitre(_ t: String) -> [String] {
        let vides: Set<String> = ["the", "and", "les", "des", "une", "pour", "avec", "sans", "pal", "eur", "ntsc", "jeu", "jeux", "video", "version", "edition", "complet", "loose", "boite", "cartouche", "notice", "nintendo", "sony", "sega", "microsoft"]
        return t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacingOccurrences(of: #"['’`]"#, with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 && !vides.contains($0) }
    }

    /// L'article à vendre (ou le lot) dont le titre se retrouve dans le texte de la conversation : au moins 80 % de ses mots,
    /// le plus précis gagne (un lot qui contient « Super Mario Galaxy » l'emporte sur le jeu seul), rien en cas d'égalité.
    func articlePour(_ texte: String, statuts: [String] = ["en_vente", "reserve"]) -> Article? {
        let vus = Set(Appli.motsTitre(texte))
        var meilleurs: [(a: Article, score: Double, n: Int)] = []
        for a in articles where statuts.contains(a.statut) {
            for t in [a.titreAnnonce, a.titre] where !t.isEmpty {
                let m = Appli.motsTitre(t); guard !m.isEmpty else { continue }
                let n = m.filter { vus.contains($0) }.count, s = Double(n) / Double(m.count)
                if s >= 0.8 { meilleurs.append((a, s, n)) }
            }
        }
        meilleurs.sort { $0.score != $1.score ? $0.score > $1.score : $0.n > $1.n }
        guard let p = meilleurs.first else { return nil }
        if meilleurs.contains(where: { $0.a.id != p.a.id && $0.score == p.score && $0.n == p.n }) { return nil }
        return p.a
    }

    /// Conversations relues : chaque nouveau signal de vente met à jour le statut de l'article concerné.
    func signauxMessagerie(_ conversations: [ConversationLbc]) {
        for c in conversations { traiterSignal(cle: c.cle, texteAnnonce: c.lignes.joined(separator: " "), message: c.apercu) }
    }
    /// Fil ouvert : le dernier message automatique (« Vendu ! », « Offre acceptée »…) fait foi.
    func signauxFil(_ f: FilLbc) {
        guard !f.cle.isEmpty, let m = f.messages.last(where: { $0.genre == .auto && Appli.signal($0.titreAuto) != nil }) else { return }
        traiterSignal(cle: f.cle, texteAnnonce: f.annonce.joined(separator: " "), message: m.texte)
    }

    /// E-mail de Le Bon Coin ou d'eBay (Mails.swift) : son objet donne le signal, l'objet et le début du message l'article.
    /// Les e-mails d'achat (tu es l'acheteur) sont ignorés.
    func signalMail(cle: String, objet: String, texte: String) {
        let o = objet.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard o.range(of: #"votre achat|vous avez achete|votre commande|achat immediat confirme"#, options: .regularExpression) == nil else { return }
        traiterSignal(cle: cle, texteAnnonce: texte, message: objet)
    }

    private func traiterSignal(cle: String, texteAnnonce: String, message: String) {
        guard etat == .connecte, ProcessInfo.processInfo.environment["RR_DEMO"] == nil,
              let s = Appli.signal(message.components(separatedBy: "\n").first ?? message) else { return }
        var faits = UserDefaults.standard.dictionary(forKey: Appli.cleSignaux) as? [String: String] ?? [:]
        guard faits[cle] != s.rawValue else { return }
        var reserves = UserDefaults.standard.dictionary(forKey: Appli.cleAutoReserves) as? [String: String] ?? [:]
        guard let a = articlePour(texteAnnonce, statuts: s == .livre ? ["vendu", "envoye"] : ["en_vente", "reserve"]) else { return }
        faits[cle] = s.rawValue; UserDefaults.standard.set(faits, forKey: Appli.cleSignaux)
        let prix = message.range(of: #"(\d{1,3}(?:[  ]\d{3})*|\d+)(?:,\d{2})?\s?€"#, options: .regularExpression)
            .flatMap { Double(message[$0].replacingOccurrences(of: #"[^\d,]"#, with: "", options: .regularExpression).replacingOccurrences(of: ",", with: ".")) }
        var corps: [String: Any] = [:], titre = "", texte = ""
        switch s {
        case .vendu:
            corps = ["statut": "vendu", "remise": "envoi"]
            if a.prixVente == nil, let p = prix ?? a.prixDemande { corps["prixVente"] = p }
            titre = "Vendu !"; texte = "« \(a.titre) » est passé en Vendu" + ((prix ?? a.prixDemande).map { " à " + Libelles.prix($0) } ?? "") + ", d'après ta messagerie Le Bon Coin."
            reserves[a.id] = nil
        case .accepte:
            guard a.statut == "en_vente" else { return }
            corps = ["statut": "reserve"]; reserves[a.id] = cle
            titre = "Article réservé"; texte = "« \(a.titre) » est passé en Réservé : offre acceptée, l'acheteur doit encore payer."
        case .livre:
            corps = ["statut": "recu"]
            titre = "Colis livré"; texte = "« \(a.titre) » est passé en Reçu : le colis est arrivé chez l'acheteur."
        case .annule:
            guard a.statut == "reserve", reserves[a.id] == cle else { return }
            corps = ["statut": "en_vente"]; reserves[a.id] = nil
            titre = "De nouveau en vente"; texte = "« \(a.titre) » repasse En vente : l'offre a expiré ou a été refusée."
        }
        UserDefaults.standard.set(reserves, forKey: Appli.cleAutoReserves)
        Task {
            do {
                _ = try await API.json("PUT", "/api/objets/\(a.id)", ["objet": corps])
                await recharger()
                noter(titre, texte, symbole: s == .vendu ? "eurosign.circle.fill" : s == .livre ? "shippingbox.fill" : s == .accepte ? "clock.badge.checkmark" : "arrow.uturn.backward", cible: .article, article: a.id)
                if s == .vendu { fete = a.titre; DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.fete = nil } }
            } catch {
                var f = UserDefaults.standard.dictionary(forKey: Appli.cleSignaux) as? [String: String] ?? [:]
                f[cle] = nil; UserDefaults.standard.set(f, forKey: Appli.cleSignaux)   // réessayé au prochain passage
            }
        }
    }
}
