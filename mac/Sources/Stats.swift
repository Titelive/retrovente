#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI
import WebKit

// MARK: Données

/// Vues et favoris d'une annonce sur un site (« lbc » ou « ebay »), relevés sur « Mes annonces » ou Seller Hub.
struct StatsSite: Hashable {
    struct Jour: Hashable { let j: String; let v: Int?; let f: Int? }
    var vues: Int? = nil, favoris: Int? = nil, at = ""
    var hist: [Jour] = []
    init(_ d: [String: Any]) {
        vues = (d["vues"] as? NSNumber)?.intValue; favoris = (d["favoris"] as? NSNumber)?.intValue; at = d["at"] as? String ?? ""
        hist = (d["hist"] as? [[String: Any]] ?? []).map { Jour(j: $0["j"] as? String ?? "", v: ($0["v"] as? NSNumber)?.intValue, f: ($0["f"] as? NSNumber)?.intValue) }
    }
    var date: Date? { ISO8601DateFormatter.avecFractions.date(from: at) ?? ISO8601DateFormatter().date(from: at) }
    /// Gagnés en 7 jours, d'après le premier relevé de la semaine.
    var semaine: (vues: Int?, favoris: Int?)? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "UTC")
        let limite = f.string(from: Date().addingTimeInterval(-7 * 86400))
        guard let b = hist.first(where: { $0.j >= limite }), b.j != hist.last?.j else { return nil }
        return (vues.flatMap { v in b.v.map { v - $0 } }, favoris.flatMap { x in b.f.map { x - $0 } })
    }
}

extension ISO8601DateFormatter {
    static let avecFractions: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
}

extension Article {
    static func lireStats(_ d: [String: Any]) -> [String: StatsSite] {
        var r: [String: StatsSite] = [:]
        for (k, v) in d["stats"] as? [String: Any] ?? [:] { if let x = v as? [String: Any] { r[k] = StatsSite(x) } }
        return r
    }
    /// Vues et favoris de toutes les annonces de l'article (Le Bon Coin + eBay).
    var vuesTotal: Int? { let l = stats.values.compactMap(\.vues); return l.isEmpty ? nil : l.reduce(0, +) }
    var favorisTotal: Int? { let l = stats.values.compactMap(\.favoris); return l.isEmpty ? nil : l.reduce(0, +) }
}

// MARK: Relevé en arrière-plan

/// Ouvre « Mes annonces » du Bon Coin (et Seller Hub d'eBay quand un article y est lié) dans une vue web cachée,
/// sans rien montrer, et y lit les vues et favoris de chaque annonce (extension/stats.js, le même code que l'extension).
/// Il y lit aussi le titre, le prix et le lien de chaque annonce : RetroRevente aligne le prix demandé sur celui de l'annonce
/// en ligne et rattache à sa fiche une annonce encore sans lien (Paper Mario sans prix, lot sans vues…).
/// Toutes les heures au plus par site, ou à la demande (↻ de la liste, ⌘R, « Actualiser » dans la fiche). Une page de connexion ou de
/// vérification arrête le relevé sans rien demander : il reprendra au prochain passage.
@MainActor
final class ReleveStats: NSObject, ObservableObject, WKNavigationDelegate {
    weak var appli: Appli?
    @Published private(set) var enCours: String? = nil { didSet { majEnCours() } }   // site en cours de relevé
    @Published private(set) var connexion: Set<String> = []       // sites qui demandent de se connecter
    private var vue: WKWebView?
    private var file: [String] = []
    private var pages: [String] = []        // pages suivantes de « Mes annonces »
    private var lignes: [String: [String: Any]] = [:]
    private var vus: [String: String] = [:], enAttente: Set<String> = [], enPause: Set<String> = []   // annonces de « Mes annonces » (id → texte) et celles pas encore validées
    private var minuterie: Timer?, veille: Timer?
    private var essais = 0, precedent = -1, complet = false
    /// Relevé demandé à la main (↻, ⌘R) : un petit bandeau dit ce qui a été relu à la fin.
    private var manuel = false, bilan = (annonces: 0, liees: 0, prix: 0), bloque: String? = nil
    static let intervalle: TimeInterval = 3600
    private func majEnCours() { let v = enCours != nil || !file.isEmpty; if appli?.releveEnCours != v { appli?.releveEnCours = v } }
    static let adresses = ["lbc": "https://www.leboncoin.fr/compte/part/mes-annonces", "ebay": "https://www.ebay.fr/sh/lst/active"]

    private func derniere(_ s: String) -> Date { Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: "statsAt_" + s)) }
    private func marquer(_ s: String) { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "statsAt_" + s) }

    /// Le Bon Coin dès qu'un article est à vendre (une annonce sans lien y est retrouvée par son titre) ; eBay s'il y a une
    /// annonce eBay liée.
    private func sites(_ articles: [Article]) -> [String] {
        let actifs = articles.filter { ["en_vente", "reserve"].contains($0.statut) }
        let attente = !(appli?.enValidation.isEmpty ?? true)
        return (attente || !actifs.isEmpty ? ["lbc"] : []) + (actifs.contains { !$0.annonceEbay.isEmpty } ? ["ebay"] : [])
    }
    /// Après chaque chargement des fiches, et toutes les 15 minutes : relevé des sites dont le dernier date de plus de 2 h.
    func planifier(_ articles: [Article]) {
        guard ProcessInfo.processInfo.environment["RR_DEMO"] == nil else { return }
        if veille == nil {
            veille = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in
                Task { @MainActor in if let s = self, let a = s.appli { s.planifier(a.articles) } }
            }
        }
        // Une annonce liée sans aucun chiffre (lien ajouté depuis le dernier relevé) : relevé dès 10 minutes.
        let actifs = articles.filter { ["en_vente", "reserve"].contains($0.statut) }
        for s in sites(articles) {
            let manque = actifs.contains { (s == "lbc" ? !$0.annonce.isEmpty : !$0.annonceEbay.isEmpty) && $0.stats[s] == nil }
            let delai = manque || (s == "lbc" && !(appli?.enValidation.isEmpty ?? true)) ? 600 : ReleveStats.intervalle
            if Date().timeIntervalSince(derniere(s)) > delai && !file.contains(s) && enCours != s { file.append(s) }
        }
        suivant()
    }
    /// « Actualiser » : tous les sites, tout de suite. `manuel` : bandeau de bilan à la fin.
    func releverMaintenant(manuel m: Bool = false) {
        guard let a = appli, ProcessInfo.processInfo.environment["RR_DEMO"] == nil else { return }
        connexion = []
        if m && !manuel { manuel = true; bilan = (0, 0, 0); bloque = nil }
        for s in sites(a.articles) where !file.contains(s) && enCours != s { file.append(s) }
        majEnCours()
        if manuel && file.isEmpty && enCours == nil { manuel = false }
        suivant()
    }

    /// « Mes annonces » du Bon Coin seulement, tout de suite : une annonce qu'on vient de supprimer y est-elle encore ?
    func releverLbc() {
        guard ProcessInfo.processInfo.environment["RR_DEMO"] == nil, enCours != "lbc", !file.contains("lbc") else { return }
        file.insert("lbc", at: 0); suivant()
    }

    /// Plus rien à lire : la page du Bon Coin s'en va, au lieu de continuer à tourner derrière l'app (publicités, minuteries…).
    private func liberer() { vue?.navigationDelegate = nil; vue?.stopLoading(); vue?.removeFromSuperview(); vue = nil }
    private func suivant() {
        if enCours == nil, file.isEmpty { liberer() }
        guard enCours == nil, !file.isEmpty else { return }
        let s = file.removeFirst()
        guard let u = URL(string: ReleveStats.adresses[s] ?? "") else { return suivant() }
        enCours = s; lignes = [:]; vus = [:]; enAttente = []; enPause = []; pages = []; essais = 0; precedent = -1; complet = false
        if vue == nil {
            let conf = WKWebViewConfiguration()
            conf.websiteDataStore = .default()   // la même session Le Bon Coin / eBay que le reste de l'app
            conf.applicationNameForUserAgent = Fenetre.identiteSafari
            let uc = conf.userContentController
            uc.addUserScript(WKUserScript(source: Extension.texte("stats-page.js"), injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
            uc.addUserScript(WKUserScript(source: Extension.texte("stats.js"), injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Scripts.monde))
            let v = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 1000), configuration: conf)
            v.navigationDelegate = self
            v.uiDelegate = DelegueWebCrypto.partage
            vue = v
        }
        // Taille fixe : Le Bon Coin montre « Mes annonces » en grand (avec les vues et favoris), quelle que soit la fenêtre.
        if let v = vue, v.superview == nil { appli?.fenetre?.accueillirEnFond(v, taille: NSSize(width: 1440, height: 1000)) }
        vue?.load(URLRequest(url: u))
        minuterie?.invalidate()
        minuterie = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in Task { @MainActor in self?.fin() } }
    }

    func webView(_ v: WKWebView, didFinish n: WKNavigation!) {
        guard let s = enCours else { return }
        let u = v.url, hote = u?.host?.lowercased() ?? "", chemin = u?.path.lowercased() ?? ""
        // Connexion demandée : rien à lire, on le signale dans la fiche et on reprendra plus tard.
        if hote.hasPrefix("auth.") || hote.hasPrefix("signin.") || chemin.contains("login") || chemin.contains("signin") {
            connexion.insert(s); bloque = "Connecte-toi à \(StatsTexte.noms[s] ?? s) dans l'app pour relire tes annonces."
            NSLog("RetroRevente : vues et favoris %@ → connexion demandée", s); fin(); return
        }
        lire()
    }
    func webView(_ v: WKWebView, didFail n: WKNavigation!, withError e: Error) { fin() }
    func webView(_ v: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { fin() }

    /// Lit la page toutes les 2 s (elle se dessine et charge ses annonces petit à petit) jusqu'à ce que le compte ne bouge plus.
    private func lire() {
        guard let v = vue, enCours != nil else { return }
        let js = """
        (function () {
          if (document.querySelector("iframe[src*='captcha-delivery'], iframe[src*='datadome'], iframe[src*='hcaptcha'], iframe[src*='recaptcha']")) return JSON.stringify({ verification: true });
          window.scrollTo(0, document.body ? document.body.scrollHeight : 0);
          var r = typeof RR_STATS !== "undefined" ? RR_STATS.tout() : { site: "", annonces: [] };
          var s = [].find.call(document.querySelectorAll("a[rel=next], a[aria-label], a[title]"), function (a) { return a.rel === "next" || /page suivante|suivant/i.test((a.getAttribute("aria-label") || "") + " " + (a.title || "")); });
          // Annonces de la page : en ligne, ou encore en attente de validation par Le Bon Coin (texte de leur carte).
          var enLigne = {}, attente = [], pause = {};
          var plat = function (s) { return String(s || "").normalize("NFD").replace(/[\\u0300-\\u036f]/g, "").replace(/\\s+/g, " ").toLowerCase(); };
          // Le plus grand bloc autour du lien qui ne parle que de cette annonce : « Annonce mise en pause » y est écrit.
          var seule = function (a, id) {
            var c = a;
            for (var p = a.parentElement, k = 0; p && p !== document.body && k < 12; p = p.parentElement, k++) {
              if ([].some.call(p.querySelectorAll("a[href*='/ad/']"), function (x) { var y = /\\/(\\d{6,15})(?:[/?#]|$)/.exec(x.getAttribute("href") || ""); return y && y[1] !== id; })) break;
              c = p;
            }
            return c;
          };
          [].forEach.call(document.querySelectorAll("a[href*='/ad/']"), function (a) {
            var m = /\\/(\\d{6,15})(?:[/?#]|$)/.exec(a.getAttribute("href") || ""); if (!m) return;
            var c = a; for (var k = 0; k < 6 && c.parentElement; k++) { var p = c.parentElement; if ((p.innerText || "").length > 700 || p.querySelectorAll("a[href*='/ad/']").length > 3) break; c = p; }
            var t = (c.innerText || a.innerText || "").replace(/\\s+/g, " ").trim();
            if (/en attente|en cours de (validation|mod[ée]ration|v[ée]rification)|validation en cours|pas encore (en ligne|visible)|sera (bient[ôo]t )?(en ligne|visible)/i.test(t)) attente.push(m[1]);
            if (/annonce mise en pause|reactiver l.annonce/.test(plat(seule(a, m[1]).innerText))) pause[m[1]] = 1;
            enLigne[m[1]] = ((enLigne[m[1]] || "") + " " + t).slice(0, 400);
          });
          r.enLigne = enLigne; r.attente = attente; r.pause = Object.keys(pause);
          r.suivante = s && s.href && s.href.indexOf(location.origin) === 0 ? s.href : "";
          return JSON.stringify(r);
        })()
        """
        v.evaluateJavaScript(js, in: nil, in: Scripts.monde) { [weak self] r in
            Task { @MainActor in
                guard let self = self, self.enCours != nil else { return }
                guard case .success(let x) = r, let t = x as? String, let d = t.data(using: .utf8),
                      let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return self.encore() }
                if o["verification"] as? Bool == true {
                    self.bloque = "\(StatsTexte.noms[self.enCours ?? ""] ?? "Le site") demande une vérification : ouvre « Mes annonces » dans l'app, puis réessaie."
                    NSLog("RetroRevente : vues et favoris → vérification anti-robot"); return self.fin()
                }
                for l in o["annonces"] as? [[String: Any]] ?? [] { if let id = l["id"] as? String { self.lignes[id] = l } }
                if self.enCours == "lbc" {
                    for (k, v) in o["enLigne"] as? [String: String] ?? [:] { self.vus[k] = v }
                    self.enAttente.formUnion(o["attente"] as? [String] ?? [])
                    self.enPause.formUnion(o["pause"] as? [String] ?? [])
                }
                let n = self.lignes.count
                if n > 0 && n == self.precedent {
                    if let p = o["suivante"] as? String, !p.isEmpty, self.pages.count < 5, !self.pages.contains(p), let u = URL(string: p) {
                        self.pages.append(p); self.precedent = -1; self.essais = 0; self.vue?.load(URLRequest(url: u)); return
                    }
                    self.complet = self.pages.count < 5 || (o["suivante"] as? String ?? "").isEmpty
                    return self.fin()
                }
                self.precedent = n
                self.encore()
            }
        }
    }
    private func encore() {
        essais += 1
        if essais > 12 { return fin() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.lire() }
    }

    /// Envoi des lignes lues, puis fiches rechargées (cartes et fiche à jour).
    private func fin() {
        minuterie?.invalidate(); minuterie = nil
        guard let s = enCours else { return }
        let l = Array(lignes.values)
        if s == "lbc", !vus.isEmpty {
            appli?.validerAnnonces(enLigne: vus, attente: enAttente)
            appli?.pausesRelues(Set(vus.keys), pause: enPause)
            appli?.annoncesRelues(Set(vus.keys), complet: complet)
        }
        enCours = nil; lignes = [:]; vus = [:]; enAttente = []
        vue?.stopLoading()
        marquer(s)
        NSLog("RetroRevente : vues et favoris %@ → %d annonce(s) lue(s)", s, l.count)
        Task { @MainActor in
            if !l.isEmpty {
                connexion.remove(s)
                bilan.annonces += l.count
                if let r = try? await API.json("POST", "/api/stats", ["site": s, "annonces": l]) {
                    let liees = r["liees"] as? [[String: Any]] ?? [], prix = r["prix"] as? [[String: Any]] ?? []
                    bilan.liees += liees.count; bilan.prix += prix.count
                    for x in liees { appli?.noter("Annonce retrouvée", "« \(x["titre"] as? String ?? "") » est maintenant liée à son annonce \(StatsTexte.noms[s] ?? s).", symbole: "link", cible: .article, article: x["id"] as? String) }
                    for x in prix {
                        let apres = (x["apres"] as? NSNumber)?.doubleValue, avant = (x["avant"] as? NSNumber)?.doubleValue
                        appli?.noter("Prix mis à jour", "« \(x["titre"] as? String ?? "") » : \(Libelles.prix(apres))" + (avant != nil ? " (avant \(Libelles.prix(avant)))" : "") + ", comme sur \(StatsTexte.noms[s] ?? s).", symbole: "eurosign.circle", cible: .article, article: x["id"] as? String)
                    }
                    await appli?.recharger()
                }
            }
            if file.isEmpty && manuel { manuel = false; appli?.message = resume() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.suivant() }
        }
    }
}

extension ReleveStats {
    /// Bilan du relevé demandé à la main, pour le petit bandeau.
    fileprivate func resume() -> String {
        if bilan.annonces == 0 { return bloque ?? "Annonces relues : rien de nouveau." }
        var t = "Annonces relues : \(bilan.annonces) annonce\(bilan.annonces > 1 ? "s" : ""), vues et favoris à jour"
        if bilan.liees > 0 { t += ", \(bilan.liees) retrouvée\(bilan.liees > 1 ? "s" : "")" }
        if bilan.prix > 0 { t += ", \(bilan.prix) prix mis à jour" }
        return t
    }
}

// MARK: Affichage

enum StatsTexte {
    static func nombre(_ n: Int) -> String { n >= 10000 ? String(format: "%.1f k", Double(n) / 1000).replacingOccurrences(of: ".", with: ",") : n.formatted() }
    static func depuis(_ d: Date?) -> String {
        guard let d = d else { return "" }
        let m = Int(Date().timeIntervalSince(d) / 60)
        return m < 2 ? "à l'instant" : m < 60 ? "il y a \(m) min" : m < 48 * 60 ? "il y a \(m / 60) h" : "il y a \(m / 1440) jours"
    }
    static let noms = ["lbc": "Le Bon Coin", "ebay": "eBay"]
}

/// Ligne « 👁 128  ♥ 7 » d'une carte : le total des sites, le détail en bulle d'aide.
struct StatsCarte: View {
    let article: Article
    var body: some View {
        if !article.vendu, article.vuesTotal != nil || article.favorisTotal != nil {
            HStack(spacing: 10) {
                if let v = article.vuesTotal { Label(StatsTexte.nombre(v), systemImage: "eye") }
                if let f = article.favorisTotal { Label(StatsTexte.nombre(f), systemImage: "heart") }
            }
            .labelStyle(StatsLabel())
            .font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(Color.rrDoux)
            .help(aide)
        }
    }
    private var aide: String {
        ["lbc", "ebay"].compactMap { s -> String? in
            guard let x = article.stats[s] else { return nil }
            return "\(StatsTexte.noms[s] ?? s) : \(x.vues.map { "\($0) vues" } ?? "vues ?"), \(x.favoris.map { "\($0) favoris" } ?? "favoris ?") (\(StatsTexte.depuis(x.date)))"
        }.joined(separator: "\n")
    }
}
struct StatsLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 3) { configuration.icon.font(.system(size: 10, weight: .bold)); configuration.title } }
}

/// « Actualiser » de la carte « Où c'est en vente » : relit vues, favoris et observateurs sur les deux sites.
struct BoutonReleve: View {
    @ObservedObject var releve: ReleveStats
    var body: some View {
        HStack(spacing: 6) {
            if releve.enCours != nil { ProgressView().controlSize(.small) }
            Button { releve.releverMaintenant(manuel: true) } label: { Label("Actualiser", systemImage: "arrow.clockwise") }
                .auClavier().buttonStyle(.borderless).foregroundStyle(Color.rrDoux).disabled(releve.enCours != nil)
                .help("Relit les vues, favoris et observateurs sur Le Bon Coin et eBay, en arrière-plan")
        }
    }
}

/// Audience d'une annonce dans sa tuile (« Où c'est en vente ») : vues et favoris (observateurs sur eBay),
/// ce qui a bougé cette semaine, et quand c'était relevé.
struct AudienceSite: View {
    @ObservedObject var releve: ReleveStats
    let article: Article
    let site: String
    var body: some View {
        // Une ligne si la place le permet, sinon le relevé passe dessous (jamais de chiffres coupés lettre par lettre).
        ViewThatFits(in: .horizontal) { ligne(large: true); ligne(large: false); ligne(large: false, empile: true) }
    }
    @ViewBuilder private func ligne(large: Bool, empile: Bool = false) -> some View {
        let favori = site == "ebay" ? "observateur" : "favori"
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            if let x = article.stats[site], empile {
                // Écran étroit (iPhone) : vues et favoris l'un sous l'autre.
                VStack(alignment: .leading, spacing: 4) {
                    chiffre(x.vues, "vue", "eye", x.semaine?.vues).fixedSize()
                    chiffre(x.favoris, favori, "heart", x.semaine?.favoris).fixedSize()
                }
            } else if let x = article.stats[site] {
                chiffre(x.vues, "vue", "eye", x.semaine?.vues).fixedSize()
                chiffre(x.favoris, favori, "heart", x.semaine?.favoris).fixedSize()
                if large {
                    Spacer(minLength: 0)
                    Text("Relevé " + StatsTexte.depuis(x.date)).font(.caption).foregroundStyle(Color.rrDoux).fixedSize()
                }
            } else if releve.connexion.contains(site) {
                Text("**Connecte-toi à \(StatsTexte.noms[site] ?? site)** dans l'app pour relever les vues.").explication()
            } else {
                Text(releve.enCours == site ? LocalizedStringKey("Relevé des vues en cours…") : "Vues **pas encore relevées**.").explication()
            }
        }
    }
    @ViewBuilder private func chiffre(_ n: Int?, _ mot: String, _ icone: String, _ gain: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: icone).font(.system(size: 12, weight: .bold)).foregroundStyle(Color.rrDoux)
            Text(n.map { StatsTexte.nombre($0) } ?? "—").font(.title3.weight(.bold).monospacedDigit())
            Text(mot + ((n ?? 0) > 1 ? "s" : "")).font(.callout).foregroundStyle(Color.rrDoux)
            if let g = gain, g > 0 { Text("+\(StatsTexte.nombre(g)) en 7 j").font(.caption.weight(.bold)).foregroundStyle(Libelles.couleursStatut("en_vente").texte) }
        }
    }
}

// Captures (RR_DEMO) : dates relatives à aujourd'hui pour les stats d'exemple.
func demoIl(_ heures: Double) -> String { ISO8601DateFormatter.avecFractions.string(from: Date().addingTimeInterval(-heures * 3600)) }
func demoJour(_ jours: Double) -> String { String(ISO8601DateFormatter().string(from: Date().addingTimeInterval(-jours * 86400)).prefix(10)) }
