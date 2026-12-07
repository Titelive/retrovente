// Vues et favoris (et numéros de suivi des colis, voir suivi.js) : écoute, dans la page elle-même (« monde principal »), les réponses JSON que Le Bon Coin et eBay
// chargent pour afficher « Mes annonces » ou Seller Hub, et y repère pour chaque annonce son nombre de vues et de
// favoris. Rien n'est envoyé nulle part : les lignes trouvées sont passées à stats.js par un message de la fenêtre.
// Ne lit que les réponses que la page reçoit déjà ; ne fait aucune requête.
(function () {
  if (window.__rrStatsPage) return;
  window.__rrStatsPage = true;

  var ID = /^(list_?id|listing_?id|ad_?id|item_?id|id)$/i;
  var VUES = /^(views?|nb_?views|views?_?count|count_?views|page_?views|visits?|visit_?count|nb_?visits|vues|nb_?vues|impressions_?detail)$/i;
  var FAV = /^(favou?rites?|nb_?favou?rites?|favou?rites?_?count|saved|saved_?count|saves|bookmarks?|bookmark_?count|watchers?|watch_?count|watchers?_?count|favoris|nb_?favoris|likes?)$/i;
  var nombre = function (v) { var n = typeof v === "string" ? Number(v.replace(/[\s ]/g, "")) : v; return typeof n === "number" && isFinite(n) && n >= 0 ? Math.round(n) : null; };

  // Compteurs d'un objet : clés directes, sous-objets « stats »/« counters », ou listes [{ name|key|type, value|count }].
  function compteurs(o, prof, r) {
    if (!o || typeof o !== "object" || prof > 3) return r;
    if (Array.isArray(o)) {
      o.forEach(function (x) {
        if (!x || typeof x !== "object") return;
        var k = x.name || x.key || x.type || x.label, v = x.value != null ? x.value : x.count != null ? x.count : x.total;
        if (typeof k === "string" && nombre(v) != null) { if (VUES.test(k) && r.vues == null) r.vues = nombre(v); else if (FAV.test(k) && r.favoris == null) r.favoris = nombre(v); }
        else if (prof < 3) compteurs(x, prof + 1, r);
      });
      return r;
    }
    Object.keys(o).forEach(function (k) {
      var v = o[k];
      if (v && typeof v === "object") { if (prof < 3 && !ID.test(k)) compteurs(v, prof + 1, r); return; }
      if (VUES.test(k) && r.vues == null && nombre(v) != null) r.vues = nombre(v);
      else if (FAV.test(k) && r.favoris == null && nombre(v) != null) r.favoris = nombre(v);
    });
    return r;
  }
  function idDe(o) {
    for (var k in o) if (ID.test(k) && /^\d{6,15}$/.test(String(o[k]))) return String(o[k]);
    var u = o.url || o.link || o.href || o.itemUrl || o.viewItemURL;
    var m = typeof u === "string" && /\/(?:ad\/[a-z_]+|itm\/(?:[^/?#]+\/)?)(\d{6,15})/.exec(u);
    return m ? m[1] : "";
  }
  // Prix et lien de l'annonce dans la réponse (Le Bon Coin : price: [45] ou price_cents ; eBay : price.value).
  function prixDe(o) {
    var p = o.price != null ? o.price : o.prix;
    if (Array.isArray(p)) p = p[0];
    if (p && typeof p === "object") p = p.value != null ? p.value : p.amount;
    var n = nombre(p); if (n == null && nombre(o.price_cents) != null) n = Math.round(nombre(o.price_cents) / 100);
    return n != null && n > 0 ? n : null;
  }
  function urlDe(o) { var u = o.url || o.link || o.itemUrl || o.viewItemURL; return typeof u === "string" && /^https:\/\/www\.(leboncoin\.fr\/ad\/|ebay\.fr\/itm\/)/.test(u) ? u : ""; }
  // Parcourt la réponse : chaque objet qui porte un identifiant d'annonce et au moins un compteur donne une ligne.
  function parcourir(o, l, prof) {
    if (!o || typeof o !== "object" || prof > 12 || l.length > 500) return;
    if (Array.isArray(o)) { o.forEach(function (x) { parcourir(x, l, prof + 1); }); return; }
    var id = idDe(o);
    if (id) {
      var c = compteurs(o, 0, {});
      if (c.vues != null || c.favoris != null) { l.push({ id: id, vues: c.vues != null ? c.vues : null, favoris: c.favoris != null ? c.favoris : null, prix: prixDe(o), titre: typeof (o.subject || o.title) === "string" ? (o.subject || o.title) : "", url: urlDe(o) }); return; }
    }
    for (var k in o) if (o[k] && typeof o[k] === "object") parcourir(o[k], l, prof + 1);
  }
  window.__rrStatsJSON = function (j) { var l = []; parcourir(j, l, 0); return l; };

  /* Numéros de suivi des colis (transactions Le Bon Coin, commandes eBay) : chaque numéro va avec l'annonce du plus
     petit bloc de la réponse qui contient les deux, et jamais avec un bloc qui porte un autre numéro. Lu par suivi.js. */
  var SUIVI = /^(tracking_?(number|id|code|no|numbers)?|shipment_?tracking_?numbers?|parcel_?(number|id|code)|shipping_?(number|tracking_?number)|numero_?(de_?)?suivi)$/i;
  var TRANSP = /^(carrier|carrier_?(name|code|label)|shipping_?carrier(_?code)?|transporteur|provider_?(name|label)?|delivery_?(mode|provider|carrier)(_?(name|label))?|shipping_?(provider|service|method)(_?name)?)$/i;
  var ID_ANNONCE = /^(list_?id|listing_?id|ad_?id|item_?id|legacy_?item_?id)$/i, PARENT_ANNONCE = /^(ad|ads|item|items|listing|listings|annonce|line_?items?)$/i;
  function numeroSuivi(v) {
    if (v && typeof v === "object" && !Array.isArray(v)) v = v.number || v.value || v.trackingNumber || v.tracking_number || "";
    var n = String(typeof v === "string" || typeof v === "number" ? v : "").toUpperCase().replace(/[^A-Z0-9]/g, "");
    return n.length >= 8 && n.length <= 34 && /\d/.test(n) ? n : "";
  }
  function idAnnonceDe(o, cleParent) {
    for (var k in o) if ((ID_ANNONCE.test(k) || (k === "id" && PARENT_ANNONCE.test(cleParent || ""))) && /^\d{6,15}$/.test(String(o[k]))) return String(o[k]);
    var u = o.url || o.link || o.href || o.itemUrl || o.viewItemURL;
    var m = typeof u === "string" && /\/(?:ad\/[a-z_]+|itm\/(?:[^/?#]+\/)?)(\d{6,15})/.exec(u);
    return m ? m[1] : "";
  }
  // Renvoie { n: { numéro: transporteur }, ids: [] } du bloc ; émet dans « l » les paires trouvées.
  function blocSuivi(o, cle, l, prof) {
    var r = { n: {}, ids: [] };
    if (!o || typeof o !== "object" || prof > 14 || l.length > 100) return r;
    var ajouter = function (x) { Object.keys(x.n).forEach(function (k) { if (!(k in r.n) || !r.n[k]) r.n[k] = x.n[k]; }); x.ids.forEach(function (i) { if (r.ids.indexOf(i) < 0) r.ids.push(i); }); };
    if (Array.isArray(o)) { o.forEach(function (x) { ajouter(blocSuivi(x, cle, l, prof + 1)); }); return r; }
    var id = idAnnonceDe(o, cle); if (id) r.ids.push(id);
    var tr = "";
    for (var k in o) { if (TRANSP.test(k) && typeof o[k] === "string" && o[k].length < 60) tr = o[k]; else if (TRANSP.test(k) && o[k] && typeof o[k] === "object" && typeof (o[k].name || o[k].label) === "string") tr = o[k].name || o[k].label; }
    for (var k2 in o) {
      var v = o[k2];
      if (SUIVI.test(k2) && v && typeof v === "object" && !Array.isArray(v)) { ajouter(blocSuivi(v, k2, l, prof + 1)); var n0 = numeroSuivi(v); if (n0 && !(n0 in r.n)) r.n[n0] = tr; continue; }
      if (SUIVI.test(k2)) { [].concat(v).forEach(function (x) { var n = numeroSuivi(x); if (n) r.n[n] = tr; }); continue; }
      if (v && typeof v === "object") ajouter(blocSuivi(v, k2, l, prof + 1));
    }
    var nums = Object.keys(r.n);
    if (nums.length === 1 && r.ids.length && r.ids.length <= 6) {
      r.ids.forEach(function (i) { l.push({ id: i, numero: nums[0], transporteur: r.n[nums[0]] || tr || "" }); });
      r.n = {}; r.ids = [];      // déjà attribué : le bloc parent ne s'en sert plus
    }
    return r;
  }
  window.__rrSuiviJSON = function (j) { var l = []; blocSuivi(j, "", l, 0); return l; };
  function publier(texte, url) {
    if (!texte || texte.length > 5e6 || !/^[\s]*[\[{]/.test(texte)) return;
    try { publierJSON(JSON.parse(texte), url); } catch (e) {}
  }
  function publierJSON(j, url) {
    try { var l = window.__rrStatsJSON(j); if (l.length) window.postMessage({ source: "rr-stats", url: String(url || "").slice(0, 200), lignes: l }, location.origin); } catch (e) {}
    try { var c = window.__rrSuiviJSON(j); if (c.length) window.postMessage({ source: "rr-suivi", url: String(url || "").slice(0, 200), colis: c }, location.origin); } catch (e) {}
  }
  var interessant = function (u) { return /leboncoin\.fr|ebay\.|\/api\/|graphql|dashboard|listing|seller|sh\/|ord|transaction|purchase|shipping|tracking/i.test(String(u || "")); };

  var f0 = window.fetch;
  if (f0) window.fetch = function (r, o) {
    var p = f0.apply(this, arguments);
    try {
      var u = typeof r === "string" ? r : r && r.url;
      if (interessant(u)) p.then(function (rep) { try { if (/json/.test(rep.headers.get("content-type") || "")) rep.clone().text().then(function (t) { publier(t, u); }, function () {}); } catch (e) {} }, function () {});
    } catch (e) {}
    return p;
  };
  var X = window.XMLHttpRequest && window.XMLHttpRequest.prototype;
  if (X) {
    var ouvrir = X.open, envoyer = X.send;
    X.open = function (m, u) { this.__rrUrl = u; return ouvrir.apply(this, arguments); };
    X.send = function () {
      var x = this;
      if (interessant(x.__rrUrl)) x.addEventListener("load", function () { try { if (!x.responseType || x.responseType === "text") publier(x.responseText, x.__rrUrl); else if (x.responseType === "json") publierJSON(x.response, x.__rrUrl); } catch (e) {} });
      return envoyer.apply(this, arguments);
    };
  }
  // Données déjà dans la page (rendu serveur : __NEXT_DATA__, état initial).
  function initiales() {
    [].forEach.call(document.querySelectorAll("script#__NEXT_DATA__, script[type='application/json']"), function (s) { publier(s.textContent, "page"); });
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", initiales); else initiales();
})();
