// Commun aux scripts de l'extension : API du navigateur (Safari et Firefox : browser.*, Chrome : chrome.*).
// On utilise uniquement la forme « promesse » des API, la seule commune aux trois (Firefox refuse les rappels sur browser.*).
var RR = globalThis.browser || globalThis.chrome;
/** Envoie un message au script d'arrière-plan et renvoie sa réponse (erreur si { error }).
 *  Safari endort l'arrière-plan et perd parfois le premier message : délai, puis un nouvel essai, puis, pour les
 *  lectures, un appel direct à RetroRevente avec la clé. On ne reste jamais bloqué sur « Chargement… ». */
var RR_DELAIS = { reponse: 45000, cle: 20000, annonces: 6000 };
function rrUneFois(msg, ms) {
  return new Promise(function (ok, ko) {
    var t = setTimeout(function () { var e = new Error("L'extension ne répond pas."); e.delai = true; ko(e); }, ms);
    Promise.resolve().then(function () { return RR.runtime.sendMessage(msg); }).then(function (r) { clearTimeout(t); ok(r); }, function (e) { clearTimeout(t); ko(e); });
  });
}
async function rrDirect(msg) {
  var s = await RR.storage.local.get(["cle", "serveur"]);
  if (!s.cle) { var e0 = new Error("Extension pas encore connectée à ton compte RetroRevente."); e0.status = 401; throw e0; }
  var base = /^(https:\/\/retrorevente\.fr|http:\/\/(127\.0\.0\.1|localhost)(:\d+)?)$/.test(s.serveur || "") ? s.serveur : "https://retrorevente.fr";
  var r = await fetch(base + "/api/extension/annonces", { cache: "no-store", credentials: "omit", headers: { Authorization: "Bearer " + s.cle } });
  var j = await r.json().catch(function () { return {}; });
  if (!r.ok) { var e = new Error(j.error || "RetroRevente ne répond pas (erreur " + r.status + ")."); e.status = r.status; throw e; }
  return j;
}
async function rrDemander(msg) {
  var ms = RR_DELAIS[msg.type] || 12000, r;
  try { r = await rrUneFois(msg, ms); }
  catch (e) {
    if (!e.delai && !/receiving end|could not establish|message port|disconnected/i.test(e.message || "")) throw e;
    try { r = await rrUneFois(msg, ms); }
    catch (e2) {
      if (msg.type === "annonces") return rrDirect(msg);
      throw new Error("L'extension ne répond pas. Recharge la page (⌘R), ou désactive puis réactive RetroRevente dans les réglages de Safari.");
    }
  }
  if (!r) { if (msg.type === "annonces") return rrDirect(msg); throw new Error("Pas de réponse de l'extension."); }
  if (r.error) { var e = new Error(r.error); e.status = r.status; throw e; }
  return r;
}

/* ===== Sons « à toi » : petits sons rétro façon console 8 bits, fabriqués ici (aucun fichier, aucune licence) =====
   Chaque note : [fréquence en Hz, début en s, durée en s]. Timbre doux : une onde carrée réduite à ses premières
   harmoniques (le grain « chiptune » sans le côté criard), mêlée à une onde triangle. */
var RR_SONS = {
  piece:   { nom: "Pièce",    carre: 0.55, notes: [[880, 0, 0.07], [1319, 0.07, 0.42]] },
  powerup: { nom: "Power-up", carre: 0.35, notes: [[523, 0, 0.05], [659, 0.04, 0.05], [784, 0.08, 0.05], [587, 0.13, 0.05], [740, 0.17, 0.05], [880, 0.21, 0.05], [659, 0.26, 0.05], [831, 0.30, 0.05], [988, 0.34, 0.05], [1319, 0.38, 0.34]] },
  jingle:  { nom: "Jingle",   carre: 0.25, notes: [[784, 0, 0.12], [1047, 0.12, 0.12], [1319, 0.24, 0.5], [1568, 0.24, 0.5]], echo: 0.22 },
  // Annonce publiée (pas proposé dans la liste) : « pop » de canon à confettis, puis pluie de petites notes scintillantes.
  confettis: { nom: "Confettis", cache: true, carre: 0.3, echo: 0.18,
    pops: [[0, 0.09, 1], [0.05, 0.07, 0.6]],
    notes: [[1047, 0.10, 0.06], [1568, 0.15, 0.06], [1319, 0.20, 0.06], [2093, 0.25, 0.06], [1760, 0.30, 0.06], [2637, 0.35, 0.06], [2093, 0.41, 0.06], [3136, 0.47, 0.30], [2637, 0.47, 0.30]] },
};
var RR_SON_DEFAUT = "piece";
var RR_TAUX = 22050;
var rrSonsRendus = {};
/** Échantillons du son (Float32Array, mono, RR_TAUX Hz), crête à 0,4. */
function rrRendreSon(cle) {
  if (rrSonsRendus[cle]) return rrSonsRendus[cle];
  var s = RR_SONS[cle] || RR_SONS[RR_SON_DEFAUT], fin = 0;
  s.notes.forEach(function (n) { fin = Math.max(fin, n[1] + n[2]); });
  var n = Math.ceil((fin + (s.echo ? 0.2 : 0) + 0.03) * RR_TAUX), x = new Float32Array(n), P = 2 * Math.PI;
  s.notes.forEach(function (no) {
    var f = no[0], d0 = Math.round(no[1] * RR_TAUX), m = Math.round(no[2] * RR_TAUX);
    for (var i = 0; i < m && d0 + i < n; i++) {
      var t = i / RR_TAUX, ph = P * f * t;
      // carré « adouci » (harmoniques 1, 3, 5, 7) et triangle (1, 3, 5)
      var carre = Math.sin(ph) + Math.sin(3 * ph) / 3 + Math.sin(5 * ph) / 5 + Math.sin(7 * ph) / 7;
      var tri = Math.sin(ph) - Math.sin(3 * ph) / 9 + Math.sin(5 * ph) / 25;
      var env = Math.min(1, t / 0.004) * Math.exp(-t * 5) * Math.min(1, (m - i) / (0.025 * RR_TAUX));
      x[d0 + i] += (s.carre * carre * 0.8 + (1 - s.carre) * tri) * env;
    }
  });
  // « Pop » : bruit blanc (pseudo-aléatoire fixe, donc toujours le même son) très bref, filtré vers les aigus.
  (s.pops || []).forEach(function (po) {
    var d0 = Math.round(po[0] * RR_TAUX), m = Math.round(po[1] * RR_TAUX), g = 1234567, avant = 0;
    for (var i = 0; i < m && d0 + i < n; i++) {
      g = (g * 1103515245 + 12345) % 2147483648; var b = g / 1073741824 - 1, t = i / RR_TAUX;
      x[d0 + i] += (b - avant) * 0.9 * po[2] * Math.min(1, t / 0.002) * Math.exp(-t * 45); avant = b;
    }
  });
  if (s.echo) { var r = Math.round(0.11 * RR_TAUX); for (var j = n - 1; j >= r; j--) x[j] += x[j - r] * s.echo; }
  var crete = 0; for (var k = 0; k < n; k++) crete = Math.max(crete, Math.abs(x[k]));
  for (var k2 = 0; k2 < n; k2++) x[k2] *= 0.4 / (crete || 1);
  return (rrSonsRendus[cle] = x);
}
/** Le même son en WAV 16 bits, encodé en base64 (pour <audio> et pour l'app Mac de Safari). */
function rrSonWav64(cle) {
  var x = rrRendreSon(cle), n = x.length, d = new DataView(new ArrayBuffer(44 + n * 2));
  var w = function (o, t) { for (var i = 0; i < t.length; i++) d.setUint8(o + i, t.charCodeAt(i)); };
  w(0, "RIFF"); d.setUint32(4, 36 + n * 2, true); w(8, "WAVEfmt "); d.setUint32(16, 16, true); d.setUint16(20, 1, true); d.setUint16(22, 1, true);
  d.setUint32(24, RR_TAUX, true); d.setUint32(28, RR_TAUX * 2, true); d.setUint16(32, 2, true); d.setUint16(34, 16, true); w(36, "data"); d.setUint32(40, n * 2, true);
  for (var i = 0; i < n; i++) d.setInt16(44 + i * 2, Math.round(Math.max(-1, Math.min(1, x[i])) * 32767), true);
  var o = "", u = new Uint8Array(d.buffer); for (var k = 0; k < u.length; k += 8192) o += String.fromCharCode.apply(null, u.subarray(k, k + 8192));
  return btoa(o);
}

// Logo RetroRevente (SVG), partagé par les panneaux Le Bon Coin et eBay.
var RR_LOGO = '<svg xmlns="http://www.w3.org/2000/svg" height="22" aria-hidden="true" focusable="false" viewBox="2 3 586 76"><g><g transform="translate(0 2) scale(1.2)"><defs><clipPath id="rr-sol-x"><circle cx="32" cy="32" r="15"/></clipPath></defs><path d="M 32 6.5 L 36.8 11 L 43.1 9 L 45.4 15.2 L 51.9 16.1 L 51.4 22.7 L 56.9 26.3 L 53.5 32 L 56.9 37.7 L 51.4 41.3 L 51.9 47.9 L 45.4 48.8 L 43.1 55 L 36.8 53 L 32 57.5 L 27.2 53 L 20.9 55 L 18.6 48.8 L 12.1 47.9 L 12.6 41.3 L 7.1 37.7 L 10.5 32 L 7.1 26.3 L 12.6 22.7 L 12.1 16.1 L 18.6 15.2 L 20.9 9 L 27.2 11 Z" fill="#D4F57A" stroke="#D4F57A" stroke-width="2.5" stroke-linejoin="round"/><g clip-path="url(#rr-sol-x)"><circle cx="32" cy="32" r="15" fill="#FFFFFF"/><g fill="#12150C"><rect x="10" y="34.00" width="44" height="1.60"/><rect x="10" y="38.20" width="44" height="2.40"/><rect x="10" y="42.40" width="44" height="3.20"/><rect x="10" y="46.60" width="44" height="4.00"/></g></g></g></g><g><rect x="80.00" y="13.13" width="217.12" height="59.87" rx="10" fill="#D4F57A" transform="translate(188.6 43.1) skewX(-8) translate(-188.6 -43.1)" /><path fill="#12150C" d="M102.4 47.1V39.4H109.2Q111.4 39.4 112.7 38.2Q113.9 37.1 113.9 35.3Q113.9 33.4 112.7 32.3Q111.4 31.2 109.2 31.2H102.4V23.1H110.9Q115.1 23.1 118.2 24.6Q121.4 26.2 123.2 28.8Q124.9 31.5 124.9 35.1Q124.9 38.7 123.1 41.4Q121.3 44.1 118.1 45.6Q114.8 47.1 110.4 47.1ZM93.3 63.0V23.1H104.5V63.0ZM114.8 63.0 103.9 46 114 43.8 127.5 63.0ZM131.4 63.0V23.1H142.6V63.0ZM140.5 63.0V53.7H161.9V63.0ZM140.5 47.2V38.1H159.8V47.2ZM140.5 32.4V23.1H161.6V32.4ZM177.9 63.0V23.1H189.1V63.0ZM165.9 32.6V23.1H201V32.6ZM215.4 47.1V39.4H222.2Q224.5 39.4 225.7 38.2Q226.9 37.1 226.9 35.3Q226.9 33.4 225.7 32.3Q224.5 31.2 222.2 31.2H215.4V23.1H224Q228.2 23.1 231.3 24.6Q234.4 26.2 236.2 28.8Q238 31.5 238 35.1Q238 38.7 236.2 41.4Q234.4 44.1 231.1 45.6Q227.9 47.1 223.4 47.1ZM206.4 63.0V23.1H217.6V63.0ZM227.9 63.0 217 46 227.1 43.8 240.6 63.0ZM264.3 63.8Q259.6 63.8 255.7 62.2Q251.7 60.6 248.8 57.8Q245.8 55 244.2 51.2Q242.6 47.4 242.6 43Q242.6 38.5 244.2 34.8Q245.8 31 248.7 28.2Q251.6 25.4 255.6 23.9Q259.5 22.3 264.2 22.3Q268.9 22.3 272.9 23.9Q276.8 25.4 279.7 28.2Q282.6 31 284.2 34.8Q285.8 38.6 285.8 43.1Q285.8 47.5 284.2 51.3Q282.6 55 279.7 57.9Q276.8 60.7 272.9 62.2Q269 63.8 264.3 63.8ZM264.2 53.9Q267.4 53.9 269.6 52.6Q271.9 51.2 273.2 48.8Q274.4 46.3 274.4 43Q274.4 40.5 273.7 38.6Q273 36.6 271.7 35.1Q270.3 33.7 268.4 33Q266.6 32.2 264.2 32.2Q261.1 32.2 258.8 33.5Q256.5 34.8 255.3 37.3Q254 39.7 254 43Q254 45.5 254.7 47.5Q255.4 49.6 256.8 51Q258.1 52.4 260 53.2Q261.9 53.9 264.2 53.9Z"/></g><path fill="currentColor" d="M325.5 47.1V39.4H332.3Q334.6 39.4 335.8 38.2Q337 37.1 337 35.3Q337 33.4 335.8 32.3Q334.6 31.2 332.3 31.2H325.5V23.1H334.1Q338.2 23.1 341.3 24.6Q344.5 26.2 346.3 28.8Q348.1 31.5 348.1 35.1Q348.1 38.7 346.2 41.4Q344.4 44.1 341.2 45.6Q337.9 47.1 333.5 47.1ZM316.4 63.0V23.1H327.6V63.0ZM337.9 63.0 327.1 46 337.1 43.8 350.6 63.0ZM354.6 63.0V23.1H365.8V63.0ZM363.6 63.0V53.7H385V63.0ZM363.6 47.2V38.1H383V47.2ZM363.6 32.4V23.1H384.7V32.4ZM402.4 63.0 387.8 23.1H399.6L410.4 55.3H405.2L416.2 23.1H427.9L413 63.0ZM432.7 63.0V23.1H443.9V63.0ZM441.8 63.0V53.7H463.1V63.0ZM441.8 47.2V38.1H461.1V47.2ZM441.8 32.4V23.1H462.8V32.4ZM469.6 63.0V23.1H477.4L480.8 31.5V63.0ZM497 63.0 473.9 33.9 477.4 23.1 500.6 52.2ZM497 63.0 494.2 54.2V23.1H505.4V63.0ZM522.7 63.0V23.1H533.9V63.0ZM510.7 32.6V23.1H545.9V32.6ZM551.2 63.0V23.1H562.4V63.0ZM560.2 63.0V53.7H581.6V63.0ZM560.2 47.2V38.1H579.6V47.2ZM560.2 32.4V23.1H581.3V32.4Z"/></svg>';

/** Bouton vert « Remplir avec RetroRevente » (icône manette), posé au-dessus d'un champ de la page, à droite.
 *  Il s'efface quand une fenêtre du site couvre le champ. rrBoutonRemplir(clic).placer(champ) / .placer(null). */
function rrBoutonRemplir(clic, id, evite) {
  var h = null, champ = null;
  function creer() {
    h = document.createElement("div"); h.id = id || "retrorevente-remplir";
    var o = h.attachShadow({ mode: "open" }), st = document.createElement("style");
    st.textContent = ".r{display:inline-flex;align-items:center;gap:8px;border:0;border-radius:999px;padding:6px 16px 6px 6px;background:#D4F57A;color:#1A1A1A;" +
      "font:700 14px/1 'RR Rubik',ui-rounded,system-ui,-apple-system,sans-serif;cursor:pointer;box-shadow:0 6px 18px rgba(0,0,0,.18);transition:transform .2s}" +
      ".r:hover{transform:translateY(-1px)}.r:focus-visible{outline:2px solid #1A1A1A;outline-offset:2px}.r img{display:block;width:30px;height:30px;border-radius:9px}";
    var b = document.createElement("button"); b.className = "r"; b.type = "button";
    var i = document.createElement("img"); i.src = RR.runtime.getURL("icones/icone-128.png"); i.alt = "";
    b.appendChild(i); b.appendChild(document.createTextNode("Remplir avec RetroRevente"));
    b.addEventListener("click", function (e) { e.preventDefault(); e.stopPropagation(); clic(); });
    o.appendChild(st); o.appendChild(b);
    h.style.cssText = "position:fixed;z-index:2147483645;display:none";
    document.documentElement.appendChild(h);
    addEventListener("scroll", function () { placer(champ); }, true); addEventListener("resize", function () { placer(champ); });
  }
  function placer(c) {
    champ = c;
    if (!c || !c.isConnected) { if (h) h.style.display = "none"; return; }
    if (!h) creer();
    var r = c.getBoundingClientRect();
    if (r.width < 4 || r.bottom < 0 || r.top > innerHeight) { h.style.display = "none"; return; }
    var dessus = document.elementFromPoint(r.left + Math.min(20, r.width / 2), r.top + Math.min(r.height / 2, 20));
    if (dessus && dessus !== c && !c.contains(dessus) && !(dessus.contains && dessus.contains(c)) && dessus !== h) { h.style.display = "none"; return; }
    h.style.display = ""; var w = h.getBoundingClientRect();
    var haut = Math.max(4, r.top - w.height - 10), droite = r.right;
    // Pas sous le panneau RetroRevente : le bouton se décale à sa gauche.
    var p = evite && evite(), pr = p && p.getBoundingClientRect && p.getBoundingClientRect();
    if (pr && pr.width && haut < pr.bottom && haut + w.height > pr.top && droite > pr.left - 12) droite = pr.left - 12;
    h.style.top = Math.round(haut) + "px"; h.style.left = Math.round(Math.max(4, droite - w.width)) + "px";
  }
  return { placer: placer, hote: function () { return h; }, titre: function (t) { if (h) h.shadowRoot.querySelector("button").title = t; } };
}
