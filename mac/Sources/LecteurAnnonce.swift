#if os(macOS)
import AppKit
#else
import UIKit
#endif
import WebKit

/// Ce que montre l'annonce d'un autre vendeur.
struct AnnonceLue { var titre = "", texte = "", prix: Double? = nil, photo: URL? = nil }

enum EchecLecture: Error { case disparue, verification, illisible }

/// Lit une annonce Le Bon Coin ou eBay dans une page cachée (« Je l'achète ou pas ? »), avec la session de l'app.
/// Une seule page, à la demande : rien n'est cliqué, rien n'est envoyé au vendeur.
@MainActor
final class LecteurAnnonce {
    private var vue: WKWebView?

    func lire(_ url: URL, dans fenetre: Fenetre?) async throws -> AnnonceLue {
        fermer()
        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .default()
        conf.applicationNameForUserAgent = Fenetre.identiteSafari
        let v = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 900), configuration: conf)
        v.uiDelegate = DelegueWebCrypto.partage
        vue = v
        defer { if vue === v { fermer() } }
        fenetre?.accueillirEnFond(v, taille: NSSize(width: 1440, height: 1000))
        v.load(URLRequest(url: url))
        var lue: AnnonceLue? = nil, dernier = "", disparue = 0, complet = 0
        for _ in 0..<25 {
            try await Task.sleep(nanoseconds: 1_000_000_000)
            guard let d = await LecteurAnnonce.evaluer(v) else { continue }
            dernier = d["etat"] as? String ?? ""
            // « Plus en ligne » vu deux fois de suite : la page peut s'afficher en plusieurs temps.
            disparue = dernier == "disparue" ? disparue + 1 : 0
            if disparue >= 2 { throw EchecLecture.disparue }
            guard dernier == "lue", let t = d["titre"] as? String, !t.isEmpty else { continue }
            var a = AnnonceLue(titre: t, texte: d["texte"] as? String ?? "", prix: (d["prix"] as? NSNumber)?.doubleValue)
            if let p = d["photo"] as? String, let u = URL(string: p), u.scheme == "https" { a.photo = u }
            lue = a; complet += 1
            // Titre, prix et photo : c'est complet. Sinon, trois secondes de plus pour ce qui manque.
            if (a.prix != nil && a.photo != nil && !a.texte.isEmpty) || complet >= 4 { return a }
        }
        if let a = lue { return a }
        throw dernier == "verification" ? EchecLecture.verification : EchecLecture.illisible
    }
    func fermer() { vue?.stopLoading(); vue?.removeFromSuperview(); vue = nil }

    private static func evaluer(_ v: WKWebView) async -> [String: Any]? {
        let texte: String? = await withCheckedContinuation { c in
            v.evaluateJavaScript(js) { r, _ in c.resume(returning: r as? String) }
        }
        guard let d = texte?.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    /// Rend toujours du texte JSON : { etat: lue | disparue | verification | attente, titre, texte, prix, photo }.
    static let js = #"""
    (function () {
      function net(t) { return String(t || "").replace(/[ \t\u00a0\u202f]+/g, " ").trim(); }
      function euros(t) {
        var m = /(\d[\d\s.\u00a0\u202f]*(?:,\d{1,2})?)\s*(?:€|EUR)|(?:€|EUR)\s*(\d[\d\s.\u00a0\u202f]*(?:,\d{1,2})?)/.exec(String(t || ""));
        if (!m) return null;
        var n = parseFloat((m[1] || m[2]).replace(/[\s.\u00a0\u202f]/g, "").replace(",", "."));
        return isFinite(n) ? n : null;
      }
      function un(s) { return document.querySelector(s); }
      function lire(s) { var e = un(s); return e ? net(e.innerText || e.textContent) : ""; }
      function meta(p) { var e = un("meta[property='" + p + "']"); return e ? e.getAttribute("content") || "" : ""; }
      function produit() {
        var l = document.querySelectorAll("script[type='application/ld+json']");
        for (var i = 0; i < l.length; i++) {
          try {
            var j = JSON.parse(l[i].textContent), t = [].concat(j["@graph"] || j);
            for (var k = 0; k < t.length; k++) if (t[k] && /Product/.test(String(t[k]["@type"]))) return t[k];
          } catch (e) {}
        }
        return null;
      }
      var hote = location.hostname, chemin = location.pathname, r = { etat: "attente", titre: "", texte: "", prix: null, photo: "" };
      if (un("iframe[src*='captcha-delivery'], iframe[src*='datadome'], #captcha_form") || /\/splashui\/|\/captcha/.test(chemin)) { r.etat = "verification"; return JSON.stringify(r); }
      var id = (/(\d{6,})/.exec(chemin) || [])[1] || "";
      var tete = net(document.body && document.body.innerText).slice(0, 3000).normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
      var lbc = /(^|\.)leboncoin\.fr$/.test(hote);
      if (lbc) {
        // Les données de la page, si elles parlent bien de cette annonce ; sinon ce qui est affiché.
        var a = null;
        try { a = JSON.parse(un("#__NEXT_DATA__").textContent).props.pageProps.ad; } catch (e) {}
        if (a && String(a.list_id) === id && a.subject) {
          r.titre = net(a.subject); r.texte = String(a.body || "");
          r.prix = typeof a.price_cents === "number" ? a.price_cents / 100 : Array.isArray(a.price) && typeof a.price[0] === "number" ? a.price[0] : null;
          var im = a.images || {}; r.photo = [].concat(im.urls_large || [], im.urls || [])[0] || "";
        }
        r.titre = r.titre || lire("[data-qa-id='adview_title'] h1") || lire("h1[data-qa-id='adview_title']") || lire("[data-qa-id='adview_title']");
        if (r.prix == null) r.prix = euros(lire("[data-qa-id='adview_price']"));
        r.texte = r.texte || lire("[data-qa-id='adview_description_container']");
      } else {
        var p = produit() || {}, o = [].concat(p.offers || [])[0] || {};
        r.titre = lire("h1.x-item-title__mainTitle") || lire("h1") || net(p.name);
        r.prix = euros(lire(".x-price-approx__price")) || euros(lire(".x-price-primary"));
        if (r.prix == null && o.priceCurrency === "EUR" && isFinite(parseFloat(o.price))) r.prix = parseFloat(o.price);
        // La description du vendeur est dans un cadre à part : les caractéristiques de l'objet suffisent pour la cote.
        r.texte = lire("#viTabs_0_is") || lire("[data-testid='x-about-this-item']") || net(p.description);
        r.photo = String([].concat(p.image || [])[0] || "");
      }
      r.photo = r.photo || meta("og:image");
      r.titre = r.titre.slice(0, 200); r.texte = r.texte.slice(0, 4000);
      if (/cette annonce est desactivee|cette annonce a expire|annonce n.est plus (disponible|en ligne)|annonce introuvable|page introuvable|cette annonce n.existe|objet (n.est plus|a ete retire)/.test(tete) && !(lbc && r.prix != null)) r.etat = "disparue";
      else if (r.titre && id) r.etat = "lue";
      return JSON.stringify(r);
    })()
    """#
}
