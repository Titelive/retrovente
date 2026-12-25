#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

// Offres écartées : une offre trop basse (plus de `seuil` % sous le prix affiché) ou une offre sur un article en prix
// non négociable reçoit une réponse automatique polie, l'offre est refusée (« Refuser l'offre »), et la conversation quitte la liste des
// messages. Elle reste sur Le Bon Coin et dans le menu « Offres écartées » ; elle revient dès que l'acheteur écrit autre chose.

/// Réponse automatique en attente. `texte` nil : la réponse est déjà partie, il ne reste que l'offre à refuser.
struct ReponseAuto { let conversation: ConversationLbc; let texte: String?; let plafond: Double }

enum OffresEcartees {
    static let cleActif = "offresAutoActif"
    static let cleSeuil = "offresAutoSeuil"
    static var actif: Bool { UserDefaults.standard.object(forKey: cleActif) as? Bool ?? true }
    static var seuil: Int { let s = UserDefaults.standard.object(forKey: cleSeuil) as? Int ?? 10; return min(50, max(1, s)) }

    enum Raison { case tropBasse, prixFerme }

    /// Pourquoi l'offre de cette conversation est écartée (nil : elle reste dans la liste).
    @MainActor static func raison(_ c: ConversationLbc, appli: Appli) -> (Raison, Article, Double)? {
        let t = c.apercu.isEmpty ? (c.details.last ?? "") : c.apercu
        guard let o = AvisOffre.montant(t), t.range(of: #"refus|accept|expir"#, options: [.regularExpression, .caseInsensitive]) == nil,
              let a = AvisOffre.article(c, appli), let px = a.prixDemande, px > 0, o < px else { return nil }
        // Sous un lot, un message peut ne viser que quelques articles : son prix ne se compare pas à celui du lot.
        if PartieLot.aGarder(c, texte: t, lot: a) { return nil }
        if a.prixFerme { return (.prixFerme, a, px) }
        return o < px * (1 - Double(seuil) / 100) ? (.tropBasse, a, px) : nil
    }

    /// Prix sous lequel une offre sur cet article est refusée (même règle que `raison`).
    static func plafond(_ a: Article) -> Double? {
        guard let px = a.prixDemande, px > 0 else { return nil }
        return a.prixFerme ? px : px * (1 - Double(seuil) / 100)
    }
    /// Aperçu après un refus : « Offre refusée », « Vous avez refusé l'offre de 110 € ».
    static func dejaRefusee(_ ap: String) -> Bool { ap.range(of: #"^(offre refusée|vous avez refusé l.offre)"#, options: .regularExpression) != nil }
    /// Refus manqués depuis l'ouverture de l'app : trois essais par conversation, puis on n'insiste plus.
    @MainActor static var essais: [String: Int] = [:]

    /// Message automatique, dans le style de Titelive (validé) : vouvoiement, salutation et formule de fin sur leur ligne.
    static func texte(_ r: Raison, acheteur: String, article: String, prix: Double, quand: Date = Date()) -> String {
        let soir = Calendar.current.component(.hour, from: quand) >= 18
        let prenom = acheteur.split(separator: " ").first.map(String.init) ?? ""
        let salut = (soir ? "Bonsoir" : "Bonjour") + (prenom.isEmpty ? " !" : " \(prenom) !") + " 😊"
        let px = Libelles.prix(prix)
        let corps: String
        switch r {
        // Une phrase par ligne, comme Titelive écrit ses messages.
        case .tropBasse: corps = "Merci pour votre offre, mais elle est un peu trop éloignée du prix affiché (\(px)).\nJe préfère le garder pour l'instant !"
        case .prixFerme: corps = "Merci pour votre intérêt !\nLe prix de \(article) est ferme, il n'est pas négociable.\nIl reste disponible à \(px) si ça vous dit !"
        }
        return [salut, corps, soir ? "Belle soirée à vous 🙂" : "Belle journée à vous 🙂"].joined(separator: "\n")
    }

    static func norme(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: #"^(vous|moi)\s*:\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .…"))
    }
}

extension Messagerie {
    /// Conversations écartées gardées d'une lecture à l'autre : clé → aperçus qui la laissent cachée (l'offre, puis notre réponse).
    private var memoire: [String: [String]] {
        get { UserDefaults.standard.dictionary(forKey: "offresEcartees") as? [String: [String]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "offresEcartees") }
    }
    /// Conversations que tu as fait réapparaître : plus jamais écartées pour cette même offre.
    private var exceptions: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "offresEcarteesExceptions") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "offresEcarteesExceptions") }
    }

    /// Conversations dont l'offre n'est plus à refuser (refusée par l'app, ou déjà close sur Le Bon Coin).
    private var refusees: [String] {
        get { UserDefaults.standard.stringArray(forKey: "offresRefusees") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.suffix(300)), forKey: "offresRefusees") }
    }

    /// Appelé à chaque lecture de la liste : retire les offres écartées (et lance leurs réponses automatiques).
    func ecarter(_ l: [ConversationLbc]) -> [ConversationLbc] {
        guard OffresEcartees.actif, let appli = fenetre?.modele else { if !ecartees.isEmpty { ecartees = [] }; return l }
        var garde: [ConversationLbc] = [], cachees: [ConversationLbc] = [], mem = memoire
        for c in l {
            let ap = OffresEcartees.norme(c.apercu.isEmpty ? (c.details.last ?? "") : c.apercu)
            if c.cle == ouverte || exceptions[c.cle] == ap { garde.append(c); continue }
            if let x = OffresEcartees.raison(c, appli: appli) {
                let (r, a, px) = x
                if mem[c.cle]?.contains(ap) != true {
                    mem[c.cle] = [ap]
                    refusees.removeAll { $0 == c.cle }; OffresEcartees.essais[c.cle] = nil   // nouvelle offre : à refuser aussi
                    if !fileAuto.contains(where: { $0.conversation.cle == c.cle }) {
                        fileAuto.append(ReponseAuto(conversation: c, texte: OffresEcartees.texte(r, acheteur: c.acheteur, article: a.titre, prix: px), plafond: OffresEcartees.plafond(a) ?? px))
                    }
                }
                cachees.append(c)
            } else if mem[c.cle] != nil, OffresEcartees.dejaRefusee(ap) {
                cachees.append(c)   // l'offre vient d'être refusée : toujours écartée
            } else if let aps = mem[c.cle], !ap.isEmpty, aps.contains(where: { !$0.isEmpty && (ap.hasPrefix(String($0.prefix(24))) || (ap.count >= 12 && $0.hasPrefix(String(ap.prefix(24))))) }) {
                cachees.append(c)   // notre réponse automatique est le dernier message : toujours écartée
                // Réponse partie mais offre encore ouverte (refus manqué, ou réponse d'avant cette version) : on la refuse.
                if !autoEnCours, !refusees.contains(c.cle), OffresEcartees.essais[c.cle, default: 0] < 3,
                   !fileAuto.contains(where: { $0.conversation.cle == c.cle }),
                   let a = AvisOffre.article(c, appli), let plafond = OffresEcartees.plafond(a) {
                    fileAuto.append(ReponseAuto(conversation: c, texte: nil, plafond: plafond))
                }
            } else {
                mem[c.cle] = nil    // l'acheteur a écrit autre chose : la conversation revient
                garde.append(c)
            }
        }
        memoire = mem
        if cachees.map(\.cle) != ecartees.map(\.cle) { ecartees = cachees }
        if !fileAuto.isEmpty, !autoEnCours { Task { await repondreAuto() } }
        return garde
    }

    /// Envoie les réponses automatiques et refuse les offres, une par une, dans le navigateur caché, puis rouvre ta conversation.
    func repondreAuto() async {
        guard !autoEnCours else { return }
        autoEnCours = true; defer { autoEnCours = false }
        let tienne = ouverte.flatMap { k in conversations.first { $0.cle == k } }
        var envoyees = 0, refus = 0, rendues = 0
        while !fileAuto.isEmpty {
            let auto = fileAuto.removeFirst(), c = auto.conversation
            if auto.texte == nil { OffresEcartees.essais[c.cle, default: 0] += 1 }
            guard let r = await appelPage("return await window.rrMessagerie.ouvrir(cle, lignes);", ["cle": c.cle, "lignes": c.lignes]),
                  r["erreur"] == nil else { continue }
            let f = FilLbc(r), nom = c.acheteur.lowercased()
            // Sécurité : seulement dans la bonne conversation, et pas si tu as déjà répondu après l'offre.
            guard nom.isEmpty || f.acheteur.lowercased().contains(nom) || (!f.acheteur.isEmpty && nom.contains(f.acheteur.lowercased())),
                  !f.bloque else { continue }
            // Offre sur un lot, mais l'acheteur a écrit plus haut qu'il n'en veut qu'une partie : ni réponse ni refus
            // automatique, la conversation revient dans la liste avec le bon calcul.
            if let modele = fenetre?.modele, let a = articleDe(c, modele), a.estLot, PartieLot.dansFil(f, cle: c.cle, lot: a, appli: modele) != nil {
                var x = exceptions; x[c.cle] = OffresEcartees.norme(c.apercu.isEmpty ? (c.details.last ?? "") : c.apercu); exceptions = x
                var mem = memoire; mem[c.cle] = nil; memoire = mem
                rendues += 1
                continue
            }
            let dernier = f.messages.last { $0.genre == .message && $0.cote != "centre" }
            guard let texte = auto.texte else {
                // Réponse déjà partie : on refuse seulement si elle est encore le dernier message (tu n'as pas repris la main).
                let aps = memoire[c.cle] ?? []
                guard let d = dernier, d.cote == "moi",
                      d.texte.components(separatedBy: "\n").map(OffresEcartees.norme).contains(where: { $0.count >= 12 && aps.contains($0) }) else { continue }
                if await refuserOffre(c, plafond: auto.plafond) { refus += 1 }
                continue
            }
            guard dernier?.cote != "moi" else { continue }
            let e = await appelPage("return await window.rrMessagerie.envoyer(texte);", ["texte": texte])
            if e?["ok"] as? Bool == true {
                envoyees += 1
                var mem = memoire; mem[c.cle, default: []].append(contentsOf: texte.components(separatedBy: "\n").map(OffresEcartees.norme)); memoire = mem
                NSLog("RetroRevente messagerie : réponse automatique envoyée (offre écartée)")
                if await refuserOffre(c, plafond: auto.plafond) { refus += 1 }
            }
        }
        if let t = tienne { _ = await appelPage("return await window.rrMessagerie.ouvrir(cle, lignes);", ["cle": t.cle, "lignes": t.lignes]) }
        if rendues > 0 { Task { await lire() } }
        if refus > 0 {
            fenetre?.modele.message = refus == 1 ? "Offre trop basse refusée sur Le Bon Coin." : "\(refus) offres trop basses refusées sur Le Bon Coin."
        } else if envoyees > 0 {
            fenetre?.modele.message = envoyees == 1 ? "Offre trop basse écartée : réponse automatique envoyée." : "\(envoyees) offres écartées : réponses automatiques envoyées."
        }
    }

    /// Clique « Refuser l'offre » dans la conversation ouverte du navigateur caché. Vrai seulement si l'offre a bien disparu.
    private func refuserOffre(_ c: ConversationLbc, plafond: Double) async -> Bool {
        let r = await appelPage("return await window.rrMessagerie.refuserOffre(plafond);", ["plafond": plafond])
        let ok = r?["ok"] as? Bool == true
        if ok || r?["close"] as? Bool == true { refusees = refusees.filter { $0 != c.cle } + [c.cle] }
        NSLog("RetroRevente messagerie : refus de l'offre, %@", ok ? "fait" : (r?["erreur"] as? String ?? "plus d'offre à refuser"))
        return ok
    }

    /// Fait réapparaître une conversation écartée dans la liste et l'ouvre.
    func reafficher(_ c: ConversationLbc) {
        var x = exceptions; x[c.cle] = OffresEcartees.norme(c.apercu.isEmpty ? (c.details.last ?? "") : c.apercu); exceptions = x
        ecartees.removeAll { $0.cle == c.cle }
        Task { await lire(); await ouvrir(c) }
    }
}

/// Réglages des offres écartées (Mon compte) : enregistrés tout de suite sur ce Mac.
struct ReglagesOffres: View {
    @AppStorage(OffresEcartees.cleActif) private var actif = true
    @AppStorage(OffresEcartees.cleSeuil) private var seuil = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label { Text("Offres trop basses").font(.headline) } icon: { Image(systemName: "hand.raised.slash").foregroundStyle(Color.rrAccent) }
            Toggle(isOn: $actif) {
                Text("**Réponse automatique** et **refus de l'offre** quand elle est trop basse ou que l'article est en **prix non négociable**, et conversation **rangée à part** dans la fiche de l'article.")
            }.toggleStyle(.switch).tint(Color.rrAccent)
            if actif {
                Stepper(value: $seuil, in: 1...50) {
                    Text("Offre trop basse : plus de **\(seuil) %** sous le prix affiché")
                }
                Text("Elles restent sur Le Bon Coin, et dans la **fiche de l'article** (« Offres écartées »).").font(.callout).foregroundStyle(Color.rrDoux)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).fondCarte(22)
    }
}
