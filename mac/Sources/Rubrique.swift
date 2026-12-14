// Ce que la fenêtre montre (l'app native ou Le Bon Coin) et les rubriques Le Bon Coin : commun au Mac et à l'iPhone.
import Foundation

enum Vue { case appli, lbc }

enum Rubrique: Int, CaseIterable {
    case appli, deposer, messages, annonces
    var titre: String { ["RetroRevente", "Déposer", "Messages", "Mes annonces"][rawValue] }
    var symbole: String { ["sun.horizon", "plus.app", "bubble.left.and.bubble.right", "list.bullet.rectangle"][rawValue] }
    var aide: String { ["Ton appli RetroRevente", "Déposer une annonce sur Le Bon Coin", "Ta messagerie Le Bon Coin, avec les réponses IA", "Tes annonces en ligne sur Le Bon Coin"][rawValue] }
    var adresse: URL {
        URL(string: ["\(Actions.serveurDefaut)/app/", "https://www.leboncoin.fr/deposer-une-annonce", "https://www.leboncoin.fr/messages", "https://www.leboncoin.fr/compte/part/mes-annonces"][rawValue])!
    }
    /// La rubrique Le Bon Coin d'une adresse (pour allumer le bon onglet).
    static func de(_ url: URL?) -> Rubrique? {
        let p = url?.path ?? ""
        if p.hasPrefix("/deposer-une-annonce") { return .deposer }
        if p.hasPrefix("/messages") { return .messages }
        if p.contains("mes-annonces") || p.hasPrefix("/compte") { return .annonces }
        return nil
    }
}
