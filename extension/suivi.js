// Numéro de suivi des colis envoyés, repris tout seul sur Le Bon Coin et eBay.
// Quand la personne ouvre une page qui affiche le numéro de suivi d'une de ses ventes (Le Bon Coin : transactions,
// détail d'une vente, conversation avec l'acheteur ; eBay : Seller Hub › Commandes, détail d'une commande), on repère
// chaque numéro et l'annonce à laquelle il appartient (lien /ad/… ou /itm/… dans le même bloc). Deux sources, réunies :
//   - le texte affiché (« Numéro de suivi : 6A12345678901 », lien vers la page de suivi du transporteur) ;
//   - les réponses JSON que la page reçoit (stats-page.js, monde principal, message « rr-suivi »).
// Les colis { id, numero, transporteur } partent vers RetroRevente, qui range le numéro dans la vente dont le lien
// correspond et la passe en « Envoyé ». Rien n'est envoyé à Le Bon Coin ni à eBay, aucune requête n'est faite.
var RR_SUIVI = (typeof RR_SUIVI !== "undefined" && RR_SUIVI) || (function () {
  var norm = function (s) { return String(s || "").normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[\s  ]+/g, " ").trim().toLowerCase(); };
  function site(loc) {
    var h = (loc || location).hostname;
    if (/(^|\.)leboncoin\.fr$/.test(h)) return "lbc";
    if (/(^|\.)ebay\.fr$/.test(h)) return "ebay";
    return "";
  }
  /** Numéro nettoyé (lettres et chiffres en majuscules), ou "" s'il n'a pas l'air d'un numéro de suivi. */
  function numero(v) {
    var n = String(v || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
    if (n.length < 8 || n.length > 34 || !/\d/.test(n)) return "";
    if (/^\d+$/.test(n) && /^(19|20)\d{6}$/.test(n)) return "";      // une date 20261207, pas un colis
    if (/^0+$/.test(n) || /^(\d)\1+$/.test(n)) return "";            // 00000000, 11111111 : un exemple, pas un colis
    return n;
  }
  // Transporteur cité près du numéro (le serveur le traduit en identifiant).
  var TRANSPORTEURS = /colissimo|mondial\s?relay|relais\s?colis|chronopost|shop\s?2\s?shop|lettre suivie|la\s?poste|\bdpd\b|\bups\b|\bgls\b|vinted go|happy[- ]?post|inpost|colis prive|dhl|fedex/i;
  function transporteurDe(t) { var m = TRANSPORTEURS.exec(norm(t)); return m ? m[0] : ""; }
  // Liens de suivi : [motif d'adresse, paramètre ou motif qui porte le numéro, transporteur].
  var LIENS = [
    [/laposte\.fr\/outils\/suivre-vos-envois|laposte\.fr\/suivi/i, "code", "la poste"],
    [/colissimo\.fr/i, "parcelnumber", "colissimo"],
    [/mondialrelay\.(fr|com)/i, "NumeroExpedition", "mondial relay"],
    [/chronopost\.fr/i, "listeNumerosLT", "chronopost"],
    [/relaiscolis\.com/i, "valeur", "relais colis"],
    [/trace\.dpd\.fr\/fr\/trace\/([A-Z0-9]+)/i, null, "dpd"],
    [/ups\.com\/track/i, "tracknum", "ups"],
    [/gls-group\.(com|eu)/i, "match", "gls"],
    [/ebay\.fr\/(ship\/trk|vod|mesh\/ord)/i, ["tId", "trackingNumber", "itemtrackingnumber"], ""],
  ];
  function numeroDuLien(href) {
    var u; try { u = new URL(href, location.href); } catch (e) { return null; }
    for (var i = 0; i < LIENS.length; i++) {
      var l = LIENS[i], m = l[0].exec(u.href); if (!m) continue;
      var v = "";
      if (l[1] === null) v = m[1];
      else [].concat(l[1]).some(function (k) { u.searchParams.forEach(function (x, cle) { if (!v && cle.toLowerCase() === k.toLowerCase()) v = x; }); return !!v; });
      var n = numero(String(v || "").split(/[,;]/)[0]);
      if (n) return { numero: n, transporteur: l[2] };
    }
    return null;
  }
  // « Numéro de suivi : 6A 123 456 789 01 », « N° de suivi », « Suivi du colis », « Tracking number »… (la valeur peut être à la ligne)
  var LIBELLE = /(?:num[ée]ro de suivi|n[°o]\.?\s*de suivi|num[ée]ro de colis|n[°o]\.?\s*de colis|suivi du colis|num[ée]ro d.exp[ée]dition|code de suivi|tracking(?: number| n[°o])?|suivi)\s*(?:\([^)]{0,30}\))?\s*:?\s*\n?\s*([A-Z0-9][A-Z0-9 \-]{6,40}[A-Z0-9])/gi;
  function numerosDuTexte(t) {
    var l = [], m; LIBELLE.lastIndex = 0;
    while ((m = LIBELLE.exec(String(t || "")))) {
      // « 6A 123 456 789 01 Colissimo » : on s'arrête au premier mot qui n'est pas un morceau du numéro
      var brut = m[1].split(/\s+/).reduce(function (a, x) { return a.fin || (a.v && /^[A-Z]{3,}$/i.test(x) && !/\d/.test(x)) ? (a.fin = true, a) : (a.v += x, a); }, { v: "", fin: false }).v;
      var n = numero(brut); if (n && l.indexOf(n) < 0) l.push(n);
    }
    return l;
  }
  function idLien(href, s) {
    var h = String(href || "");
    var m = s === "ebay" ? /\/itm\/(?:[^/?#]+\/)?(\d{9,15})(?:[/?#]|$)/.exec(h) || /[?&](?:item|itemid)=(\d{9,15})\b/i.exec(h) : /\/ad\/[a-z_]+\/(\d{6,15})(?:[/?#]|$)/.exec(h);
    return m ? m[1] : "";
  }
  var SEL = { lbc: "a[href*='/ad/']", ebay: "a[href*='/itm/'], a[href*='item='], a[href*='itemid=']" };
  function idsDans(x, s) {
    var l = [];
    [].forEach.call(x.querySelectorAll ? x.querySelectorAll(SEL[s]) : [], function (a) { var id = idLien(a.getAttribute("href"), s); if (id && l.indexOf(id) < 0) l.push(id); });
    return l;
  }
  function numerosDans(x) {
    var l = numerosDuTexte(x.innerText || x.textContent || "");
    [].forEach.call(x.querySelectorAll ? x.querySelectorAll("a[href]") : [], function (a) { var r = numeroDuLien(a.getAttribute("href")); if (r && l.indexOf(r.numero) < 0) l.push(r.numero); });
    return l;
  }
  // Le bloc d'un numéro : on remonte jusqu'au premier parent qui contient un lien d'annonce, sans jamais englober un
  // autre numéro de suivi (sinon on ne sait pas lequel va avec quelle annonce).
  function annoncesDuBloc(x, s, n) {
    for (var e = x, i = 0; e && e !== document.documentElement && i < 14; e = e.parentElement, i++) {
      if (numerosDans(e).some(function (y) { return y !== n; })) return [];
      var ids = idsDans(e, s);
      if (ids.length) return ids.length <= 6 ? ids : [];
    }
    return [];
  }
  /** Colis lus dans la page affichée : [{ id, numero, transporteur }]. */
  function lire() {
    var s = site(); if (!s || !document.body) return { site: "", colis: [] };
    var trouves = [];   // [{ numero, transporteur, el }]
    [].forEach.call(document.querySelectorAll("a[href]"), function (a) {
      var r = numeroDuLien(a.getAttribute("href")); if (r) trouves.push({ numero: r.numero, transporteur: r.transporteur || transporteurDe(a.innerText + " " + (a.parentElement ? a.parentElement.innerText : "")), el: a });
    });
    // Texte : le plus petit élément qui porte à la fois le libellé et le numéro.
    var w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), vus = 0;
    while (w.nextNode() && vus < 300) {
      var t = w.currentNode.nodeValue || "";
      if (!/suivi|tracking|colis|exp[ée]dition/i.test(t)) continue;
      vus++;
      for (var e = w.currentNode.parentElement, i = 0; e && i < 4; e = e.parentElement, i++) {
        if (e.closest && e.closest("#retrorevente-panneau, [id^='retrorevente']")) break;
        var tx = e.innerText || e.textContent || ""; if (tx.length > 4000) break;
        var l = numerosDuTexte(tx);
        if (l.length) { l.forEach(function (n) { trouves.push({ numero: n, transporteur: transporteurDe(e.parentElement ? e.parentElement.innerText : e.innerText), el: e }); }); break; }
      }
    }
    var colis = {}, tous = [];
    trouves.forEach(function (x) {
      if (tous.indexOf(x.numero) < 0) tous.push(x.numero);
      annoncesDuBloc(x.el, s, x.numero).forEach(function (id) {
        var k = id + "|" + x.numero, p = colis[k];
        if (!p) colis[k] = { id: id, numero: x.numero, transporteur: x.transporteur || "" };
        else if (!p.transporteur && x.transporteur) p.transporteur = x.transporteur;
      });
    });
    // Page d'une seule vente (détail de la commande, conversation) : un seul numéro et une seule annonce vont ensemble.
    var l = Object.keys(colis).map(function (k) { return colis[k]; });
    if (!l.length && tous.length === 1) {
      var ids = idsDans(document.body, s);
      if (ids.length === 1) { var tr = trouves.filter(function (x) { return x.transporteur; })[0]; l.push({ id: ids[0], numero: tous[0], transporteur: tr ? tr.transporteur : "" }); }
    }
    return { site: s, colis: l };
  }
  // Colis venus des réponses JSON (stats-page.js) : déjà associés à leur annonce.
  var json = {};
  window.addEventListener("message", function (e) {
    if (e.source !== window || !e.data || e.data.source !== "rr-suivi" || !Array.isArray(e.data.colis)) return;
    e.data.colis.slice(0, 100).forEach(function (x) {
      var n = numero(x && x.numero), id = String((x && x.id) || "");
      if (n && /^\d{6,15}$/.test(id)) json[id + "|" + n] = { id: id, numero: n, transporteur: typeof x.transporteur === "string" ? x.transporteur.slice(0, 40) : "" };
    });
    if (RR_SUIVI.surNouveau) RR_SUIVI.surNouveau();
  });
  /** Tout ce qui est connu pour cette page : texte affiché complété par le JSON. */
  function tout() {
    var r = lire(); if (!r.site) return r;
    var vus = {}; r.colis.forEach(function (x) { vus[x.id + "|" + x.numero] = x; });
    Object.keys(json).forEach(function (k) { if (!vus[k]) vus[k] = json[k]; else if (!vus[k].transporteur) vus[k].transporteur = json[k].transporteur; });
    r.colis = Object.keys(vus).map(function (k) { return vus[k]; }).slice(0, 50);
    return r;
  }
  return { site: site, lire: lire, tout: tout, numero: numero, numerosDuTexte: numerosDuTexte, numeroDuLien: numeroDuLien, surNouveau: null };
})();

// Dans l'extension : envoi à RetroRevente quand la page change. Chaque numéro n'est envoyé qu'une fois par annonce
// (mémorisé 30 jours), et un petit message confirme ce qui a été enregistré.
(function () {
  if (typeof RR === "undefined" || !RR || !RR.runtime || !RR.runtime.id || typeof rrDemander !== "function" || window.__rrSuiviExt) return;
  window.__rrSuiviExt = true;
  var minuterie = null, enCours = false, deja = {};
  function bulle(texte) {
    if (window.top !== window) return;
    var h = document.createElement("div"); h.id = "retrorevente-suivi";
    var o = h.attachShadow({ mode: "open" }), st = document.createElement("style");
    st.textContent = ".b{position:fixed;right:20px;bottom:20px;z-index:2147483646;max-width:340px;padding:12px 16px;border-radius:14px;background:#0C1512;color:#FFFFFF;" +
      "font:500 14px/1.4 'RR Rubik',ui-rounded,system-ui,-apple-system,sans-serif;box-shadow:0 10px 30px rgba(12,21,18,.35);border:2px solid #FF7A45;transition:opacity .4s,transform .4s}" +
      ".b strong{color:#FF7A45;font-weight:700}.b.x{opacity:0;transform:translateY(8px)}";
    var b = document.createElement("div"); b.className = "b"; b.setAttribute("role", "status");
    var f = document.createElement("strong"); f.textContent = "RetroRevente : ";
    b.appendChild(f); b.appendChild(document.createTextNode(texte));
    o.appendChild(st); o.appendChild(b); document.documentElement.appendChild(h);
    setTimeout(function () { b.className = "b x"; setTimeout(function () { h.remove(); }, 500); }, 6000);
  }
  async function envoyer() {
    if (enCours) return;
    var r = RR_SUIVI.tout(); if (!r.site || !r.colis.length) return;
    var s = await RR.storage.local.get(["cle", "suivisEnvoyes"]).catch(function () { return {}; });
    if (!s || !s.cle) return;
    var memo = s.suivisEnvoyes || {}, auj = Date.now();
    var neufs = r.colis.filter(function (x) { var k = r.site + "|" + x.id + "|" + x.numero; return !deja[k] && !memo[k]; });
    if (!neufs.length) return;
    enCours = true;
    try {
      var rep = await rrDemander({ type: "suivi", site: r.site, colis: neufs });
      neufs.forEach(function (x) { var k = r.site + "|" + x.id + "|" + x.numero; deja[k] = 1; if (rep && rep.connus && rep.connus.indexOf(x.id) >= 0) memo[k] = auj; });
      Object.keys(memo).forEach(function (k) { if (auj - memo[k] > 30 * 864e5) delete memo[k]; });
      var cles = Object.keys(memo); if (cles.length > 300) cles.sort(function (a, b) { return memo[a] - memo[b]; }).slice(0, cles.length - 300).forEach(function (k) { delete memo[k]; });
      await RR.storage.local.set({ suivisEnvoyes: memo }).catch(function () {});
      var faits = (rep && rep.faits) || [];
      if (faits.length) bulle(faits.length === 1 ? "numéro de suivi " + faits[0].suivi + " enregistré pour « " + faits[0].titre + " », passé en Envoyé." : faits.length + " numéros de suivi enregistrés, ventes passées en Envoyé.");
    } catch (e) { /* hors connexion, extension déconnectée : on réessaiera au prochain passage */ }
    finally { enCours = false; }
  }
  var plusTard = function () { clearTimeout(minuterie); minuterie = setTimeout(envoyer, 2000); };
  RR_SUIVI.surNouveau = plusTard;
  if (RR_SUIVI.site()) {
    new MutationObserver(plusTard).observe(document.documentElement, { childList: true, subtree: true, characterData: true });
    plusTard();
  }
})();
