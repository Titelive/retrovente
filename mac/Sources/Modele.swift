// RetroRevente en natif : le compte et les articles, lus et modifiés par l'API de retrorevente.fr (/api/…),
// avec la même session (cookie) que l'appli web. Aucune page web pour cette partie de l'app.
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import ImageIO
import SwiftUI
import Combine

// MARK: Données

struct Photo: Identifiable, Hashable { let id: String; var legende: String }

extension Article {
    /// Prix demandé changé : l'annonce suit tout de suite, comme sur le serveur (lots.mjs).
    /// Lot : la phrase « Vendus séparément, ils valent environ S : le lot est à P. » reprend le prix du lot et la somme
    /// des articles à l'unité (retirée si le lot n'est plus moins cher). Article seul : l'ancien prix cité (« 20 € »)
    /// devient le nouveau, les autres montants ne bougent pas.
    static func avecNouveauPrix(_ texte: String, ancien: Double?, nouveau: Double?, sommeLot: Double?) -> String {
        guard !texte.isEmpty else { return texte }
        let euros: (Double) -> String = { x in x == x.rounded() ? String(Int(x)) : String(format: "%.2f", x).replacingOccurrences(of: ".", with: ",") }
        if let somme = sommeLot {
            guard somme > 0, let r = texte.range(of: "Vendus séparément, ils valent environ [^\n]*? : le lot est à [^\n]*?€\\.", options: .regularExpression) else { return texte }
            let ph = (nouveau.map { $0 > 0 && $0 < somme } ?? false) ? "Vendus séparément, ils valent environ \(euros(somme.rounded())) € : le lot est à \(euros(nouveau!)) €." : ""
            var t = texte.replacingCharacters(in: r, with: ph)
            t = t.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            return t.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let a = ancien, let n = nouveau, a > 0, n > 0, a != n else { return texte }
        let motif = a == a.rounded() ? "\(Int(a))(?:[,.]00?)?" : "\(Int(a))[,.]" + String(String(format: "%.2f", a).suffix(2)).replacingOccurrences(of: "0$", with: "", options: .regularExpression) + "0?"
        guard let re = try? NSRegularExpression(pattern: "(^|[^\\d,.])" + motif + "(?=\\s?€)") else { return texte }
        return re.stringByReplacingMatches(in: texte, range: NSRange(texte.startIndex..., in: texte), withTemplate: "$1" + NSRegularExpression.escapedTemplate(for: euros(n)))
    }
    /// Prix non négociable : « Prix ferme, non négociable. » toujours écrit dans le texte de l'annonce (avant la liste
    /// des photos), une seule fois. Interrupteur coupé : la phrase ajoutée par l'app est retirée. Même règle que le serveur.
    static let phrasePrixFerme = "Prix ferme, non négociable."
    static func avecPrixFerme(_ texte: String, _ ferme: Bool) -> String {
        let ligne = try! NSRegularExpression(pattern: "^[ \\t]*Prix ferme, non n[ée]gociable\\.?[ \\t]*$", options: [.caseInsensitive, .anchorsMatchLines])
        if !ferme {
            guard ligne.firstMatch(in: texte, range: NSRange(texte.startIndex..., in: texte)) != nil else { return texte }
            var t = ligne.stringByReplacingMatches(in: texte, range: NSRange(texte.startIndex..., in: texte), withTemplate: "")
            t = t.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            while t.hasPrefix("\n") { t.removeFirst() }
            while let c = t.last, c.isWhitespace { t.removeLast() }
            return t
        }
        var d = texte
        while let c = d.last, c.isWhitespace { d.removeLast() }
        if d.range(of: "prix (ferme|fixe)|non[ -]n[ée]gociable", options: [.regularExpression, .caseInsensitive]) != nil { return d }
        var corps = d, photos = ""
        if let r = d.range(of: "\\n*Photos :\\n(\\d+\\. [^\\n]*(\\n|$))*\\s*$", options: .regularExpression) {
            corps = String(d[..<r.lowerBound]); while let c = corps.last, c.isWhitespace { corps.removeLast() }
            var p = String(d[r]); while p.hasPrefix("\n") { p.removeFirst() }; while let c = p.last, c.isWhitespace { p.removeLast() }
            photos = "\n\n" + p
        }
        return (corps.isEmpty ? phrasePrixFerme : corps + "\n" + phrasePrixFerme) + photos
    }
    /// Texte de l'annonce avec UNE seule section « Photos : » (une ligne par photo décrite) : toute liste numérotée
    /// ou section photo écrite par l'IA est retirée d'abord, pour ne jamais avoir de doublon.
    static func avecPhotos(_ texte: String, _ legendes: [String]) -> String {
        let entete = try! NSRegularExpression(pattern: "^\\W*(d[ée]tail des |description des |les )?photos?\\b[^\\n]{0,40}:\\W*$", options: [.caseInsensitive])
        let numero = try! NSRegularExpression(pattern: "^\\s*(photo\\s*)?\\d+\\s*[.):–-]\\s", options: [.caseInsensitive])
        let garde = texte.components(separatedBy: "\n").filter { l in
            let r = NSRange(l.startIndex..., in: l)
            return entete.firstMatch(in: l, range: r) == nil && numero.firstMatch(in: l, range: r) == nil
        }
        var t = garde.joined(separator: "\n").replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lignes = legendes.enumerated().filter { !$0.element.trimmingCharacters(in: .whitespaces).isEmpty }.map { "\($0.offset + 1). \($0.element)" }
        if !lignes.isEmpty { t += "\n\nPhotos :\n" + lignes.joined(separator: "\n") }
        return t
    }

    /// Annonce simple composée à partir des champs (même modèle que le serveur quand l'annonce est vide).
    static func titreSimple(_ a: Article) -> String { String([a.titre, a.plateforme].filter { !$0.isEmpty }.joined(separator: " ").prefix(100)) }
    static func texteSimple(_ a: Article) -> String {
        let etats = ["neuf": "Neuf.", "tres_bon": "Très bon état.", "bon": "Bon état.", "correct": "État correct.", "pieces": "Pour pièces."]
        let contenus = ["seul": "Cartouche ou disque seul.", "boite": "En boîte, sans notice.", "complet": "Complet : boîte et notice.", "boite_vide": "Boîte seule, sans le jeu."]
        let l1 = [a.titre, a.plateforme].filter { !$0.isEmpty }.joined(separator: ", ") + "."
        let contenu = Libelles.sansNotice(a.plateforme) && ["boite", "complet"].contains(a.contenu) ? "Complet en boîte (pas de notice papier sur cette console)." : contenus[a.contenu]
        return [l1, a.region.isEmpty ? nil : "Version " + a.region + ".", etats[a.etat], contenu, "Remise en main propre ou envoi."].compactMap { $0 }.joined(separator: "\n")
    }
}

/// Lot dont l'annonce propose encore un article vendu : à supprimer sur les sites (comme l'encart de l'accueil du site).
struct LotAEffacer: Hashable { var id, titre, annonce, annonceEbay: String; var defait: Bool }

/// Défaut réel de l'objet vu sur les photos (« film plastique du boîtier déchiré »), avec sa gravité : leger, marque, grave.
struct Defaut: Hashable { var texte: String; var gravite: String
    init(texte: String, gravite: String) { self.texte = texte; self.gravite = gravite }
    init?(_ d: [String: Any]) { guard let t = d["texte"] as? String, !t.isEmpty else { return nil }; texte = t; gravite = d["gravite"] as? String ?? "marque" }
    var brut: [String: String] { ["texte": texte, "gravite": gravite] }
}

struct Article: Identifiable, Hashable {
    var id: String = ""
    var titre = "", categorie = "jeux", plateforme = "", region = "", etat = "", contenu = ""
    var prixAchat: Double? = nil, prixDemande: Double? = nil, prixVente: Double? = nil, frais: Double? = nil
    var statut = "en_vente", titreAnnonce = "", texteAnnonce = "", annonce = "", notes = ""
    var dateMiseEnVente = "", dateVente = "", modifie = "", cree = "", remise = ""
    var photos: [Photo] = []
    var ia = false
    var cote: Cote? = nil
    // Comme sur le site : rareté, sites, lots, colis, champs des cartes et des films
    var rareteJeu = "", annonceEbay = "", numero = "", gradation = "", edition = "", annee = ""
    var marque = ""                        // objets connectés et autres objets (Apple, Sony…)
    var membres: [String]? = nil          // lot : ses articles (nil pour un article)
    var lots: [String] = []                // article : les lots qui le contiennent
    var themeNom = "", themeType = ""
    var alerteVendus = 0                   // lot : articles vendus à part
    var suivi = "", transporteur = "", livreLe = "", suiviLibelle = ""
    var coteLot = false                    // la cote conseille de vendre en lot
    var stats: [String: StatsSite] = [:]   // vues et favoris relevés sur les sites (« lbc », « ebay »), voir Stats.swift
    var histPrix: [JourPrix] = []          // prix demandé, un par changement, voir Evolution.swift
    var lotsAEffacer: [LotAEffacer] = []    // article vendu : les lots qui le proposent encore en ligne
    var defauts: [Defaut] = []              // défauts vus par l'IA sur les photos : ils baissent l'état et la cote
    var rangement = ""                      // où il est rangé (« boîte 3 ») : pour toi, jamais dans l'annonce
    var preuves: [Preuve] = []              // photos de preuve d'envoi, à part de la galerie, voir Preuves.swift
    var prixFerme = false                   // prix non négociable : dit dans l'annonce, offres écartées (voir OffresEcartees.swift)
    // Format de vente eBay : « fixe » (achat immédiat, par défaut) ou « enchere » (prix de départ, durée, achat immédiat facultatif).
    var formatEbay = "fixe", departEbay: Double? = nil, dureeEbay = 7, immediatEbay: Double? = nil

    init() {}
    init(_ d: [String: Any]) {
        func t(_ k: String) -> String { d[k] as? String ?? "" }
        func n(_ k: String) -> Double? { (d[k] as? NSNumber)?.doubleValue }
        id = t("id"); titre = t("titre"); categorie = t("categorie").isEmpty ? "jeux" : t("categorie")
        plateforme = t("plateforme"); region = t("region"); etat = t("etat"); contenu = t("contenu")
        prixAchat = n("prixAchat"); prixDemande = n("prixDemande"); prixVente = n("prixVente"); frais = n("frais")
        statut = t("statut").isEmpty ? "en_vente" : t("statut")
        titreAnnonce = t("titreAnnonce"); texteAnnonce = t("texteAnnonce"); annonce = t("annonce"); notes = t("notes")
        dateMiseEnVente = t("dateMiseEnVente"); dateVente = t("dateVente"); modifie = t("modifie")
        ia = d["ia"] as? Bool ?? false
        cree = t("cree"); remise = t("remise")
        cote = (d["cote"] as? [String: Any]).flatMap(Cote.init)
        if let l = d["photos"] as? [[String: Any]] {
            photos = l.compactMap { p in (p["id"] as? String).map { Photo(id: $0, legende: p["legende"] as? String ?? "") } }
        } else if d["photo"] as? Bool == true { photos = [Photo(id: "p0", legende: "")] }
        if d["photo"] as? Bool == false { photos = [] }
        rareteJeu = t("rareteJeu"); annonceEbay = t("annonceEbay"); numero = t("numero"); gradation = t("gradation")
        edition = t("edition"); annee = t("annee"); marque = t("marque")
        membres = d["articles"] as? [String]
        var l = d["lots"] as? [String] ?? []
        if let x = d["lot"] as? String, !x.isEmpty, !l.contains(x) { l.append(x) }
        lots = l
        if let th = d["theme"] as? [String: Any] { themeNom = th["nom"] as? String ?? ""; themeType = th["type"] as? String ?? "" }
        alerteVendus = ((d["alerte"] as? [String: Any])?["vendus"] as? [Any])?.count ?? 0
        suivi = t("suivi"); transporteur = t("transporteur"); livreLe = t("livreLe")
        suiviLibelle = (d["suiviEtat"] as? [String: Any])?["libelle"] as? String ?? ""
        coteLot = (d["cote"] as? [String: Any])?["lot"] as? Bool ?? false
        stats = Article.lireStats(d); histPrix = Article.lireHistPrix(d)
        defauts = (d["defauts"] as? [[String: Any]] ?? []).compactMap(Defaut.init)
        prixFerme = d["prixFerme"] as? Bool ?? false
        rangement = t("rangement"); preuves = (d["preuves"] as? [[String: Any]] ?? []).compactMap(Preuve.init)
        formatEbay = t("formatEbay") == "enchere" ? "enchere" : "fixe"
        departEbay = n("departEbay"); immediatEbay = n("immediatEbay"); dureeEbay = (d["dureeEbay"] as? NSNumber)?.intValue ?? 7
        lotsAEffacer = (d["lotsAEffacer"] as? [[String: Any]] ?? []).compactMap { e in
            guard let i = e["id"] as? String, !i.isEmpty else { return nil }
            return LotAEffacer(id: i, titre: e["titre"] as? String ?? "", annonce: e["annonce"] as? String ?? "",
                               annonceEbay: e["annonceEbay"] as? String ?? "", defait: e["defait"] as? Bool ?? false)
        }
    }
    var estLot: Bool { membres != nil }
    var vendu: Bool { ["vendu", "envoye", "recu"].contains(statut) }
    /// Prix affiché : le prix de vente une fois vendu, sinon le prix demandé.
    var prixAffiche: Double? { vendu ? prixVente : prixDemande }
    /// Valeur à l'unité : le prix demandé, sinon le prix conseillé de la cote.
    var valeur: Double? { prixDemande ?? cote?.conseille }
    /// Cartes, films, objets connectés et autres objets : pas de rareté de jeu, ni de boîte et notice.
    var sansRarete: Bool { ["cartes", "films", "connectes", "autres"].contains(categorie) }
    var estObjet: Bool { categorie == "connectes" || categorie == "autres" }
    var rangRarete: Int { sansRarete || estLot ? 0 : (["commun": 1, "peu_commun": 2, "rare": 3, "tres_rare": 4][rareteJeu] ?? 0) }
    /// Ligne sous le titre, comme sur le site.
    var ligne: String {
        let l: [String]
        switch categorie {
        case "cartes": l = [numero, plateforme, gradation]
        case "films": l = [Libelles.formatCourt(plateforme), edition.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces) ?? "", annee]
        case "connectes": l = [marque, plateforme, region]
        case "autres": l = [marque, plateforme]
        default: l = [plateforme, Libelles.contenuCourt[contenu] ?? ""]
        }
        return l.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    /// Champs envoyés au serveur (il fusionne avec la fiche existante).
    var envoi: [String: Any] {
        func p(_ x: Double?) -> Any { x.map { $0 as Any } ?? NSNull() }
        return ["titre": titre, "categorie": categorie, "plateforme": plateforme, "region": region, "etat": etat, "contenu": contenu,
                "prixAchat": p(prixAchat), "prixDemande": p(prixDemande), "prixVente": p(prixVente), "frais": p(frais),
                "statut": statut, "titreAnnonce": titreAnnonce, "texteAnnonce": texteAnnonce, "annonce": annonce, "notes": notes, "rangement": rangement, "ia": ia,
                "remise": remise, "cote": cote?.brut ?? NSNull(), "defauts": defauts.map(\.brut), "prixFerme": prixFerme,
                "formatEbay": formatEbay, "departEbay": p(departEbay), "dureeEbay": dureeEbay, "immediatEbay": p(immediatEbay), "photos": photos.map { ["id": $0.id, "legende": $0.legende] }]
    }
    var publiee: Bool { !annonce.isEmpty }
    var sousTitre: String { [plateforme, region].filter { !$0.isEmpty }.joined(separator: " · ") }
}

/// Cote estimée par l'IA (ventes conclues, annonces) : fourchette, prix conseillé, prix pour vendre vite, relevés.
struct Cote: Hashable {
    struct Releve: Hashable { let site: String, titre: String, prix: Double?, date: String, url: String }
    let bas: Double?, haut: Double?, conseille: Double?, rapide: Double?
    let resume: String, methode: String, date: String
    let releves: [Releve]
    let brut: NSDictionary
    init?(_ d: [String: Any]) {
        func n(_ k: String) -> Double? { (d[k] as? NSNumber)?.doubleValue }
        bas = n("bas"); haut = n("haut"); conseille = n("conseille"); rapide = n("rapide")
        guard bas != nil || conseille != nil else { return nil }
        resume = d["resume"] as? String ?? ""; methode = d["methode"] as? String ?? ""; date = d["date"] as? String ?? ""
        releves = (d["releves"] as? [[String: Any]] ?? []).map {
            Releve(site: $0["site"] as? String ?? "", titre: $0["titre"] as? String ?? "", prix: ($0["prix"] as? NSNumber)?.doubleValue,
                   date: $0["date"] as? String ?? "", url: $0["url"] as? String ?? "")
        }
        brut = d as NSDictionary
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

enum Libelles {
    /// Filtres de la liste, comme sur le site (« Vendus » réunit vendus, envoyés et reçus).
    static let statuts: [(String, String, String)] = [   // id, nom, symbole
        ("en_vente", "En vente", "tag"), ("reserve", "Réservés", "clock"), ("vendu", "Vendus", "checkmark.seal"),
        ("retire", "Retirés", "archivebox"),
    ]
    /// Le parcours d'une vente (menu de statut des cartes et de la fiche).
    static let ordreStatuts = ["en_vente", "reserve", "vendu", "envoye", "recu", "retire"]
    static func statut(_ s: String) -> String {
        ["en_vente": "En vente", "reserve": "Réservé", "vendu": "Vendu", "envoye": "Envoyé", "recu": "Reçu", "retire": "Retiré"][s] ?? s
    }
    static func aideStatut(_ s: String) -> String {
        ["en_vente": "Annonce en ligne, en attente d'un acheteur", "reserve": "Un acheteur s'est engagé, pas encore payé",
         "vendu": "Payé, reste à le remettre ou l'envoyer", "envoye": "Colis parti ou remis en main propre",
         "recu": "L'acheteur l'a bien reçu, vente bouclée", "retire": "Plus en vente, gardé dans ta liste"][s] ?? ""
    }
    static func symboleStatut(_ s: String) -> String {
        ["en_vente": "tag", "reserve": "clock", "vendu": "checkmark", "envoye": "shippingbox", "recu": "house", "retire": "archivebox"][s] ?? "tag"
    }
    /// Couleurs des statuts (fond, texte) : vert, jaune ou orange seulement, claires ou sombres selon l'apparence.
    /// Gardées : une couleur refaite à chaque affichage paraît nouvelle à SwiftUI, qui redessine alors toute la carte.
    private static let couleurs: [String: (fond: Color, texte: Color)] = [
        "bien": (.rrDyn(0xE6F6D2, 0x24401A), .rrDyn(0x1F5E12, 0xB5F09A)),      // tout va bien : vert
        "attend": (.rrDyn(0xFFF0B8, 0x4A3806), .rrDyn(0x6A4400, 0xFFD873)),    // ça attend : jaune
        "vendu": (.rrDyn(0xEFECFA, 0x2E2750), .rrDyn(0x2B2350, 0xE9E4FF)),     // vendu, à suivre
        "retire": (.rrDyn(0xEFECFA, 0x2E2750), .rrDyn(0x4B4470, 0xC4BEEA)),    // retiré : prune, jamais de gris
    ]
    static func couleursStatut(_ s: String) -> (fond: Color, texte: Color) {
        couleurs[["en_vente": "bien", "recu": "bien", "reserve": "attend", "vendu": "vendu", "envoye": "vendu"][s] ?? "retire"]!
    }
    static func couleurStatut(_ s: String) -> Color { couleursStatut(s).fond }
    static let rarete = ["commun": "Commun", "peu_commun": "Peu commun", "rare": "Rare", "tres_rare": "Très rare"]
    static let rareteGroupe = ["commun": "Communs", "peu_commun": "Peu communs", "rare": "Rares", "tres_rare": "Très rares"]
    static let contenuCourt = ["seul": "Jeu en loose", "boite": "En boîte", "complet": "Complet (CIB)", "boite_vide": "Boîte seule"]
    static let nomsCategories = ["jeux": "Jeux vidéo", "consoles": "Consoles", "accessoires": "Accessoires", "cartes": "Cartes Pokémon", "films": "Films", "connectes": "Objets connectés", "autres": "Autres objets"]
    static let typesTheme = ["licence": "Licence", "série": "Série", "studio": "Studio", "lignée": "Lignée", "univers": "Univers", "genre": "Genre", "petits prix": "Petits prix", "support": "Même console"]
    static func formatCourt(_ f: String) -> String { ["Blu-Ray 4K UHD": "4K UHD", "Blu-Ray 4K UHD + Blu-Ray": "4K UHD + Blu-Ray"][f] ?? f }
    static let categories: [(String, String)] = [("jeux", "Jeu vidéo"), ("consoles", "Console"), ("accessoires", "Accessoire"),
                                                 ("cartes", "Carte Pokémon"), ("films", "Film"), ("connectes", "Objet connecté"), ("autres", "Autre objet")]
    static func symboleCategorie(_ c: String) -> String {
        ["jeux": "gamecontroller", "consoles": "tv", "accessoires": "cable.connector", "cartes": "rectangle.portrait.on.rectangle.portrait",
         "films": "film", "connectes": "headphones", "autres": "shippingbox"][c] ?? "gamecontroller"
    }
    static let etats: [(String, String)] = [("", "Non précisé"), ("neuf", "Neuf"), ("tres_bon", "Très bon état"), ("bon", "Bon état"),
                                            ("correct", "État correct"), ("pieces", "Pour pièces")]
    static let contenus: [(String, String)] = [("", "Non précisé"), ("seul", "Jeu seul"), ("boite", "En boîte, sans notice"),
                                               ("complet", "Complet (boîte et notice)"), ("boite_vide", "Boîte seule")]
    /// Consoles récentes sans notice papier (Switch, PS5, Xbox Series) : un jeu en boîte est complet.
    static func sansNotice(_ plateforme: String) -> Bool { plateforme.range(of: #"switch|ps5|playstation 5|xbox series"#, options: [.regularExpression, .caseInsensitive]) != nil }
    static func contenus(pour plateforme: String) -> [(String, String)] {
        guard sansNotice(plateforme) else { return contenus }
        return [("", "Non précisé"), ("seul", "Jeu seul"), ("complet", "Complet en boîte"), ("boite_vide", "Boîte seule")]
    }
    /// Fabriqués une seule fois : en créer un par prix affiché coûtait plus cher que dessiner la carte.
    private static let euros: [NumberFormatter] = [0, 2].map { n in
        let f = NumberFormatter(); f.numberStyle = .currency; f.currencyCode = "EUR"; f.locale = Locale(identifier: "fr_FR")
        f.maximumFractionDigits = n; return f
    }
    static func prix(_ x: Double?) -> String {
        guard let x = x else { return "—" }
        return euros[x.rounded() == x ? 0 : 1].string(from: NSNumber(value: x)) ?? "\(x) €"
    }
}

struct Profil: Equatable {
    var email = "", nom = "", pseudo = "", avatar = "", lbc = "", adresse = "", cree = "", formule = "Découverte", formuleId = "gratuit"
    var quotaMax: Int? = nil, quotaUtilise = 0, emailOk = true, emailEnAttente = ""
    var fiscal = false, abonnement = "", statutAbonnement = "", finAbonnement = "", resiliation = false, paiement = false, client = false
    var usageLbc = 0
    var vendeur: [String: String] = [:]   // profil de vendeur : rythme, remise, echanges, prix, ton, note (comme sur le site)
    init() {}
    init(_ d: [String: Any]) {
        email = d["email"] as? String ?? ""; nom = d["nom"] as? String ?? email; avatar = d["avatar"] as? String ?? ""
        pseudo = d["pseudo"] as? String ?? ""; lbc = d["lbc"] as? String ?? ""; adresse = d["adresse"] as? String ?? ""; cree = d["cree"] as? String ?? ""
        emailOk = d["emailOk"] as? Bool ?? true; emailEnAttente = d["emailEnAttente"] as? String ?? ""
        paiement = d["paiement"] as? Bool ?? false; client = d["client"] as? Bool ?? false
        usageLbc = ((d["usage"] as? [String: Any])?["lbc"] as? NSNumber)?.intValue ?? 0
        vendeur = (d["vendeur"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
        if let f = d["formule"] as? [String: Any] {
            formule = f["nom"] as? String ?? formule; formuleId = f["id"] as? String ?? formuleId
            fiscal = f["fiscal"] as? Bool ?? false; abonnement = f["abonnement"] as? String ?? ""
            statutAbonnement = f["statut"] as? String ?? ""; finAbonnement = f["fin"] as? String ?? ""
            resiliation = (f["resiliation"] as? Bool) ?? ((f["resiliation"] as? String).map { !$0.isEmpty } ?? false)
        }
        if let q = d["quota"] as? [String: Any] { quotaMax = (q["max"] as? NSNumber)?.intValue; quotaUtilise = (q["utilise"] as? NSNumber)?.intValue ?? 0 }
    }
}

// MARK: API

enum API {
    static var serveur: String { Actions.serveurDefaut }
    /// Identifiant de cet appareil (même rôle que « rr-app » de l'appli web).
    static let appareil: String = {
        if let a = UserDefaults.standard.string(forKey: "rr-app"), a.count >= 16 { return a }
        let a = (UUID().uuidString + UUID().uuidString).lowercased().filter { $0.isLetter || $0.isNumber }.prefix(32)
        UserDefaults.standard.set(String(a), forKey: "rr-app"); return String(a)
    }()

    static func json(_ methode: String, _ chemin: String, _ corps: [String: Any]? = nil) async throws -> [String: Any] {
        let d = try await brut(methode, chemin, corps)
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
    }
    static func brut(_ methode: String, _ chemin: String, _ corps: [String: Any]? = nil) async throws -> Data {
        var r = URLRequest(url: URL(string: serveur + chemin)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        r.httpMethod = methode
        r.setValue(serveur, forHTTPHeaderField: "Origin")
        r.setValue(appareil, forHTTPHeaderField: "x-rr-app")
        if let c = corps { r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try JSONSerialization.data(withJSONObject: c) }
        let (d, rep) = try await URLSession.shared.data(for: r)
        let code = (rep as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(code) {
            let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            throw ErreurRR(message: j?["error"] as? String ?? "RetroRevente ne répond pas (erreur \(code)).", status: code)
        }
        return d
    }
    static func urlPhoto(_ article: String, _ photo: String, v: String = "") -> URL {
        URL(string: "\(serveur)/api/photo/\(article)/\(photo)" + (v.isEmpty ? "" : "?v=" + (v.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")))!
    }
}

/// Une image choisie par la personne, en JPEG « data: » (format attendu par l'API), au plus `max` pixels de côté.
func jpegData(_ image: NSImage, max: CGFloat = 2000, poids: Int = 2_000_000) -> String? {
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    var cote = max
    for _ in 0..<6 {
        let e = min(1, cote / CGFloat(Swift.max(cg.width, cg.height)))
        let w = Int(CGFloat(cg.width) * e), h = Int(CGFloat(cg.height) * e)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        // fond blanc : une photo avec de la transparence ne devient pas noire en JPEG
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let r = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: r)
        if let d = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) {
            let s = "data:image/jpeg;base64," + d.base64EncodedString()
            if s.count <= poids { return s }
        }
        cote *= 0.8
    }
    return nil
}

/// Images de l'API (avec la session), gardées en mémoire.
/// Fluidité : chaque photo est réduite à la taille où elle s'affiche (une vignette de carte n'a pas besoin des
/// 2000 px d'origine) et décodée hors du fil principal ; le défilement ne décode plus rien. Un même fichier n'est
/// téléchargé qu'une fois, même si plusieurs cartes le demandent en même temps.
@MainActor
final class Images {
    enum Taille: CGFloat { case mini = 240, vignette = 640, carte = 1040, grande = 1600, pleine = 0 }
    private static let images: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.totalCostLimit = 300 << 20; return c }()
    private static let donnees: NSCache<NSURL, NSData> = { let c = NSCache<NSURL, NSData>(); c.totalCostLimit = 150 << 20; return c }()
    private static var menageFait = false
    private static var enVol: [String: Task<NSImage?, Never>] = [:]
    private static var telechargements: [URL: Task<Data?, Never>] = [:]

    private static func cle(_ url: URL, _ t: Taille) -> NSString { "\(Int(t.rawValue))|\(url.absoluteString)" as NSString }
    /// Déjà prête : la vue l'affiche tout de suite, sans case vide le temps d'une image.
    static func enCache(_ url: URL, _ t: Taille = .carte) -> NSImage? { images.object(forKey: cle(url, t)) }

    /// Petites tailles : la vignette de 640 px préparée par le serveur, bien plus légère que la photo entière.
    private static func source(_ url: URL, _ t: Taille) -> URL {
        guard t == .mini || t == .vignette, url.path.hasPrefix("/api/photo/") else { return url }
        return URL(string: url.absoluteString + (url.query == nil ? "?" : "&") + "t=v") ?? url
    }
    static func charger(_ url: URL, _ t: Taille = .pleine) async -> NSImage? {
        let k = cle(url, t)
        if let i = images.object(forKey: k) { return i }
        if let e = enVol[k as String] { return await e.value }
        let tache = Task<NSImage?, Never> {
            guard let d = await telecharger(source(url, t)) else { return nil }
            let i = await Task.detached(priority: .userInitiated) { Images.decoder(d, t.rawValue) }.value
            if let i = i { images.setObject(i, forKey: k, cost: Int(i.size.width * i.size.height * 4)) }
            return i
        }
        enVol[k as String] = tache
        let i = await tache.value
        enVol[k as String] = nil
        return i
    }
    private static func telecharger(_ url: URL) async -> Data? {
        if let d = donnees.object(forKey: url as NSURL) { return d as Data }
        if let e = telechargements[url] { return await e.value }
        let tache = Task<Data?, Never> {
            if !menageFait { menageFait = true; Task.detached(priority: .background) { PhotosGardees.menage() } }
            if let d = await Task.detached(priority: .userInitiated, operation: { PhotosGardees.lire(url) }).value {
                donnees.setObject(d as NSData, forKey: url as NSURL, cost: d.count); return d
            }
            var r = URLRequest(url: url); r.setValue(API.appareil, forHTTPHeaderField: "x-rr-app")
            guard let (d, rep) = try? await URLSession.shared.data(for: r), (rep as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            donnees.setObject(d as NSData, forKey: url as NSURL, cost: d.count)
            Task.detached(priority: .utility) { PhotosGardees.ecrire(d, url) }
            return d
        }
        telechargements[url] = tache
        let d = await tache.value
        telechargements[url] = nil
        return d
    }
    /// Décodage réduit (ImageIO), orientation appliquée, pixels prêts : rien à décoder au moment de dessiner.
    nonisolated static func decoder(_ d: Data, _ max: CGFloat) -> NSImage? {
        guard let src = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        var o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceShouldCacheImmediately: true]
        if max > 0 { o[kCGImageSourceThumbnailMaxPixelSize] = max }
        else if let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            o[kCGImageSourceThumbnailMaxPixelSize] = Swift.max((p[kCGImagePropertyPixelWidth] as? Int) ?? 4000, (p[kCGImagePropertyPixelHeight] as? Int) ?? 4000)
        }
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, o as CFDictionary) else { return NSImage(data: d) }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
    static func oublier(_ url: URL) {
        for u in [url, source(url, .mini)] { donnees.removeObject(forKey: u as NSURL); PhotosGardees.retirer(u) }
        for t in [Taille.mini, .vignette, .carte, .grande, .pleine] { images.removeObject(forKey: cle(url, t)) }
    }
    static func toutOublier() { donnees.removeAllObjects(); images.removeAllObjects(); Task.detached { PhotosGardees.vider() } }
}

// MARK: État de l'appli

/// Dépôt « en coulisses » : Le Bon Coin est rempli sans être affiché, la personne valide dans l'app.
struct DepotEnCours: Identifiable, Equatable {
    enum Etape: Equatable {
        case remplissage(String)                 // message de progression
        case aide(String)                        // Le Bon Coin demande quelque chose : rien n'est montré sans l'accord
        case adresse(String)                     // Le Bon Coin demande où se trouve le bien : on la demande dans l'app
        case pret(bouton: String, payant: Bool)  // écran final atteint : on attend « Publier »
        case publication
    }
    let id: String; let titre: String
    var etape: Etape
}

/// Modifier ou supprimer une annonce Le Bon Coin en coulisses (voir Gestion.swift).
struct GestionAnnonce: Identifiable, Equatable {
    enum Action: Equatable { case modifier, supprimer }
    enum Etape: Equatable {
        case travail(String)       // message de progression
        case aide(String)          // Le Bon Coin demande quelque chose
        case pret(bouton: String)  // modification : écran final atteint, on attend « Enregistrer »
        case envoi
        case fait(String)
    }
    let id: String; let titre: String; let action: Action
    var etape: Etape
    var envoye = false   // le bouton final a été cliqué
}

/// Tout ce qui se commande au clavier : les menus et le panneau « Toutes les actions » (Clavier.swift) envoient, les écrans exécutent.
enum CommandeClavier: Equatable {
    enum Champ: Equatable { case titre, prix, annonce, notes, rangement }
    // Rubriques, liste et lots
    case rubrique(String?), tri(String), groupe(String), affichage(String), triSuivant, groupeSuivant, affichageSuivant, composerLot, ideesIA
    // Article ouvert, ou choisi avec les flèches dans la liste
    case ouvrir, statut(String), ecrire(Champ), prixFerme, voisin(Int), onglet(Int), rediger, coter, prendreCote, supprimer
    case categorie(String), etat(String), contenu(String), formatEbay(String), dureeEbay(Int)
    case suivreConseil, ecarterConseil, preuves
    case deposer, mettreAJour, voirLbc, relierLbc, oublierLbc, retirerLbc, relancerLbc, vendreEbay, voirEbay, relierEbay
    // Photos
    case agrandir, photosApp, photosFichier, retoucher, retoucherTout, pivoter, original, exporter, photoEnPremier, deplacerPhoto(Int), retirerPhoto
    // Messages
    case conversation(Int), proposition(Int), autresIdees, consigne, ecrireMessage, envoyer, fermerConversation, masquer, bloquer, supprimerConversation
    case vacances, relireMessages, repondreAlerte, alertePlusTard
}

@MainActor
final class Appli: ObservableObject {
    enum Etat { case chargement, deconnecte, connecte }
    @Published var etat: Etat = .chargement { didSet { if etat != oldValue { fenetre?.majActualisation() } } }
    /// Actualisations visibles en cours (bouton ↻, ⌘R, premier chargement) : la barre et les boutons s'animent.
    var actualise = 0 { willSet { prevenirActualisation() } didSet { fenetre?.majActualisation() } }
    /// Relecture de « Mes annonces » / Seller Hub en cours, en arrière-plan : le bouton ↻ continue de tourner.
    var releveEnCours = false { willSet { prevenirActualisation() } didSet { fenetre?.majActualisation() } }
    /// Sur Mac, seule la barre de titre montre l'actualisation : les écrans ne sont redessinés que s'ils affichent « Chargement… ».
    private func prevenirActualisation() {
        #if os(macOS)
        if articles.isEmpty { objectWillChange.send() }
        #else
        objectWillChange.send()
        #endif
    }
    @Published var profil = Profil()
    @Published var articles: [Article] = [] { didSet { index = Dictionary(articles.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a }); versionArticles += 1; messagerie.rattacher(self); suivreVentes() } }
    private(set) var versionArticles = 0          // change avec les articles : clé des calculs gardés (Fluidite.swift)
    let calculs = CalculsGardes()
    private(set) var index: [String: Int] = [:]   // id → position : parId en temps constant (appelé des centaines de fois par rendu)
    @Published var erreur: String? = nil
    @Published var fete: String? = nil        // titre de l'annonce publiée (confettis)
    @Published var compteOuvert = false
    @Published var ongletCompte: String? = nil   // onglet de « Mon compte » à montrer en l'ouvrant
    /// Rubrique affichée : « @accueil », « @trophees »…, un statut, ou nil pour tous les articles.
    @Published var rubrique: String? = "@accueil"
    /// Article choisi avec les flèches du clavier (contour orange), et la disposition de la liste à l'écran, rangée par rangée.
    @Published var curseur: String? = nil
    var rangees: [[String]] = []
    var colonnes = 1
    @Published var panneauActions = false    // « Toutes les actions » (⇧⌘P ou ?)
    let commandes = PassthroughSubject<CommandeClavier, Never>()
    let commandesMessages = PassthroughSubject<CommandeClavier, Never>()   // pour la colonne Messages, une fois affichée
    @Published var effacerOuvert = false       // bulle « lots à retirer des sites » de l'Accueil
    let conseilASuivre = PassthroughSubject<RegleConseil, Never>()          // pour la fiche ouverte (Conseils.swift)
    @Published var conseilsEcartes: [String: Double] = Appli.ecartesEnregistres()
    /// Acheteurs à relancer : ventes tombées à l'eau, acheteur de chaque vente, propositions faites (RelanceAcheteurs.swift).
    @Published var relances = MemoireRelances.charger()
    @Published var page: String? = nil       // trophees, bilan, compte (sinon : mes articles)
    @Published var notifications: [NotifRR] = Appli.notifsEnregistrees()   // cloche en haut à droite (Notifications.swift)
    @Published var nouveauOuvert = false
    @Published var nouveauMode = ""        // « film » : photo de jaquette ; « main » : fiche vide
    @Published var achatOuvert = false     // « Je l'achète ou pas ? » (Achat.swift)
    @Published var cartesOuvert = false    // plusieurs cartes Pokémon sur une photo
    /// Nouveaux messages et nouvelles offres : grandes alertes en haut de l'app, jusqu'à ton clic (MessagesFiche.swift).
    @Published var alertes: [AlerteMessage] = []
    /// Conversation à ouvrir dans la fiche qui s'affiche (clic sur une alerte ou une notification).
    @Published var conversationAOuvrir: String? = nil
    let messagerie = Messagerie()
    @Published var choixDepot = false        // « Déposer » : choisir l'article, le dépôt se fait en coulisses
    @Published var selection: String? = nil   // article ouvert
    /// Barre latérale cachée (⌃⌘S ou bouton des en-têtes), retenue d'une ouverture à l'autre.
    /// Barre latérale masquée mais montrée par-dessus la page (souris sur le bord gauche ou sur le bouton de la barre).
    @Published var barreSurvol = false
    /// Visionneuse ouverte : l'article et la photo affichée (par-dessus toute la fenêtre).
    @Published var visionneuse: (article: String, photo: Int)? = nil
    @Published var barreCachee = UserDefaults.standard.bool(forKey: "barreCachee") {
        didSet { UserDefaults.standard.set(barreCachee, forKey: "barreCachee") }
    }
    /// Dépôt en coulisses en cours (feuille de suivi). Le remettre à nil arrête les coulisses.
    @Published var depot: DepotEnCours? = nil {
        didSet { if depot == nil, oldValue != nil { fenetre?.finCoulisses() } }
    }
    // Liste, comme sur le site : tri et regroupement (gardés), idées de lots, composition d'un lot, recherche (⌘K)
    @Published var tri = UserDefaults.standard.string(forKey: "tri") ?? "recent" { didSet { UserDefaults.standard.set(tri, forKey: "tri") } }
    @Published var groupe = UserDefaults.standard.string(forKey: "groupe") ?? "" { didSet { UserDefaults.standard.set(groupe, forKey: "groupe") } }
    /// Présentation des articles : « tuiles » (cartes avec grande photo) ou « liste » (une ligne par article).
    @Published var affichage = UserDefaults.standard.string(forKey: "affichage") ?? "tuiles" { didSet { UserDefaults.standard.set(affichage, forKey: "affichage") } }
    @Published var idees: [IdeeLot] = []
    @Published var ideesIA = false
    @Published var ideesCharge = false
    var ideesCle = ""
    @Published var choix: [String]? = nil      // articles choisis pour un lot (nil : pas de composition en cours)
    @Published var choixTheme: IdeeLot? = nil
    @Published var recherche = ""              // Mac : champ de recherche en haut de la fenêtre (⌘K)
    @Published var enregistrerFiche = 0        // ⌘↩ (menu Fichier) : enregistre la fiche ouverte
    /// Petit message de confirmation (statut changé, lot créé…), dans son propre objet : il passe sans redessiner l'app.
    var message: String? { get { bandeau.texte } set { if newValue != bandeau.texte { bandeau.texte = newValue } } }
    let bandeau = TexteBandeau()
    var dernierChargement = Date.distantPast
    /// Annonces Le Bon Coin vues désactivées (article → lien vérifié), gardées d'une ouverture à l'autre.
    @Published var annoncesMortes: [String: String] = UserDefaults.standard.dictionary(forKey: "annoncesMortes") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(annoncesMortes, forKey: "annoncesMortes") }
    }
    let verif = VerifAnnonces()
    /// Annonces du Bon Coin vues en pause (article → numéro de l'annonce, jour où c'est vu), par la personne ou par l'app (Vacances.swift).
    @Published var pauses: [String: PauseAnnonce] = PauseAnnonce.lire() { didSet { PauseAnnonce.ecrire(pauses) } }
    let vacances = Vacances()                  // annonces en pause pendant une absence (Vacances.swift)
    /// Dernière lecture complète de « Mes annonces » (onglet En ligne) : les identifiants des annonces vues, et quand.
    var listeLbc: (ids: Set<String>, date: Date)?
    private var retraitsEnCours: Set<String> = []
    let releve = ReleveStats()                 // vues et favoris des annonces, relevés en arrière-plan
    let mails = LectureMails()                 // e-mails de vente Le Bon Coin / eBay (app Mail), avec ton accord
    @Published var gestion: GestionAnnonce? = nil {
        didSet { if gestion == nil, oldValue != nil { relance = nil; fenetre?.finCoulisses() } }
    }
    var relance: Relance?   // suppression suivie d'une remise en ligne moins chère (Relance.swift)
    weak var fenetre: Fenetre?

    func demarrer() async {
        // Captures automatiques (GitHub) : données d'exemple, sans réseau.
        if let d = ProcessInfo.processInfo.environment["RR_DEMO"], ["articles", "fiche", "fichevente", "ficheebay", "relance", "conseilprix", "nouveau", "compte", "depot", "gestion", "choixdepot", "fichelot", "adresse", "messages", "messageslot", "messagescolis", "messagesdispo", "messagesrefus", "alerte", "achat", "preuves"].contains(d) {
            profil = Profil(["email": "demo@retrorevente.fr", "nom": "Titelive", "pseudo": "Titelive", "cree": "2025-06-01T10:00:00Z",
                             "formule": ["nom": "Collectionneur", "id": "collectionneur", "fiscal": true, "abonnement": "collectionneur", "statut": "active"], "quota": ["max": NSNull(), "utilise": 37]])
            var ex: [[String: Any]] = [
                ["id": "a1", "titre": "Super Mario 64", "plateforme": "Nintendo 64", "region": "PAL EUR", "etat": "bon", "contenu": "complet", "prixDemande": 45, "statut": "en_vente", "modifie": "6", "cree": "2026-11-20", "rareteJeu": "peu_commun", "lots": ["l1"], "annonce": "https://www.leboncoin.fr/ad/jeux_video/3000000001",
                 "stats": ["lbc": ["vues": 128, "favoris": 7, "at": demoIl(2), "hist": [["j": demoJour(6), "v": 96, "f": 4], ["j": demoJour(0), "v": 128, "f": 7]]]],
                 "cote": ["bas": 38, "haut": 52, "conseille": 49, "rapide": 42, "date": "2026-11-20", "resume": "Ventes eBay conclues entre 38 et 52 € en complet ; annonces Le Bon Coin entre 40 et 60 €.",
                          "releves": [["site": "eBay", "titre": "Super Mario 64 complet PAL", "prix": 45, "date": "2026-11-02", "url": "https://www.ebay.fr/"], ["site": "PriceCharting", "titre": "Cote moyenne CIB", "prix": 48, "date": "2026-11-10", "url": "https://www.pricecharting.com/"]]]],
                ["id": "a2", "titre": "The Legend of Zelda: Ocarina of Time", "plateforme": "Nintendo 64", "region": "PAL EUR", "prixDemande": 39, "statut": "en_vente", "modifie": "5", "cree": "2026-11-19", "rareteJeu": "rare", "lots": ["l1"], "annonceEbay": "https://www.ebay.fr/itm/123456789",
                 "stats": ["ebay": ["vues": 54, "favoris": 3, "at": demoIl(3), "hist": [["j": demoJour(5), "v": 41, "f": 2], ["j": demoJour(0), "v": 54, "f": 3]]]]],
                ["id": "l1", "titre": "Lot Nintendo 64 : 11 jeux et 1 accessoire, Zelda, Mario, Banjo", "annonce": "https://www.leboncoin.fr/ad/jeux_video/3000000009", "plateforme": "Nintendo 64", "prixDemande": 75, "statut": "en_vente", "modifie": "7", "cree": "2026-11-21", "articles": ["a1", "a2"], "theme": ["nom": "Nintendo 64", "type": "support"],
                 "stats": ["lbc": ["vues": 342, "favoris": 19, "at": demoIl(1), "hist": [["j": demoJour(7), "v": 250, "f": 12], ["j": demoJour(0), "v": 342, "f": 19]]]]],
                ["id": "a8", "titre": "Perfect Dark", "plateforme": "Nintendo 64", "contenu": "seul", "prixDemande": 22, "prixVente": 20, "statut": "recu", "remise": "envoi", "transporteur": "colissimo", "suivi": "6A12345678901", "livreLe": "2026-11-18", "dateVente": "2026-11-14", "modifie": "0", "cree": "2026-10-02", "rareteJeu": "peu_commun"],
                ["id": "a9", "titre": "Conker's Bad Fur Day", "plateforme": "Nintendo 64", "contenu": "seul", "prixDemande": 185, "statut": "en_vente", "modifie": "0", "cree": "2026-11-10", "rareteJeu": "tres_rare"],
                ["id": "a3", "titre": "Game Boy Color Violette", "categorie": "consoles", "plateforme": "Game Boy Color", "prixDemande": 70, "statut": "reserve", "modifie": "4"],
                ["id": "a4", "titre": "Dracaufeu holo 4/102", "categorie": "cartes", "plateforme": "Set de base", "prixDemande": 180, "statut": "en_vente", "modifie": "3"],
                ["id": "a5", "titre": "Kirby 64: The Crystal Shards", "plateforme": "Nintendo 64", "prixDemande": 55, "prixVente": 55, "frais": 3, "statut": "vendu", "dateMiseEnVente": "2026-11-01", "dateVente": "2026-11-05", "modifie": "2"],
                ["id": "a7", "titre": "Pokémon Stadium", "plateforme": "Nintendo 64", "prixDemande": 30, "prixVente": 28, "statut": "envoye", "remise": "envoi", "transporteur": "mondial_relay", "suivi": "12345678", "dateVente": "2026-10-12", "modifie": "0", "cree": "2026-10-01"],
                ["id": "a6", "titre": "Manette DualShock 2", "categorie": "accessoires", "plateforme": "PlayStation 2", "prixDemande": 15, "statut": "en_vente", "modifie": "1"],
            ]
            // « fichevente » : en ligne sur les deux sites ; « ficheebay » : en ligne sur Le Bon Coin, pas encore sur eBay.
            if d == "fichevente" {
                ex[0]["annonceEbay"] = "https://www.ebay.fr/itm/123456789012"
                ex[0]["stats"] = ["lbc": ["vues": 128, "favoris": 7, "at": demoIl(2), "hist": demoHist(24, vues: 128, favoris: 7)],
                                  "ebay": ["vues": 61, "favoris": 4, "at": demoIl(3), "hist": demoHist(15, vues: 61, favoris: 4)]] as [String: Any]
            } else if d == "ficheebay" {
                ex[0]["stats"] = ["lbc": ["vues": 128, "favoris": 7, "at": demoIl(2), "hist": demoHist(40, vues: 128, favoris: 7)]] as [String: Any]
            }
            if d == "fichevente" || d == "ficheebay" { ex[0]["histPrix"] = [["j": demoJour(40), "p": 55], ["j": demoJour(9), "p": 45]] }
            // « preuves » : un article vendu aujourd'hui, rangé, dont une photo de preuve est déjà prise.
            if d == "preuves", let i = ex.firstIndex(where: { $0["id"] as? String == "a5" }) {
                ex[i]["rangement"] = "Boîte 3, étagère du haut"; ex[i]["dateVente"] = demoJour(0)
                ex[i]["preuves"] = [["id": "e1", "genre": "jeu", "le": "2026-12-29T14:05:00.000Z"]]
            }
            // RR_DEMO_NB : complète la liste jusqu'à ce nombre d'articles (présentation des longues listes).
            if let nb = Int(ProcessInfo.processInfo.environment["RR_DEMO_NB"] ?? "") {
                let jeux = ["Banjo-Kazooie", "Mario Kart 64", "GoldenEye 007", "Diddy Kong Racing", "Paper Mario", "Lylat Wars", "Yoshi's Story", "Donkey Kong 64"]
                for i in 0..<max(0, nb - ex.count) {
                    let vendu = i % 2 == 1
                    var x: [String: Any] = ["id": "n\(i)", "titre": jeux[i % jeux.count], "plateforme": "Nintendo 64", "contenu": "seul", "prixDemande": 20 + 5 * (i % 9),
                                            "statut": vendu ? "vendu" : "en_vente", "modifie": "0", "cree": "2026-09-01"]
                    if vendu { x["prixVente"] = 18 + 5 * (i % 9); x["dateVente"] = demoJour(Double(i * 6)) }
                    ex.append(x)
                }
            }
            // Des photos et un texte partout, sauf sur la manette : ses conseils le demandent.
            for i in ex.indices where ex[i]["id"] as? String != "a6" {
                ex[i]["photos"] = [["id": "p1", "legende": "Face"], ["id": "p2", "legende": "Dos"], ["id": "p3", "legende": "État"]]
                ex[i]["texteAnnonce"] = "\(ex[i]["titre"] as? String ?? ""), en bon état.\nRemise en main propre ou envoi."
            }
            articles = ex.map(Article.init); etat = .connecte
            idees = [IdeeLot(["theme": "Mario", "type": "série", "raison": "Une série se vend mieux réunie.", "articles": ["a1", "a2"], "cote": ["conseille": 78, "somme": 84, "ajust": -0.07]]),
                     IdeeLot(["theme": "Rareware", "type": "studio", "raison": "Les fans les cherchent ensemble.", "articles": ["a9", "a2"], "cote": ["conseille": 210, "somme": 224, "ajust": -0.06]])]
            if d == "fiche" { selection = "a1"; annoncesMortes = ["a1": articles.first { $0.id == "a1" }?.annonce ?? ""] }
            else if d == "fichevente" || d == "ficheebay" || d == "relance" || d == "conseilprix" { selection = "a1"; annoncesMortes = [:] }
            else if d == "fichelot" { selection = "l1"; annoncesMortes = ["l1": articles.first { $0.id == "l1" }?.annonce ?? ""] }
            else { annoncesMortes = [:] }
            if d == "preuves" { selection = "a5" }
            if d == "nouveau" { nouveauOuvert = true }
            if d == "achat" { achatOuvert = true }
            if d == "choixdepot" { choixDepot = true }
            if d == "gestion" { selection = "a1"; gestion = GestionAnnonce(id: "a1", titre: articles.first { $0.id == "a1" }?.titre ?? "", action: .modifier, etape: .pret(bouton: "Valider les modifications")) }
            if d == "messages" || d == "alerte" { selection = "a1"; messagerie.demo(); messagerie.rattacher(self) }
            if ["messagescolis", "messagesdispo", "messagesrefus"].contains(d) { demoRelance(d); if ProcessInfo.processInfo.environment["RR_DEMO_PAGE"] != nil { selection = nil } }
            if d == "messageslot" { selection = "l1"; annoncesMortes = [:]; messagerie.demoLot(); messagerie.rattacher(self) }
            if d == "alerte" {
                alertes = [AlerteMessage(cle: "c2", acheteur: "EM54Retro", annonce: "Super Mario 64", texte: "Voici l'offre de EM54Retro : 38 €", image: "", offre: 38, article: "a1"),
                           AlerteMessage(cle: "c3", acheteur: "Evelyne", annonce: "Dracaufeu holo 4/102", texte: "Vous feriez 150 € ?", image: "", offre: nil, article: "a4")]
            }
            if d == "adresse" { selection = "a3"; depot = DepotEnCours(id: "a3", titre: articles.first { $0.id == "a3" }?.titre ?? "", etape: .adresse("")) }
            if d == "depot" { selection = "a1"; depot = DepotEnCours(id: "a1", titre: articles.first { $0.id == "a1" }?.titre ?? "", etape: .pret(bouton: "Déposer sans booster mon annonce", payant: false)) }
            barreCachee = ProcessInfo.processInfo.environment["RR_DEMO_BARRE"] == "cachee"
            if ["accueil", "trophees", "bilan", "compte", "tous", "en_vente", "vendu"].contains(ProcessInfo.processInfo.environment["RR_DEMO_PAGE"] ?? "") { page = ProcessInfo.processInfo.environment["RR_DEMO_PAGE"] }
            return
        }
        do { try await chargerProfil(); etat = .connecte
            // Animation dès l'ouverture : la liste vide montre « Chargement de tes articles… », pas « Aucun article ».
            actualise += 1; await brancherLeBonCoin(); await recharger(anime: true); actualise -= 1; prechaufferMessages() }
        catch let e as ErreurRR where e.status == 401 { etat = .deconnecte }
        catch { etat = .deconnecte; erreur = (error as? ErreurRR)?.message ?? "Pas de connexion à RetroRevente." }
    }
    func chargerProfil() async throws { let p = Profil(try await API.json("GET", "/api/moi")); if p != profil { profil = p } }
    /// `anime` : la barre bleue glisse et les boutons ↻ tournent (au moins 0,8 s, pour que ça se voie) ;
    /// `confirme` : un petit bandeau « Articles à jour » à la fin (actualisation demandée à la main).
    func recharger(anime: Bool = false, confirme: Bool = false) async {
        guard anime else { _ = await lireArticles(); return }
        if confirme && actualise > 0 { return }   // double clic : une seule actualisation
        let debut = Date(); actualise += 1
        let ok = await lireArticles()
        let reste = 0.8 - Date().timeIntervalSince(debut)
        if reste > 0 { try? await Task.sleep(nanoseconds: UInt64(reste * 1_000_000_000)) }
        actualise -= 1
        if ok && confirme && actualise == 0 {
            let n = articles.count
            message = n == 0 ? "Articles à jour" : "Articles à jour : \(n) article\(n > 1 ? "s" : "")"
        }
    }
    /// ↻ et ⌘R : tout est relu. Les fiches et le compte sur RetroRevente, puis, en arrière-plan, « Mes annonces » de
    /// Le Bon Coin et Seller Hub d'eBay (vues, favoris, prix, annonces encore sans lien), les annonces liées absentes de
    /// « Mes annonces » (vendues, expirées ?) et la messagerie.
    func toutActualiser() async {
        if ProcessInfo.processInfo.environment["RR_DEMO"] == nil {
            releve.appli = self; verif.appli = self
            releve.releverMaintenant(manuel: true)
            messagerie.recharger()
            mails.appli = self; mails.lire()
        }
        await recharger(anime: true, confirme: true)
        try? await chargerProfil()
    }
    /// La messagerie Le Bon Coin relue en arrière-plan toutes les 10 minutes (même app en fond) :
    /// nouveaux messages notifiés et statuts des ventes mis à jour tout seuls (Ventes.swift).
    private func veilleMessagerie() {
        guard ProcessInfo.processInfo.environment["RR_DEMO"] == nil, Appli.minuterieMessagerie == nil else { return }
        Appli.minuterieMessagerie = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor in
                // jamais pendant que tu lis ou écris une conversation dans une fiche
                guard let s = self, s.etat == .connecte, s.messagerie.ouverte == nil else { return }
                s.messagerie.recharger()
            }
        }
    }
    private static var minuterieMessagerie: Timer?
    /// « Mes annonces » relue : une annonce liée qui y figure est en ligne ; une annonce liée qui n'y figure plus (liste lue
    /// en entier) est revérifiée tout de suite sur sa page.
    func annoncesRelues(_ ids: Set<String>, complet: Bool) {
        if complet { listeLbc = (ids, Date()) }
        for a in articles where !a.annonce.isEmpty && ["en_vente", "reserve"].contains(a.statut) {
            let ad = a.annonce.split(separator: "/").last.map(String.init) ?? ""
            if ids.contains(ad) { if annoncesMortes[a.id] != nil { annoncesMortes[a.id] = nil } }
            else if complet && annoncesMortes[a.id] == a.annonce { annonceSupprimee(a) }
            else if complet { verif.appli = self; verif.verifierMaintenant(a) }
        }
    }
    /// Annonce supprimée sur Le Bon Coin (et pas vendue : voir ses conversations) : sa page est désactivée (vu deux fois d'affilée, pas expirée) et elle n'est plus
    /// dans « Mes annonces » lue en entier il y a moins de 2 h. L'article (ou le lot) passe tout seul en Retiré ; les jeux
    /// d'un lot gardent leur statut et restent en vente à l'unité. Rien ne bouge s'il est réservé (vente en cours) ou
    /// encore en ligne sur eBay.
    func annonceSupprimee(_ a: Article) {
        let ad = a.annonce.split(separator: "/").last.map(String.init) ?? ""
        guard a.statut == "en_vente", !enAttente(a), !enPause(a), a.annonceEbay.isEmpty, !ad.isEmpty, annoncesMortes[a.id] == a.annonce,
              !verif.expiree(a), let l = listeLbc, Date().timeIntervalSince(l.date) < 7200, !l.ids.contains(ad),
              !retraitsEnCours.contains(a.id), relance?.id != a.id else { return }
        retraitsEnCours.insert(a.id)
        Task { @MainActor in
            // Une annonce vendue disparaît aussi : les conversations de cet article disent si c'est une vente (alors Vendu,
            // par Ventes.swift) ; un fil illisible remet la décision au prochain relevé.
            let convs = messagerie.conversations.filter { articlePour($0.lignes.joined(separator: " "))?.id == a.id }.prefix(3)
            for c in convs {
                guard let f = await messagerie.lireFilEnFond(c) else { retraitsEnCours.remove(a.id); return }
                if Appli.venteDansFil(f) {
                    signauxFil(f); retraitsEnCours.remove(a.id); return
                }
            }
            guard parId(a.id)?.statut == "en_vente" else { retraitsEnCours.remove(a.id); return }
            await changerStatut(a, "retire")
            retraitsEnCours.remove(a.id)
            guard parId(a.id)?.statut == "retire" else { return }
            let jeux = a.estLot ? " Ses jeux restent en vente à l'unité." : ""
            noter("Annonce supprimée", "« \(a.titre) » n'est plus sur Le Bon Coin : passé en Retiré.\(jeux)", symbole: "archivebox", cible: .article, article: a.id)
        }
    }
    private func lireArticles() async -> Bool {
        do {
            let d = try await API.brut("GET", "/api/objets")
            // Lecture et comparaison hors du fil principal : la relecture régulière ne saccade plus un défilement en cours.
            let version = versionArticles, avant = articles
            let lu = try await Task.detached(priority: .userInitiated) { () throws -> (l: [Article], change: Bool) in
                let j = try JSONSerialization.jsonObject(with: d) as? [String: Any] ?? [:]
                let l = (j["objets"] as? [[String: Any]] ?? []).map(Article.init).sorted { $0.modifie > $1.modifie }
                return (l, l != avant)
            }.value
            // Modifiés entre-temps (prix, statut) : comparer à ce qui est là maintenant.
            if (version == versionArticles ? lu.change : lu.l != articles) { articles = lu.l }   // rien de changé : la grille n'est pas redessinée
            dernierChargement = Date()
            verif.appli = self; verif.planifier(articles)
            releve.appli = self; releve.planifier(articles)
            vacances.appli = self; vacances.verifier()
            veilleMessagerie()
            mails.appli = self; mails.demarrer()
            return true
        } catch { signaler(error); return false }
    }
    func connecter(email: String, motdepasse: String) async throws {
        _ = try await API.json("POST", "/api/connexion", ["email": email, "motdepasse": motdepasse])
        try await chargerProfil(); etat = .connecte
        actualise += 1; await brancherLeBonCoin(force: true); await recharger(anime: true); actualise -= 1; prechaufferMessages()
    }
    /// La messagerie Le Bon Coin se charge en fond (cachée) dès la connexion, puis se relit toutes les 30 s : chaque fiche
    /// a ses conversations prêtes, et un nouveau message ou une nouvelle offre est signalé tout de suite.
    func prechaufferMessages() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard etat == .connecte, let f = fenetre else { return }
            messagerie.demarrer(f)
        }
    }
    func oubli(email: String) async throws { _ = try await API.json("POST", "/api/oubli", ["email": email]) }
    func deconnecter() async {
        _ = try? await API.json("DELETE", "/api/extension/cle")
        _ = try? await API.json("POST", "/api/deconnexion")
        Stockage.partage.effacer(["cle", "email"])
        HTTPCookieStorage.shared.cookies(for: URL(string: API.serveur)!)?.forEach(HTTPCookieStorage.shared.deleteCookie)
        Images.toutOublier(); articles = []; profil = Profil(); selection = nil; compteOuvert = false; etat = .deconnecte
    }
    /// Le panneau Le Bon Coin (remplissage, réponses IA) utilise une clé rre_ : l'app la crée toute seule.
    func brancherLeBonCoin(force: Bool = false) async {
        if !force, !(Stockage.partage.texte("cle") ?? "").isEmpty { return }
        guard let j = try? await API.json("POST", "/api/extension/cle"), let cle = j["cle"] as? String else { return }
        Stockage.partage.ecrire(["cle": cle, "serveur": API.serveur, "email": profil.email])
    }

    func enregistrer(_ a: Article) async -> Article? {
        do {
            let j = try await API.json("PUT", "/api/objets/\(a.id)", ["objet": a.envoi])
            let n = Article(j["objet"] as? [String: Any] ?? [:]); remplacer(n); return n
        } catch { signaler(error); return nil }
    }
    /// Relie (ou oublie, lien vide) l'annonce eBay d'un article : seul ce champ part, le reste de la fiche ne bouge pas.
    func lierEbay(_ a: Article, _ lien: String) async -> Article? {
        do {
            let j = try await API.json("PUT", "/api/objets/\(a.id)", ["objet": ["annonceEbay": lien]])
            let n = Article(j["objet"] as? [String: Any] ?? [:]); remplacer(n); return n
        } catch { signaler(error); return nil }
    }
    func creer(_ a: Article, photo: String?) async -> Article? {
        var corps: [String: Any] = ["objet": a.envoi]
        if let p = photo { corps["photo"] = p }
        do {
            let j = try await API.json("POST", "/api/objets", corps)
            let n = Article(j["objet"] as? [String: Any] ?? [:]); articles.insert(n, at: 0)
            try? await chargerProfil(); return n
        } catch { signaler(error); return nil }
    }
    /// Fiche créée à partir de champs bruts (cartes repérées sur une photo de classeur).
    func creerBrut(_ objet: [String: Any], photo: String?) async throws -> Article {
        var corps: [String: Any] = ["objet": objet]
        if let p = photo { corps["photo"] = p }
        let j = try await API.json("POST", "/api/objets", corps)
        let n = Article(j["objet"] as? [String: Any] ?? [:]); articles.insert(n, at: 0); return n
    }
    /// « C'est fait » : l'annonce du lot est supprimée sur les sites.
    func lotEfface(article: String, lot: String) async {
        do {
            let j = try await API.json("PUT", "/api/objets/\(article)", ["objet": [String: Any](), "lotEfface": lot])
            remplacer(Article(j["objet"] as? [String: Any] ?? [:])); message = "Noté : l'annonce du lot est effacée."
        } catch { signaler(error) }
    }
    func supprimer(_ a: Article) async {
        do { _ = try await API.json("DELETE", "/api/objets/\(a.id)"); articles.removeAll { $0.id == a.id }; if selection == a.id { selection = nil } }
        catch { signaler(error) }
    }
    @discardableResult func ajouterPhoto(_ a: Article, _ data: String) async -> Bool {
        do { let j = try await API.json("POST", "/api/objets/\(a.id)/photos", ["photo": data]); remplacer(Article(j["objet"] as? [String: Any] ?? [:])); return true }
        catch { signaler(error); return false }
    }
    // MARK: Retouche des photos (comme le bouton « Retoucher » du site)

    /// Photo retouchée : l'original et la retouche, gardés le temps de la session pour revenir en arrière.
    struct Retouche { var original: String; var retouchee: String; var voitOriginal = false }
    @Published var retouches: [String: Retouche] = [:]          // « article/photo »
    @Published var retoucheEnCours: Set<String> = []
    static func cle(_ a: Article, _ p: Photo) -> String { a.id + "/" + p.id }

    /// La photo telle qu'elle est sur le serveur, en JPEG « data: » (au plus 2400 px, comme le site).
    private func donneesPhoto(_ a: Article, _ p: Photo) async -> String? {
        guard let i = await Images.charger(API.urlPhoto(a.id, p.id, v: a.modifie), .pleine) else { return nil }
        return jpegData(i, max: 2400, poids: 1_500_000)
    }
    @discardableResult private func remplacerPhoto(_ a: Article, _ p: Photo, _ data: String) async -> Bool {
        do {
            let j = try await API.json("PUT", "/api/objets/\(a.id)/photos/\(p.id)", ["photo": data])
            Images.oublier(API.urlPhoto(a.id, p.id, v: a.modifie))
            remplacer(Article(j["objet"] as? [String: Any] ?? [:])); return true
        } catch { signaler(error); return false }
    }
    /// Retoucher : fond, lumière, cadrage, toujours depuis la photo d'origine. L'original reste à un clic.
    func retoucher(_ a: Article, _ p: Photo) async {
        let k = Appli.cle(a, p)
        guard !retoucheEnCours.contains(k) else { return }
        retoucheEnCours.insert(k); defer { retoucheEnCours.remove(k) }
        var source = retouches[k]?.original
        if source == nil { source = await donneesPhoto(a, p) }
        guard let base = source else { erreur = "Photo illisible."; return }
        do {
            let j = try await API.json("POST", "/api/ia/nettoyer", ["photo": base, "rotation": 0])
            guard let nouvelle = j["photo"] as? String, !nouvelle.isEmpty else { erreur = "Retouche impossible."; return }
            if await remplacerPhoto(a, p, nouvelle) {
                retouches[k] = Retouche(original: base, retouchee: nouvelle)
                message = "Photo retouchée. L'original est gardé : « Original » pour y revenir."
            }
        } catch { signaler(error) }
    }
    /// Toutes les photos de la fiche, l'une après l'autre (celles déjà retouchées sont gardées telles quelles).
    @Published var retoucheTout: String? = nil   // id de l'article en cours
    func retoucherTout(_ a: Article) async {
        guard retoucheTout == nil else { return }
        retoucheTout = a.id; defer { retoucheTout = nil }
        var faites = 0
        // Toutes les photos, même déjà retouchées : chacune repart de son original (une retouche améliorée s'applique).
        for p in a.photos {
            guard let actuel = parId(a.id) else { break }
            let avant = retouches[Appli.cle(a, p)]?.retouchee
            await retoucher(actuel, p)
            if let r = retouches[Appli.cle(a, p)], r.retouchee != avant { faites += 1 }
        }
        message = faites == 0 ? "Toutes les photos étaient déjà retouchées." : "\(faites) photo\(faites > 1 ? "s" : "") retouchée\(faites > 1 ? "s" : ""). Les originaux sont gardés : « Original » pour y revenir."
    }
    /// Photos retouchées de la fiche, et combien montrent en ce moment leur original.
    func etatRetouches(_ a: Article) -> (retouchees: Int, originaux: Int) {
        let l = a.photos.compactMap { retouches[Appli.cle(a, $0)] }
        return (l.count, l.filter(\.voitOriginal).count)
    }
    /// Toutes les photos de la fiche d'un coup : originaux (original = true) ou retouches.
    func originalTout(_ a: Article, original: Bool) async {
        guard retoucheTout == nil else { return }
        retoucheTout = a.id; defer { retoucheTout = nil }
        var n = 0
        for p in a.photos {
            guard let r = retouches[Appli.cle(a, p)], r.voitOriginal != original, let actuel = parId(a.id) else { continue }
            await basculerOriginal(actuel, p)
            n += 1
        }
        message = n == 0 ? "Aucune photo à changer." : original
            ? "\(n) photo\(n > 1 ? "s" : "") remise\(n > 1 ? "s" : "") en original. « Retouches » pour revenir aux photos retouchées."
            : "\(n) photo\(n > 1 ? "s" : "") retouchée\(n > 1 ? "s" : "") de nouveau."
    }
    /// Original ⇄ retouchée.
    func basculerOriginal(_ a: Article, _ p: Photo) async {
        let k = Appli.cle(a, p)
        guard var r = retouches[k] else { return }
        if await remplacerPhoto(a, p, r.voitOriginal ? r.retouchee : r.original) { r.voitOriginal.toggle(); retouches[k] = r }
    }
    /// Un quart de tour dans le sens des aiguilles d'une montre (l'original retouché tourne avec).
    func pivoter(_ a: Article, _ p: Photo) async {
        let k = Appli.cle(a, p)
        guard let cur = await donneesPhoto(a, p), let t = Appli.tourner(cur) else { erreur = "Rotation impossible."; return }
        if await remplacerPhoto(a, p, t), var r = retouches[k] {
            if let o = Appli.tourner(r.original), let n = Appli.tourner(r.retouchee) { r.original = o; r.retouchee = n; retouches[k] = r } else { retouches[k] = nil }
        }
    }
    nonisolated static func tourner(_ data: String) -> String? {
        guard let b = data.split(separator: ",").last, let d = Data(base64Encoded: String(b)), let i = NSImage(data: d),
              let cg = i.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: nil, width: cg.height, height: cg.width, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        // repère CoreGraphics (origine en bas à gauche) : quart de tour horaire
        ctx.translateBy(x: 0, y: CGFloat(cg.width)); ctx.rotate(by: -.pi / 2)
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let r = ctx.makeImage() else { return nil }
        return jpegData(NSImage(cgImage: r, size: NSSize(width: r.width, height: r.height)), max: 2400, poids: 1_500_000)
    }
    /// Exporter les photos de l'article dans un dossier, en JPEG numérotés.
    func exporterPhotos(_ a: Article) async {
        #if os(iOS)
        // iPhone : les photos vont dans l'app Photos.
        var n = 0
        for p in a.photos {
            guard let img = await Images.charger(API.urlPhoto(a.id, p.id, v: a.modifie), .pleine) else { continue }
            UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil); n += 1
        }
        message = n > 0 ? "\(n) photo\(n > 1 ? "s" : "") enregistrée\(n > 1 ? "s" : "") dans Photos." : "Aucune photo enregistrée."
        #else
        let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.canCreateDirectories = true; o.prompt = "Exporter ici"
        o.message = "Choisis où enregistrer les \(a.photos.count) photo\(a.photos.count > 1 ? "s" : "") de « \(a.titre) »"
        guard o.runModal() == .OK, let dossier = o.url else { return }
        let nom = a.titre.replacingOccurrences(of: "[/:\\\\]", with: "-", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        var n = 0
        for (i, p) in a.photos.enumerated() {
            guard let img = await Images.charger(API.urlPhoto(a.id, p.id, v: a.modifie), .pleine), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let d = NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.92]) else { continue }
            if (try? d.write(to: dossier.appendingPathComponent("\(nom.isEmpty ? "Photo" : nom) \(i + 1).jpg"))) != nil { n += 1 }
        }
        message = n > 0 ? "\(n) photo\(n > 1 ? "s" : "") exportée\(n > 1 ? "s" : "") dans « \(dossier.lastPathComponent) »." : "Aucune photo exportée."
        if n > 0 { NSWorkspace.shared.activateFileViewerSelecting([dossier]) }
        #endif
    }

    func retirerPhoto(_ a: Article, _ p: Photo) async {
        do {
            let j = try await API.json("DELETE", "/api/objets/\(a.id)/photos/\(p.id)")
            Images.oublier(API.urlPhoto(a.id, p.id)); remplacer(Article(j["objet"] as? [String: Any] ?? [:]))
        } catch { signaler(error) }
    }
    func identifier(_ photo: String, indice: String = "") async throws -> Article {
        let j = try await API.json("POST", "/api/ia/identifier", indice.isEmpty ? ["photo": photo] : ["photo": photo, "indice": indice])
        let o = j["objet"] as? [String: Any] ?? [:]
        var a = Article(o); a.ia = true
        if let r = o["remarques"] as? String, !r.isEmpty { a.notes = r }
        // L'IA rédige le titre et le texte de l'annonce (« annonce » et « description ») : on les garde dans la fiche.
        if a.titreAnnonce.isEmpty, let t = o["annonce"] as? String { a.titreAnnonce = t }
        if a.texteAnnonce.isEmpty, let d = o["description"] as? String { a.texteAnnonce = d }
        return a
    }
    /// Titre et texte de l'annonce rédigés par l'IA à partir de la fiche (comme le dialogue de la fiche sur le site).
    /// Sans réponse de l'IA : une annonce simple composée à partir des champs.
    struct Redaction { var titre: String; var texte: String; var etat: String?; var legendes: [String]; var defauts: [Defaut]? = nil }
    /// Notes de la fiche après des défauts vus sur les photos : les phrases qui disent le contraire (« sans défaut »,
    /// « en bon état », « impeccable »…) sont retirées, le reste est gardé, et chaque défaut est ajouté s'il n'y est pas.
    /// Les défauts vus à la description précédente (`anciens`) sont retirés d'abord : une réécriture ne les ajoute pas en double
    /// (Jet Force Gemini : « Petite rayure sombre… » puis « Petite rayure et point sombre… » à la suite).
    static func notesAvecDefauts(_ notes: String, _ d: [Defaut], anciens: [Defaut] = []) -> String {
        let vieux = Set(anciens.map { $0.texte.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". ")) })
        var notes = notes
        if !vieux.isEmpty {
            var gardees: [String] = []
            notes.enumerateSubstrings(in: notes.startIndex..., options: .bySentences) { p, _, _, _ in
                guard let p = p?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty else { return }
                if !vieux.contains(p.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))) { gardees.append(p) }
            }
            notes = gardees.joined(separator: " ")
        }
        guard !d.isEmpty else { return notes }
        let contraire = try? NSRegularExpression(pattern: "sans (aucun )?défaut|aucun défaut|(très )?bon état|impeccable|parfait|comme neuf|intact", options: [.caseInsensitive])
        var phrases: [String] = []
        notes.enumerateSubstrings(in: notes.startIndex..., options: .bySentences) { p, _, _, _ in
            guard let p = p?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty else { return }
            if contraire?.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)) == nil { phrases.append(p) }
        }
        let bas = notes.lowercased()
        for x in d where !bas.contains(x.texte.lowercased()) {
            phrases.append(x.texte.prefix(1).uppercased() + x.texte.dropFirst() + ".")
        }
        return phrases.joined(separator: " ")
    }
    /// Le moins bon des deux états (neuf < très bon < bon < correct < pour pièces) : un défaut ne fait que baisser l'état.
    static func pireEtat(_ a: String, _ b: String) -> String {
        let rang = ["neuf": 0, "tres_bon": 1, "bon": 2, "correct": 3, "pieces": 4]
        guard let x = rang[a] else { return b }; guard let y = rang[b] else { return a }
        return x >= y ? a : b
    }
    /// Légendes de chaque photo de l'article (l'IA regarde les photos une par une).
    func legender(_ a: Article) async -> (legendes: [String], code: String, defauts: [Defaut]?, etatMax: String) {
        var datas: [String] = []
        // Le serveur refuse un envoi de plus de 4 Mo : toutes les photos ensemble doivent tenir dans ~3,2 Mo.
        // (Avant, 8 photos à 900 Ko étaient refusées : l'IA n'avait aucune légende et inventait sa propre liste.)
        let poids = min(450_000, 3_200_000 / max(1, min(8, a.photos.count)))
        for p in a.photos.prefix(8) {
            // Une photo illisible : on s'arrête là, pour que chaque légende reste en face de sa photo.
            guard let (d, _) = try? await URLSession.shared.data(from: API.urlPhoto(a.id, p.id)), let i = NSImage(data: d), let j = jpegData(i, max: 1200, poids: poids) else { break }
            datas.append(j)
        }
        // L'id de l'article et de ses photos : le serveur lit ses propres fichiers (une copie refaite ici arrivait parfois toute noire).
        let ids = a.photos.prefix(8).map(\.id)
        guard !datas.isEmpty, let j = try? await API.json("POST", "/api/ia/legender", ["photos": datas, "objet": ["id": a.id, "photoIds": ids, "titre": a.titre, "plateforme": a.plateforme, "categorie": a.categorie]]) else { return ([], "", nil, "") }
        // « code » : « non_utilise » ou « utilise » quand une photo montre un code (téléchargement, DLC, bonus), "" sinon.
        // « defauts » : défauts réels vus sur l'ensemble des photos ; « etatMax » : le meilleur état qu'ils permettent.
        let defauts = (j["defauts"] as? [[String: Any]]).map { $0.compactMap(Defaut.init) }
        return ((j["legendes"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespaces) }, j["code"] as? String ?? "", defauts, j["etatMax"] as? String ?? "")
    }
    /// Titre et texte de l'annonce rédigés par l'IA à partir de la fiche ET de chaque photo, décrite une par une.
    /// Sans réponse de l'IA : une annonce simple composée à partir des champs.
    func rediger(_ a: Article) async -> Redaction {
        let (legendes, code, defauts, etatMax) = await legender(a)
        if legendes.allSatisfy({ $0.isEmpty }), !a.photos.isEmpty { message = "Les photos n'ont pas pu être décrites cette fois : l'annonce est rédigée sans la liste des photos." }
        var fiche: [String: Any] = [:]
        let e = a.envoi
        for k in ["titre", "plateforme", "region", "categorie", "etat", "contenu", "origine", "modif", "particularites", "prixDemande", "numero", "rarete", "edition", "gradation", "etatCarte", "annee", "realisateur"] {
            if let v = e[k], !(v is NSNull), "\(v)" != "" { fiche[k] = v }
        }
        let liste = legendes.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        var consigne = "Rédige le titre Le Bon Coin (titreAnnonce) et le texte complet de l'annonce (texteAnnonce) de cet objet."
        consigne += " N'écris aucune liste des photos ni de section « Photos » : l'app l'ajoute elle-même à la fin."
        consigne += a.prixFerme ? " Ne parle pas de négociation ni de prix ferme : l'app ajoute elle-même « Prix ferme, non négociable. »." : " Ne parle pas de négociation ni de prix ferme."
        if !liste.isEmpty {
            consigne += " La description tient en 3 ou 4 lignes courtes : nom, console, version et langue ; contenu et état général en une seule phrase ; une particularité seulement si elle compte pour l'acheteur ; « Remise en main propre ou envoi. ». Ne reprends pas, même reformulé, le détail photo par photo (face avant, dos, tranche, contacts…) et ne parle ni des couleurs ni du décor imprimé. Pour info, voici ce que montrent mes photos :\n\(liste)\n L'état doit correspondre aux photos : sans film plastique d'origine (blister) visible, ce n'est pas neuf, alors mets etat à tres_bon (ou moins s'il y a un défaut) et n'écris pas « neuf »."
        }
        // Code vu sur les photos : l'annonce le dit (un code non utilisé compte pour l'acheteur). Sans indice, on n'en parle pas.
        if code == "non_utilise" { consigne += " Une photo montre un code (téléchargement, DLC ou bonus) non utilisé : dis-le dans le texte (« avec le code … non utilisé »)." }
        if code == "utilise" { consigne += " Une photo montre un code déjà gratté : écris « code déjà utilisé »." }
        if Libelles.sansNotice(a.plateforme) { consigne += " Cette console n'a pas de notice papier : n'en parle pas." }
        // Défauts vus sur les photos : l'annonce les dit franchement (l'acheteur les verra), et l'état suit.
        if let d = defauts, !d.isEmpty {
            consigne += " Défauts réels vus sur mes photos : \(d.map(\.texte).joined(separator: " ; ")). Dis-les clairement dans la phrase d'état, sans les minimiser ni en rajouter, et n'écris ni « très bon état » ni « impeccable »."
            if !etatMax.isEmpty { consigne += " Mets etat à \(etatMax) au mieux." }
        }
        var r = Redaction(titre: Article.titreSimple(a), texte: Article.texteSimple(a), etat: nil, legendes: legendes, defauts: defauts)
        if let j = try? await API.json("POST", "/api/ia/dialoguer", ["messages": [["role": "vendeur", "texte": consigne]], "fiche": fiche]),
           let ch = j["changements"] as? [String: Any] {
            if let t = ch["titreAnnonce"] as? String, !t.isEmpty { r.titre = t }
            if let d = ch["texteAnnonce"] as? String, !d.isEmpty { r.texte = d }
            if let et = ch["etat"] as? String, !et.isEmpty { r.etat = et }
        }
        if !etatMax.isEmpty { r.etat = Appli.pireEtat(r.etat ?? a.etat, etatMax) }
        r.texte = Article.avecPrixFerme(Article.avecPhotos(r.texte, legendes), a.prixFerme)
        return r
    }

    /// Cote IA de l'article, gardée dans sa fiche.
    /// Une cote introuvable s'affiche dans le bandeau du bas, jamais dans une fenêtre à fermer. « discret » : cote refaite
    /// toute seule (après la rédaction de l'annonce), l'échec ne s'affiche pas ici.
    func estimerCote(_ a: Article, discret: Bool = false) async -> Article? {
        do {
            var objet: [String: Any] = ["titre": a.titre, "categorie": a.categorie, "plateforme": a.plateforme, "region": a.region, "etat": a.etat, "contenu": a.contenu, "defauts": a.defauts.map(\.brut)]
            // La cote part toujours de la PREMIÈRE photo (la face de l'objet) : l'IA y reconnaît l'édition exacte.
            if let p = a.photos.first, let (d, _) = try? await URLSession.shared.data(from: API.urlPhoto(a.id, p.id)),
               let i = NSImage(data: d), let jp = jpegData(i, max: 1200, poids: 450_000) { objet["photo"] = jp }
            let j = try await API.json("POST", "/api/ia/cote", ["objet": objet])
            guard let c = j["cote"] as? [String: Any] else { return nil }
            var b = a; b.cote = Cote(c)
            if b.prixDemande == nil, let p = (c["conseille"] as? NSNumber)?.doubleValue { b.prixDemande = p }   // prix vide : le prix conseillé
            return await enregistrer(b)
        } catch {
            if let r = error as? ErreurRR, r.status == 401 { signaler(error) }
            else if !discret { message = "⚠️ " + ((error as? ErreurRR)?.message ?? error.localizedDescription) }
            return nil
        }
    }

    // Compte
    func modifierProfil(_ champs: [String: Any]) async -> Bool {
        do { profil = Profil(try await API.json("POST", "/api/compte/profil", champs)); return true } catch { signaler(error); return false }
    }
    func changerMotDePasse(ancien: String, nouveau: String) async -> Bool {
        do { _ = try await API.json("POST", "/api/compte/motdepasse", ["ancien": ancien, "nouveau": nouveau]); return true } catch { signaler(error); return false }
    }
    func changerEmail(_ email: String, motdepasse: String) async -> String? {
        do {
            let j = try await API.json("POST", "/api/compte/email", ["email": email, "motdepasse": motdepasse])
            try? await chargerProfil()
            return (j["applique"] as? Bool) == true ? "Adresse changée." : "Ouvre le lien envoyé à \(email) pour confirmer."
        } catch { signaler(error); return nil }
    }
    func renvoyerVerification() async { do { _ = try await API.json("POST", "/api/verifier/renvoyer") } catch { signaler(error) } }
    /// Paiement et abonnement : pages sécurisées de Stripe, ouvertes dans le navigateur.
    func payer(offre: String, periode: String) async {
        do { if let u = (try await API.json("POST", "/api/paiement", ["offre": offre, "periode": periode]))["url"] as? String, let url = URL(string: u) { NSWorkspace.shared.open(url) } }
        catch { signaler(error) }
    }
    func portail() async {
        do { if let u = (try await API.json("POST", "/api/portail"))["url"] as? String, let url = URL(string: u) { NSWorkspace.shared.open(url) } }
        catch { signaler(error) }
    }
    func supprimerCompte(motdepasse: String) async -> Bool {
        do {
            _ = try await API.json("POST", "/api/compte/supprimer", ["motdepasse": motdepasse])
            Stockage.partage.effacer(["cle", "email"])
            HTTPCookieStorage.shared.cookies(for: URL(string: API.serveur)!)?.forEach(HTTPCookieStorage.shared.deleteCookie)
            Images.toutOublier(); articles = []; profil = Profil(); etat = .deconnecte; return true
        } catch { signaler(error); return false }
    }

    private func remplacer(_ n: Article) {
        guard !n.id.isEmpty else { return }
        if let i = articles.firstIndex(where: { $0.id == n.id }) { articles[i] = n } else { articles.insert(n, at: 0) }
    }
    func signaler(_ e: Error) {
        if let r = e as? ErreurRR, r.status == 401 { etat = .deconnecte; return }
        erreur = (e as? ErreurRR)?.message ?? e.localizedDescription
    }

    /// « Déposer sur Le Bon Coin » : le panneau de l'extension reprend cet article sur la page de dépôt.
    /// Dépôt en coulisses : Le Bon Coin se remplit sans s'afficher, puis l'app demande « Publier ».
    func deposer(_ a: Article) { fenetre?.deposerEnCoulisses(a) }
    /// Dépôt à l'écran, comme avec l'extension (la personne suit et publie sur Le Bon Coin).
    func deposerAVue(_ a: Article) {
        Stockage.partage.ecrire(["aDeposer": ["id": a.id, "at": Date().timeIntervalSince1970 * 1000]])
        fenetre?.ouvrir(URL(string: "https://www.leboncoin.fr/deposer-une-annonce#rr=\(a.id)")!)
    }
    /// Annonce publiée sur Le Bon Coin (signalée par le panneau) : confettis et liste à jour.
    /// Annonces déposées que Le Bon Coin n'a pas encore validées (id de l'article → date du dépôt). Elles ne sont pas
    /// encore en ligne : l'app l'affiche, et le relevé de « Mes annonces » les retire dès qu'elles y apparaissent en ligne.
    @Published var enValidation: [String: Double] = UserDefaults.standard.dictionary(forKey: "annoncesEnValidation") as? [String: Double] ?? [:] {
        didSet { UserDefaults.standard.set(enValidation, forKey: "annoncesEnValidation") }
    }
    func enAttente(_ a: Article) -> Bool { a.statut == "en_vente" && enValidation[a.id] != nil }
    /// « En vente » dans la fiche, mais jamais publié (ni Le Bon Coin, ni eBay, ni dans un lot en ligne) : « À publier ».
    func aPublier(_ a: Article) -> Bool {
        a.statut == "en_vente" && !a.publiee && a.annonceEbay.isEmpty && !enAttente(a)
            && !lotsDe(a).contains { $0.publiee || !$0.annonceEbay.isEmpty }
    }
    // Dépôts faits par l'app (id de l'article → date), gardés même une fois l'annonce validée : tant qu'elle n'est pas
    // reliée à la fiche, rien d'autre ne dit que l'article est déjà en ligne. Oubliés quand l'annonce est retirée.
    private static let cleDepots = "depotsFaits"
    private var depotsFaits: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: Appli.cleDepots) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: Appli.cleDepots) }
    }
    func noterDepot(_ id: String) {
        let t = Date().timeIntervalSince1970
        enValidation[id] = t
        depotsFaits = depotsFaits.filter { t - $0.value < 60 * 86400 }.merging([id: t]) { _, n in n }
    }
    func oublierDepot(_ id: String) {
        enValidation[id] = nil
        var d = depotsFaits; d[id] = nil; depotsFaits = d
    }
    /// Date du dernier dépôt de cet article s'il peut encore exister sur Le Bon Coin ; nil si l'annonce a été vue supprimée ou expirée.
    func depotRecent(_ a: Article) -> Date? {
        if let t = enValidation[a.id] { return Date(timeIntervalSince1970: t) }
        guard let t = depotsFaits[a.id], annoncesMortes[a.id] == nil, Date().timeIntervalSince1970 - t < 60 * 86400 else { return nil }
        return Date(timeIntervalSince1970: t)
    }
    func deposee(id: String) {
        guard !id.isEmpty else { return }
        noterDepot(id)
        // Premier coup d'œil à « Mes annonces » dans 10 minutes, puis à chaque passage (toutes les 15 min).
        DispatchQueue.main.asyncAfter(deadline: .now() + 600) { [weak self] in self?.releve.planifier(self?.articles ?? []) }
    }
    /// Relevé de « Mes annonces » : une annonce en attente qui y apparaît en ligne (par son lien, sinon par son titre) est validée.
    func validerAnnonces(enLigne: [String: String], attente: Set<String>) {
        let n: (String) -> String = { $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        var valides: [String] = []
        for (id, quand) in enValidation {
            // Retiré : gardé, l'annonce est peut-être encore en vérification sur Le Bon Coin.
            guard let a = parId(id), ["en_vente", "retire"].contains(a.statut), Date().timeIntervalSince1970 - quand < 5 * 86400 else { enValidation[id] = nil; continue }
            let ad = a.annonce.split(separator: "/").last.map(String.init) ?? ""
            let titre = n(a.titreAnnonce.isEmpty ? a.titre : a.titreAnnonce)
            let vu = (!ad.isEmpty && enLigne[ad] != nil && !attente.contains(ad))
                || (titre.count >= 8 && enLigne.contains { !attente.contains($0.key) && n($0.value).contains(String(titre.prefix(60))) })
            if vu { valides.append(id) }
        }
        for id in valides {
            if let a = parId(id) { noter("Annonce validée", "« \(a.titre) » est en ligne sur Le Bon Coin.", symbole: "checkmark.seal", cible: .article, article: id) }
            enValidation[id] = nil
        }
    }
    func publiee(titre: String) {
        fete = titre.isEmpty ? "Ton annonce" : titre
        Task { await recharger() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { [weak self] in self?.fete = nil }
    }
    func ouvrirSurLeWeb(_ chemin: String = "/app/") { NSWorkspace.shared.open(URL(string: API.serveur + chemin)!) }
}
