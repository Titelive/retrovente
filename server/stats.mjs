/* ===== Vues et favoris des annonces en ligne =====
   Le Bon Coin (« Mes annonces ») et eBay (Seller Hub, annonces en cours) affichent pour chaque annonce son nombre de
   vues et de mises en favori (eBay : « observateurs »). L'app Mac les relève en arrière-plan, l'extension quand la
   personne passe sur ces pages ; RetroRevente les range dans la fiche de l'article dont le lien correspond :
     stats: { lbc: { url, vues, favoris, at, hist: [{ j, v, f }] }, ebay: { … } }
   « hist » garde une valeur par jour (90 jours) : ce qui a bougé cette semaine, et la courbe de la fiche (app Mac).
   « histPrix: [{ j, p }] », à part dans la fiche, garde les changements du prix demandé (voir majHistPrix). */

export const SITES_STATS = ["lbc", "ebay"];
const JOURS_HIST = 90, MAX_HIST_PRIX = 60;

/** Identifiant numérique de l'annonce dans son lien (Le Bon Coin : /ad/<catégorie>/<id>, eBay : /itm/[titre/]<id>). */
export function idAnnonce(site, url) {
  const s = String(url || "");
  const m = site === "ebay" ? /\/itm\/(?:[^/?#]+\/)?(\d{9,15})(?:[/?#]|$)/.exec(s) : /\/ad\/[a-z_]+\/(\d{6,})(?:[/?#]|$)/.exec(s);
  return m ? m[1] : "";
}

const compte = (x) => { const n = Number(x); return Number.isFinite(n) && n >= 0 && n < 1e8 ? Math.round(n) : null; };

/** Lien propre d'une annonce lue sur « Mes annonces » ou Seller Hub (rien d'autre n'est accepté). */
export function lienLu(site, url, id) {
  try {
    const u = new URL(String(url || ""));
    if (site === "ebay") return /(^|\.)ebay\.fr$/i.test(u.hostname) && idAnnonce("ebay", u.href) === id ? `https://www.ebay.fr/itm/${id}` : "";
    const m = /^\/ad\/([a-z_]+)\/(\d{6,15})\/?$/.exec(u.pathname);
    return u.protocol === "https:" && u.hostname === "www.leboncoin.fr" && m && m[2] === id ? `https://www.leboncoin.fr/ad/${m[1]}/${id}` : "";
  } catch { return ""; }
}

/** Lignes reçues (« [{ id, vues, favoris, url?, titre?, prix? }] ») : nettoyées, au plus 500, une par annonce.
    Titre, prix et lien servent à rattacher une annonce encore sans lien et à suivre son prix. */
export function lignesStats(l, site = "lbc") {
  const vus = new Map();
  for (const x of Array.isArray(l) ? l.slice(0, 500) : []) {
    const id = String((x && x.id) || "").replace(/\D/g, "");
    if (id.length < 6 || id.length > 15) continue;
    const vues = compte(x.vues), favoris = compte(x.favoris);
    const p = Number(x.prix), prix = Number.isFinite(p) && p >= 1 && p <= 100000 ? Math.round(p) : null;
    const titre = typeof x.titre === "string" ? x.titre.replace(/\s+/g, " ").trim().slice(0, 200) : "";
    const url = x.url ? lienLu(site, x.url, id) : "";
    if (vues == null && favoris == null && prix == null && !(url && titre)) continue;
    const r = { id, vues, favoris };
    if (prix != null) r.prix = prix;
    if (titre) r.titre = titre;
    if (url) r.url = url;
    vus.set(id, r);
  }
  return [...vus.values()];
}

/* ===== Annonces encore sans lien, retrouvées par leur titre =====
   « Mes annonces » ne montre que tes annonces : une annonce dont le titre reprend celui d'une fiche à vendre sans lien
   est la sienne (même règle que l'extension sur cette page). Un jeu ↔ une annonce, et rien si deux fiches se valent. */
const VIDES = new Set(("the and les des une pour avec sans pal eur ntsc jeu jeux video version edition complet loose boite cartouche notice " +
  "nintendo sony sega microsoft").split(" "));
export function motsTitre(t) {
  return String(t || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/['’`]/g, "")
    .replace(/[^a-z0-9]+/g, " ").split(" ").filter((m) => m.length >= 3 && !VIDES.has(m));
}
/** Part des mots d'un titre de fiche retrouvés dans le titre de l'annonce (0 à 1), le meilleur des titres de la fiche. */
export function scoreTitre(fiche, titre) {
  const vus = new Set(motsTitre(titre));
  return Math.max(0, ...[fiche.titreAnnonce, fiche.titre].filter(Boolean).map((t) => {
    const m = motsTitre(t); return m.length ? m.filter((x) => vus.has(x)).length / m.length : 0;
  }));
}
/** Fiches (id → ligne) à rattacher : seulement des paires nettes, au moins 75 % des mots, le même prix départage. */
export function associerAnnonces(lignes, fiches, seuil = 0.75) {
  const paires = [];
  for (const l of lignes) {
    if (!l.url || !l.titre) continue;
    for (const f of fiches) {
      const s = scoreTitre(f, l.titre); if (s < seuil) continue;
      const memePrix = l.prix != null && f.prixDemande != null && Math.round(f.prixDemande) === l.prix;
      paires.push({ l, f, s: s + (memePrix ? 0.5 : 0) });
    }
  }
  paires.sort((a, b) => b.s - a.s);
  const annonces = new Set(), pris = new Map();
  for (const p of paires) {
    if (annonces.has(p.l.id) || pris.has(p.f.id)) continue;
    // deux fiches aussi proches pour la même annonce (ou deux annonces pour la même fiche) : on ne devine pas
    if (paires.some((q) => q !== p && ((q.l.id === p.l.id && !pris.has(q.f.id)) || (q.f.id === p.f.id && !annonces.has(q.l.id))) && q.s === p.s)) { annonces.add(p.l.id); pris.set(p.f.id, null); continue; }
    annonces.add(p.l.id); pris.set(p.f.id, p.l);
  }
  for (const [k, v] of pris) if (!v) pris.delete(k);
  return pris;
}

/** Nouvelle entrée de stats d'un site pour une fiche ; une valeur absente garde la précédente. */
export function majStats(avant, url, l, quand = new Date()) {
  const a = avant && avant.url === url ? avant : null;
  const vues = l.vues != null ? l.vues : a ? a.vues : null, favoris = l.favoris != null ? l.favoris : a ? a.favoris : null;
  const j = quand.toISOString().slice(0, 10);
  const hist = (a && Array.isArray(a.hist) ? a.hist : []).filter((h) => h && h.j !== j && h.j >= jourAvant(quand, JOURS_HIST));
  hist.push({ j, v: vues, f: favoris });
  hist.sort((x, y) => (x.j < y.j ? -1 : 1));
  return { url, vues, favoris, at: quand.toISOString(), hist };
}
const jourAvant = (d, n) => new Date(d.getTime() - n * 864e5).toISOString().slice(0, 10);

/** Les stats gardées quand la fiche est réécrite : seulement celles du lien encore en place. */
export function garderStats(stats, annonce, annonceEbay) {
  if (!stats || typeof stats !== "object") return null;
  const r = {};
  if (stats.lbc && annonce && stats.lbc.url === annonce) r.lbc = stats.lbc;
  if (stats.ebay && annonceEbay && stats.ebay.url === annonceEbay) r.ebay = stats.ebay;
  return Object.keys(r).length ? r : null;
}

/** Évolution sur n jours (vues et favoris gagnés), d'après l'historique. */
export function evolution(e, n = 7, quand = new Date()) {
  if (!e || !Array.isArray(e.hist) || !e.hist.length) return null;
  const limite = jourAvant(quand, n), base = e.hist.find((h) => h.j >= limite) || null;
  if (!base) return null;
  return { vues: e.vues != null && base.v != null ? e.vues - base.v : null, favoris: e.favoris != null && base.f != null ? e.favoris - base.f : null, depuis: base.j };
}

/* ===== Prix demandé au fil du temps =====
   Une entrée par changement (la dernière valeur du jour). Une fiche d'avant ce suivi commence au jour de sa dernière
   modification : son prix n'a pas pu changer depuis sans la modifier. Rien n'est supposé avant cette date. */
/** avant : { prixDemande, histPrix, modifie } de la fiche en base (null à la création) ; prix : le nouveau prix demandé. */
export function majHistPrix(avant, prix, quand = new Date()) {
  const j = quand.toISOString().slice(0, 10), a = avant || {};
  let h = (Array.isArray(a.histPrix) ? a.histPrix : []).filter((x) => x && x.j && x.p != null);
  if (!h.length && a.prixDemande != null) h = [{ j: String(a.modifie || "").slice(0, 10) || j, p: a.prixDemande }];
  if (prix != null && (!h.length || h[h.length - 1].p !== prix)) {
    h = h.filter((x) => x.j !== j);
    // changé puis remis le même jour : il n'a pas bougé
    if (!h.length || h[h.length - 1].p !== prix) h.push({ j, p: prix });
  }
  return h.slice(-MAX_HIST_PRIX);
}
