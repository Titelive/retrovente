// Les règles des conseils : que faire pour mieux vendre un article, d'après ses vrais chiffres (vues, favoris, messages,
// prix, cote, ancienneté). Aucun réseau, aucune IA, aucune interface : le même article donne toujours le même conseil,
// et chaque conseil dit pourquoi. Essayé tout seul par test/conseils.swift.
import Foundation

/// Ce que les règles regardent d'un article. Un chiffre inconnu reste nil : jamais supposé.
struct FaitsArticle {
    var id = "", titre = ""
    var lot = false
    var enVente = true
    /// Payé, pas encore envoyé, depuis ce nombre de jours (nil : pas concerné).
    var aEnvoyerDepuis: Int? = nil
    var rangement = ""         // où aller le chercher
    var preuvesFaites = false  // l'article et le colis sont photographiés
    var surLbc = false, surEbay = false
    var attente = false        // déposée, pas encore validée par Le Bon Coin
    var pause = false          // annonce en pause sur Le Bon Coin
    var morte = false          // l'annonce n'est plus en ligne
    var dansUnLotEnLigne = false
    var prix: Double? = nil, prixAchat: Double? = nil
    var prixFerme = false
    var conseille: Double? = nil, rapide: Double? = nil
    var ageCote: Int? = nil    // en jours
    var vues: Int? = nil, favoris: Int? = nil, vuesSemaine: Int? = nil
    var conversations = 0
    var conversationsRecentes = 0      // quelqu'un écrit en ce moment
    var jours: Int? = nil              // depuis la mise en vente
    var joursDepuisPrix: Int? = nil    // depuis le dernier changement de prix connu
    var photos = 1
    var texteVide = false
}

enum GenreConseil: String { case envoyer, redeposer, fixerPrix, coter, deposer, photos, monter, baisser, rediger, ebay, lot, relancer }

struct RegleConseil: Equatable {
    let genre: GenreConseil
    /// 100 : à faire tout de suite ; sous 50 : une bonne idée, sans urgence.
    let force: Int
    let titre: String
    /// Pourquoi, avec les chiffres (mots importants en gras).
    let raison: String
    var prix: Double? = nil
}

/// Les baisses conseillées, réglables dans Mon compte > Vendeur. Au bout de `jours` sans partir, on baisse un peu et on ne
/// monte plus ; même délai entre deux baisses.
struct ReglesBaisse: Equatable {
    var jours = 14, pourcent = 5
    /// Jamais sous cette part de la cote (en %).
    var plancher = 75
    static let bornesJours = 3...90, bornesPourcent = 1...30, bornesPlancher = 30...100
    var part: Double { 1 - Double(pourcent) / 100 }
}

enum ReglesConseils {
    /// Un prix qui se dit : à l'euro sous 50 €, puis de 5 en 5, de 10 en 10 au-delà de 200 €.
    static func arrondi(_ x: Double) -> Double {
        let pas: Double = x < 50 ? 1 : x < 200 ? 5 : 10
        return max(1, (x / pas).rounded() * pas)
    }
    /// Pour une légère baisse : à l'euro sous 100 € (50 → 48 et non 45), puis de 5 en 5, de 10 en 10 au-delà de 200 €.
    static func arrondiFin(_ x: Double) -> Double {
        let pas: Double = x < 100 ? 1 : x < 200 ? 5 : 10
        return max(1, (x / pas).rounded() * pas)
    }
    static func euros(_ x: Double) -> String {
        x == x.rounded() ? "\(Int(x))\u{00A0}€" : String(format: "%.2f", x).replacingOccurrences(of: ".", with: ",") + "\u{00A0}€"
    }
    private static func pl(_ n: Int, _ mot: String) -> String { "\(n) \(mot)\(n > 1 ? "s" : "")" }
    private static func duree(_ j: Int) -> String { j >= 60 ? "\(j / 30) mois" : pl(j, "jour") }

    /// Les conseils d'un article, le plus utile d'abord.
    static func pour(_ a: FaitsArticle, _ b: ReglesBaisse = ReglesBaisse()) -> [RegleConseil] {
        if let j = a.aEnvoyerDepuis {
            guard j <= 10 else { return [] }   // plus vieux : sans doute remis en main propre, on n'insiste pas
            return [RegleConseil(genre: .envoyer, force: 92, titre: "Colis à envoyer",
                                 raison: (j < 1 ? "**Vendu aujourd'hui**" : "**Vendu il y a \(duree(j))**") + (a.rangement.isEmpty ? "." : ", rangé : **\(a.rangement)**.")
                                    + (a.preuvesFaites ? " Passe-le en **Envoyé** une fois le colis parti." : " Prends-le en **photo** avant l'envoi."))]
        }
        // En pause : personne ne la voit, il n'y a rien à conseiller avant sa réactivation.
        guard a.enVente, !a.attente, !a.pause else { return [] }
        if a.morte {
            return [RegleConseil(genre: .redeposer, force: 95, titre: "Annonce plus en ligne", raison: "Le Bon Coin l'a **désactivée**, ou elle a **expiré** : redépose-la pour la vendre.")]
        }
        var l: [RegleConseil] = []
        let enLigne = a.surLbc || a.surEbay
        guard let prix = a.prix, prix > 0 else {
            if let c = a.conseille { return [RegleConseil(genre: .fixerPrix, force: 80, titre: "Mets-le à \(euros(arrondi(c)))", raison: "**Pas encore de prix**, et sa cote est à **\(euros(c))**.", prix: arrondi(c))] }
            return [RegleConseil(genre: .coter, force: 80, titre: "Trouve le bon prix", raison: "**Pas encore de prix** : l'IA cherche ce que les autres l'ont **vraiment payé**.")]
        }
        if a.photos == 0, !a.lot { l.append(RegleConseil(genre: .photos, force: 79, titre: "Ajoute des photos", raison: "**Aucune photo** : les acheteurs veulent voir ce qu'ils achètent.")) }
        if a.texteVide { l.append(RegleConseil(genre: .rediger, force: 77, titre: "Fais écrire l'annonce", raison: "Le texte est **vide** : l'IA le rédige d'après tes **photos**.")) }
        if !enLigne, !a.dansUnLotEnLigne { l.append(RegleConseil(genre: .deposer, force: 76, titre: "Prêt à mettre en ligne", raison: "Il est dans ta liste, mais **pas encore sur Le Bon Coin**.")) }

        if let p = prixConseille(a, prix, enLigne, b) { l.append(p) }

        if enLigne, let j = a.jours, j >= 14, a.conversations == 0 {
            // Presque pas vue : le titre compte autant que le prix, les deux conseils restent.
            if let v = a.vues, v < 20 {
                l.append(RegleConseil(genre: .rediger, force: 52, titre: "Refais le titre et l'annonce", raison: "**\(pl(v, "vue")) en \(duree(j))** : un autre titre aide les acheteurs à la trouver."))
            } else if let s = a.vuesSemaine, s <= 3, j >= 30, !l.contains(where: { $0.genre == .baisser }) {
                l.append(RegleConseil(genre: .rediger, force: 50, titre: "Relance l'annonce", raison: "Seulement **\(pl(s, "vue")) cette semaine** : un nouveau titre peut la faire repartir."))
            }
        }
        if a.conseille == nil, !a.lot {
            l.append(RegleConseil(genre: .coter, force: 45, titre: "Vérifie ton prix", raison: "**\(euros(prix))**, mais **pas encore de cote** pour comparer."))
        } else if let age = a.ageCote, age >= 90, !l.contains(where: { $0.prix != nil }) {
            l.append(RegleConseil(genre: .coter, force: 32, titre: "Rafraîchis la cote", raison: "Elle date de **\(duree(age))**, les prix ont pu bouger."))
        }
        if a.surLbc, !a.surEbay, let j = a.jours, j >= 14, prix >= 15 {
            l.append(RegleConseil(genre: .ebay, force: 42, titre: "Mets-le aussi sur eBay", raison: "**\(duree(j)) sur Le Bon Coin** : la même annonce peut toucher **d'autres acheteurs**."))
        }
        if prix < 5, !a.lot, !a.dansUnLotEnLigne {
            l.append(RegleConseil(genre: .lot, force: 44, titre: "Vends-le dans un lot", raison: "À **\(euros(prix))**, le port coûte presque autant que l'article."))
        }
        if a.photos == 1, enLigne, !a.lot {
            l.append(RegleConseil(genre: .photos, force: 36, titre: "Ajoute des photos", raison: "**Une seule photo** : montre aussi le dos et l'état."))
        }
        // Tri stable : à force égale, l'ordre des règles.
        return l.enumerated().sorted { $0.element.force != $1.element.force ? $0.element.force > $1.element.force : $0.offset < $1.offset }.map(\.element)
    }

    /// Prix proposé pour supprimer puis remettre en ligne : la cote si l'article est au-dessus, sinon 10 % de moins.
    /// Pas sous le prix de vente rapide s'il est plus bas que le prix actuel ; toujours au moins 1 € de moins.
    static func prixRelance(_ prix: Double, conseille: Double?, rapide: Double?) -> Double? {
        guard prix >= 2 else { return nil }
        if let c = conseille.map(arrondi), c >= 1, c <= prix * 0.95, c <= prix - 1 { return c }
        let p = max(arrondi(prix * 0.9), rapide.map(arrondi) ?? 1)
        return p <= prix - 1 ? p : (prix - 1).rounded(.down)
    }

    /// Monter ou baisser le prix, jamais les deux. Rien si on discute déjà avec un acheteur, ou si le prix vient de changer.
    private static func prixConseille(_ a: FaitsArticle, _ prix: Double, _ enLigne: Bool, _ b: ReglesBaisse) -> RegleConseil? {
        guard (a.joursDepuisPrix ?? 99) >= min(7, b.jours) else { return nil }
        if a.conversations > 0 { return baisseLente(a, prix, enLigne, b) }
        // Une cote de plus de 6 mois ne sert plus à fixer un prix.
        let cote = (a.ageCote ?? 0) <= 180 ? a.conseille : nil
        let vues = a.vues ?? 0, favoris = a.favoris ?? 0, j = a.jours ?? 0

        if let c = cote, prix <= c * 0.85, j < b.jours {
            let p = arrondi(c)
            if p > prix {
                let interet = favoris >= 3 ? "**\(pl(favoris, "favori"))** et une cote" : "Sa cote est"
                return RegleConseil(genre: .monter, force: 64, titre: "Tu peux le monter à \(euros(p))", raison: "\(interet) à **\(euros(c))**, au-dessus de tes **\(euros(prix))**.", prix: p)
            }
        }
        guard !a.prixFerme, enLigne else { return nil }
        func perte(_ p: Double) -> String { sousAchat(a, p) }

        if let c = cote, prix >= c * 1.1, j >= 10 {
            let p = arrondi(c)
            if p <= prix - 1 {
                let vu = vues >= 10 ? "**\(pl(vues, "vue"))**, aucun message" : "**\(duree(j)) en ligne**, aucun message"
                return RegleConseil(genre: .baisser, force: 72, titre: "Baisse-le à \(euros(p))", raison: "\(vu), et sa cote est à **\(euros(c))**." + perte(p), prix: p)
            }
        }
        guard j < b.jours else { return baisseLente(a, prix, enLigne, b) }
        // Annonce récente, mais des favoris qui hésitent : petite baisse, jamais sous le prix de vente rapide de la cote.
        guard favoris >= 5, j >= 7 else { return nil }
        let p = max(arrondiFin(prix * b.part), cote == nil ? 1 : arrondi(a.rapide ?? 1))
        guard p <= prix - 1 else { return nil }
        return RegleConseil(genre: .baisser, force: 68, titre: "Essaie à \(euros(p))",
                            raison: "**\(favoris) personnes** l'ont en favori, mais **aucune n'a écrit** : un petit geste peut les décider." + perte(p), prix: p)
    }

    /// Sous le prix d'achat, on le dit.
    private static func sousAchat(_ a: FaitsArticle, _ p: Double) -> String {
        a.prixAchat.map { $0 > p ? " Tu passerais sous ton **prix d'achat** (\(euros($0)))." : "" } ?? ""
    }

    /// Ça ne part pas : une légère baisse, même si la cote est au-dessus. Les jours comptent depuis la première mise en vente
    /// (la remise en ligne ne les remet pas à zéro). Rien pendant une discussion, ni trop tôt après un autre prix.
    private static func baisseLente(_ a: FaitsArticle, _ prix: Double, _ enLigne: Bool, _ b: ReglesBaisse) -> RegleConseil? {
        guard enLigne, !a.prixFerme, a.conversationsRecentes == 0, let j = a.jours, j >= b.jours, (a.joursDepuisPrix ?? 99) >= b.jours else { return nil }
        // Le minimum choisi arrête la baisse à son niveau ; déjà dessous, plus rien à conseiller.
        let plancher = (a.ageCote ?? 0) <= 180 ? ((a.conseille ?? 0) * Double(b.plancher) / 100).rounded(.up) : 0
        let p = max(min(arrondiFin(prix * b.part), (prix - 1).rounded(.down)), plancher)
        guard p >= 1, p <= prix - 1 else { return nil }
        let f = a.favoris ?? 0, v = a.vues ?? 0
        let vu = f >= 3 ? ", **\(f) favoris**, mais toujours là" : v >= 60 ? ", **\(v) vues**, mais toujours là" : ", toujours là"
        let raison = "**En vente depuis \(duree(j))**" + vu + " : une **\(p >= prix * 0.9 ? "légère baisse" : "baisse")** peut le faire partir."
        return RegleConseil(genre: .baisser, force: 66, titre: "Essaie à \(euros(p))", raison: raison + sousAchat(a, p), prix: p)
    }
}
