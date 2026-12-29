#if os(macOS)
import AppKit
import UserNotifications
#else
import UIKit
#endif
import SwiftUI
import WebKit

/// Vacances : deux dates, et les annonces du Bon Coin sont mises en pause au départ puis réactivées au retour, en arrière-plan.
/// C'est la vraie pause du Bon Coin (« Mes annonces » > « Mettre en pause » / « Réactiver l'annonce ») : rien n'est supprimé.
/// - Une annonce à la fois, et seulement ces deux boutons.
/// - Seules les annonces mises en pause par l'app sont réactivées : celles que la personne avait déjà en pause le restent.
/// - Une annonce vendue, réservée ou retirée entre-temps n'est pas réactivée.
/// L'app doit être ouverte : sinon, c'est fait à la prochaine ouverture. Mac seulement (l'iPhone ne travaille pas en fond).
@MainActor
final class Vacances: NSObject, ObservableObject, WKNavigationDelegate {
    enum Action: String { case pause, reprise }
    weak var appli: Appli?
    @Published private(set) var etat: EtatVacances? = Vacances.demo ? Vacances.exemple() : Vacances.lire("vacances") {
        didSet { if !Vacances.demo { Vacances.ecrire(etat, "vacances") }; appli?.objectWillChange.send() }
    }
    /// Vacances passées : leurs jours ne comptent pas dans les conseils de prix.
    private(set) var passees: [PeriodeVacances] = Vacances.demo ? [] : Vacances.lire("vacancesPassees") ?? [] { didSet { Vacances.ecrire(passees, "vacancesPassees") } }
    @Published private(set) var travail: Action?

    private var vue: WKWebView?, minuterie: Timer?, veille: Timer?
    private var dernierEssai = Date.distantPast, depart = Date(), progres = Date()
    // Passage en cours
    private var aReprendre: Set<String> = [], cliques: [String: Date] = [:], attendue: String?, rates: Set<String> = []
    private var vues: Set<String> = [], pages: [String] = [], precedent = -1, stables = 0, enLigne: Int?, reussies = 0
    private var laissees: [String] = []

    private static func lire<T: Decodable>(_ cle: String) -> T? { UserDefaults.standard.data(forKey: cle).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private static func ecrire<T: Encodable>(_ x: T?, _ cle: String) {
        if let x, let d = try? JSONEncoder().encode(x) { UserDefaults.standard.set(d, forKey: cle) } else { UserDefaults.standard.removeObject(forKey: cle) }
    }
    private static var demo: Bool { ProcessInfo.processInfo.environment["RR_DEMO"] != nil }
    static var aujourdhui: String { ReglesVacances.jour(Date()) }

    /// Absent en ce moment (jusqu'à ce que tout soit réactivé).
    var absent: Bool { etat.map { ReglesVacances.etape($0, aujourdhui: Vacances.aujourdhui) != .attendre } ?? false }
    var periodes: [PeriodeVacances] { passees + (etat.map { [$0.periode] } ?? []) }
    /// Cette annonce est en pause par l'app : elle n'a pas disparu.
    func tient(_ annonce: String) -> Bool { !annonce.isEmpty && etat?.enPause[Relance.numero(annonce)] != nil }

    // MARK: Commandes

    func programmer(depart d: Date, retour r: Date) {
        let p = PeriodeVacances(debut: ReglesVacances.jour(d), retour: ReglesVacances.jour(r))
        guard etat == nil, p.debut < p.retour, p.debut >= Vacances.aujourdhui else { return }
        etat = EtatVacances(periode: p)
        dernierEssai = .distantPast; verifier()
    }
    func changerRetour(_ d: Date) {
        guard var e = etat, travail == nil else { return }
        let r = ReglesVacances.jour(d)
        guard r > e.periode.debut, r > Vacances.aujourdhui else { return }
        e.periode.retour = r; etat = e
    }
    /// « Annuler » avant le départ, « Reprendre maintenant » pendant : les annonces en pause sont réactivées tout de suite.
    func terminer() {
        guard var e = etat, travail == nil else { return }
        if ReglesVacances.etape(e, aujourdhui: Vacances.aujourdhui) == .attendre { etat = nil; return }
        e.periode.retour = min(e.periode.retour, Vacances.aujourdhui); e.erreur = nil; e.essais = 0; e.echec = nil; etat = e
        dernierEssai = .distantPast; verifier()
    }
    func reessayer() {
        guard var e = etat, travail == nil else { return }
        e.erreur = nil; e.essais = 0; e.echec = nil; etat = e; dernierEssai = .distantPast; verifier()
    }

    /// À l'ouverture, après chaque chargement des fiches et toutes les 15 minutes : est-ce le jour du départ ou du retour ?
    func verifier() {
        #if os(macOS)
        guard !Vacances.demo else { return }
        if veille == nil {
            veille = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in Task { @MainActor in self?.verifier() } }
        }
        guard let e = etat, travail == nil, let a = appli, a.etat == .connecte, a.fenetre?.enCoulisses == false else { return }
        let etape = ReglesVacances.etape(e, aujourdhui: Vacances.aujourdhui)
        // Trois essais tout seul, espacés d'une heure ; ensuite, c'est la personne qui relance.
        let memeEchec = e.echec == (etape == .reprendre ? Action.reprise : .pause).rawValue
        guard !memeEchec || (e.essais < 3 && Date().timeIntervalSince(dernierEssai) > 3600) else { return }
        switch etape {
        case .attendre, .absent: return
        case .mettreEnPause: lancer(.pause)
        case .reprendre: if e.enPause.isEmpty { fermer() } else { lancer(.reprise) }
        }
        #endif
    }

    // MARK: Passage sur « Mes annonces »

    private func lancer(_ action: Action) {
        guard let e = etat, let u = URL(string: ReleveStats.adresses["lbc"] ?? "") else { return }
        dernierEssai = Date(); depart = Date(); progres = Date()
        cliques = [:]; attendue = nil; rates = []; vues = []; pages = []; precedent = -1; stables = 0; enLigne = nil; reussies = 0; laissees = []; aReprendre = []
        if action == .reprise {
            for (id, titre) in e.enPause {
                // Vendu, réservé ou retiré pendant l'absence : l'annonce reste en pause.
                if let a = appli?.articles.first(where: { Relance.numero($0.annonce) == id }), a.statut != "en_vente" { laissees.append(titre) } else { aReprendre.insert(id) }
            }
            if aReprendre.isEmpty { etat?.enPause = [:]; bilanReprise(); return }
        }
        travail = action
        if vue == nil {
            let conf = WKWebViewConfiguration()
            conf.websiteDataStore = .default()   // la même session Le Bon Coin que le reste de l'app
            conf.applicationNameForUserAgent = Fenetre.identiteSafari
            let v = WKWebView(frame: NSRect(x: 0, y: 0, width: 1440, height: 1000), configuration: conf)
            v.navigationDelegate = self; v.uiDelegate = DelegueWebCrypto.partage
            vue = v
        }
        if let v = vue, v.superview == nil { appli?.fenetre?.accueillirEnFond(v, taille: NSSize(width: 1440, height: 1000)) }
        vue?.load(URLRequest(url: u))
        minuterie?.invalidate()
        minuterie = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.pas() } }
    }

    func webView(_ v: WKWebView, didFinish n: WKNavigation!) {
        guard travail != nil else { return }
        let hote = v.url?.host?.lowercased() ?? "", chemin = v.url?.path.lowercased() ?? ""
        if hote.hasPrefix("auth.") || chemin.contains("login") { echouer("Le Bon Coin te demande de te **connecter**. Ouvre « Mes annonces » dans l'app, puis réessaie.") }
    }
    func webView(_ v: WKWebView, didFail n: WKNavigation!, withError e: Error) { rate(e) }
    func webView(_ v: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { rate(e) }
    private func rate(_ e: Error) {
        guard travail != nil, (e as NSError).code != NSURLErrorCancelled else { return }
        echouer("Le Bon Coin ne répond pas. Vérifie ta **connexion internet**, puis réessaie.")
    }

    private func pas() {
        guard let action = travail, let v = vue else { return }
        if Date().timeIntervalSince(progres) > 60 || Date().timeIntervalSince(depart) > 900 {
            echouer("Je n'ai pas trouvé tes annonces dans « Mes annonces ». Ouvre la page pour vérifier, puis réessaie."); return
        }
        guard !v.isLoading else { return }
        let p: [String: Any] = ["action": action.rawValue, "ids": Array(aReprendre), "cliques": Array(cliques.keys), "attendue": attendue ?? ""]
        v.callAsyncJavaScript(Vacances.js, arguments: ["p": p], in: nil, in: Scripts.monde) { [weak self] r in
            Task { @MainActor in
                guard let self, self.travail == action, case .success(let x) = r, let t = x as? String, let d = t.data(using: .utf8),
                      let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
                self.suivre(o, action)
            }
        }
    }

    private func suivre(_ o: [String: Any], _ action: Action) {
        let etape = o["etat"] as? String ?? ""
        if etape == "verification" { echouer("Le Bon Coin veut vérifier que tu n'es **pas un robot**. Ouvre « Mes annonces » dans l'app, puis réessaie."); return }
        if etape == "connexion" { echouer("Le Bon Coin te demande de te **connecter**. Ouvre « Mes annonces » dans l'app, puis réessaie."); return }
        if etape == "aide" { echouer("Le Bon Coin pose une **question inattendue**. Ouvre « Mes annonces » pour finir toi-même, puis réessaie."); return }
        vues.formUnion(o["vues"] as? [String] ?? [])
        if let n = (o["enLigne"] as? NSNumber)?.intValue { enLigne = n }
        let faites = Set(o["faites"] as? [String] ?? [])   // annonces déjà dans l'état voulu
        if let id = attendue {
            if faites.contains(id) {
                attendue = nil; reussies += 1; progres = Date(); appli?.pausesRelues([id], pause: action == .pause ? [id] : [])
                if action == .reprise { etat?.enPause[id] = nil }
            } else if Date().timeIntervalSince(cliques[id] ?? Date()) > 25 { rates.insert(id); attendue = nil; progres = Date() }
            return
        }
        if etape == "clic", let id = o["id"] as? String {
            // Retenue dès le clic : si l'app se ferme maintenant, l'annonce sera quand même réactivée au retour.
            cliques[id] = Date(); attendue = id; progres = Date(); precedent = -1; stables = 0
            if action == .pause { etat?.enPause[id] = o["titre"] as? String ?? "" }
            return
        }
        // Plus rien à faire sur cette page : on attend que la liste ne bouge plus, puis page suivante.
        let n = (o["vues"] as? [String])?.count ?? 0
        // Une liste vraiment vide le dit (« En ligne (0) ») ; sinon elle n'est pas encore chargée.
        guard n > 0 || enLigne == 0 else { return }
        stables = n == precedent ? stables + 1 : 0; precedent = n
        guard stables >= 2 else { return }
        if let s = o["suivante"] as? String, !s.isEmpty, !pages.contains(s), pages.count < 15, let u = URL(string: s) {
            pages.append(s); precedent = -1; stables = 0; progres = Date(); vue?.load(URLRequest(url: u)); return
        }
        finir(action)
    }

    private func arreter() { minuterie?.invalidate(); minuterie = nil; travail = nil; attendue = nil; vue?.stopLoading(); vue?.removeFromSuperview(); vue = nil }

    private func echouer(_ raison: String) {
        guard travail != nil else { return }
        let action = travail
        arreter()
        guard var e = etat else { return }
        e.essais = e.echec == action?.rawValue ? e.essais + 1 : 1; e.echec = action?.rawValue; e.erreur = raison; etat = e
        NSLog("RetroRevente : vacances, arrêt (%@)", raison)
        prevenir(action == .pause ? "Tes annonces ne sont pas toutes en pause" : "Tes annonces ne sont pas toutes réactivées", raison)
    }

    private func finir(_ action: Action) {
        guard rates.isEmpty else {
            echouer("Le Bon Coin n'a pas pris en compte **\(Vacances.pl(rates.count))**. Ouvre « Mes annonces » pour vérifier, puis réessaie."); return
        }
        let absentes = action == .reprise ? aReprendre.subtracting(vues) : []
        arreter()
        guard var e = etat else { return }
        e.erreur = nil; e.essais = 0; e.echec = nil
        if action == .pause {
            e.pauseFaite = true; etat = e
            let reste = max(0, (enLigne ?? 0) - vues.count)
            let n = e.enPause.count
            prevenir("Bonnes vacances !", (n == 0 ? "Aucune annonce à mettre en pause" : "\(Vacances.pl(n)) en pause sur Le Bon Coin") + ", retour \(ReglesVacances.lisible(e.periode.retour))."
                     + (reste > 0 ? " \(Vacances.pl(reste)) sans bouton de pause, sans doute en vérification." : ""))
        } else {
            laissees += absentes.compactMap { e.enPause[$0] }
            e.enPause = [:]; etat = e
            bilanReprise()
        }
    }
    private func bilanReprise() {
        let l = laissees.filter { !$0.isEmpty }
        let texte = (reussies > 0 ? "\(Vacances.pl(reussies)) de nouveau en ligne sur Le Bon Coin." : "Tes vacances sont finies.")
            + (l.isEmpty ? "" : " Pas réactivé (vendu, réservé, retiré ou expiré) : " + l.joined(separator: ", ") + ".")
        fermer(); prevenir("Bon retour !", texte)
        appli?.releve.releverLbc()
    }
    /// Vacances finies : leurs jours restent retenus pour les conseils.
    private func fermer() {
        guard let e = etat else { return }
        if e.pauseFaite || reussies > 0, e.periode.debut < e.periode.retour { passees = Array((passees + [e.periode]).suffix(20)) }
        etat = nil; dernierEssai = .distantPast; reussies = 0
    }

    static func pl(_ n: Int) -> String { "\(n) annonce\(n > 1 ? "s" : "")" }

    private func prevenir(_ titre: String, _ texte: String) {
        let t = texte.replacingOccurrences(of: "**", with: "")
        appli?.noter(titre, t, symbole: "beach.umbrella")
        #if os(macOS)
        if NSApp.isActive { appli?.message = titre + " " + t; return }
        let centre = UNUserNotificationCenter.current()
        centre.requestAuthorization(options: [.alert, .badge]) { ok, _ in
            guard ok else { return }
            let c = UNMutableNotificationContent(); c.title = titre; c.body = String(t.prefix(200))
            centre.add(UNNotificationRequest(identifier: "rr-vacances-\(Date().timeIntervalSince1970)", content: c, trigger: nil))
        }
        #endif
    }

    /// Démo (captures) : des vacances en cours, sans rien enregistrer ni toucher au Bon Coin.
    static func exemple() -> EtatVacances? {
        guard ProcessInfo.processInfo.environment["RR_DEMO_VACANCES"] != nil else { return nil }
        return EtatVacances(periode: PeriodeVacances(debut: ReglesVacances.jour(Date().addingTimeInterval(-2 * 86400)), retour: ReglesVacances.jour(Date().addingTimeInterval(9 * 86400))),
                     pauseFaite: true, enPause: ["1": "Banjo-Tooie", "2": "Conker"])
    }

    /// Le moteur, un passage à la fois dans « Mes annonces » : au plus un clic par passage. Essai : test/vacances.navigateur.mjs.
    static let js = """
    var n = function (s) { return String(s || "").normalize("NFD").replace(/[\\u0300-\\u036f]/g, "").replace(/\\s+/g, " ").trim().toLowerCase(); };
    var vis = function (x) { if (!x || !x.isConnected) return false; var r = x.getBoundingClientRect(), st = getComputedStyle(x); return r.width > 0 && r.height > 0 && st.visibility !== "hidden" && st.display !== "none"; };
    var libre = function (b) { return vis(b) && !b.disabled && b.getAttribute("aria-disabled") !== "true"; };
    var rendre = function (o) { return JSON.stringify(o); };
    if (document.querySelector("iframe[src*='captcha-delivery'], iframe[src*='datadome'], iframe[src*='hcaptcha'], iframe[src*='recaptcha']")) return rendre({ etat: "verification" });
    if ([].some.call(document.querySelectorAll("input[type=password]"), vis)) return rendre({ etat: "connexion" });
    var pause = p.action === "pause";
    var PAUSE = /^mettre en pause$/, REPRISE = /^reactiver l.annonce$/;
    var numeros = function (x) { var s = {}; [].forEach.call(x.querySelectorAll("a[href*='/ad/']"), function (a) { var m = /\\/(\\d{6,15})(?:[/?#]|$)/.exec(a.getAttribute("href") || ""); if (m) s[m[1]] = a; }); return s; };
    // La carte d'un bouton : le premier bloc autour de lui qui contient le lien d'une annonce, et d'une seule.
    var carte = function (b) {
      for (var c = b.parentElement, i = 0; c && c !== document.body && i < 12; c = c.parentElement, i++) {
        var s = numeros(c), k = Object.keys(s);
        if (k.length > 1) return null;
        if (k.length === 1) {
          var h = c.querySelector("h2, h3, [data-qa-id*='title'], [data-test-id*='title']");
          return { id: k[0], titre: ((h && h.innerText) || s[k[0]].innerText || s[k[0]].getAttribute("aria-label") || s[k[0]].title || "").split("\\n")[0].replace(/\\s+/g, " ").trim().slice(0, 120) };
        }
      }
      return null;
    };
    var vues = {}, faites = {}, cibles = [];
    [].forEach.call(document.querySelectorAll("button, a, [role=button]"), function (b) {
      if (b.closest("[role=dialog], [role=alertdialog], dialog")) return;
      var t = n(b.textContent || b.getAttribute("aria-label")), actif = PAUSE.test(t), dort = REPRISE.test(t);
      if ((!actif && !dort) || !vis(b)) return;
      var c = carte(b); if (!c) return;
      vues[c.id] = 1;
      if (pause ? dort : actif) faites[c.id] = 1; else if (libre(b)) cibles.push({ id: c.id, titre: c.titre, bouton: b });
    });
    var compte = /en ligne \\((\\d+)\\)/.exec(n(document.body.innerText));
    var r = { etat: "page", vues: Object.keys(vues), faites: Object.keys(faites), enLigne: compte ? Number(compte[1]) : null };

    if (p.attendue) {
      r.etat = "attente";
      // Fenêtre de confirmation : validée une fois, et seulement si elle parle bien de pause ou de réactivation, sans rien à payer.
      var dlg = [].filter.call(document.querySelectorAll("[role=dialog], [role=alertdialog], dialog[open]"), vis).pop();
      if (dlg && !faites[p.attendue] && window.__rrVacances !== p.attendue) {
        var td = n(dlg.textContent);
        if ((pause ? /pause/ : /reactiv/).test(td)) {
          if (/€|payer|paiement/.test(td)) return rendre({ etat: "aide" });
          var ok = [].filter.call(dlg.querySelectorAll("button, [role=button]"), function (b) {
            return libre(b) && (pause ? /^(mettre( l.annonce| mon annonce)? en pause|confirmer|valider|oui|continuer)/ : /^(reactiver|confirmer|valider|oui|continuer)/).test(n(b.textContent));
          })[0];
          if (ok) { window.__rrVacances = p.attendue; ok.click(); }
        }
      }
      return rendre(r);
    }
    var x = cibles.filter(function (c) { return p.cliques.indexOf(c.id) < 0 && (pause || p.ids.indexOf(c.id) >= 0); })[0];
    if (x) { x.bouton.click(); r.etat = "clic"; r.id = x.id; r.titre = x.titre; return rendre(r); }
    window.scrollTo(0, document.body.scrollHeight);   // la suite de la liste se charge en descendant
    var s = [].find.call(document.querySelectorAll("a[rel=next], a[aria-label], a[title]"), function (a) { return a.rel === "next" || /page suivante|suivant/i.test((a.getAttribute("aria-label") || "") + " " + (a.title || "")); });
    r.suivante = s && s.href && s.href.indexOf(location.origin) === 0 ? s.href : "";
    return rendre(r);
    """
}

// MARK: Annonces en pause, par la personne ou par l'app

struct PauseAnnonce: Codable, Equatable {
    /// Numéro de l'annonce en pause et jour où l'app l'a vue ainsi ; nil : pas en pause.
    var numero: String?, depuis: String?
    var passees: [PeriodeVacances] = []
    private static let cle = "annoncesEnPause"
    private static var demo: Bool { ProcessInfo.processInfo.environment["RR_DEMO"] != nil }
    static func lire() -> [String: PauseAnnonce] {
        guard !demo else { return [:] }
        return UserDefaults.standard.data(forKey: cle).flatMap { try? JSONDecoder().decode([String: PauseAnnonce].self, from: $0) } ?? [:]
    }
    static func ecrire(_ p: [String: PauseAnnonce]) {
        guard !demo, let d = try? JSONEncoder().encode(p) else { return }
        UserDefaults.standard.set(d, forKey: cle)
    }
}

extension Appli {
    /// L'annonce est en pause sur Le Bon Coin : cachée aux acheteurs, mais pas disparue.
    func enPause(_ a: Article) -> Bool {
        guard a.publiee, !a.vendu else { return false }
        if ProcessInfo.processInfo.environment["RR_DEMO_PAUSE"] == a.id { return true }   // démo
        return vacances.tient(a.annonce) || (pauses[a.id]?.numero).map { $0 == Relance.numero(a.annonce) } ?? false
    }
    func periodesPause(_ a: Article) -> [PeriodeVacances] {
        guard let p = pauses[a.id] else { return [] }
        guard let d = p.depuis else { return p.passees }
        return p.passees + [PeriodeVacances(debut: d, retour: Vacances.aujourdhui)]
    }
    /// « Mes annonces » relue : `vues` y figurent, dont `pause` en pause.
    func pausesRelues(_ vues: Set<String>, pause: Set<String>) {
        var l = pauses
        let jour = Vacances.aujourdhui
        for a in articles {
            let n = Relance.numero(a.annonce)
            guard !n.isEmpty, vues.contains(n) else { continue }
            var p = l[a.id] ?? PauseAnnonce()
            if pause.contains(n) {
                if p.numero != n || p.depuis == nil { p.numero = n; p.depuis = p.depuis ?? jour }
            } else if let d = p.depuis {
                if d < jour { p.passees = Array((p.passees + [PeriodeVacances(debut: d, retour: jour)]).suffix(20)) }
                p.numero = nil; p.depuis = nil
            } else { continue }
            l[a.id] = p
        }
        if l != pauses { pauses = l }
    }
}

// MARK: Réglage

#if os(macOS)
/// « Mon compte » > vendeur : les dates, ce que l'app a mis en pause, et de quoi arrêter.
/// Un mois, semaine commençant le lundi, aux couleurs de l'app (celui de macOS est gris).
private struct Calendrier: View {
    @Binding var jour: Date
    let depuis: Date
    let choisi: () -> Void
    @State private var mois = Date()
    private static let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: "fr_FR"); c.firstWeekday = 2; return c }()
    private var debut: Date { Self.cal.dateInterval(of: .month, for: mois)?.start ?? mois }
    private var titre: String { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "LLLL yyyy"; return f.string(from: debut).capitalized }
    /// Les cases du mois, précédées des cases vides jusqu'au premier jour.
    private var cases: [Date?] {
        let vides = (Self.cal.component(.weekday, from: debut) + 5) % 7
        let n = Self.cal.range(of: .day, in: .month, for: debut)?.count ?? 30
        return Array(repeating: nil, count: vides) + (0..<n).map { Self.cal.date(byAdding: .day, value: $0, to: debut) }
    }
    private func aller(_ n: Int) { if let m = Self.cal.date(byAdding: .month, value: n, to: debut) { mois = m } }

    var body: some View {
        let premier = Self.cal.startOfDay(for: depuis)
        VStack(spacing: 10) {
            HStack {
                Button { aller(-1) } label: { Image(systemName: "chevron.left") }.boutonVerre().accessibilityLabel("Mois précédent")
                    .disabled(debut <= premier).opacity(debut <= premier ? 0 : 1)   // rien avant : pas de flèche estompée, elle paraît grise
                Spacer()
                Text(titre).font(.headline).foregroundStyle(Color.rrTexteFort)
                Spacer()
                Button { aller(1) } label: { Image(systemName: "chevron.right") }.boutonVerre().accessibilityLabel("Mois suivant")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(["L", "M", "M", "J", "V", "S", "D"].enumerated()), id: \.offset) { x in
                    Text(x.element).font(.caption.weight(.bold)).foregroundStyle(Color.rrDoux)
                }
                ForEach(Array(cases.enumerated()), id: \.offset) { x in
                    if let d = x.element { caseJour(d, permis: d >= premier) } else { Color.clear.frame(height: 32) }
                }
            }
        }
        .frame(width: 262)
        .onAppear { mois = jour }
    }
    @ViewBuilder private func caseJour(_ d: Date, permis: Bool) -> some View {
        let choix = Self.cal.isDate(d, inSameDayAs: jour)
        let chiffre = Text("\(Self.cal.component(.day, from: d))").font(.callout.weight(choix ? .bold : .medium)).monospacedDigit()
            .foregroundStyle(choix ? Color.white : permis ? Color.rrTexteFort : Color.rrPrune.opacity(0.55))
            .frame(width: 34, height: 32)
            .background { if choix { Circle().fill(Color.rrAccentFond) } }
        if permis {
            Button { jour = d; choisi() } label: { chiffre.contentShape(Rectangle()) }
                .auClavier().buttonStyle(.plain)
                .accessibilityLabel(ReglesVacances.lisible(ReglesVacances.jour(d)))
                .accessibilityAddTraits(choix ? .isSelected : [])
        } else { chiffre.accessibilityHidden(true) }   // pas un bouton inactif : macOS l'estompe jusqu'au gris
    }
}

/// Une date, en toutes lettres, qui ouvre un calendrier (le champ de date de macOS a des flèches grises).
private struct ChoixJour: View {
    let titre: String
    @Binding var jour: Date
    let depuis: Date
    @State private var ouvert = false
    var body: some View {
        HStack(spacing: 8) {
            Text(titre).font(.callout.weight(.semibold))
            Button { ouvert = true } label: { Label(ReglesVacances.lisible(ReglesVacances.jour(jour)), systemImage: "calendar") }.boutonVerre()
                .accessibilityLabel("\(titre) : \(ReglesVacances.lisible(ReglesVacances.jour(jour)))")
                .popover(isPresented: $ouvert, arrowEdge: .bottom) {
                    Calendrier(jour: $jour, depuis: depuis) { ouvert = false }.padding(16).background(Color.rrCarte)
                }
        }.fixedSize()
    }
}

struct ReglagesVacances: View {
    @ObservedObject var appli: Appli
    @ObservedObject var vacances: Vacances
    @State private var depart = Date().addingTimeInterval(86400)   // demain : rien ne part au premier clic
    @State private var retour = Date().addingTimeInterval(8 * 86400)
    private var demain: Date { Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date() }
    private var departImmediat: Bool { Calendar.current.isDateInToday(depart) }
    private var minRetour: Date { max(demain, Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: depart)) ?? demain) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label { Text("Vacances").font(.headline) } icon: { Image(systemName: "beach.umbrella").foregroundStyle(Color.rrIcone) }
            if let e = vacances.etat { enCours(e) } else { nouvelles }
            if appli.articles.contains(where: { !$0.annonceEbay.isEmpty && $0.statut == "en_vente" }) {
                Text("Sur **eBay**, programme aussi ton absence dans **tes réglages eBay** : l'app ne le fait pas à ta place.").explication()
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).fondCarte(22)
        .onAppear { if let r = vacances.etat.flatMap({ ReglesVacances.date($0.periode.retour) }) { retour = r } }
    }

    @ViewBuilder private var nouvelles: some View {
        Text("Tes annonces du **Bon Coin** sont mises **en pause** au départ, puis **réactivées** au retour. Rien n'est supprimé, et ces jours ne comptent pas dans tes **conseils de prix**.").explication()
        HStack(spacing: 18) {
            ChoixJour(titre: "Départ", jour: $depart, depuis: Calendar.current.startOfDay(for: Date()))
            ChoixJour(titre: "Retour", jour: $retour, depuis: minRetour)
        }
        .onChange(of: depart) { _ in if retour < minRetour { retour = minRetour } }
        Button(departImmediat ? "Mettre en pause maintenant" : "Programmer") { vacances.programmer(depart: depart, retour: retour) }.boutonVerre(principal: true)
        Text("Laisse l'app **ouverte** le jour du départ et du retour. Sinon, elle le fait **à sa prochaine ouverture**.").explication()
    }

    @ViewBuilder private func enCours(_ e: EtatVacances) -> some View {
        let absent = vacances.absent
        if let t = vacances.travail {
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text(t == .pause ? "Je mets tes annonces en pause…" : "Je réactive tes annonces…").font(.callout.weight(.semibold)) }
        } else if let x = e.erreur {
            Text(LocalizedStringKey(x)).font(.callout).foregroundStyle(Color.rrAlerte).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Réessayer") { vacances.reessayer() }.boutonVerre(principal: true)
                Button("Ouvrir « Mes annonces »") { appli.fenetre?.allerSurLeSite(.annonces) }.boutonVerre()
            }
        } else if !absent {
            Text("Départ **\(ReglesVacances.lisible(e.periode.debut))**, retour **\(ReglesVacances.lisible(e.periode.retour))**.").font(.callout)
        } else {
            Text("**\(Vacances.pl(e.enPause.count))** en pause, retour **\(ReglesVacances.lisible(e.periode.retour))**.").font(.callout)
            if !e.enPause.isEmpty { Text(e.enPause.values.filter { !$0.isEmpty }.sorted().joined(separator: ", ")).explication() }
        }
        HStack(spacing: 12) {
            if ReglesVacances.etape(e, aujourdhui: Vacances.aujourdhui) != .reprendre {
                ChoixJour(titre: "Retour", jour: $retour, depuis: max(demain, (ReglesVacances.date(e.periode.debut) ?? demain).addingTimeInterval(86400)))
                    .onChange(of: retour) { r in vacances.changerRetour(r) }
                Button(absent ? "Reprendre maintenant" : "Annuler les vacances") { vacances.terminer() }.boutonVerre()
            }
        }.disabled(vacances.travail != nil)
    }
}
#endif
