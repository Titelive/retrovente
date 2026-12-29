import SwiftUI
import JavaScriptCore

// Demande sur une partie d'un lot : sous une annonce de lot, un acheteur n'en veut souvent que quelques articles et propose
// un prix pour ceux-là. On retrouve les articles cités et on compare son prix à leur somme, jamais au prix du lot entier.
// La lecture et le calcul sont dans server/partie-lot.js (embarqué, le même fichier que le serveur), testés avec le site.

struct DemandePartie: Equatable {
    enum Conseil: String { case accepter, contre, prix }
    let articles: [Article]
    let offre: Double?, somme: Double?, prix: Double?
    let conseil: Conseil?, raison: String, texte: String
    /// Offre faite avec le bouton du Bon Coin : elle porte sur l'annonce du lot, l'accepter vendrait tout le lot.
    let officielle: Bool
    static func == (a: DemandePartie, b: DemandePartie) -> Bool { a.articles.map(\.id) == b.articles.map(\.id) && a.texte == b.texte && a.offre == b.offre && a.officielle == b.officielle }
}

@MainActor
enum PartieLot {
    private static let moteur: JSContext? = {
        guard let c = JSContext(), let u = Bundle.main.resourceURL?.appendingPathComponent("partie-lot.js"),
              let source = try? String(contentsOf: u, encoding: .utf8) else { NSLog("RetroRevente : partie-lot.js absent"); return nil }
        c.exceptionHandler = { _, e in NSLog("RetroRevente partie-lot.js : %@", e?.toString() ?? "?") }
        c.evaluateScript(source)
        return c
    }()
    private static func appel(_ fonction: String, _ args: [Any]) -> JSValue? {
        moteur?.objectForKeyedSubscript("RRPartieLot")?.objectForKeyedSubscript(fonction)?.call(withArguments: args)
    }
    private static func fiches(_ l: [Article]) -> [[String: Any]] { l.map { ["id": $0.id, "titre": $0.titre] } }

    /// Demandes déjà lues dans un fil (conversation → articles) : une offre officielle arrivée ensuite (« Voici l'offre
    /// de Lucas : 250 € ») ne dit pas qu'elle ne vise que ces articles.
    private static var connues: [String: [String]] {
        get { UserDefaults.standard.dictionary(forKey: "demandesPartieLot") as? [String: [String]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "demandesPartieLot") }
    }

    static func estOfficielle(_ t: String) -> Bool { appel("estOfficielle", [t])?.toBool() ?? false }

    /// Message écrit sous un lot, sans certitude qu'il parle du lot entier : jamais de réponse ni de refus automatique.
    static func aGarder(_ c: ConversationLbc, texte t: String, lot: Article) -> Bool {
        guard lot.estLot else { return false }
        if connues[c.cle] != nil { return true }
        return !estOfficielle(t) && !(appel("toutLeLot", [t])?.toBool() ?? false)
    }

    /// Demande lue dans l'aperçu de la liste (le dernier message seulement).
    static func dansApercu(_ c: ConversationLbc, lot: Article, appli: Appli) -> DemandePartie? {
        guard lot.estLot else { return nil }
        let t = c.apercu.isEmpty ? (c.details.last ?? "") : c.apercu
        guard !ConversationLbc.deMoi(t) else { return nil }
        if estOfficielle(t), let ids = connues[c.cle] {
            let o = appel("montant", [t]).flatMap { $0.isNumber ? $0.toDouble() : nil }
            return demande(ids: ids, offre: o, officielle: true, acheteur: c.acheteur, lot: lot, appli: appli)
        }
        guard let r = appel("lire", [t, fiches(appli.membres(lot))]), r.isObject, let d = r.toDictionary(), let ids = d["ids"] as? [String] else { return nil }
        return demande(ids: ids, offre: (d["offre"] as? NSNumber)?.doubleValue, officielle: false, acheteur: c.acheteur, lot: lot, appli: appli)
    }

    /// Demande lue dans toute la conversation ouverte ; retenue pour les offres officielles à venir.
    static func dansFil(_ f: FilLbc, cle: String, lot: Article, appli: Appli) -> DemandePartie? {
        guard lot.estLot else { return nil }
        let l: [[String: Any]] = f.messages.filter { $0.genre != .heure }.map { ["moi": $0.cote == "moi", "texte": $0.texte] }
        guard !l.isEmpty, let r = appel("lireFil", [l, fiches(appli.membres(lot))]) else { return nil }
        guard r.isObject, let d = r.toDictionary(), let ids = d["ids"] as? [String] else {
            if connues[cle] != nil { connues[cle] = nil }
            return nil
        }
        if connues[cle] != ids { connues[cle] = ids }
        return demande(ids: ids, offre: (d["offre"] as? NSNumber)?.doubleValue, officielle: d["officielle"] as? Bool ?? false,
                       acheteur: f.acheteur, lot: lot, appli: appli)
    }

    private static func demande(ids: [String], offre: Double?, officielle: Bool, acheteur: String, lot: Article, appli: Appli) -> DemandePartie? {
        let l = appli.membres(lot).filter { ids.contains($0.id) }
        guard !l.isEmpty else { return nil }
        let arts: [[String: Any]] = l.map { a in
            var d: [String: Any] = ["titre": a.titre, "ferme": a.prixFerme, "dispo": a.statut == "en_vente"]
            if let p = a.valeur { d["prix"] = p }
            return d
        }
        let v = appli.profil.vendeur
        var options: [String: Any] = ["part": AvisOffre.part(v), "ferme": lot.prixFerme || v["prix"] == "ferme", "acheteur": acheteur,
                                      "soir": Calendar.current.component(.hour, from: Date()) >= 18]
        if let o = offre { options["offre"] = o }
        let r = appel("conseiller", [arts, options])?.toDictionary() ?? [:]
        return DemandePartie(articles: l, offre: offre, somme: (r["somme"] as? NSNumber)?.doubleValue, prix: (r["prix"] as? NSNumber)?.doubleValue,
                             conseil: (r["conseil"] as? String).flatMap(DemandePartie.Conseil.init), raison: r["raison"] as? String ?? "",
                             texte: r["texte"] as? String ?? "", officielle: officielle)
    }
}

/// Au-dessus des réponses de l'IA : les articles que l'acheteur veut, leur prix à l'unité, son offre et une réponse prête.
struct CartePartieLot: View {
    let demande: DemandePartie
    @Binding var brouillon: String

    /// « Conker 175 € · Banjo-Tooie 50 € » : une ligne ou deux, la conversation garde la place.
    private var contenu: Text {
        demande.articles.enumerated().reduce(Text("")) { t, x in
            let (i, a) = x, dispo = a.statut == "en_vente"
            let prix = dispo ? (a.valeur.map { Libelles.prix($0) } ?? "sans prix") : "plus en vente"
            return t + Text(i > 0 ? "  ·  " : "") + Text(a.titre + " ") + Text(prix).fontWeight(.heavy).foregroundColor(dispo ? Teinte.orange.vif : Color.rrAlerte)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label { Text("Il ne veut qu'une partie du lot").font(.callout.weight(.heavy)) } icon: { Image(systemName: "square.stack.3d.up.fill").foregroundStyle(Teinte.orange.vif) }
            contenu.font(.callout).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            // Colonne étroite : le bouton passe sous les prix, qui restent toujours lisibles.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 14) { chiffres; Spacer(minLength: 0); bouton }
                VStack(alignment: .leading, spacing: 8) { HStack(alignment: .bottom, spacing: 14) { chiffres }; bouton }
            }
            if demande.officielle {
                Label { Text("**N'accepte pas cette offre sur Le Bon Coin** : elle porte sur le **lot entier**. Réponds par message.").fixedSize(horizontal: false, vertical: true) }
                    icon: { Image(systemName: "exclamationmark.triangle.fill") }
                    .font(.callout).foregroundStyle(Color.rrAlerte)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Teinte.orange.vif.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Teinte.orange.vif.opacity(0.35)))
        .help(demande.raison)
    }
    @ViewBuilder private var chiffres: some View {
        if let s = demande.somme { chiffre("À l'unité", s, Color.primary) }
        if let o = demande.offre { chiffre("Son offre", o, Color.rrAlerte) }
        if demande.conseil == .contre, let p = demande.prix { chiffre("À proposer", p, Teinte.vert.vif) }
    }
    @ViewBuilder private var bouton: some View {
        if !demande.texte.isEmpty {
            Button { withAnimation(.easeOut(duration: 0.15)) { brouillon = demande.texte } } label: {
                Label(brouillon == demande.texte ? "Réponse placée" : "Préparer la réponse", systemImage: brouillon == demande.texte ? "checkmark" : "text.bubble.fill")
            }
            .auClavier().buttonStyle(.borderless).foregroundStyle(Color.rrAccent).font(.callout.weight(.bold)).fixedSize()
            .help("Place cette réponse dans le message (rien ne part sans ton clic sur Envoyer)")
        }
    }
    private func chiffre(_ titre: String, _ v: Double, _ couleur: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(titre).font(.caption).foregroundStyle(Color.rrDoux)
            Text(Libelles.prix(v)).font(.system(size: 17, weight: .heavy, design: .rounded)).foregroundStyle(couleur)
        }.fixedSize()
    }
}
