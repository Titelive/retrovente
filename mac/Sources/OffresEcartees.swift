#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

// Offres écartées : une offre trop basse (plus de `seuil` % sous le prix affiché) ou une offre sur un article en prix
// non négociable reçoit une réponse automatique polie, et la conversation quitte la liste des messages. Elle reste sur
// Le Bon Coin et dans le menu « Offres écartées » ; elle revient dès que l'acheteur écrit autre chose.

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
        if a.prixFerme { return (.prixFerme, a, px) }
        return o < px * (1 - Double(seuil) / 100) ? (.tropBasse, a, px) : nil
    }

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
                    if !fileAuto.contains(where: { $0.0.cle == c.cle }) {
                        fileAuto.append((c, OffresEcartees.texte(r, acheteur: c.acheteur, article: a.titre, prix: px)))
                    }
                }
                cachees.append(c)
            } else if let aps = mem[c.cle], !ap.isEmpty, aps.contains(where: { !$0.isEmpty && (ap.hasPrefix(String($0.prefix(24))) || (ap.count >= 12 && $0.hasPrefix(String(ap.prefix(24))))) }) {
                cachees.append(c)   // notre réponse automatique est le dernier message : toujours écartée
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

    /// Envoie les réponses automatiques une par une dans le navigateur caché, puis rouvre ta conversation.
    func repondreAuto() async {
        guard !autoEnCours else { return }
        autoEnCours = true; defer { autoEnCours = false }
        let tienne = ouverte.flatMap { k in conversations.first { $0.cle == k } }
        var envoyees = 0
        while !fileAuto.isEmpty {
            let (c, texte) = fileAuto.removeFirst()
            guard let r = await appelPage("return await window.rrMessagerie.ouvrir(cle, lignes);", ["cle": c.cle, "lignes": c.lignes]),
                  r["erreur"] == nil else { continue }
            let f = FilLbc(r), nom = c.acheteur.lowercased()
            // Sécurité : seulement dans la bonne conversation, et pas si tu as déjà répondu après l'offre.
            guard nom.isEmpty || f.acheteur.lowercased().contains(nom) || (!f.acheteur.isEmpty && nom.contains(f.acheteur.lowercased())),
                  !f.bloque, f.messages.last(where: { $0.genre == .message && $0.cote != "centre" })?.cote != "moi" else { continue }
            let e = await appelPage("return await window.rrMessagerie.envoyer(texte);", ["texte": texte])
            if e?["ok"] as? Bool == true {
                envoyees += 1
                var mem = memoire; mem[c.cle, default: []].append(contentsOf: texte.components(separatedBy: "\n").map(OffresEcartees.norme)); memoire = mem
                NSLog("RetroRevente messagerie : réponse automatique envoyée (offre écartée)")
            }
        }
        if let t = tienne { _ = await appelPage("return await window.rrMessagerie.ouvrir(cle, lignes);", ["cle": t.cle, "lignes": t.lignes]) }
        if envoyees > 0 { fenetre?.modele.message = envoyees == 1 ? "Offre trop basse écartée : réponse automatique envoyée." : "\(envoyees) offres écartées : réponses automatiques envoyées." }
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
                Text("**Réponse automatique** aux offres trop basses et aux articles en **prix non négociable**, et conversation **rangée à part** dans la fiche de l'article.")
            }.toggleStyle(.switch).tint(Color.rrAccent)
            if actif {
                Stepper(value: $seuil, in: 1...50) {
                    Text("Offre trop basse : plus de **\(seuil) %** sous le prix affiché")
                }
                Text("Elles restent sur Le Bon Coin, et dans la **fiche de l'article** (« Offres écartées »).").font(.callout).foregroundStyle(Color.rrDoux)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).verre(RoundedRectangle(cornerRadius: 22))
    }
}
