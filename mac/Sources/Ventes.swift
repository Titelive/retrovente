import Foundation

// MARK: Statuts mis à jour tout seuls, d'après la messagerie Le Bon Coin

/// La messagerie Le Bon Coin, relue en arrière-plan, dit où en est chaque vente : « Offre acceptée » (l'acheteur doit
/// encore payer), « Vendu ! » ou « Paiement effectué » (vente conclue), « Offre expirée » ou « refusée ». L'app en déduit
/// le statut de l'article (ou du lot) dont le titre correspond, sans rien demander :
///   offre acceptée → Réservé ; vente conclue → Vendu (au prix de l'offre) ; offre expirée/refusée → de nouveau En vente
///   (seulement un article que l'app avait elle-même passé en Réservé) ; envoi pris en compte → Envoyé ; colis livré ou réception confirmée → Reçu.
/// Un statut n'est jamais « reculé » à la main de la personne : Envoyé, Reçu ou Retiré ne bougent pas.
enum SignalVente: String { case accepte, vendu, envoye, annule, livre }

extension Appli {
    private static let cleSignaux = "signauxVente", cleAutoReserves = "reservesAuto", cleLotsAcheteurs = "lotsAcheteurs"

    /// Signal le plus récent d'un texte de messagerie (aperçu de la conversation ou message automatique).
    static func signal(_ texte: String) -> SignalVente? {
        let t = texte.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        if t.range(of: #"colis (a ete |est )?livre|a confirme la reception|reception (du colis )?confirmee|commande (a ete )?livree|objet (a ete )?livre"#, options: .regularExpression) != nil { return .livre }
        if t.range(of: #"offre (a ete )?(refusee|expiree|annulee)|transaction annulee|vente (a ete |est )?annulee|achat annule|(l'acheteur|commande) a (ete )?annule"#, options: .regularExpression) != nil { return .annule }
        if estEnvoi(texte) { return .envoye }
        if estRappelEnvoi(texte) { return .vendu }
        if t.range(of: #"^\s*vendu\b|vous avez vendu|(a ete|est) vendue?\b|article vendu|objet vendu|paiement (a ete )?(effectue|recu|valide|confirme)|vous avez recu (un|le) paiement|achat (a ete )?confirme|transaction (confirmee|terminee)|vente (confirmee|conclue)|porte-monnaie (leboncoin )?a ete credite|votre paiement va bientot arriver"#, options: .regularExpression) != nil { return .vendu }
        if t.range(of: #"offre (a ete )?acceptee|vous avez accepte (l'|son |cette )?offre"#, options: .regularExpression) != nil { return .accepte }
        return nil
    }

    /// Message automatique du Bon Coin après l'envoi (« Nous avons bien pris en compte l'envoi de la commande. Le colis sera
    /// livré dans un délai de 3 à 5 jours ouvrés. ») : il fait passer l'article en Envoyé, sans alerte ni bulle dans le fil.
    nonisolated static func estEnvoi(_ texte: String) -> Bool {
        let t = texte.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).replacingOccurrences(of: "’", with: "'")
        return t.range(of: #"nous avons bien pris en compte l'envoi|^\s*commande (a ete )?envoyee"#, options: .regularExpression) != nil
    }

    /// Rappels automatiques d'une vente en cours (« Avez-vous envoyé le colis ? Il vous reste encore 24 heures pour confirmer
    /// l'envoi… », « Retrouvez aussi votre QR code dans votre boite mail ou votre détail de transaction ») : l'article est
    /// vendu, le colis reste à envoyer. Seulement les phrases du Bon Coin, jamais ce qu'une personne pourrait écrire.
    nonisolated static func estRappelEnvoi(_ texte: String) -> Bool {
        let t = texte.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).replacingOccurrences(of: "’", with: "'")
        return t.range(of: #"il vous reste (encore )?\d+ (heures?|jours?) pour confirmer l'envoi|votre qr code dans votre bo[iî]te mail"#, options: .regularExpression) != nil
    }
    /// Message de suivi du Bon Coin : utile au statut, jamais montré comme un message. « Commande envoyée » seul ne suffit
    /// pas ici : tu peux l'avoir écrit toi-même.
    nonisolated static func estSuivi(_ texte: String) -> Bool {
        estRappelEnvoi(texte) || texte.replacingOccurrences(of: "’", with: "'").range(of: "nous avons bien pris en compte l'envoi", options: [.caseInsensitive, .diacriticInsensitive]) != nil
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
        for c in conversations {
            if let s = Appli.signal(c.apercu), [.accepte, .vendu, .envoye].contains(s) { noterAcheteur(c) }
            traiterSignal(cle: c.cle, texteAnnonce: c.lignes.joined(separator: " "), message: c.apercu, recent: c.recent, acheteur: messagerie.cleStable(c))
        }
    }
    /// Fil ouvert : le dernier message automatique (« Vendu ! », « Offre acceptée »…) fait foi.
    /// Si l'encadré de l'annonce dit « Article vendu », la vente est conclue, même si le message « Vendu ! » est passé.
    func signauxFil(_ f: FilLbc, titre: String = "", recent: Bool = true, conversation: ConversationLbc? = nil) {
        guard !f.cle.isEmpty else { return }
        let acheteur = conversation.map(messagerie.cleStable)
        // L'encadré ne nomme pas toujours l'article une fois vendu : le titre de la liste prend alors le relais.
        let annonce = f.annonce.joined(separator: " ") + " " + titre
        // Le message d'envoi peut porter un titre au-dessus de sa phrase : il se reconnaît sur tout son texte.
        let signalDe: (MessageLbc) -> SignalVente? = { Appli.signal($0.titreAuto) ?? (Appli.estSuivi($0.texte) ? (Appli.estRappelEnvoi($0.texte) ? .vendu : .envoye) : nil) }
        let m = f.messages.last(where: { $0.genre == .auto && signalDe($0) != nil })
        let s = m.flatMap(signalDe)
        // Vente payée puis annulée : l'encadré peut encore dire « Article vendu ».
        if s == .annule, let m = m, MessagesAcheteurs.venteAnnulee(m.titreAuto) { return traiterSignal(cle: f.cle, texteAnnonce: annonce, message: m.texte, acheteur: acheteur) }
        if let c = conversation, Appli.venteDansFil(f) || s == .accepte { noterAcheteur(c) }
        if s == .envoye { return traiterSignal(cle: f.cle, texteAnnonce: annonce, message: "Commande envoyée", recent: recent) }
        if Appli.venduDansEncadre(f), s != .livre {
            // le montant de la vente : « crédité de 80,00 € », sinon le prix de l'encadré
            let credit = f.messages.last { $0.genre == .auto && Appli.signal($0.texte) == .vendu && $0.texte.contains("€") }
            let prix = f.annonce.first { $0.range(of: #"\d\s?€"#, options: .regularExpression) != nil } ?? ""
            return traiterSignal(cle: f.cle, texteAnnonce: annonce, message: "Vendu ! " + (credit.map { $0.texte.replacingOccurrences(of: "\n", with: " ") } ?? prix))
        }
        guard let m = m else { return }
        if Appli.estRappelEnvoi(m.texte) { return traiterSignal(cle: f.cle, texteAnnonce: annonce, message: "Vendu !") }
        traiterSignal(cle: f.cle, texteAnnonce: annonce, message: m.texte)
    }
    static func venduDansEncadre(_ f: FilLbc) -> Bool {
        f.annonce.contains { $0.range(of: #"(^|\s)(article )?vendu\s*!?\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil }
    }
    /// Le fil dit que l'article est vendu (encadré « Article vendu » ou message automatique de vente).
    static func venteDansFil(_ f: FilLbc) -> Bool {
        venduDansEncadre(f) || f.messages.contains { $0.genre == .auto && (Appli.signal($0.texte) == .vendu || Appli.estSuivi($0.texte)) }
    }

    /// E-mail du Bon Coin ou d'eBay (Mails.swift) : son objet donne le signal, l'objet et le début du message l'article.
    /// Les e-mails d'achat (tu es l'acheteur) sont ignorés.
    func signalMail(cle: String, objet: String, texte: String) {
        let o = objet.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard o.range(of: #"votre achat|vous avez achete|votre commande|achat immediat confirme"#, options: .regularExpression) == nil else { return }
        traiterSignal(cle: cle, texteAnnonce: texte, message: objet)
    }

    /// Achat groupé : l'acheteur a mis plusieurs de tes annonces dans un même panier. La conversation s'appelle alors
    /// « Lot de 2 articles » et ne nomme aucun jeu. On retrouve les N articles à vendre, chacun avec son annonce Le Bon Coin,
    /// dont les prix font ensemble le prix du lot (celui affiché avec le lot, sinon celui du message) ; rien si plusieurs
    /// combinaisons collent. Une fois trouvés, ils restent attachés à la conversation (offre acceptée, vendu, livré).
    func articlesLotAcheteur(cle: String, texte: String, message: String, statuts: [String]) -> [Article]? {
        let t = texte.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacingOccurrences(of: #"[\s\x{202F}\x{00A0}]+"#, with: " ", options: .regularExpression)
        guard let r = t.range(of: #"lot de (\d{1,2}) articles?"#, options: .regularExpression) else { return nil }
        if let ids = (UserDefaults.standard.dictionary(forKey: Appli.cleLotsAcheteurs) as? [String: [String]])?[cle] {
            let l = ids.compactMap { parId($0) }.filter { statuts.contains($0.statut) }
            return l.isEmpty ? nil : l
        }
        guard let n = Int(t[r].filter(\.isNumber)), n >= 2, n <= 5 else { return nil }
        // Prix du lot : « Lot de 2 articles 45 € » dans l'encadré, puis le montant du message (« Recevez 45,00 € »).
        var prix: [Double] = []
        for x in [String(t[r.upperBound...].prefix(40)), message] {
            if let m = x.range(of: #"\d{1,5}(?:[.,]\d{1,2})?\s?€"#, options: .regularExpression),
               let v = Double(x[m].filter { $0.isNumber || $0 == "," || $0 == "." }.replacingOccurrences(of: ",", with: ".")), v > 0 { prix.append(v) }
        }
        let candidats = articles.filter { statuts.contains($0.statut) && !$0.estLot && !$0.annonce.isEmpty && ($0.prixDemande ?? 0) > 0 }
        guard candidats.count >= n, candidats.count <= 30 else { return nil }
        for total in prix {
            var trouves: [[Article]] = []
            func chercher(_ debut: Int, _ choisis: [Article], _ somme: Double) {
                if trouves.count > 1 || somme > total + 0.5 { return }
                if choisis.count == n { if abs(somme - total) <= 0.5 { trouves.append(choisis) }; return }
                guard debut < candidats.count else { return }
                for k in debut..<candidats.count { chercher(k + 1, choisis + [candidats[k]], somme + (candidats[k].prixDemande ?? 0)) }
            }
            chercher(0, [], 0)
            if trouves.count == 1, let l = trouves.first {
                var d = UserDefaults.standard.dictionary(forKey: Appli.cleLotsAcheteurs) as? [String: [String]] ?? [:]
                d[cle] = l.map(\.id); UserDefaults.standard.set(d, forKey: Appli.cleLotsAcheteurs)
                return l
            }
        }
        return nil
    }

    /// Prix de vente d'un achat groupé réparti au prorata des prix demandés (comme le serveur pour un lot), au centime près.
    static func repartir(_ total: Double, _ l: [Article]) -> [Double] {
        let c = Int((total * 100).rounded()), poids = l.map { max($0.prixDemande ?? 1, 0.01) }, tot = poids.reduce(0, +)
        var parts = poids.map { Int((Double(c) * $0 / tot).rounded(.down)) }
        var reste = c - parts.reduce(0, +)
        let ordre = poids.indices.sorted { poids[$0] > poids[$1] }
        var k = 0
        while reste > 0 { parts[ordre[k % ordre.count]] += 1; reste -= 1; k += 1 }
        return parts.map { Double($0) / 100 }
    }

    private static func venteRecente(_ a: Article) -> Bool {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: String(a.dateVente.prefix(10))) else { return false }
        return Date().timeIntervalSince(d) < 7 * 86400
    }

    private func traiterSignal(cle: String, texteAnnonce: String, message: String, recent: Bool = true, acheteur: String? = nil) {
        guard etat == .connecte, ProcessInfo.processInfo.environment["RR_DEMO"] == nil,
              let s = Appli.signal(message.components(separatedBy: "\n").first ?? message) else { return }
        var faits = UserDefaults.standard.dictionary(forKey: Appli.cleSignaux) as? [String: String] ?? [:]
        guard faits[cle] != s.rawValue else { return }
        var reserves = UserDefaults.standard.dictionary(forKey: Appli.cleAutoReserves) as? [String: String] ?? [:]
        // Vente annulée : l'article déjà en Vendu repasse En vente, seulement si c'est bien cet acheteur qui l'avait pris.
        if s == .annule, MessagesAcheteurs.venteAnnulee(message), let k = acheteur {
            let l = articles.filter { $0.statut == "vendu" && relances.acheteurs[$0.id] == k }
            if !l.isEmpty { faits[cle] = s.rawValue; UserDefaults.standard.set(faits, forKey: Appli.cleSignaux); remettreEnVente(l, cle: cle); return }
        }
        let statuts = s == .livre ? ["vendu", "envoye"] : s == .envoye ? ["en_vente", "reserve", "vendu"] : ["en_vente", "reserve"]
        let cibles: [Article]
        // Envoi : la vente a pu passer inaperçue (app fermée), l'article est alors encore En vente. À titre égal, l'exemplaire
        // déjà vendu passe devant celui qui reste à vendre.
        let trouve = articlePour(texteAnnonce, statuts: statuts) ?? (s == .envoye ? articlePour(texteAnnonce, statuts: ["vendu"]) ?? articlePour(texteAnnonce, statuts: ["reserve"]) : nil)
        // Un autre exemplaire déjà envoyé : le message parle de lui s'il est ancien, ou si cette vente date de moins de 7 jours.
        if s == .envoye, trouve?.statut == "en_vente", let autre = articlePour(texteAnnonce, statuts: ["envoye", "recu"]),
           !recent || Appli.venteRecente(autre) { return }
        if let a = trouve { cibles = [a] }
        else if let l = articlesLotAcheteur(cle: cle, texte: texteAnnonce, message: message, statuts: statuts) { cibles = l }
        else { return }
        let prix = message.range(of: #"(\d{1,3}(?:[  ]\d{3})*|\d+)(?:,\d{2})?\s?€"#, options: .regularExpression)
            .flatMap { Double(message[$0].replacingOccurrences(of: #"[^\d,]"#, with: "", options: .regularExpression).replacingOccurrences(of: ",", with: ".")) }
        // Articles à changer, chacun avec son nouveau statut (et son prix de vente).
        var envois: [(a: Article, corps: [String: Any])] = []
        let groupe = cibles.count > 1, nom = groupe ? cibles.map { "« \($0.titre) »" }.joined(separator: " et ") : "« \(cibles[0].titre) »"
        var titre = "", texte = ""
        switch s {
        case .vendu:
            let total: Double? = prix ?? (groupe ? Optional(cibles.compactMap(\.prixDemande).reduce(0, +)) : cibles[0].prixDemande)
            let parts = groupe ? total.map { Appli.repartir($0, cibles) } : nil
            for (i, a) in cibles.enumerated() {
                var corps: [String: Any] = ["statut": "vendu", "remise": "envoi"]
                if let p = parts?[i] ?? (a.prixVente == nil ? total : nil) { corps["prixVente"] = p }
                envois.append((a, corps)); reserves[a.id] = nil
            }
            titre = "Vendu !"
            texte = groupe ? "\(nom) sont passés en Vendu, vendus ensemble" + (total.map { " à " + Libelles.prix($0) } ?? "") + " (achat groupé), d'après ta messagerie Le Bon Coin."
                : "\(nom) est passé en Vendu" + (total.map { " à " + Libelles.prix($0) } ?? "") + ", d'après ta messagerie Le Bon Coin."
            texte += rappelRangement(cibles)
        case .envoye:
            // Vente jamais vue : le prix demandé compte comme prix de vente (modifiable dans la fiche).
            for a in cibles {
                var corps: [String: Any] = ["statut": "envoye", "remise": "envoi"]
                if a.prixVente == nil, let p = a.prixDemande { corps["prixVente"] = p }
                envois.append((a, corps)); reserves[a.id] = nil
            }
            titre = "Colis envoyé"
            texte = "\(nom) " + (groupe ? "sont passés" : "est passé") + " en Envoyé, d'après ta messagerie Le Bon Coin."
        case .accepte:
            for a in cibles where a.statut == "en_vente" { envois.append((a, ["statut": "reserve"])); reserves[a.id] = cle }
            titre = groupe ? "Articles réservés" : "Article réservé"
            texte = "\(nom) " + (groupe ? "sont passés" : "est passé") + " en Réservé : offre acceptée, l'acheteur doit encore payer."
        case .livre:
            for a in cibles { envois.append((a, ["statut": "recu"])) }
            titre = "Colis livré"; texte = "\(nom) " + (groupe ? "sont passés" : "est passé") + " en Reçu : le colis est arrivé chez l'acheteur."
        case .annule:
            for a in cibles where a.statut == "reserve" && reserves[a.id] == cle { envois.append((a, ["statut": "en_vente"])); reserves[a.id] = nil }
            titre = "De nouveau en vente"; texte = "\(nom) " + (groupe ? "repassent" : "repasse") + " En vente : l'offre a expiré ou a été refusée."
        }
        guard !envois.isEmpty else { return }
        faits[cle] = s.rawValue; UserDefaults.standard.set(faits, forKey: Appli.cleSignaux)
        UserDefaults.standard.set(reserves, forKey: Appli.cleAutoReserves)
        Task {
            do {
                for e in envois { _ = try await API.json("PUT", "/api/objets/\(e.a.id)", ["objet": e.corps]) }
                await recharger()
                noter(titre, texte, symbole: s == .vendu ? "eurosign.circle.fill" : s == .livre || s == .envoye ? "shippingbox.fill" : s == .accepte ? "clock.badge.checkmark" : "arrow.uturn.backward", cible: .article, article: envois[0].a.id)
                if s == .vendu { fete = groupe ? "Achat groupé" : envois[0].a.titre; DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.fete = nil } }
            } catch {
                var f = UserDefaults.standard.dictionary(forKey: Appli.cleSignaux) as? [String: String] ?? [:]
                f[cle] = nil; UserDefaults.standard.set(f, forKey: Appli.cleSignaux)   // réessayé au prochain passage
            }
        }
    }

    private func remettreEnVente(_ l: [Article], cle: String) {
        Task {
            do {
                for a in l { _ = try await API.json("PUT", "/api/objets/\(a.id)", ["objet": ["statut": "en_vente", "prixVente": NSNull(), "remise": ""] as [String: Any]]) }
                await recharger()
                let nom = l.map { "« \($0.titre) »" }.joined(separator: " et ")
                noter("De nouveau en vente", "\(nom) \(l.count > 1 ? "repassent" : "repasse") En vente : la vente a été annulée.", symbole: "arrow.uturn.backward", cible: .article, article: l[0].id)
            } catch {
                var f = UserDefaults.standard.dictionary(forKey: Appli.cleSignaux) as? [String: String] ?? [:]
                f[cle] = nil; UserDefaults.standard.set(f, forKey: Appli.cleSignaux)   // réessayé au prochain passage
            }
        }
    }
}
