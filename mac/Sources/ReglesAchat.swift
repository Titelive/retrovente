// « Je l'achète ou pas ? » : le calcul, sans réseau, sans IA et sans interface. Essayé tout seul par test/achat.swift.
import Foundation

enum VerdictAchat { case acheter, negocier, laisser, sansPrix }

struct BilanAchat: Equatable {
    /// Prix de vente probable, tout compris (somme des articles d'un lot).
    let revente: Double
    /// Ce qu'il reste après avoir payé l'article, la livraison et les frais. nil : prix demandé inconnu.
    let benefice: Double?
    /// Le prix à ne pas dépasser pour garder le bénéfice visé. nil : même gratuit, le port mange tout.
    let prixMax: Double?
    let verdict: VerdictAchat
}

enum ReglesAchat {
    /// Bénéfice visé, en part du prix de revente.
    static let objectifs: [(Double, String)] = [(0.2, "20 %"), (0.3, "30 %"), (0.4, "40 %"), (0.5, "50 %")]
    static let objectifParDefaut = 0.3
    /// En dessous, le temps passé (photos, messages, colis) ne vaut pas le coup.
    static let beneficeMini = 5.0
    /// Un vendeur accepte rarement une offre plus basse que ça.
    static let offreMini = 0.7

    static func bilan(prix: Double?, frais: Double?, revente: Double, objectif: Double) -> BilanAchat {
        let frais = max(0, frais ?? 0)
        let max_ = (revente - max(beneficeMini, revente * objectif) - frais).rounded(.down)
        let prixMax: Double? = max_ >= 1 ? max_ : nil
        guard let p = prix else { return BilanAchat(revente: revente, benefice: nil, prixMax: prixMax, verdict: prixMax == nil ? .laisser : .sansPrix) }
        let v: VerdictAchat = p <= (prixMax ?? 0) ? .acheter : (prixMax ?? 0) >= p * offreMini ? .negocier : .laisser
        return BilanAchat(revente: revente, benefice: ((revente - p - frais) * 100).rounded() / 100, prixMax: prixMax, verdict: v)
    }

    /// Prix de vente probable d'après une cote du serveur. Le prix conseillé contient 10 % de marge de négociation : on la retire.
    static func revente(probable: Double?, conseille: Double?, bas: Double?, haut: Double?) -> Double? {
        if let p = probable, p > 0 { return p }
        if let c = conseille, c > 0 { return (c / 1.1).rounded() }
        if let b = bas, let h = haut, h > 0 { return ((b + h) / 2).rounded() }
        return nil
    }

    /// Le prix d'un lot, partagé entre ses articles selon leur valeur (au centime, sans rien perdre).
    static func parts(_ total: Double, _ valeurs: [Double]) -> [Double] {
        guard !valeurs.isEmpty else { return [] }
        let somme = valeurs.reduce(0, +), cents = Int((total * 100).rounded())
        var p = valeurs.map { somme > 0 ? Int(Double(cents) * $0 / somme) : cents / valeurs.count }
        p[0] += cents - p.reduce(0, +)
        return p.map { Double($0) / 100 }
    }

    /// Le lien d'une annonce Le Bon Coin ou eBay dans ce qui a été collé (le partage ajoute souvent une phrase autour).
    static func lien(_ texte: String) -> URL? {
        for mot in texte.components(separatedBy: .whitespacesAndNewlines) {
            guard let d = mot.range(of: "https?://", options: [.regularExpression, .caseInsensitive]),
                  let c = URLComponents(string: String(mot[d.lowerBound...])), let hote = c.host?.lowercased() else { continue }
            var propre = URLComponents(); propre.scheme = "https"; propre.path = c.path
            if hote == "leboncoin.fr" || hote == "www.leboncoin.fr", c.path.range(of: #"^/(ad|vi)/.*\d{6,}"#, options: .regularExpression) != nil {
                propre.host = "www.leboncoin.fr"; return propre.url
            }
            if hote.range(of: #"^(www\.|m\.)?ebay\.(fr|com|de|it|es|be|nl|at|ie|co\.uk)$"#, options: .regularExpression) != nil,
               let n = c.path.range(of: #"\d{9,14}"#, options: .regularExpression), c.path.contains("/itm/") {
                propre.host = "www.ebay.fr"; propre.path = "/itm/" + c.path[n]; return propre.url
            }
        }
        return nil
    }
    static func contientUnLien(_ texte: String) -> Bool { texte.range(of: "https?://|www\\.", options: [.regularExpression, .caseInsensitive]) != nil }
}
