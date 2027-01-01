#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI
import WebKit
import UserNotifications

// Messagerie native : la messagerie Le Bon Coin reste chargée dans un navigateur caché, posé au fond de la fenêtre et
// jamais affiché. L'app lit la liste des conversations et leurs messages (lbc.js, window.rrMessagerie), propose les
// réponses de l'IA et n'envoie un message que sur un clic « Envoyer ».

struct ConversationLbc: Identifiable, Equatable {
    let cle: String; let lignes: [String]; let image: String; var nonLu: Bool
    var id: String { cle }
    var nom: String { lignes.first ?? "Conversation" }
    /// Acheteur, date et dernier message (ni la signature, ni une date seule), lus une fois à l'arrivée de la conversation :
    /// ces recherches de texte étaient refaites à chaque affichage de chaque ligne.
    let acheteur: String, apercu: String, date: String
    /// Ligne « Charlotte G. - il y a 2 min » : l'acheteur et la date.
    private static func signature(_ lignes: [String]) -> (String, String)? {
        for l in lignes.dropFirst() {
            if let r = l.range(of: " - ", options: .backwards) {
                let d = String(l[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if ConversationLbc.estDate(d) { return (String(l[..<r.lowerBound]).trimmingCharacters(in: .whitespaces), d) }
            }
        }
        return nil
    }
    /// Lignes hors nom et date : titre de l'annonce, puis dernier message.
    var details: [String] { Array(lignes.dropFirst().filter { !ConversationLbc.estDate($0) }.prefix(2)) }
    /// Conversation sans annonce (chatbot promotionnel « Discussion avec le Père Noël »…) : pas affichée.
    var horsAnnonce: Bool { lignes.prefix(2).joined(separator: " ").range(of: #"p[èe]re no[ëe]l|chatbot|^discussion avec\b"#, options: [.regularExpression, .caseInsensitive]) != nil }
    /// Aperçu d'un message automatique du Bon Coin (suivi de commande, demande d'avis…), jamais écrit par l'acheteur.
    static func autoLbc(_ s: String) -> Bool {
        Appli.estEnvoi(s) || Appli.estSuivi(s) || s.range(of: #"^(félicitations pour votre (achat|vente)|recommandez-vous ce (vendeur|acheteur)|dites-nous si tout va bien|maintenant que vous avez reçu|votre colis|colis (déposé|livré|en cours)|paiement (reçu|confirmé|sécurisé)|message automatique)"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// Aperçu de ton propre message dans la liste (« Vous : Super ! Merci ! »).
    static func deMoi(_ s: String) -> Bool { s.range(of: #"^(vous|moi) ?:"#, options: [.regularExpression, .caseInsensitive]) != nil }
    static func estDate(_ s: String) -> Bool {
        s.range(of: #"^(il y a .*|hier.*|aujourd'hui.*|\d{1,2}[:h]\d{2}|\d{1,2}/\d{1,2}(/\d{2,4})?|(lun|mar|mer|jeu|ven|sam|dim)\w*\.?|\d{1,2} \p{L}+\.?( \d{4})?)$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
    init(_ d: [String: Any]) {
        let l = d["lignes"] as? [String] ?? [], s = ConversationLbc.signature(l)
        cle = d["cle"] as? String ?? UUID().uuidString; lignes = l
        acheteur = s?.0 ?? ""
        date = s?.1 ?? l.dropFirst().first(where: ConversationLbc.estDate) ?? ""
        apercu = l.dropFirst().first { x in !ConversationLbc.estDate(x) && !(s.map { x.hasSuffix(" - " + $0.1) } ?? false) } ?? ""
        image = d["image"] as? String ?? ""; nonLu = d["nonLu"] as? Bool ?? false
    }
    /// Dernier message d'aujourd'hui ou d'hier (« il y a 5 min », « 14:32 », « hier ») : seul un message récent mérite
    /// la grande alerte. Sans date lisible, on le considère récent (prudence : ne rien rater).
    var recent: Bool {
        let d = date.trimmingCharacters(in: .whitespaces)
        if d.isEmpty { return true }
        if d.range(of: #"\b(jours?|semaines?|mois|ans?)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return false }
        return d.range(of: #"^(il y a .*|hier.*|aujourd'hui.*|\d{1,2}[:h]\d{2})$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

struct MessageLbc: Identifiable, Equatable {
    enum Genre: Equatable { case message, heure, auto }
    let id: Int; let cote: String; var texte: String; var meta: String
    var genre: Genre = .message
    /// Première ligne d'un message automatique Le Bon Coin (« Offre reçue », « Vendu ! »…) et le reste.
    var titreAuto: String { texte.components(separatedBy: "\n").first ?? texte }
    var corpsAuto: String { texte.components(separatedBy: "\n").dropFirst().joined(separator: "\n") }
    /// « Bab a écrit : », « Vous avez écrit : » seuls dans leur bulle : étiquettes du Bon Coin pour les lecteurs d'écran, pas des messages.
    var estEtiquette: Bool {
        texte.precomposedStringWithCanonicalMapping.range(of: #"^(vous avez|[^:!?\n]{1,40} a) écrit\s*:$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
    static let premieresLignesAuto = #"^(offre (reçue|acceptée|refusée|expirée|envoyée)|vendu ?!?|paiement.*|colis.*|votre colis.*|achat.*confirm.*|transaction.*|réservé.*|annonce (désactivée|supprimée|expirée))$"#
}

struct FilLbc: Equatable {
    var cle = "", acheteur = "", annonce: [String] = [], dernierMoi = false, bloque = false, messages: [MessageLbc] = []
    var profil: ProfilAcheteur? = nil
    init() {}
    init(_ d: [String: Any]) {
        cle = d["cle"] as? String ?? ""; acheteur = d["acheteur"] as? String ?? ""; annonce = d["annonce"] as? [String] ?? []
        dernierMoi = d["dernierMoi"] as? Bool ?? false; bloque = d["bloque"] as? Bool ?? false
        profil = ProfilAcheteur(d["profil"] as? [String: Any])
        let bruts = (d["messages"] as? [[String: Any]] ?? []).enumerated().map { i, m in
            MessageLbc(id: i, cote: m["cote"] as? String ?? "lui", texte: (m["texte"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines), meta: m["meta"] as? String ?? "")
        }
        messages = FilLbc.ranger(bruts)
    }
    /// Messages montrés dans la fiche : les rappels et la confirmation d'envoi du Bon Coin n'y sont pas (l'étape de la vente le dit déjà).
    var affiches: [MessageLbc] { messages.filter { !($0.genre == .auto && Appli.estSuivi($0.texte)) } }
    /// Le fil lu est bien celui de cette conversation (la page a pu en ouvrir une autre entre-temps).
    static func memeAcheteur(_ f: FilLbc, _ c: ConversationLbc) -> Bool {
        // Le prénom d'une signature (« Merci, Paul ») peut passer pour le nom : le pseudo en haut de l'encadré fait foi aussi.
        c.acheteur.isEmpty || f.acheteur.isEmpty || ([f.acheteur] + f.annonce).contains { $0.compare(c.acheteur, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }
    /// Le dernier message est une carte automatique du Bon Coin qui n'est pas une offre (« Offre reçue » alerte toujours).
    var dernierAutoSansOffre: Bool {
        guard let m = messages.last(where: { $0.genre != .heure }), m.genre == .auto else { return false }
        return m.titreAuto.range(of: #"^offre"#, options: [.regularExpression, .caseInsensitive]) == nil && AvisOffre.montant(m.texte) == nil
    }
    /// Range le fil lu dans la page : les mentions « il y a 7 min - Message automatique leboncoin » rejoignent le message
    /// qu'elles signent (qui devient une carte Le Bon Coin), les heures seules deviennent des séparateurs.
    static func ranger(_ l: [MessageLbc]) -> [MessageLbc] {
        var out: [MessageLbc] = []
        for var m in l where !m.texte.isEmpty && !m.estEtiquette {
            if m.texte.range(of: #"message automatique"#, options: [.regularExpression, .caseInsensitive]) != nil, m.texte.count < 90, !out.isEmpty {
                out[out.count - 1].genre = .auto
                continue
            }
            if ConversationLbc.estDate(m.texte) {
                if out.last?.genre == .heure { out[out.count - 1].texte = m.texte; continue }
                m.genre = .heure; out.append(m); continue
            }
            // Le Bon Coin affiche ces messages à droite, comme les tiens : seul leur texte les trahit.
            if m.titreAuto.range(of: MessageLbc.premieresLignesAuto, options: [.regularExpression, .caseInsensitive]) != nil || Appli.estSuivi(m.texte) { m.genre = .auto }
            out.append(m)
        }
        return out
    }
}

struct ReponseIA: Identifiable, Equatable {
    let id = UUID(); let approche: String; let titre: String; let texte: String
}

@MainActor
final class Messagerie: NSObject, ObservableObject, WKNavigationDelegate {
    enum Etat: Equatable { case veille, chargement, pret, connexion, erreur(String) }
    @Published var etat: Etat = .veille
    @Published var conversations: [ConversationLbc] = []
    @Published var ouverte: String? = nil
    @Published var fil = FilLbc()
    @Published var filCharge = false
    @Published var reponses: [ReponseIA] = []
    @Published var resume = ""
    @Published var iaCharge = false
    @Published var iaErreur = ""
    @Published var brouillon = ""
    @Published var envoi = false
    @Published var avis = ""

    /// Conversations masquées dans l'app (gardées sur Le Bon Coin) : on peut les faire réapparaître.
    @Published var masquees: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "conversationsMasquees") ?? []) {
        didSet { UserDefaults.standard.set(Array(masquees), forKey: "conversationsMasquees") }
    }
    /// Conversations dont l'acheteur est bloqué (vu dans Le Bon Coin ou bloqué depuis l'app).
    @Published var bloques: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "conversationsBloquees") ?? []) {
        didSet { UserDefaults.standard.set(Array(bloques), forKey: "conversationsBloquees") }
    }
    var ouverteBloquee: Bool { fil.bloque || (ouverte.map { bloques.contains($0) } ?? false) }
    /// Offres trop basses ou sur un prix non négociable : réponse automatique, rangées à part (OffresEcartees.swift).
    @Published var ecartees: [ConversationLbc] = []
    var fileAuto: [ReponseAuto] = []
    var autoEnCours = false
    @Published var suppression: String? = nil
    /// Message préparé par un conseil (conversation, texte) : posé dans la zone de réponse une fois la bonne conversation lue.
    var brouillonPret: (cle: String, texte: String)? = nil
    /// Conversation → article (ou lot) dont elle parle : la fiche montre ses conversations, la carte sa pastille.
    @Published var rattachees: [String: String] = [:]
    /// Photo, note et nombre d'avis des acheteurs déjà lus (ProfilAcheteur.swift).
    @Published var profils: [String: ProfilAcheteur] = ProcessInfo.processInfo.environment["RR_DEMO"] == nil ? ProfilAcheteur.charger() : [:]

    weak var fenetre: Fenetre?
    private var vue: WKWebView?
    private var minuterie: Timer?
    private var charge = false
    /// Début du chargement en cours : passé `delaiMax` sans conversation lue, on affiche une erreur claire.
    private var debut: Date? = nil
    private let delaiMax: TimeInterval = 35
    private var garde: Task<Void, Never>? = nil
    private var derniereErreur = ""

    /// Dès la connexion : la messagerie se charge en fond (une fois), puis se relit toutes les 30 s (nouveaux messages et offres).
    func demarrer(_ f: Fenetre) {
        fenetre = f
        guard ProcessInfo.processInfo.environment["RR_DEMO"] == nil else { return }
        if vue == nil {
            let v = f.navigateurCache()
            v.navigationDelegate = self
            f.accueillirEnFond(v, taille: NSSize(width: 1440, height: 960))
            vue = v
        }
        if !charge { recharger() } else { Task { await lire() } }
        minuterie?.invalidate()
        minuterie = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in Task { @MainActor in await self?.lire() } }
    }
    private static let avatarDemo = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAMAAABiM0N1AAAASFBMVEX/6sv/4sj/4MX/4ML/4MD+3sD62rf/0FL/zjv/yD//yD3/yDv9yD3+xz3jslW/bkKzQR/MOwDMOgHMOgCfMzFVMoVVMYUxHFqIT4+3AAACtElEQVR4nO3X0ZajIAwAULCAVQscO8fp///pJqBoJYl0Zh/2YfO0dMudBCgnqPEvhfoP/UOQX+NXEM6/rzFeYAKUFO9DhAjeJ+snEDA+zPPXGvMcPFAfQ5CBj3MCcuA/I3zIUQwE6YQ5KXtGOA5sUjSE6eDcr7fAMSbVDsGX54pZqZmRKMiP6NRMokAiqyOhO+skiUyJgPw98g5KkZJqCNbg+ZSg55NaJgoSCuOLqyD4a7KDEpESAYkrxK7SGZK2/lBbfQQq6LoyurYauqyMro2AnjPssBTw/y3QZT4pp5aM4MKIYuAXLqERL+leidHjFX4O4mT7qddWCN1PxD1J/GiHyWlzw4BZtxLbwGg3DfUs6hrZIAtlFKkMECIm1dAwDbYzaWqIYZP2gensQKREQg4hmPp6vVbpMDCd+xRaYO6yQWXwCWRlqLW0cUiLbZWDuW6DygAWG77SAJXth8nB7Yu9Ddq3v5wjq1W3b3+ndNn+VqgvB/J2iHIg+3bI3JJklNssa53Kn91MK3RYpIhHJwWcoygtEQP1BQIpBZzHDSIToqExH8ksLdG5uBSnIzef6UbKcudfRoqw/WTphJj+aD8BKmUDWSlp7wWoN51Zj0+KfKDgQyYhrvXD4vIR2O7FvPVcYXwzilLOaQ/T8Q7fHmN12hwoA0PeEfpskJzWJhdlrdHaCY7U+Q8TUJ3WCGndASM44lsEnw29W6O/8826DCED75BlDXiPiBQLIbN8v8WC1IcQpIPM8haJ4pLinhD3eGYyFbmkmCfEYyGYRC2PD54QvMNLZOcvOKxEtDUP0UnSo63zj6IDEvUYIRr2cOGAFBoa9qvCuOKIZvTSIYtTZ6chIXLnKqglISqlc2lNCaWUxNJatmyVzht3htoqI2o7ldZYGVHbG5QuoVboVNsZanTqRfoDnoTs+06H1lYAAAAASUVORK5CYII="
    /// Captures de démonstration (CI) : une messagerie fictive.
    func demo() {
        etat = .pret
        conversations = [
            ConversationLbc(["cle": "c1", "lignes": ["Super Mario 64", "Garnier - 14:32", "D'accord pour 40 €. Je peux passer ce soir ?"], "nonLu": true]),
            ConversationLbc(["cle": "c2", "lignes": ["Super Mario 64", "EM54Retro - hier", "Voici l'offre de EM54Retro : 38 €"]]),
            ConversationLbc(["cle": "c3", "lignes": ["Dracaufeu holo 4/102", "Evelyne - lun.", "Vous feriez 150 € ?"]]),
        ]
        // Avatar dessiné pour la démo : aucune photo ni aucun pseudo de vrai acheteur.
        profils = ["c1": ProfilAcheteur(nom: "Garnier", avatar: Messagerie.avatarDemo, note: 4.8, avis: 46), "c2": ProfilAcheteur(nom: "EM54Retro", note: 5, avis: 7), "c3": ProfilAcheteur(nom: "Evelyne", avis: 0)]
        if let a = fenetre?.modele { rattacher(a) }
        ouverte = "c1"
        fil = FilLbc(["cle": "c1", "acheteur": "Garnier", "annonce": ["Super Mario 64", "45 €"], "messages": [
            ["cote": "centre", "texte": "Aujourd'hui"],
            ["cote": "lui", "texte": "Bonjour, il est toujours disponible ? Vous feriez 35 € ?", "meta": "14:28"],
            ["cote": "moi", "texte": "Bonjour Garnier ! Oui, il est disponible 🙂 Je peux le laisser à 40 €.", "meta": "14:30 · Lu"],
            ["cote": "lui", "texte": "D'accord pour 40 €. Je peux passer ce soir ?", "meta": "14:32"],
        ]])
        resume = "Garnier accepte 40 € et propose de passer ce soir."
        reponses = [
            ReponseIA(approche: "accepter", titre: "Confirmer le rendez-vous", texte: "Parfait, ce soir ça me va ! À partir de 18 h, je vous envoie l'adresse 🙂"),
            ReponseIA(approche: "ferme", titre: "Proposer l'envoi", texte: "Super ! Si c'est plus simple, je peux aussi l'envoyer avec le paiement sécurisé 🙂"),
        ]
    }
    /// Capture « messageslot » : un acheteur qui ne veut qu'un article du lot.
    func demoLot() {
        etat = .pret
        let t = "Bonjour, je vous prends zelda ocarrina pour 30 €. Ça vous va ?"
        conversations = [ConversationLbc(["cle": "c4", "lignes": ["Lot Nintendo 64 : 11 jeux et 1 accessoire, Zelda, Mario, Banjo", "Lucas_R12 - 08:41", t]])]
        ouverte = "c4"
        fil = FilLbc(["cle": "c4", "acheteur": "Lucas_R12", "annonce": ["Lot Nintendo 64 : 11 jeux et 1 accessoire, Zelda, Mario, Banjo", "75 €"],
                      "messages": [["cote": "centre", "texte": "Aujourd'hui"], ["cote": "lui", "texte": t, "meta": "08:41"]]])
    }
    func arreter() { minuterie?.invalidate(); minuterie = nil }

    func recharger() {
        guard let v = vue else { return }
        NSLog("RetroRevente messagerie : chargement de la messagerie Le Bon Coin (en fond)")
        etat = .chargement; charge = true; debut = Date(); derniereErreur = ""
        v.load(URLRequest(url: URL(string: "https://www.leboncoin.fr/messages")!))
        // Garde-fou : relit toutes les 3 s jusqu'au délai maximum, puis erreur claire (plus de roue sans fin).
        garde?.cancel()
        garde = Task { [weak self] in
            while let s = self, s.debut != nil {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled, let s = self, let d = s.debut else { return }
                await s.lire()
                if s.debut != nil, Date().timeIntervalSince(d) > s.delaiMax {
                    s.debut = nil
                    await s.diagnostiquer("delai")
                    s.etat = .erreur("La messagerie Le Bon Coin ne s'est pas chargée." + (s.derniereErreur.isEmpty ? "" : "\n(" + s.derniereErreur + ")"))
                    return
                }
            }
        }
    }

    func webView(_ v: WKWebView, didFinish n: WKNavigation!) {
        Task { for d in [1.0, 2.5, 5.0] { try? await Task.sleep(nanoseconds: UInt64(d * 1e9)); await lire(); if !conversations.isEmpty { break } } }
    }
    func webView(_ v: WKWebView, didFail n: WKNavigation!, withError e: Error) { echec("Le Bon Coin ne répond pas.", e) }
    func webView(_ v: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { echec("Le Bon Coin ne répond pas. Vérifie ta connexion.", e) }
    private func echec(_ t: String, _ e: Error) {
        if (e as NSError).code == NSURLErrorCancelled { return }   // navigation remplacée par une autre (redirection) : pas une erreur
        NSLog("RetroRevente messagerie : échec de chargement %@", e.localizedDescription)
        debut = nil; garde?.cancel(); etat = .erreur(t); derniereErreur = e.localizedDescription
        Task { await diagnostiquer("echec") }
    }

    func appelPage(_ js: String, _ args: [String: Any] = [:]) async -> [String: Any]? { await appel(js, args) }
    private func appel(_ js: String, _ args: [String: Any] = [:]) async -> [String: Any]? {
        guard let v = vue else { return nil }
        do {
            // Résultat passé en texte JSON : rien ne se perd entre la page et l'app.
            let r = try await Messagerie.appelJS(v, "const __r = await (async () => { if (!window.rrMessagerie) return { absent: true }; " + js + " })(); return JSON.stringify(__r === undefined ? null : __r);", args)
            if let t = r as? String, let o = try? JSONSerialization.jsonObject(with: Data(t.utf8)) as? [String: Any] { return o }
            return r as? [String: Any] ?? ["erreur": "Réponse vide de la page (\(r.map { String(describing: type(of: $0)) + " " + String(describing: $0).prefix(80) } ?? "nil"))"]
        } catch {
            NSLog("RetroRevente messagerie : erreur JavaScript %@", String(describing: error))
            return ["erreur": "Erreur JavaScript", "pile": String(describing: error)]
        }
    }

    /// Relit la liste (et le fil ouvert) sans rien toucher sur la page.
    func lire() async {
        guard let r = await appel("return await window.rrMessagerie.liste();") else { return }
        if (r["absent"] as? Bool) == true { derniereErreur = "RetroRevente n'est pas encore chargé dans la page"; return }
        if let e = r["erreur"] as? String {
            derniereErreur = e
            NSLog("RetroRevente messagerie : %@ %@", e, r["pile"] as? String ?? "")
            return
        }
        if (r["connexion"] as? Bool) == true {
            if debut != nil { debut = nil; await diagnostiquer("connexion") }
            if etat != .connexion { etat = .connexion }; return
        }
        // null : la page ne montre que la conversation ouverte, on garde la liste déjà lue.
        let l = (r["conversations"] as? [[String: Any]]).map { $0.map(ConversationLbc.init).filter { !$0.horsAnnonce && !masquees.contains($0.cle) } } ?? conversations
        let marquee = marquerNonLus(l)
        if marquee != conversations { withAnimation(.easeOut(duration: 0.25)) { conversations = marquee } }
        if let a = fenetre?.modele { rattacher(a) }
        // ventes conclues, offres acceptées ou expirées : statuts mis à jour tout seuls (Ventes.swift)
        if !l.isEmpty { fenetre?.modele.signauxMessagerie(l); relireVente() }
        if !l.isEmpty {
            if debut != nil { debut = nil; await diagnostiquer("ok") }
            if etat != .pret { etat = .pret }   // rien de neuf : rien à redessiner
        } else if (r["vide"] as? Bool) == true {
            debut = nil; if etat != .pret { etat = .pret }   // la page dit qu'il n'y a aucune conversation
        }
        if ouverte != nil, let f = r["fil"] as? [String: Any] {
            var n = purger(FilLbc(f))
            // Une relecture vide (page encore en train de charger) n'efface jamais un fil déjà affiché.
            let vide: (FilLbc) -> Bool = { !$0.messages.contains(where: { $0.genre != .heure }) }
            // La relecture régulière ne voit que les messages encore dans la page : on garde le début déjà chargé.
            if n.cle == fil.cle, let p = n.messages.first(where: { $0.genre != .heure }),
               let i = fil.messages.firstIndex(where: { $0.genre == p.genre && $0.cote == p.cote && $0.texte == p.texte }), i > 0 {
                n.messages = (Array(fil.messages[..<i]) + n.messages).enumerated().map { k, m in
                    MessageLbc(id: k, cote: m.cote, texte: m.texte, meta: m.meta, genre: m.genre)
                }
            }
            let lue = conversations.first(where: { $0.cle == ouverte })
            fenetre?.modele.signauxFil(n, titre: lue.map { FilLbc.memeAcheteur(n, $0) ? $0.nom : "" } ?? "", recent: lue?.recent ?? true, conversation: lue.flatMap { FilLbc.memeAcheteur(n, $0) ? $0 : nil })
            if n.cle == fil.cle, let c = conversations.first(where: { $0.cle == ouverte }) { retenirProfil(n, c) }
            if n.cle == fil.cle, n != fil, !(vide(n) && !vide(fil)) {
                let nouveau = n.messages.count != fil.messages.count
                fil = n
                if nouveau && !n.dernierMoi { reponses = []; Task { await proposer() } }
            }
        }
    }

    // Versions à rappel (completion handler) : les variantes async de WebKit rendaient un résultat vide sur certains macOS.
    static func appelJS(_ v: WKWebView, _ js: String, _ args: [String: Any]) async throws -> Any? {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Any?, Error>) in
            v.callAsyncJavaScript(js, arguments: args, in: nil, in: Scripts.monde) { r in
                switch r { case .success(let x): c.resume(returning: x); case .failure(let e): c.resume(throwing: e) }
            }
        }
    }
    static func evaluerJS(_ v: WKWebView, _ js: String) async throws -> Any? {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Any?, Error>) in
            v.evaluateJavaScript(js, in: nil, in: Scripts.monde) { r in
                switch r { case .success(let x): c.resume(returning: x); case .failure(let e): c.resume(throwing: e) }
            }
        }
    }

    /// Diagnostic sans contenu privé (structure de la page, pas les messages) : ~/Library/Application Support/RetroRevente/diag-messagerie.json
    func diagnostiquer(_ raison: String) async {
        guard let v = vue else { return }
        let js = """
        var D = /il y a|\\bhier\\b|aujourd'hui|^\\d{1,2}[:h]\\d{2}$|^\\d{1,2}\\/\\d{1,2}(\\/\\d{2,4})?$|^(lun|mar|mer|jeu|ven|sam|dim)\\w*\\.?$|^\\d{1,2} \\p{L}+\\.?( \\d{4})?$/iu;
        var masque = function (t) { return String(t || '').replace(/\\p{L}/gu, 'x').replace(/\\d/g, '9').slice(0, 80); };
        var chemin = function (e) { var l = []; for (var k = 0; e && e !== document.body && k < 9; e = e.parentElement, k++) { var r = e.getBoundingClientRect(); l.push(e.tagName.toLowerCase() + (e.getAttribute('role') ? '[role=' + e.getAttribute('role') + ']' : '') + (e.getAttribute('data-qa-id') ? '[qa=' + e.getAttribute('data-qa-id') + ']' : '') + (e.getAttribute('data-test-id') ? '[test=' + e.getAttribute('data-test-id') + ']' : '') + (typeof e.className === 'string' && e.className ? '.' + e.className.trim().split(/\\s+/).slice(0, 3).join('.') : '') + ' ' + Math.round(r.left) + ',' + Math.round(r.top) + ' ' + Math.round(r.width) + 'x' + Math.round(r.height) + ' t' + (e.innerText || '').length); } return l; };
        var dates = [], w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), n;
        while ((n = w.nextNode()) && dates.length < 12) { var t = (n.nodeValue || '').trim(); if (t && t.length < 30 && D.test(t)) dates.push({ texte: t, chemin: chemin(n.parentElement) }); }
        var main = document.querySelector('main');
        return JSON.stringify({
          url: location.href.replace(/\\d{4,}/g, '#'), titre: document.title.replace(/\\d/g, '9'), etat: document.readyState,
          rrMessagerie: !!window.rrMessagerie, rrNatif: !!window.__rrNatif, fenetre: innerWidth + 'x' + innerHeight, visibilite: document.visibilityState,
          texteBody: (document.body && document.body.innerText || '').length, texteMain: main ? main.innerText.length : -1,
          iframes: [].map.call(document.querySelectorAll('iframe'), function (f) { try { var u = new URL(f.src, location.href); return u.host + u.pathname.replace(/\\d{4,}/g, '#') + ' ' + f.offsetWidth + 'x' + f.offsetHeight; } catch (e) { return '?'; } }).slice(0, 10),
          liens: [].map.call(document.querySelectorAll('a[href*=messag]'), function (a) { return a.getAttribute('href').replace(/[0-9a-f-]{8,}/gi, '#'); }).slice(0, 15),
          compte: { a: document.querySelectorAll('a[href]').length, li: document.querySelectorAll('li').length, listitem: document.querySelectorAll('[role=listitem]').length, boutons: document.querySelectorAll('button,[role=button]').length, textarea: document.querySelectorAll('textarea').length, editable: document.querySelectorAll('[contenteditable]').length, motDePasse: document.querySelectorAll('input[type=password]').length, img: document.querySelectorAll('img').length },
          dates: dates, esquisse: masque((main || document.body).innerText.replace(/\\s+/g, ' ')).slice(0, 600)
        });
        """
        var d: [String: Any] = ["vue": ["url": (v.url?.absoluteString ?? "nil").replacingOccurrences(of: #"\d{4,}"#, with: "#", options: .regularExpression), "titre": v.title ?? "", "charge": v.isLoading, "progres": v.estimatedProgress, "fenetre": v.window != nil, "taille": "\(Int(v.frame.width))x\(Int(v.frame.height))"],
                                "raison": raison, "quand": ISO8601DateFormatter().string(from: Date()), "derniereErreur": derniereErreur,
                                "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?", "conversations": conversations.count]
        do {
            let r = try await Messagerie.evaluerJS(v, js)
            if let t = r as? String, let o = try? JSONSerialization.jsonObject(with: Data(t.utf8)) { d["page"] = o }
            else { d["pageBrut"] = r.map { String(describing: type(of: $0)) + " " + String(describing: $0).prefix(200) } ?? "nil" }
        } catch { d["erreurDiagnostic"] = String(describing: error) }
        if let l = await appel("return await window.rrMessagerie.liste();") {
            d["liste"] = ["cles": Array(l.keys), "erreur": l["erreur"] ?? "", "pile": l["pile"] ?? "", "n": (l["conversations"] as? [Any])?.count ?? -1]
        }
        let dossier = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("RetroRevente")
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dossier.appendingPathComponent("diag-messagerie.json"))
        }
        NSLog("RetroRevente messagerie : diagnostic %@ (%d conversations)", raison, conversations.count)
    }

    /// Fil d'une conversation lu en coulisses, sans l'ouvrir dans l'app (ni réponse IA proposée) : sert à savoir si
    /// l'article d'une annonce disparue a été vendu. Rien si une conversation est ouverte ou si une réponse part.
    func lireFilEnFond(_ c: ConversationLbc) async -> FilLbc? {
        guard ouverte == nil, !autoEnCours else { return nil }
        guard let r = await appel("return await window.rrMessagerie.ouvrir(cle, lignes);", ["cle": c.cle, "lignes": c.lignes]),
              r["erreur"] == nil, r["absent"] == nil else { return nil }
        let f = purger(FilLbc(r)); retenirProfil(f, c)
        return f
    }

    // La liste ne montre que le dernier message : si l'acheteur a répondu après « Commande envoyée ! », l'envoi ne s'y voit
    // plus. Le fil de chaque article pas encore envoyé est donc relu en coulisses, un à la fois, une fois par dernier message.
    private var relus: [String: String] = UserDefaults.standard.dictionary(forKey: "filsVentesRelus") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(relus, forKey: "filsVentesRelus") }
    }
    private var echecsRelecture: [String: Int] = [:]
    private var relectureEnCours = false
    private func relireVente() {
        guard !relectureEnCours, ouverte == nil, !autoEnCours, let mo = fenetre?.modele, mo.etat == .connecte,
              // Un message non lu n'est pas ouvert ici : Le Bon Coin le marquerait comme lu.
              let c = conversations.first(where: { c in
                  // Encore En vente : la vente a pu passer inaperçue. Seulement un échange récent, car une vieille conversation
                  // peut parler d'un autre exemplaire, vendu depuis longtemps.
                  !c.nonLu && relus[c.cle] != signature(c) && echecsRelecture[c.cle, default: 0] < 3
                      && (["reserve", "vendu"] + (c.recent ? ["en_vente"] : [])).contains(rattachees[c.cle].flatMap { mo.parId($0) }?.statut ?? "")
              }) else { return }
        relectureEnCours = true
        Task {
            defer { relectureEnCours = false }
            let f = await lireFilEnFond(c)
            // Conversation ouverte entre-temps par la personne : la page a pu changer, on recommencera.
            guard ouverte == nil, !autoEnCours else { return }
            guard let f = f, !f.messages.isEmpty, FilLbc.memeAcheteur(f, c) else { echecsRelecture[c.cle, default: 0] += 1; return }
            mo.signauxFil(f, titre: c.nom, recent: c.recent, conversation: c)
            if relus.count > 300 { let la = Set(conversations.map(\.cle)); relus = relus.filter { la.contains($0.key) } }
            relus[c.cle] = signature(c)
        }
    }

    /// Le dernier clic gagne : une conversation se choisit même pendant le chargement d'une autre ou pendant que l'IA réfléchit.
    private var jetonOuverture = 0, jetonIA = 0
    func ouvrir(_ c: ConversationLbc) async {
        while autoEnCours { try? await Task.sleep(nanoseconds: 200_000_000) }   // une réponse automatique occupe la page
        jetonOuverture += 1; let jeton = jetonOuverture
        marquerLue(c)
        let pret = brouillonPret?.cle == c.cle ? brouillonPret?.texte : nil; brouillonPret = nil
        ouverte = c.cle; filCharge = true; fil = FilLbc(); reponses = []; resume = ""; iaErreur = ""; brouillon = ""; avis = ""
        jetonIA += 1; iaCharge = false
        let r = await appel("return await window.rrMessagerie.ouvrir(cle, lignes);", ["cle": c.cle, "lignes": c.lignes])
        guard jeton == jetonOuverture else { return }
        filCharge = false
        guard let r = r else { return }
        if r["erreur"] != nil { avis = "Cette conversation n'est plus dans la liste."; await lire(); return }
        fil = purger(FilLbc(r))
        // Fil vide : Le Bon Coin charge parfois les messages après coup. On relit la page deux fois avant d'abandonner.
        for _ in 0..<2 where !fil.messages.contains(where: { $0.genre != .heure }) {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard jeton == jetonOuverture else { return }
            if let r2 = await appel("return window.rrMessagerie.fil();"), r2["erreur"] == nil, r2["absent"] == nil { fil = purger(FilLbc(r2)) }
        }
        guard jeton == jetonOuverture else { return }
        if fil.bloque { bloques.insert(c.cle) }
        retenirProfil(fil, c)
        if let t = pret, !fil.messages.isEmpty, FilLbc.memeAcheteur(fil, c), !ouverteBloquee { brouillon = t }
        await lire()
        if jeton == jetonOuverture, !fil.dernierMoi, !ouverteBloquee { await proposer() }
    }

    // Non lus : le rond jaune n'apparaît que sur une conversation dont le dernier message a changé depuis que tu l'as
    // ouverte (ou que Le Bon Coin marque non lue). Au tout premier passage, tout est considéré comme lu.
    // Est aussi considéré comme lu un dernier message de plus de deux jours que Le Bon Coin ne marque pas non lu.
    private var vus: [String: String] = UserDefaults.standard.dictionary(forKey: "conversationsVues") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(vus, forKey: "conversationsVues") }
    }
    /// Messages déjà signalés par une alerte : gardés d'un lancement à l'autre, pour qu'un message n'alerte qu'une fois.
    private var notifiees: [String] = UserDefaults.standard.stringArray(forKey: "conversationsNotifiees") ?? [] {
        didSet { UserDefaults.standard.set(notifiees, forKey: "conversationsNotifiees") }
    }
    /// Signature du dernier message (sans les dates « il y a 3 min », qui changent toutes seules).
    private func signature(_ c: ConversationLbc) -> String {
        c.apercu.isEmpty ? c.lignes.dropFirst().filter { !ConversationLbc.estDate($0) }.joined(separator: "|") : c.apercu
    }
    private func marquerNonLus(_ l: [ConversationLbc]) -> [ConversationLbc] {
        let l = ecarter(l)   // offres écartées : ni dans la liste, ni pastille, ni notification
        let premier = UserDefaults.standard.object(forKey: "conversationsVues") == nil
        // Premier passage avec la liste des messages signalés (mise à jour 2.32.1 comprise) : ce qui est déjà dans la
        // liste a été vu avant, ailleurs ou dans l'ancienne version. On le note comme signalé, sans alerte.
        let amorce = !l.isEmpty && UserDefaults.standard.object(forKey: "conversationsNotifiees") == nil
        var out: [ConversationLbc] = []
        var aSignaler: [ConversationLbc] = []
        for var c in l {
            let sig = signature(c)
            // Dernier message de plus de deux jours que Le Bon Coin ne marque pas non lu : déjà lu (sur le site, le téléphone…).
            let ancienLu = !c.nonLu && !c.recent
            // Message automatique du Bon Coin (envoi pris en compte, demande d'avis…) : rien à lire ni à répondre, ni alerte ni rond.
            if c.cle == ouverte || premier || ancienLu || ConversationLbc.autoLbc(c.apercu) { vus[c.cle] = sig; c.nonLu = false }
            else if let v = vus[c.cle] { c.nonLu = c.nonLu || v != sig }
            else { c.nonLu = true }
            let cle = c.cle + "|" + sig
            // Colis à envoyer : pas d'alerte de message, mais une ligne dans la cloche, une seule fois (le délai compte).
            if Appli.estRappelEnvoi(c.apercu), c.recent, !amorce, !premier, !notifiees.contains(cle), let mo = fenetre?.modele {
                notifiees.append(cle)
                let a = articleDe(c, mo)
                mo.noter("Colis à envoyer", "\(a?.titre ?? c.nom) : \(c.apercu)", symbole: "shippingbox.fill", cible: .messages, article: a?.id, conversation: c.cle)
            }
            if amorce { if !notifiees.contains(cle) { notifiees.append(cle) } }
            else if c.nonLu, !premier, !notifiees.contains(cle) {
                notifiees.append(cle)
                if notifiees.count > 400 { notifiees.removeFirst(notifiees.count - 400) }
                if c.recent, vus[c.cle] != nil || !vus.isEmpty { aSignaler.append(c) }
            }
            out.append(c)
        }
        if premier { UserDefaults.standard.set(vus, forKey: "conversationsVues") }
        if !aSignaler.isEmpty { Task { await signalerSiAcheteur(aSignaler) } }
        // Une alerte ne survit pas à la lecture : conversation lue (ici ou sur Le Bon Coin) ou disparue, l'alerte s'en va.
        if !l.isEmpty, let m = fenetre?.modele {
            let nonLues = Set(out.filter(\.nonLu).map(\.cle))
            for a in m.alertes where !nonLues.contains(a.cle) { m.oublierAlerte(a.cle) }
        }
        let n = out.filter(\.nonLu).count
        NSApp.dockTile.badgeLabel = n > 0 ? "\(n)" : nil
        return out
    }
    /// Ton propre message (« Super ! Merci ! » envoyé du téléphone ou du site) n'est pas un nouveau message : ni alerte,
    /// ni rond. La liste Le Bon Coin ne dit pas qui a écrit en dernier, alors on lit le fil en coulisses avant d'alerter.
    private func signalerSiAcheteur(_ l: [ConversationLbc]) async {
        for c in l {
            // `await` ne peut pas aller à droite d'un `||` (fermeture automatique) : le fil est lu à part.
            // Message automatique du Bon Coin (« Félicitations pour votre achat ! », « Dites-nous si tout va bien »…) :
            // pas un message de l'acheteur, rien à lui répondre. Une offre reçue, elle, alerte toujours.
            var sansAlerte = ConversationLbc.deMoi(c.apercu) || ConversationLbc.autoLbc(c.apercu)
            if !sansAlerte, let f = await lireFilEnFond(c) {
                // « Top merci ! » écrit après « Commande envoyée ! » : le statut se lit dans le fil, pas dans l'aperçu.
                if FilLbc.memeAcheteur(f, c) { fenetre?.modele.signauxFil(f, titre: c.nom, recent: c.recent, conversation: c) }
                sansAlerte = f.dernierMoi || f.dernierAutoSansOffre
            }
            if sansAlerte {
                vus[c.cle] = signature(c)
                if let i = conversations.firstIndex(where: { $0.cle == c.cle }) { conversations[i].nonLu = false }
                continue
            }
            notifier(c)
        }
        let n = conversations.filter(\.nonLu).count
        NSApp.dockTile.badgeLabel = n > 0 ? "\(n)" : nil
    }
    /// Nouveau message ou nouvelle offre : impossible à rater. Grande alerte en haut de l'app (elle reste jusqu'à ton clic)
    /// avec un son, notification du Mac et icône du Dock qui rebondit si l'app est en fond. Rien si la conversation est
    /// déjà ouverte sous tes yeux, dans la fiche.
    private func notifier(_ c: ConversationLbc) {
        let modele = fenetre?.modele
        let article = modele.flatMap { articleDe(c, $0) }
        let offre = AvisOffre.montant(c.apercu)
        let qui = c.acheteur.isEmpty ? "" : c.acheteur
        let titre = offre.map { "Nouvelle offre : " + Libelles.prix($0) + (qui.isEmpty ? "" : " de \(qui)") } ?? (qui.isEmpty ? "Nouveau message" : "Message de \(qui)")
        // Sous un lot : dire tout de suite quels articles il veut, le titre du lot tromperait.
        let partie = modele.flatMap { mo in article.flatMap { PartieLot.dansApercu(c, lot: $0, appli: mo) } }
        let sujet = partie.map { "Une partie du lot (" + $0.articles.map(\.titre).joined(separator: ", ") + ")" } ?? c.nom
        let corps = c.apercu.isEmpty ? sujet : "\(sujet) : \(c.apercu)"
        modele?.noter(titre, corps, symbole: offre == nil ? "bubble.left.and.bubble.right.fill" : "tag.fill", cible: .messages, article: article?.id, conversation: c.cle)
        if NSApp.isActive, ouverte == c.cle, article != nil, modele?.selection == article?.id { return }
        modele?.alerter(AlerteMessage(cle: c.cle, acheteur: qui, annonce: article?.titre ?? c.nom, texte: c.apercu, image: c.image, offre: offre, article: article?.id))
        if NSApp.isActive { NSSound(named: offre == nil ? "Glass" : "Hero")?.play(); return }
        NSApp.requestUserAttention(.criticalRequest)   // l'icône rebondit jusqu'au retour dans l'app
        let centre = UNUserNotificationCenter.current()
        centre.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            guard ok else { return }
            let n = UNMutableNotificationContent()
            n.title = String(titre.prefix(80)); n.body = String(corps.prefix(200)); n.sound = .default
            n.userInfo = ["conversation": c.cle, "article": article?.id ?? ""]
            centre.add(UNNotificationRequest(identifier: "rr-msg-\(c.cle)", content: n, trigger: nil))
        }
    }

    /// L'article (ou le lot) dont parle une conversation : le titre de l'annonce d'abord parmi ce qui est en vente,
    /// puis parmi ce qui est vendu (questions sur l'envoi), enfin le début du titre (titres coupés par Le Bon Coin).
    func articleDe(_ c: ConversationLbc, _ appli: Appli) -> Article? {
        appli.articlePour(c.nom) ?? appli.articlePour(c.nom, statuts: ["vendu", "envoye", "recu"]) ?? AvisOffre.article(c, appli)
    }
    func rattacher(_ appli: Appli) {
        var r: [String: String] = [:]
        for c in conversations + ecartees { if let a = articleDe(c, appli) { r[c.cle] = a.id } }
        if r != rattachees { rattachees = r }
    }
    func conversationsDe(_ id: String) -> [ConversationLbc] { conversations.filter { rattachees[$0.cle] == id } }
    func ecarteesDe(_ id: String) -> [ConversationLbc] { ecartees.filter { rattachees[$0.cle] == id } }
    func nonLusDe(_ id: String) -> Int { conversations.reduce(0) { $0 + (rattachees[$1.cle] == id && $1.nonLu ? 1 : 0) } }

    /// Fiche fermée : plus de conversation ouverte (ni relecture du fil, ni réponses de l'IA en fond).
    func fermerConversation() {
        jetonOuverture += 1; jetonIA += 1
        ouverte = nil; fil = FilLbc(); filCharge = false; reponses = []; resume = ""; iaErreur = ""; iaCharge = false; brouillon = ""; avis = ""
    }
    private func marquerLue(_ c: ConversationLbc) {
        vus[c.cle] = signature(c)
        if let i = conversations.firstIndex(where: { $0.cle == c.cle }) { conversations[i].nonLu = false }
        fenetre?.modele.oublierAlerte(c.cle)
        let n = conversations.filter(\.nonLu).count
        NSApp.dockTile.badgeLabel = n > 0 ? "\(n)" : nil
    }

    func masquer(_ c: ConversationLbc) {
        masquees.insert(c.cle)
        fenetre?.modele.message = "Conversation masquée ici (elle reste sur Le Bon Coin)."
        withAnimation(.easeOut(duration: 0.25)) { conversations.removeAll { $0.cle == c.cle } }
        if ouverte == c.cle { ouverte = nil; fil = FilLbc() }
    }
    func toutAfficher() { masquees = []; Task { await lire() } }

    /// Supprime la conversation sur Le Bon Coin (l'app a demandé confirmation). Si le bouton n'est pas trouvé, on le dit.
    func supprimer(_ c: ConversationLbc) async {
        suppression = c.cle; defer { suppression = nil }
        fenetre?.modele.message = "Suppression de la conversation sur Le Bon Coin…"
        let r = await appel("return await window.rrMessagerie.supprimer(cle);", ["cle": c.cle])
        if (r?["ok"] as? Bool) == true {
            withAnimation(.easeOut(duration: 0.25)) { conversations.removeAll { $0.cle == c.cle } }
            if ouverte == c.cle { ouverte = nil; fil = FilLbc() }
            fenetre?.modele.message = "Conversation supprimée : Le Bon Coin ne l'affiche plus."
        } else {
            let pourquoi = r?["erreur"] as? String == "confirmation" ? "elle est toujours dans ta messagerie Le Bon Coin" : "je n'ai pas trouvé le bouton « Supprimer »"
            fenetre?.modele.message = "⚠️ Pas supprimée : \(pourquoi). Tu peux la masquer ici, ou la supprimer sur le site."
        }
        await lire()
    }

    /// Retire du fil ce qui n'est pas un message de cette conversation : morceaux de la liste (« Morgan - 22 nov. »,
    /// titre d'une autre annonce, aperçu d'une autre conversation) et fiche de l'acheteur, que Le Bon Coin glisse
    /// dans la colonne quand sa mise en page change (après un blocage, par exemple).
    func purger(_ f: FilLbc) -> FilLbc {
        let n: (String) -> String = { $0.lowercased().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " .…")) }
        var liste = Set<String>(), noms = Set<String>()
        for c in conversations {
            let a = c.acheteur.isEmpty ? (c.lignes.first ?? "") : c.acheteur
            noms.insert(n(a)); if let p = c.lignes.first { noms.insert(n(p)) }
            for l in c.lignes where !(c.cle == ouverte && l == c.apercu) {
                liste.insert(n(l))
                if let r = l.range(of: " - ", options: .backwards) { liste.insert(n(String(l[..<r.lowerBound]))) }
            }
        }
        if !f.acheteur.isEmpty { noms.insert(n(f.acheteur)) }
        let fiche = #"^(à propos de|a propos de|membre depuis|\d+ transactions?|temps de r[ée]ponse|derni[èe]re activit[ée]|l.utilisateur est bloqu|impossible de recevoir|[()]$|\(\s*\d+\s*\)$|[0-5]([.,]\d)?$)"#
        var g = f
        g.messages = f.messages.filter { m in
            if m.genre == .heure { return true }
            let ls = m.texte.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard let premiere = ls.first else { return false }
            if premiere.range(of: fiche, options: [.regularExpression, .caseInsensitive]) != nil { return false }
            if ls.count == 1, noms.contains(n(premiere)) { return false }
            // Morceaux de la liste des conversations collés dans le fil : seulement quand la mise en page a changé (bloqué)
            // ou pour un bloc de plusieurs lignes. Un message d'une ligne identique à un aperçu de la liste est un vrai message.
            if m.cote != "moi", f.bloque || ls.count > 1, ls.allSatisfy({ liste.contains(n($0)) || noms.contains(n($0)) || $0 == "-" || ConversationLbc.estDate($0) }) { return false }
            return true
        }
        // Filet de sécurité : si le tri a tout retiré alors que la page montrait des messages, on garde ceux de la page.
        if !g.messages.contains(where: { $0.genre != .heure }) {
            g.messages = f.messages.filter { m in
                guard let p = m.texte.split(separator: "\n").first.map(String.init) else { return false }
                return m.genre != .heure && p.range(of: fiche, options: [.regularExpression, .caseInsensitive]) == nil
            }
        }
        // Une heure restée seule en fin de fil (son message a été retiré) ne sert à rien.
        while g.messages.last?.genre == .heure { g.messages.removeLast() }
        return g
    }

    /// Affichage seulement (jamais dans le message envoyé) : montants, nom de l'acheteur et mots qui décident en gras.
    static func enGras(_ t: String, nom: String) -> AttributedString {
        let t = t.replacingOccurrences(of: " €", with: "\u{00A0}€")   // un prix ne se coupe jamais en fin de ligne
        var a = AttributedString(t)
        var motifs = [#"\d[\d  .,]*\s?€"#,
                      #"(?i)\b(offres? (déjà )?(refusée?s?|acceptée?s?|expirée?s?|reçue?s?)|nouvelle offre|contre-offre|achat immédiat|vendue?|réservée?|paiement sécurisé|remise en main propre|envoi|colis|dernier prix|prix ferme|petit geste|pas en dessous)\b"#]
        let n = nom.trimmingCharacters(in: .whitespaces)
        if n.count >= 2 { motifs.append("(?i)" + NSRegularExpression.escapedPattern(for: n)) }
        for motif in motifs {
            guard let re = try? NSRegularExpression(pattern: motif) else { continue }
            for r in re.matches(in: t, range: NSRange(t.startIndex..., in: t)) {
                guard let rs = Range(r.range, in: t), let lo = AttributedString.Index(rs.lowerBound, within: a), let hi = AttributedString.Index(rs.upperBound, within: a) else { continue }
                a[lo..<hi].inlinePresentationIntent = .stronglyEmphasized
            }
        }
        return a
    }

    /// Bloque l'acheteur sur Le Bon Coin (l'app a demandé confirmation). Si le bouton n'est pas trouvé, on le dit.
    func bloquer(_ c: ConversationLbc) async {
        suppression = c.cle; defer { suppression = nil }
        let qui = c.acheteur.isEmpty ? c.nom : c.acheteur
        fenetre?.modele.message = "Blocage de \(qui) sur Le Bon Coin…"
        let r = await appel("return await window.rrMessagerie.bloquer(cle, lignes);", ["cle": c.cle, "lignes": c.lignes])
        if (r?["ok"] as? Bool) == true, (r?["verifie"] as? Bool) == true {
            bloques.insert(c.cle); if ouverte == c.cle { reponses = []; resume = "" }
            fenetre?.modele.message = (r?["deja"] as? Bool) == true ? "Ce compte était déjà bloqué sur Le Bon Coin." : "Le Bon Coin confirme le blocage : \(qui) ne peut plus t'écrire."
        } else if (r?["ok"] as? Bool) == true {
            fenetre?.modele.message = "⚠️ J'ai cliqué « Bloquer », mais Le Bon Coin ne l'a pas confirmé. Vérifie sur le site."
        } else {
            fenetre?.modele.message = "⚠️ Pas bloqué : je n'ai pas trouvé le bouton « Bloquer » du Bon Coin. Tu peux le faire sur le site."
        }
        await lire()
    }

    /// Réponses de l'IA pour la conversation ouverte (avec une consigne : « dis-lui que… »).
    func proposer(_ consigne: String = "") async {
        guard let pour = ouverte, !ouverteBloquee else { return }
        jetonIA += 1; let j = jetonIA
        iaCharge = true; iaErreur = ""; defer { if j == jetonIA { iaCharge = false } }
        let rep = await appel("return await window.rrMessagerie.suggestions(consigne);", ["consigne": consigne])
        guard j == jetonIA, ouverte == pour else { return }   // une autre conversation a été choisie entre-temps
        guard let r = rep else { iaErreur = "L'IA ne répond pas."; return }
        if let e = r["erreur"] as? String { iaErreur = e; return }
        resume = r["resume"] as? String ?? ""
        reponses = (r["reponses"] as? [[String: Any]] ?? []).map { ReponseIA(approche: $0["approche"] as? String ?? "", titre: $0["titre"] as? String ?? "", texte: $0["texte"] as? String ?? "") }
        // Message par défaut fixé par le vendeur (acheteur sans avis) : déjà dans la zone de réponse, rien n'est envoyé.
        if brouillon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let f = (r["reponses"] as? [[String: Any]])?.first(where: { $0["fixe"] as? Bool == true })?["texte"] as? String { brouillon = f }
    }

    /// Seulement sur le clic « Envoyer » : écrit le message dans Le Bon Coin (caché) et clique son bouton d'envoi.
    func envoyer() async {
        let t = brouillon.trimmingCharacters(in: .whitespacesAndNewlines)
        // Conversation encore en train de s'ouvrir : la page montre peut-être la précédente, rien ne part.
        guard !t.isEmpty, !envoi, !filCharge, let cle = ouverte else { return }
        let destinataire = conversations.first { $0.cle == cle }
        while autoEnCours { try? await Task.sleep(nanoseconds: 200_000_000) }   // jamais dans la conversation d'une réponse automatique
        envoi = true; avis = ""; defer { envoi = false }
        guard let r = await appel("return await window.rrMessagerie.envoyer(texte);", ["texte": t]) else { avis = "Envoi impossible : Le Bon Coin ne répond pas."; return }
        if let e = r["erreur"] as? String { avis = e; return }
        brouillon = ""; reponses = []; resume = ""
        if let c = destinataire { fenetre?.modele.relanceEnvoyee(t, c) }
        if let f = r["fil"] as? [String: Any] { fil = purger(FilLbc(f)) }
        avis = (r["incertain"] as? Bool) == true ? "Message parti ? Je ne vois pas encore la confirmation du Bon Coin : vérifie dans un instant." : ""
        await lire()
    }
}


// MARK: Offres : regroupement par annonce et avis

/// Conversations d'une même annonce, à la place de la plus récente d'entre elles dans la liste.
struct GroupeConversations: Identifiable {
    let id: String; var conversations: [ConversationLbc]
    static func ranger(_ l: [ConversationLbc]) -> [GroupeConversations] {
        var ordre: [String] = [], par: [String: [ConversationLbc]] = [:]
        for c in l {
            let k = c.acheteur.isEmpty ? "#" + c.cle : c.nom   // sans acheteur identifié : jamais groupée
            if par[k] == nil { ordre.append(k) }
            par[k, default: []].append(c)
        }
        return ordre.map { GroupeConversations(id: $0.hasPrefix("#") ? $0 : $0, conversations: par[$0]!) }
    }
}

/// Avis sur une offre reçue, calculé comme côté serveur (analyseOffre) : prix demandé de l'article, plancher tiré du
/// profil de vendeur, et les autres offres sur la même annonce. Rien n'est envoyé : c'est un conseil.
struct AvisOffre {
    enum Conseil { case accepter, contre, refuser }
    let offre: Double, prix: Double, conseil: Conseil, contre: Double?, raison: String, enAttente: Bool, nbOffres: Int
    var titre: String {
        switch conseil {
        case .accepter: return "Accepter \(Libelles.prix(offre))"
        case .contre: return "Contre-proposer \(Libelles.prix(contre))"
        case .refuser: return "Refuser"
        }
    }
    var symbole: String { conseil == .accepter ? "checkmark.circle.fill" : conseil == .contre ? "arrow.left.arrow.right.circle.fill" : "xmark.circle.fill" }
    var couleur: Color { conseil == .accepter ? Teinte.vert.vif : conseil == .contre ? Color.rrAlerte : Color.rrDanger }
    var resumeGroupe: String {
        conseil == .contre ? "Forte demande : contre-propose \(Libelles.prix(contre)) aux meilleures offres" : "Conseil : accepter la meilleure offre (\(Libelles.prix(offre)))"
    }

    /// Offre envoyée par le vendeur lui-même (« Votre offre d'un montant de 20 € a été envoyée ») : pas une offre
    /// d'acheteur, donc aucun conseil (ni accepter, ni contre-proposer, ni refuser).
    static func estMonOffre(_ t: String) -> Bool {
        t.range(of: #"\bvotre offre\b|\boffre envoyée\b|\ba été envoyée\b|\bvous avez (fait|envoyé|proposé) une offre\b"#,
                options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// Montant d'une offre d'acheteur lu dans l'aperçu (« Voici l'offre de Mick.8 : 360 € », « offre de 60 € »).
    static func montant(_ t: String) -> Double? {
        guard t.range(of: "offre", options: .caseInsensitive) != nil, !estMonOffre(t),
              let r = t.range(of: #"(\d[\d\s\x{a0}\x{202f}]*(?:[,.]\d{1,2})?)\s*€"#, options: .regularExpression) else { return nil }
        let n = t[r].replacingOccurrences(of: "€", with: "").components(separatedBy: .whitespaces).joined()
            .replacingOccurrences(of: "\u{a0}", with: "").replacingOccurrences(of: "\u{202f}", with: "").replacingOccurrences(of: ",", with: ".")
        return Double(n)
    }
    /// Article de l'annonce : son titre d'annonce (ou son titre) au début du titre de la conversation.
    @MainActor static func article(_ c: ConversationLbc, _ appli: Appli) -> Article? {
        func n(_ s: String) -> String { s.lowercased().folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "…", with: "").trimmingCharacters(in: .whitespaces) }
        let t = n(c.nom.replacingOccurrences(of: "...", with: ""))
        guard !t.isEmpty else { return nil }
        let l = appli.articles.filter { !$0.vendu && $0.prixDemande != nil }
        return l.first { let a = n($0.titreAnnonce); return !a.isEmpty && (a.hasPrefix(t) || t.hasPrefix(a)) }
            ?? l.first { let a = n($0.titre); return a.count >= 4 && t.contains(a) }
    }
    static func rond(_ x: Double, haut: Bool = false) -> Double { let pas: Double = x >= 100 ? 10 : 5; return max(pas, ((haut ? (x / pas).rounded(.up) : (x / pas).rounded())) * pas) }

    /// Part du prix sous laquelle on ne descend pas, d'après le profil de vendeur (comme partPlancher sur le serveur).
    static func part(_ v: [String: String]) -> Double {
        var part = 0.85
        if v["rythme"] == "patient" { part += 0.05 }; if v["rythme"] == "rapide" { part -= 0.05 }; if v["prix"] == "souple" { part -= 0.05 }
        return min(0.9, max(0.75, part))
    }
    /// Offre sur quelques articles d'un lot : l'avis porte sur ces articles, pas sur le lot.
    init?(partie d: DemandePartie) {
        guard let o = d.offre, let s = d.somme, let p = d.prix, let k = d.conseil, k != .prix else { return nil }
        self.init(offre: o, prix: s, conseil: k == .accepter ? .accepter : .contre, contre: k == .contre ? p : nil,
                  raison: d.raison + (d.officielle ? " Réponds par message : accepter l'offre vendrait le lot entier." : ""), enAttente: true, nbOffres: 1)
    }
    init(offre: Double, prix: Double, conseil: Conseil, contre: Double?, raison: String, enAttente: Bool, nbOffres: Int) {
        self.offre = offre; self.prix = prix; self.conseil = conseil; self.contre = contre; self.raison = raison; self.enAttente = enAttente; self.nbOffres = nbOffres
    }

    @MainActor static func pour(_ l: [ConversationLbc], appli: Appli) -> [String: AvisOffre] {
        let v = appli.profil.vendeur, ferme = v["prix"] == "ferme", part = AvisOffre.part(v)
        var out: [String: AvisOffre] = [:]
        for g in GroupeConversations.ranger(l) {
            guard let a = article(g.conversations[0], appli), let px = a.prixDemande, px > 0 else { continue }
            // Offres de chaque acheteur ; « refusée » ou « acceptée » : déjà traitée, plus de conseil.
            let lues: [(ConversationLbc, Double, Bool)] = g.conversations.compactMap { c in
                let t = c.apercu.isEmpty ? (c.details.last ?? "") : c.apercu
                // Une partie du lot seulement : avis à part, hors de la comparaison des offres sur le lot entier.
                if a.estLot, let d = PartieLot.dansApercu(c, lot: a, appli: appli) { out[c.cle] = AvisOffre(partie: d); return nil }
                guard let o = montant(t) else { return nil }
                return (c, o, t.range(of: #"refus|accept|expir"#, options: [.regularExpression, .caseInsensitive]) == nil)
            }
            let attente = lues.filter(\.2)
            let plancher = ferme ? px : min(px, rond(px * part, haut: true))
            let meilleure = attente.map(\.1).max() ?? 0
            let bonnes = attente.filter { $0.1 >= plancher }.count
            // La plus ancienne des meilleures offres (la liste va de la plus récente à la plus ancienne).
            let premiere = attente.last { $0.1 == meilleure }?.0.cle
            for (c, o, enAttente) in lues {
                let ecart = Int(((px - o) / px * 100).rounded())
                var conseil = AvisOffre.Conseil.refuser, contre: Double? = nil, raison = ""
                if o >= px {
                    conseil = .accepter; raison = "Offre au prix demandé (\(Libelles.prix(px)))."
                } else if bonnes >= 3 && o == meilleure {
                    // Plusieurs acheteurs prêts à payer près du prix : on peut tenir son prix.
                    conseil = .contre; contre = px; raison = "\(attente.count) offres sur cette annonce, dont \(bonnes) au-dessus de ton plancher : la demande est forte, propose ton prix (\(Libelles.prix(px)))."
                } else if o >= plancher {
                    if c.cle == premiere { conseil = .accepter; raison = "\(ecart) % sous ton prix (\(Libelles.prix(px))), au-dessus de ton plancher (\(Libelles.prix(plancher))) : c'est la meilleure offre\(attente.count > 1 ? ", et la première arrivée" : "")." }
                    else { conseil = .refuser; raison = o < meilleure ? "Une meilleure offre est arrivée (\(Libelles.prix(meilleure)))." : "Un autre acheteur a fait la même offre avant." }
                } else if ecart >= 30 || ferme {
                    conseil = .refuser; raison = ferme ? "Tu tiens à ton prix (\(Libelles.prix(px)))." : "\(ecart) % sous ton prix : trop bas pour négocier."
                } else {
                    conseil = .contre; contre = max(plancher, rond(px * 0.95)); if contre! >= px { contre = px }
                    raison = "\(ecart) % sous ton prix, sous ton plancher (\(Libelles.prix(plancher))) : propose \(Libelles.prix(contre))."
                }
                out[c.cle] = AvisOffre(offre: o, prix: px, conseil: conseil, contre: contre, raison: raison, enAttente: enAttente, nbOffres: attente.count)
            }
        }
        return out
    }
}
