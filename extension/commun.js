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
var RR_LOGO = '<svg xmlns="http://www.w3.org/2000/svg" height="22" aria-hidden="true" focusable="false" viewBox="2 3 643 76"><g><g transform="translate(0 2) scale(1.2)"><defs><clipPath id="rr-sol-x"><circle cx="32" cy="32" r="15"/></clipPath></defs><path d="M 32 6.5 L 36.8 11 L 43.1 9 L 45.4 15.2 L 51.9 16.1 L 51.4 22.7 L 56.9 26.3 L 53.5 32 L 56.9 37.7 L 51.4 41.3 L 51.9 47.9 L 45.4 48.8 L 43.1 55 L 36.8 53 L 32 57.5 L 27.2 53 L 20.9 55 L 18.6 48.8 L 12.1 47.9 L 12.6 41.3 L 7.1 37.7 L 10.5 32 L 7.1 26.3 L 12.6 22.7 L 12.1 16.1 L 18.6 15.2 L 20.9 9 L 27.2 11 Z" fill="#D4F57A" stroke="#D4F57A" stroke-width="2.5" stroke-linejoin="round"/><g clip-path="url(#rr-sol-x)"><circle cx="32" cy="32" r="15" fill="#FFFFFF"/><g fill="#12150C"><rect x="10" y="34.00" width="44" height="1.60"/><rect x="10" y="38.20" width="44" height="2.40"/><rect x="10" y="42.40" width="44" height="3.20"/><rect x="10" y="46.60" width="44" height="4.00"/></g></g></g></g><g><rect x="80.00" y="12.86" width="242.78" height="60.14" rx="10" fill="#D4F57A" transform="translate(201.4 42.9) skewX(-8) translate(-201.4 -42.9)" /><path fill="#12150C" d="M125.6 43.1Q128.5 43.3 129.9 44.8Q131.3 46.2 131.3 48.5Q131.3 49.4 131 50.8L130.4 53.7Q130.3 54.3 130.3 54.5Q130.3 55.3 130.6 55.7Q131 56.1 131.6 56.1Q132.9 56.1 133.5 56.5Q134 56.8 133.9 57.8Q133.6 59.2 132.4 60.5Q131.2 61.8 129 62.7Q126.8 63.5 123.7 63.5Q119.8 63.5 117.4 61.8Q115.1 60.0 115.1 56.7Q115.1 55.4 115.4 54.0L116.4 50.2Q116.6 49.4 116.6 48.5Q116.6 47.2 115.7 46.6Q114.8 46 112.7 46H110.5L107.7 55.9Q107.6 56.3 107.6 56.8Q107.6 57.7 108.0 58.3Q108.4 58.9 109.1 59.5Q109.7 59.9 110 60.3Q110.3 60.7 110.3 61.1Q110.3 62.2 109.3 62.6Q108.4 63.0 106.5 63.0H91.4Q89.9 63.0 89.1 62.4Q88.3 61.9 88.6 60.8Q88.7 60.3 89 60Q89.3 59.6 90.0 59.2Q91 58.6 91.6 58Q92.2 57.3 92.6 55.9L99.9 30.1Q100.1 29.3 100.1 28.6Q100.1 27.9 99.9 27.4Q99.7 27.0 99.4 26.4Q98.8 25.6 98.8 25.1Q98.8 25 98.9 24.5Q99.2 23.7 100 23.4Q100.8 23 102.5 23H122.6Q126.7 23 129.8 24.3Q132.9 25.6 134.6 27.8Q136.2 29.9 136.2 32.7Q136.2 34 135.8 35.2Q134.9 38.7 132.2 40.7Q129.6 42.6 125.6 43.1ZM120.8 32.5Q120.8 29.3 117.3 29.3H114.8L112.1 40H114.7Q117.0 40 118.3 38.8Q119.7 37.7 120.5 34.6Q120.8 33.2 120.8 32.5ZM179.9 26.6Q179.9 27.5 179.6 28.3L178.1 33.8Q177.7 35.5 176.8 36.1Q176 36.7 174.5 36.7Q173.1 36.7 172.3 36.1Q171.5 35.5 171.1 34L170.1 30.6Q169.8 29.5 169.4 29.2Q169 28.8 167.8 28.8H161.5L158.5 39.5H161.1Q161.5 39.5 162.2 38.9L164.3 37.1Q165.2 36.3 165.8 35.9Q166.5 35.6 167.5 35.6Q168.5 35.6 169.2 36.1Q169.9 36.7 169.9 37.6Q169.9 37.9 169.8 38.3L167.3 46.7Q167 48.0 166.1 48.6Q165.2 49.3 164.2 49.3Q162.5 49.3 161.7 47.5L160.7 45.4Q160.3 44.5 159.4 44.5H157L153.5 57.2H158.8Q159.9 57.2 160.8 56.8Q161.6 56.3 162.7 55.2L166.3 51.2Q167.2 50.2 168.1 49.8Q169 49.3 170.2 49.3Q171.5 49.3 172.4 49.9Q173.2 50.5 173.2 51.7Q173.2 52.2 173 52.9L171.3 58.9Q170.6 61.2 169.4 62.1Q168.1 63.0 165.7 63.0H137.1Q135.8 63.0 135.1 62.6Q134.5 62.2 134.5 61.4Q134.5 61.1 134.6 60.7Q134.9 60.0 135.4 59.6Q136 59.3 136.1 59.2Q137 58.6 137.6 58Q138.2 57.4 138.7 55.9L146 30.1Q146.3 29.3 146.3 28.6Q146.3 27.9 146.1 27.4Q145.9 26.9 145.4 26.4Q144.9 25.6 144.9 25.1Q144.9 25 145 24.5Q145.3 23.7 146.1 23.4Q146.9 23 148.6 23H175.2Q177.4 23 178.6 24.0Q179.9 25 179.9 26.6ZM228.1 25.7Q228.1 26.6 227.8 27.8L226.3 32.7Q225.7 34.9 224.7 35.8Q223.7 36.7 221.9 36.7Q220.4 36.7 219.6 35.9Q218.8 35.2 218.1 33.5L217.1 31Q216.6 29.9 216.1 29.5Q215.5 29 214.4 29H213.0L205.4 55.9Q205.2 56.6 205.2 57.2Q205.2 58 205.4 58.4Q205.6 58.9 206 59.5Q206.6 60.3 206.6 60.8Q206.6 61 206.5 61.4Q206.2 62.2 205.3 62.6Q204.4 62.9 202.8 62.9H188.7Q187.4 62.9 186.8 62.5Q186.1 62.1 186.1 61.3Q186.1 61 186.2 60.6Q186.5 60.1 186.8 59.8Q187.1 59.5 187.8 59.1Q188.7 58.6 189.3 57.9Q189.9 57.2 190.3 55.9L197.9 29H196.5Q195.2 29 194.3 29.5Q193.5 29.9 192.5 31L190.6 33.5Q189.2 35.1 187.9 35.9Q186.6 36.7 185.1 36.7Q183.7 36.7 182.9 36.0Q182.2 35.3 182.2 34Q182.2 33.4 182.3 32.7L183.9 27.2Q184.4 25.6 185 24.7Q185.6 23.8 186.7 23.4Q187.8 23 189.8 23H224.8Q228.1 23 228.1 25.7ZM258.4 43.1Q261.2 43.3 262.7 44.8Q264.1 46.2 264.1 48.5Q264.1 49.4 263.8 50.8L263.2 53.7Q263 54.3 263 54.5Q263 55.3 263.4 55.7Q263.8 56.1 264.4 56.1Q265.7 56.1 266.2 56.5Q266.8 56.8 266.6 57.8Q266.4 59.2 265.2 60.5Q264.0 61.8 261.8 62.7Q259.6 63.5 256.5 63.5Q252.5 63.5 250.2 61.8Q247.9 60.0 247.9 56.7Q247.9 55.4 248.2 54.0L249.2 50.2Q249.4 49.4 249.4 48.5Q249.4 47.2 248.5 46.6Q247.6 46 245.5 46H243.2L240.5 55.9Q240.4 56.3 240.4 56.8Q240.4 57.7 240.8 58.3Q241.2 58.9 241.9 59.5Q242.5 59.9 242.8 60.3Q243.1 60.7 243.1 61.1Q243.1 62.2 242.1 62.6Q241.1 63.0 239.3 63.0H224.2Q222.7 63.0 221.9 62.4Q221.1 61.9 221.3 60.8Q221.5 60.3 221.8 60Q222.1 59.6 222.8 59.2Q223.8 58.6 224.4 58Q225.0 57.3 225.4 55.9L232.7 30.1Q232.9 29.3 232.9 28.6Q232.9 27.9 232.7 27.4Q232.5 27.0 232.1 26.4Q231.6 25.6 231.6 25.1Q231.6 25 231.7 24.5Q232 23.7 232.8 23.4Q233.6 23 235.3 23H255.4Q259.5 23 262.6 24.3Q265.7 25.6 267.3 27.8Q269 29.9 269 32.7Q269 34 268.6 35.2Q267.7 38.7 265 40.7Q262.4 42.6 258.4 43.1ZM253.6 32.5Q253.6 29.3 250.1 29.3H247.6L244.9 40H247.4Q249.8 40 251.1 38.8Q252.5 37.7 253.3 34.6Q253.6 33.2 253.6 32.5ZM314.1 36.0Q314.1 39.2 313.1 42.8Q311.3 49.6 307.6 54.2Q303.8 58.9 298.6 61.3Q293.3 63.7 287.2 63.7Q279.7 63.7 275.5 60.1Q271.2 56.6 271.2 49.9Q271.2 46.8 272.2 42.8Q274 36.2 277.7 31.5Q281.5 26.9 286.6 24.5Q291.8 22.1 298 22.1Q305.6 22.1 309.8 25.7Q314.1 29.3 314.1 36.0ZM287.8 43.3Q285.4 51.7 285.4 54.8Q285.4 56.7 286.1 57.5Q286.7 58.4 288.2 58.4Q290 58.4 291.4 56.9Q292.9 55.4 294.2 52.2Q295.6 49 297.3 43.3Q299.6 35 299.6 31.6Q299.6 29.7 299 28.9Q298.3 28 296.9 28Q295.1 28 293.7 29.5Q292.3 30.9 290.8 34.2Q289.4 37.4 287.8 43.3Z"/></g><path fill="currentColor" d="M374.4 43.1Q377.2 43.3 378.7 44.8Q380.1 46.2 380.1 48.5Q380.1 49.4 379.8 50.8L379.2 53.7Q379 54.3 379 54.5Q379 55.3 379.4 55.7Q379.8 56.1 380.4 56.1Q381.7 56.1 382.2 56.5Q382.8 56.8 382.6 57.8Q382.4 59.2 381.2 60.5Q380.0 61.8 377.8 62.7Q375.6 63.5 372.5 63.5Q368.5 63.5 366.2 61.8Q363.9 60.0 363.9 56.7Q363.9 55.4 364.2 54.0L365.2 50.2Q365.4 49.4 365.4 48.5Q365.4 47.2 364.5 46.6Q363.6 46 361.5 46H359.2L356.5 55.9Q356.4 56.3 356.4 56.8Q356.4 57.7 356.8 58.3Q357.2 58.9 357.9 59.5Q358.5 59.9 358.8 60.3Q359.1 60.7 359.1 61.1Q359.1 62.2 358.1 62.6Q357.1 63.0 355.3 63.0H340.2Q338.7 63.0 337.9 62.4Q337.1 61.9 337.3 60.8Q337.5 60.3 337.8 60Q338.1 59.6 338.8 59.2Q339.8 58.6 340.4 58Q341.0 57.3 341.4 55.9L348.7 30.1Q348.9 29.3 348.9 28.6Q348.9 27.9 348.7 27.4Q348.5 27.0 348.1 26.4Q347.6 25.6 347.6 25.1Q347.6 25 347.7 24.5Q348 23.7 348.8 23.4Q349.6 23 351.3 23H371.4Q375.5 23 378.6 24.3Q381.7 25.6 383.3 27.8Q385 29.9 385 32.7Q385 34 384.6 35.2Q383.7 38.7 381 40.7Q378.4 42.6 374.4 43.1ZM369.6 32.5Q369.6 29.3 366.1 29.3H363.6L360.9 40H363.4Q365.8 40 367.1 38.8Q368.5 37.7 369.3 34.6Q369.6 33.2 369.6 32.5ZM428.7 26.6Q428.7 27.5 428.4 28.3L426.9 33.8Q426.4 35.5 425.6 36.1Q424.8 36.7 423.3 36.7Q421.9 36.7 421.1 36.1Q420.3 35.5 419.8 34L418.9 30.6Q418.6 29.5 418.2 29.2Q417.7 28.8 416.5 28.8H410.2L407.2 39.5H409.9Q410.3 39.5 411 38.9L413.1 37.1Q414 36.3 414.6 35.9Q415.3 35.6 416.2 35.6Q417.3 35.6 418 36.1Q418.7 36.7 418.7 37.6Q418.7 37.9 418.6 38.3L416.1 46.7Q415.8 48.0 414.9 48.6Q414 49.3 413 49.3Q411.3 49.3 410.5 47.5L409.5 45.4Q409 44.5 408.1 44.5H405.8L402.3 57.2H407.5Q408.7 57.2 409.5 56.8Q410.4 56.3 411.4 55.2L415 51.2Q416 50.2 416.9 49.8Q417.7 49.3 419 49.3Q420.3 49.3 421.2 49.9Q422 50.5 422 51.7Q422 52.2 421.8 52.9L420.1 58.9Q419.4 61.2 418.2 62.1Q416.9 63.0 414.5 63.0H385.9Q384.6 63.0 383.9 62.6Q383.2 62.2 383.2 61.4Q383.2 61.1 383.4 60.7Q383.7 60.0 384.2 59.6Q384.7 59.3 384.9 59.2Q385.8 58.6 386.4 58Q387 57.4 387.4 55.9L394.8 30.1Q395.1 29.3 395.1 28.6Q395.1 27.9 394.8 27.4Q394.6 26.9 394.2 26.4Q393.7 25.6 393.7 25.1Q393.7 25 393.8 24.5Q394 23.7 394.9 23.4Q395.7 23 397.3 23H424Q426.2 23 427.4 24.0Q428.7 25 428.7 26.6ZM470.4 35.7Q469 35.7 467.8 35.1Q466.6 34.5 465.9 33.5L451.4 57.8Q449.8 60.6 448.4 61.8Q447 63.0 445.3 63.0Q443.4 63.0 442.3 61.8Q441.2 60.5 440.7 57.8L435.7 30.1Q435.5 29 435 28.4Q434.5 27.7 433.8 26.9Q433.2 26.4 432.9 26.1Q432.7 25.7 432.7 25.3Q432.4 23 435.3 23H450.3Q451.7 23 452.4 23.6Q453.1 24.2 453.1 25.1Q453.1 25.7 452.9 26Q452.7 26.4 452.2 26.9Q451.6 27.5 451.3 28.1Q451 28.6 451 29.4Q451 29.8 451.1 30.0L453.4 44L461.4 29.8Q463.5 26 465.5 24.4Q467.5 22.8 470.5 22.8Q473.3 22.8 474.9 24.4Q476.6 26 476.6 28.8Q476.6 31 475.7 32.5Q474.7 34.1 473.3 34.9Q471.9 35.7 470.4 35.7ZM513.9 26.6Q513.9 27.5 513.6 28.3L512.1 33.8Q511.6 35.5 510.8 36.1Q510 36.7 508.5 36.7Q507.1 36.7 506.3 36.1Q505.5 35.5 505 34L504.1 30.6Q503.8 29.5 503.4 29.2Q502.9 28.8 501.7 28.8H495.4L492.4 39.5H495.1Q495.5 39.5 496.2 38.9L498.3 37.1Q499.2 36.3 499.8 35.9Q500.5 35.6 501.4 35.6Q502.5 35.6 503.2 36.1Q503.9 36.7 503.9 37.6Q503.9 37.9 503.8 38.3L501.3 46.7Q501 48.0 500.1 48.6Q499.2 49.3 498.2 49.3Q496.5 49.3 495.7 47.5L494.7 45.4Q494.2 44.5 493.3 44.5H491.0L487.5 57.2H492.7Q493.9 57.2 494.8 56.8Q495.6 56.3 496.6 55.2L500.2 51.2Q501.2 50.2 502.1 49.8Q502.9 49.3 504.2 49.3Q505.5 49.3 506.4 49.9Q507.2 50.5 507.2 51.7Q507.2 52.2 507 52.9L505.3 58.9Q504.6 61.2 503.4 62.1Q502.1 63.0 499.7 63.0H471.1Q469.8 63.0 469.1 62.6Q468.4 62.2 468.4 61.4Q468.4 61.1 468.6 60.7Q468.9 60.0 469.4 59.6Q469.9 59.3 470.1 59.2Q471 58.6 471.6 58Q472.2 57.4 472.6 55.9L480 30.1Q480.3 29.3 480.3 28.6Q480.3 27.9 480 27.4Q479.8 26.9 479.4 26.4Q478.9 25.6 478.9 25.1Q478.9 25 479.0 24.5Q479.2 23.7 480.1 23.4Q480.9 23 482.5 23H509.2Q511.4 23 512.6 24.0Q513.9 25 513.9 26.6ZM559.9 24.6Q559.9 25 559.9 25.2Q559.7 25.8 559.3 26.1Q559 26.5 558.3 26.9Q557.4 27.4 556.8 28.1Q556.2 28.7 555.8 30.1L548.4 56.8Q547.3 60.4 545.8 61.8Q544.3 63.2 541.6 63.2Q539.2 63.2 537.6 61.8Q536.0 60.4 534.6 57.5L525.6 38.4L520.5 55.9Q520.3 56.7 520.3 57.3Q520.3 58.1 520.6 58.6Q520.9 59.1 521.4 59.6Q522 60.4 522 61Q522 61.3 522 61.5Q521.7 62.3 520.9 62.7Q520 63.0 518.4 63.0H511.8Q509.4 63.0 509.4 61.4Q509.4 61 509.4 60.8Q509.6 60.2 510 59.9Q510.3 59.6 511 59.2Q511.9 58.6 512.5 58Q513.1 57.3 513.5 55.9L521.1 29L520.2 27.0Q519.6 25.8 519.6 24.9Q519.6 23 522 23H530.8Q532.8 23 533.8 23.9Q534.7 24.8 535.9 27.0L544.6 44.6L548.8 30.1Q549 29.3 549 28.7Q549 28 548.7 27.5Q548.4 26.9 547.9 26.4Q547.3 25.6 547.3 25.1Q547.3 24.7 547.3 24.5Q547.6 23.7 548.4 23.4Q549.3 23 550.9 23H557.5Q559.9 23 559.9 24.6ZM606.2 25.7Q606.2 26.6 605.8 27.8L604.4 32.7Q603.7 34.9 602.8 35.8Q601.8 36.7 600 36.7Q598.5 36.7 597.7 35.9Q596.9 35.2 596.2 33.5L595.2 31Q594.7 29.9 594.1 29.5Q593.6 29 592.5 29H591.1L583.5 55.9Q583.3 56.6 583.3 57.2Q583.3 58 583.5 58.4Q583.7 58.9 584.1 59.5Q584.7 60.3 584.7 60.8Q584.7 61 584.5 61.4Q584.2 62.2 583.4 62.6Q582.5 62.9 580.9 62.9H566.8Q565.5 62.9 564.8 62.5Q564.1 62.1 564.1 61.3Q564.1 61 564.3 60.6Q564.6 60.1 564.9 59.8Q565.2 59.5 565.9 59.1Q566.8 58.6 567.4 57.9Q568 57.2 568.4 55.9L576 29H574.6Q573.3 29 572.4 29.5Q571.6 29.9 570.6 31L568.6 33.5Q567.3 35.1 566 35.9Q564.7 36.7 563.2 36.7Q561.8 36.7 561 36.0Q560.2 35.3 560.2 34Q560.2 33.4 560.4 32.7L562 27.2Q562.5 25.6 563.1 24.7Q563.7 23.8 564.8 23.4Q565.9 23 567.9 23H602.9Q606.2 23 606.2 25.7ZM644.7 26.6Q644.7 27.5 644.5 28.3L642.9 33.8Q642.5 35.5 641.7 36.1Q640.9 36.7 639.4 36.7Q637.9 36.7 637.1 36.1Q636.3 35.5 635.9 34L634.9 30.6Q634.6 29.5 634.2 29.2Q633.8 28.8 632.6 28.8H626.3L623.3 39.5H625.9Q626.4 39.5 627.1 38.9L629.1 37.1Q630 36.3 630.7 35.9Q631.3 35.6 632.3 35.6Q633.4 35.6 634.1 36.1Q634.8 36.7 634.8 37.6Q634.8 37.9 634.6 38.3L632.2 46.7Q631.8 48.0 630.9 48.6Q630.1 49.3 629.1 49.3Q627.4 49.3 626.5 47.5L625.5 45.4Q625.1 44.5 624.2 44.5H621.9L618.3 57.2H623.6Q624.7 57.2 625.6 56.8Q626.5 56.3 627.5 55.2L631.1 51.2Q632.1 50.2 632.9 49.8Q633.8 49.3 635.1 49.3Q636.4 49.3 637.2 49.9Q638.1 50.5 638.1 51.7Q638.1 52.2 637.9 52.9L636.1 58.9Q635.5 61.2 634.2 62.1Q633 63.0 630.6 63.0H601.9Q600.7 63.0 600 62.6Q599.3 62.2 599.3 61.4Q599.3 61.1 599.5 60.7Q599.7 60.0 600.3 59.6Q600.8 59.3 600.9 59.2Q601.9 58.6 602.5 58Q603.1 57.4 603.5 55.9L610.9 30.1Q611.1 29.3 611.1 28.6Q611.1 27.9 610.9 27.4Q610.7 26.9 610.3 26.4Q609.7 25.6 609.7 25.1Q609.7 25 609.9 24.5Q610.1 23.7 610.9 23.4Q611.8 23 613.4 23H640Q642.3 23 643.5 24.0Q644.7 25 644.7 26.6Z"/></svg>';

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
