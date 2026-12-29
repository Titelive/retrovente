// Les messages pour relancer un acheteur : ses mots, et rien d'autre. Aucun réseau, aucune interface, aucun envoi :
// le texte est posé dans la zone de message, il ne part que sur le clic « Envoyer ». Essayé par test/acheteurs.swift.
import Foundation

enum MessagesAcheteurs {
    /// Salutation et formule de fin seules sur leur ligne, comme Titelive écrit ses messages.
    private static func lettre(_ acheteur: String, _ corps: [String], _ quand: Date) -> String {
        let h = Calendar.current.component(.hour, from: quand), soir = h >= 18 || h < 4
        let prenom = acheteur.split(separator: " ").first.map(String.init) ?? ""
        return ([(soir ? "Bonsoir" : "Bonjour") + (prenom.isEmpty ? "" : " " + prenom) + " ! 😊"] + corps + [soir ? "Belle soirée à vous 🙂" : "Belle journée à vous 🙂"]).joined(separator: "\n")
    }

    /// Après une vente, avant l'envoi : les autres jeux de la même console, dans le même colis. Prix affichés, sans rabais.
    static func memeColis(acheteur: String, console: String, jeux: [(titre: String, prix: String)], quand: Date = Date()) -> String? {
        guard !jeux.isEmpty else { return nil }
        let l = jeux.map { "\($0.titre) (\($0.prix))" }
        if l.count == 1 {
            return lettre(acheteur, ["Merci beaucoup pour votre achat ! J'ai aussi un autre jeu \(console) en vente : \(l[0]).",
                                     "S'il vous tente, dites-le-moi avant l'envoi : je peux le glisser dans le même colis !"], quand)
        }
        return lettre(acheteur, ["Merci beaucoup pour votre achat ! J'ai aussi d'autres jeux \(console) en vente : \(l.dropLast().joined(separator: ", ")) et \(l[l.count - 1]).",
                                 "Si l'un d'eux vous tente, dites-le-moi avant l'envoi : je peux le glisser dans le même colis !"], quand)
    }

    /// La vente est tombée à l'eau. Jamais un mot sur le prix : pas de quoi attendre une baisse.
    static func deNouveauDisponible(acheteur: String, titre: String, quand: Date = Date()) -> String {
        lettre(acheteur, ["La vente ne s'est finalement pas faite : « \(titre) » est de nouveau disponible !", "Si ça vous intéresse toujours, dites-le-moi !"], quand)
    }

    /// Le message envoyé est bien l'une de ces propositions, même retouchée : on ne la refera pas à cet acheteur.
    static func parleDuColis(_ t: String) -> Bool { t.range(of: "même colis", options: .caseInsensitive) != nil }
    static func parleDispo(_ t: String) -> Bool { t.range(of: #"de nouveau disponible|toujours disponible|redevenue? disponible"#, options: [.regularExpression, .caseInsensitive]) != nil }

    /// « Transaction annulée », « L'acheteur a annulé » : une vente payée qui ne se fait pas (une offre refusée n'en est pas une).
    static func venteAnnulee(_ t: String) -> Bool {
        t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacingOccurrences(of: "’", with: "'")
            .range(of: #"transaction (a ete |est )?annulee|vente (a ete |est )?annulee|achat (a ete |est )?annule|(l'acheteur|commande) a (ete )?annule"#, options: .regularExpression) != nil
    }
}

/// Articles réservés ou vendus qui repassent En vente : la vente est tombée à l'eau, quel que soit l'endroit où le statut a changé.
struct SuiviVentes: Codable, Equatable {
    var engages: Set<String> = []
    var tombees: [String: Double] = [:]      // id → quand
    static let duree: Double = 14 * 86400    // après, les acheteurs ont trouvé ailleurs

    /// Au premier passage, rien n'est encore engagé : aucune fausse alerte. Un article absent de la liste garde son état.
    mutating func relire(_ statuts: [(id: String, statut: String)], maintenant t: Double = Date().timeIntervalSince1970) {
        for (id, s) in statuts {
            if s == "reserve" || s == "vendu" { engages.insert(id); tombees[id] = nil }
            else {
                if s == "en_vente", engages.contains(id) { tombees[id] = t }
                if s != "en_vente" { tombees[id] = nil }
                engages.remove(id)
            }
        }
        tombees = tombees.filter { t - $0.value < SuiviVentes.duree }
    }
}
