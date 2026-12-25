// Demande sur une partie d'un lot : sous une annonce de lot, un acheteur écrit « je vous prends l'expansion pack avec
// banjo tonie et conker pour 250 € ». On retrouve les articles cités (même mal écrits) et on compare son prix à la somme
// de CES articles, jamais au prix du lot entier.
// Un seul fichier pour le serveur (réponses de l'IA) et les apps Mac et iPhone (PartieLot.swift, dans JavaScriptCore) :
// ni import, ni export, ni accès au réseau ou à la page. Testé dans test/partie-lot.test.mjs.
globalThis.RRPartieLot = (function () {
  "use strict";
  var plat = function (t) { return String(t || "").replace(/œ/gi, "oe").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase(); };
  var mots = function (t) { return plat(t).replace(/[^a-z0-9]+/g, " ").trim().split(" ").filter(Boolean); };
  var liste = function (s) { return new Set(s.split(" ")); };
  // Mots de titre qui ne désignent pas un article à eux seuls (consoles, versions, mots courants).
  var VAGUES = liste("the and les des une pour avec sans pal eur ntsc fra jeu jeux video nintendo sega sony playstation xbox game cube gamecube boy advance color console manette loose boite cartouche notice complet version edition collector super world party new pack lot serie carte cartes film films blu ray bluray dvd accessoire impossible mission action aventure bonne grand petit noir blanc rouge bleu vert jaune gris rose");
  // Mots courants des messages : jamais pris pour un nom mal écrit (« papier » n'est pas Paper Mario).
  var COURANTS = liste("papier papiers bonjour bonsoir merci journee soiree possible impossible interesse interessee interesserait prendre prends prendrais acheter achete acheterais voudrais voulais aimerais aimerai serait seriez pouvez pourriez faire faites offre offres annonce toujours disponible disponibles separement seulement uniquement simplement juste ensemble envoi envoyer livraison remise propre paiement euros prix total compte collection belle beau super comme combien cherche recherche marche marchent fonctionne parfait etat photo photos message reponse question vendre vendez vendriez encore aussi");

  function distance(a, b, max) {
    if (Math.abs(a.length - b.length) > max) return max + 1;
    var avant = [], i, j;
    for (j = 0; j <= b.length; j++) avant[j] = j;
    for (i = 1; i <= a.length; i++) {
      var ligne = [i];
      for (j = 1; j <= b.length; j++) ligne[j] = Math.min(avant[j] + 1, ligne[j - 1] + 1, avant[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
      avant = ligne;
    }
    return avant[b.length];
  }
  // Même mot, à une faute près (deux pour un mot long) ; les mots courts et les mots courants doivent être exacts.
  function pareil(ecrit, mot) {
    if (ecrit === mot) return true;
    if (Math.min(ecrit.length, mot.length) < 5 || ecrit[0] !== mot[0] || COURANTS.has(ecrit) || /\d/.test(ecrit + mot)) return false;
    var max = mot.length >= 8 ? 2 : 1;
    return distance(ecrit, mot, max) <= max;
  }

  /** Identifiants des articles nommés dans un texte. Un mot partagé par deux articles du lot (« Banjo », « Mario ») ne
      suffit pas : il faut un mot, ou deux mots de suite (« Mario 64 »), qui n'appartiennent qu'à un seul. */
  function cites(texte, articles) {
    var t = mots(texte), titres = articles.map(function (a) { return mots(a.titre); });
    var seul = function (i, test) { return titres.every(function (x, k) { return k === i || !test(x); }); };
    var suite = function (l, a, b) { for (var k = 0; k + 1 < l.length; k++) if (pareil(l[k], a) && pareil(l[k + 1], b)) return true; return false; };
    return articles.filter(function (a, i) {
      return titres[i].some(function (m, k) {
        if (m.length >= 4 && !VAGUES.has(m) && !/^\d+$/.test(m) && seul(i, function (x) { return x.some(function (y) { return pareil(y, m); }); })
          && t.some(function (e) { return pareil(e, m); })) return true;
        var n = titres[i][k + 1];
        if (!n || (VAGUES.has(m) && VAGUES.has(n)) || (m.length < 3 && n.length < 3)) return false;
        // « Nintendo 64 » nomme la console, pas un jeu.
        if (VAGUES.has(m) && /^\d+$/.test(n)) return false;
        return seul(i, function (x) { return suite(x, m, n); }) && suite(t, m, n);
      });
    }).map(function (a) { return a.id; });
  }

  var OFFICIELLE = /offre de [^:\n]{1,60}:\s*\d/i;
  var TOUT = /(?:^|[^a-z])(?:(?:tout |pour |prends? |prendrais |acheter |veux |voudrais |avoir )(?:le|ce|votre) lot|tout le lot|lot (?:entier|complet)|le tout|l.ensemble|(?:les|vos) \d+ (?:jeux|articles|objets|films|cartes))(?![a-z])/;
  var PARTIE = /\b(juste|seulement|uniquement|que l[ea]s?|separement|a l.unite|au detail|seule?s?|pas (?:tout )?(?:le|ce|votre) lot|pas tout|hors du lot|une partie)\b/;
  var SAUF = /\b(?:sauf|hormis|excepte|a part|sans)\b/;
  var VEUT = /\b(prend(?:s|re|rais?|rai)|achet\w*|interess\w*|veux|voudrai\w*|voulais|aimerai\w*|souhait\w*|cherche|vend(?:ez|re|riez|rez)|combien|prix|separ\w*|unite|detail|juste|seulement|uniquement|seule?s?|offre|propose|faire)\b/;

  function nombre(s) { var n = parseFloat(String(s).replace(/[\s\u00a0\u202f]/g, "").replace(",", ".")); return isFinite(n) && n > 0 ? n : null; }
  /** Prix proposé dans un message (« pour 250€ », « 250 euros »). Le dernier cité l'emporte. */
  function montant(texte) {
    var re = /(\d{1,3}(?:[ \u00a0\u202f]\d{3})+|\d+)(?:[.,](\d{1,2}))?\s*(?:€|euros?\b|eur\b)/gi, m, r = null;
    while ((m = re.exec(String(texte || "")))) r = nombre(m[1] + (m[2] ? "." + m[2] : ""));
    return r;
  }
  var estOfficielle = function (t) { return OFFICIELLE.test(String(t || "")); };
  /** L'acheteur parle clairement du lot entier (« pour le lot », « les 5 jeux ») et de rien d'autre. */
  function toutLeLot(texte) { var p = plat(texte); return TOUT.test(p) && !PARTIE.test(p) && !SAUF.test(p); }

  /** Un message : { ids, offre } s'il ne vise qu'une partie du lot, { tout } s'il vise le lot entier, sinon null. */
  function lire(texte, articles) {
    var p = plat(texte), l = Array.isArray(articles) ? articles : [];
    if (l.length < 2 || !p) return null;
    if (toutLeLot(texte)) return { tout: true };
    // « tout sauf Paper Mario », « le lot sans Banjo » : les autres articles.
    var s = SAUF.exec(p), ids;
    if (s) {
      var avant = cites(p.slice(0, s.index), l), exclus = cites(p.slice(s.index).split(/[.!?\n]/)[0], l);
      ids = avant.length ? avant : exclus.length && (TOUT.test(p) || /\b(tout|lot)\b/.test(p.slice(0, s.index))) ? l.map(function (a) { return a.id; }).filter(function (i) { return exclus.indexOf(i) < 0; }) : [];
    } else ids = cites(p, l);
    if (!ids.length) return null;
    if (ids.length === l.length) return { tout: true };
    var offre = montant(texte);
    // Citer un jeu ne suffit pas (« Conker est en français ? ») : il faut un prix ou l'envie d'acheter.
    return offre != null || VEUT.test(p) ? { ids: ids, offre: offre } : null;
  }

  /** Toute la conversation, du plus ancien au plus récent : [{ moi, texte }]. La dernière demande de l'acheteur compte ;
      un prix donné ensuite (« 260 € ? », offre officielle) la complète. */
  function lireFil(messages, articles) {
    var r = null;
    (Array.isArray(messages) ? messages : []).forEach(function (m) {
      if (!m || m.moi) return;
      if (estOfficielle(m.texte)) { if (r) { r.offre = montant(m.texte); r.officielle = true; } return; }
      var x = lire(m.texte, articles);
      if (x) r = x.tout ? null : { ids: x.ids, offre: x.offre, officielle: false };
      else if (r) { var o = montant(m.texte); if (o != null) { r.offre = o; r.officielle = false; } }
    });
    return r;
  }

  var euros = function (n) { return (Math.round(n * 100) / 100).toFixed(n % 1 ? 2 : 0).replace(".", ",").replace(/\B(?=(\d{3})+(?!\d))/g, "\u202f") + " €"; };
  var et = function (l) { return l.length < 2 ? l.join("") : l.slice(0, -1).join(", ") + " et " + l[l.length - 1]; };
  // Prix ronds, comme partout dans l'app : de 5 en 5, de 10 en 10 à partir de 100 €.
  var rond = function (x, haut) { var pas = x >= 100 ? 10 : 5; return Math.max(pas, (haut ? Math.ceil(x / pas - 1e-9) : Math.round(x / pas)) * pas); };
  function court(t) {
    var n = String(t || "").replace(/\s+/g, " ").trim().replace(/^the legend of zelda\s*[:-]\s*/i, "");
    if (/^conker.?s bad fur day$/i.test(n)) return "Conker";
    var i = n.indexOf(":");
    return i >= 5 && n.length > 24 ? n.slice(0, i).trim() : n;
  }
  // « Lucas_R12 » → Lucas, « Mick.8 » → Mick ; un pseudo sans prénom lisible (« EM54Retro ») : pas de nom.
  function prenom(a) { var m = /^\p{L}[\p{Ll}'’-]{2,}(?=$|[\s_.\d-])/u.exec(String(a || "").trim()); return m ? m[0] : ""; }

  /** Conseil et réponse prête. articles : [{ titre, prix, ferme, dispo }] cités par l'acheteur ; o : { offre, part, ferme, acheteur, soir }.
      Rien n'est jamais envoyé tout seul : c'est un conseil. */
  function conseiller(articles, o) {
    o = o || {};
    var dispo = articles.filter(function (a) { return a.dispo !== false; }), partis = articles.filter(function (a) { return a.dispo === false; });
    var noms = dispo.map(function (a) { return court(a.titre); }), px = dispo.map(function (a) { return nombre(a.prix); });
    var r = { noms: noms, partis: partis.map(function (a) { return court(a.titre); }), offre: o.offre || null, somme: null, plancher: null, prix: null, conseil: "", raison: "", texte: "" };
    if (!dispo.length || px.some(function (p) { return p == null; })) return r;
    var part = o.part > 0 && o.part <= 1 ? o.part : 0.85;
    var somme = px.reduce(function (n, p) { return n + p; }, 0);
    var bas = dispo.reduce(function (n, a, i) { return n + px[i] * (o.ferme || a.ferme ? 1 : part); }, 0);
    var plancher = bas >= somme ? somme : Math.min(somme, rond(bas, true));
    r.somme = somme; r.plancher = plancher;
    // Contre-proposition : la poire en deux entre le prix et l'offre (habitude de Titelive), jamais sous le plancher.
    // Offre à 5 % du prix ou mieux : rien à renégocier.
    var of = r.offre, contre = somme;
    if (of && of < somme) {
      var milieu = (somme + of) / 2, pas = somme >= 50 ? 5 : 1;
      contre = Math.min(somme, Math.max(plancher, Math.ceil(milieu / pas - 1e-9) * pas));
    }
    var bonne = of >= somme || (plancher < somme && of >= plancher && of >= somme * 0.95), pour = dispo.length > 1 ? "ces " + dispo.length + " articles" : noms[0];
    if (!of) { r.conseil = "prix"; r.prix = somme; r.raison = "Il demande un prix pour " + pour + " : " + euros(somme) + " à l'unité."; }
    else if (bonne) { r.conseil = "accepter"; r.prix = of; r.raison = euros(of) + " pour " + pour + ", affichés " + euros(somme) + " en tout : bonne offre."; if (dispo.length === 1) r.raison = r.raison.replace("affichés", "affiché").replace(" en tout", ""); }
    else {
      var ecart = Math.round((somme - of) / somme * 100);
      r.conseil = "contre"; r.prix = contre;
      r.raison = "Son offre est " + ecart + " % sous le prix " + (dispo.length > 1 ? "de " + pour : "affiché") + " (" + euros(somme) + ")." + (contre >= somme ? " Tu tiens à ton prix." : contre > plancher ? " On coupe la poire en deux : " + euros(contre) + "." : " Ne descends pas sous " + euros(plancher) + ".");
    }
    var nom = prenom(o.acheteur), lignes = [(o.soir ? "Bonsoir" : "Bonjour") + (nom ? " " + nom : "") + " ! 😊"];
    if (r.partis.length) lignes.push(et(r.partis) + (r.partis.length > 1 ? " ne sont plus disponibles." : " n'est plus disponible."));
    if (r.conseil === "accepter") lignes.push("C'est d'accord pour " + et(noms) + " à " + euros(of) + " !");
    else lignes.push("Merci beaucoup pour votre " + (of ? "offre" : "intérêt") + " !", "Je peux vous faire " + et(noms) + " à " + euros(r.prix) + ".", "Est-ce que ça vous irait ?");
    lignes.push(o.soir ? "Belle soirée à vous 🙂" : "Belle journée à vous 🙂");
    r.texte = lignes.join("\n");
    return r;
  }
  return { cites: cites, montant: montant, lire: lire, lireFil: lireFil, toutLeLot: toutLeLot, estOfficielle: estOfficielle, conseiller: conseiller };
})();
