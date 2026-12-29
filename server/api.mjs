// API de l'appli (/api/…). Réponses JSON ; session par cookie (voir auth.mjs).
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import { db, now, month, bump, usageOf, usageTotal, allow, photoPath, tx } from "./db.mjs";
import { retoucher } from "./photo.mjs";
import { hashPass, checkPass, validEmail, createSession, sessionCookie, currentUser, endSession, endAllSessions, makeReset, useReset, sendMail, createExtKey, extUser, endExtKeys, countExtKeys } from "./auth.mjs";
import { rights, isAdmin, PLANS, SEUIL_VENTES, SEUIL_MONTANT, CGV_VERSION, TEINTES, teinteDe } from "./plans.mjs";
import * as ia from "./ia.mjs";
import { ESSAI, ouvrirEssai, essaiOuvert, jetable } from "./essai.mjs";
import { ETAT_LBC_DE_CARTE } from "./cartes.mjs";
import { infosJeu } from "./jeux.mjs";
import { infosFilm, formatFilm, formatCourt, editionTexte } from "./films.mjs";
import { typeConnecte, batterieTexte, phraseConnecte, fourniTexte } from "./connectes.mjs";
import * as stripe from "./stripe.mjs";
import { IDS_TRANSPORTEURS, numeroSuivi, devinerTransporteur, suiviAuto, etatLaPoste } from "./colis.mjs";
import { coteLot, repartir, resumeLot, annonceLotSimple, majPhrasePrix, majPrixUnitaires, majPrixCite, sansPrixLigne, suggestionsLocales, rondLot, valeurArticle, MIN_LOT, MAX_LOT } from "./lots.mjs";
import { normaliserProfil, lireProfil } from "./profil.mjs";
import { SITES_STATS, idAnnonce, lignesStats, majStats, garderStats, associerAnnonces, majHistPrix } from "./stats.mjs";

const { txt, prix, jour, parmi, lien } = ia;
const STATUTS = ["en_vente", "reserve", "vendu", "envoye", "recu", "retire"];
const REMISES = ["main_propre", "envoi", ""];
const FAIR_USE = 600;   // appels IA par mois, plafond de bon usage des formules illimitées

const SITE = () => (process.env.SITE_URL || "https://retrorevente.fr").replace(/\/$/, "");
const secure = () => process.env.COOKIE_INSECURE !== "1";

export class HttpError extends Error { constructor(status, msg, extra) { super(msg); this.status = status; this.extra = extra; } }
const fail = (status, msg, extra) => { throw new HttpError(status, msg, extra); };

/* ===== Fiches ===== */
function nettoyer(v, avant) {
  const titre = txt(v.titre, 160);
  const categorie = parmi(v.categorie, ia.CATEGORIES, "jeux"), carte = categorie === "cartes", film = categorie === "films";
  const connecte = categorie === "connectes", objet = connecte || categorie === "autres";   // objets du quotidien : ni jeu, ni carte, ni film
  if (!titre) fail(400, carte ? "Indique le nom de la carte." : film ? "Indique le titre du film." : connecte ? "Indique le modèle de l'objet." : objet ? "Indique le nom de l'objet." : "Indique le nom du jeu.");
  const statut = parmi(v.statut, STATUTS, "en_vente");
  const auj = new Date().toISOString().slice(0, 10);
  const etatCarte = carte ? parmi(v.etatCarte, ia.ETATS_CARTE, "") : "";
  const remise = parmi(v.remise, REMISES, "");
  // Le colis (vendu ou envoyé, pas en main propre) : transporteur, numéro de suivi, date de livraison, dernier état lu.
  const colis = ["vendu", "envoye", "recu"].includes(statut) && remise !== "main_propre";
  const suivi = colis ? numeroSuivi(v.suivi) : "", transporteur = colis ? parmi(v.transporteur, IDS_TRANSPORTEURS, "") || devinerTransporteur(suivi) : "";
  const memeColis = avant && suivi && avant.suivi === suivi && avant.transporteur === transporteur;
  return {
    titre,
    categorie,
    // Cartes Pokémon : plateforme = extension, region = langue ; l'état Le Bon Coin suit l'état collectionneur s'il manque.
    ...(carte ? { numero: txt(v.numero, 20), rarete: txt(v.rarete, 40), edition: txt(v.edition, 40), gradation: txt(v.gradation, 30), etatCarte } : {}),
    // Films : plateforme = format (Blu-Ray 4K UHD, Blu-Ray, DVD…), region = langues et zone, edition = steelbook, collector…
    ...(film ? { annee: /^(18|19|20)\d{2}$/.test(String(v.annee || "").trim()) ? String(v.annee).trim() : "", realisateur: txt(v.realisateur, 80), edition: txt(v.edition, 80) } : {}),
    // Objets connectés : plateforme = type d'appareil, region = couleur, annee = année d'achat, edition = ce qui est fourni,
    // batterie (« 92 % » ou texte libre), reinit = « oui » s'il est réinitialisé et retiré du compte du vendeur. Autres objets : marque.
    ...(objet ? { marque: txt(v.marque, 40) } : {}),
    ...(connecte ? { annee: /^20\d{2}$/.test(String(v.annee || "").trim()) ? String(v.annee).trim() : "", edition: txt(v.edition, 160), batterie: batterieTexte(v.batterie), reinit: v.reinit === "oui" || v.reinit === true ? "oui" : "" } : {}),
    // Jeux, consoles, accessoires : rareté sur le marché de l'occasion, établie automatiquement (voir rareteAuto).
    ...(carte || film || objet ? {} : rareteDe(v, avant, titre)),
    plateforme: film ? formatFilm(txt(v.plateforme, 60)) : connecte ? typeConnecte(txt(v.plateforme, 60), titre) : txt(v.plateforme, 60), region: txt(v.region, 30),
    etat: parmi(v.etat, ia.ETATS, "") || (carte ? ETAT_LBC_DE_CARTE[etatCarte] || "" : ""), contenu: carte || film || objet ? "" : parmi(v.contenu, ia.CONTENUS, ""),
    prixAchat: prix(v.prixAchat), prixDemande: prix(v.prixDemande), prixVente: prix(v.prixVente), frais: prix(v.frais),
    // Prix non négociable : dit dans l'annonce, et toute offre reçoit une réponse automatique (app Mac).
    prixFerme: v.prixFerme === true || v.prixFerme === "oui",
    // Format de vente eBay : prix fixe (par défaut, rien n'est gardé) ou enchère (prix de départ, durée, achat immédiat).
    ...venteEbay(v),
    statut,
    dateMiseEnVente: jour(v.dateMiseEnVente) || (avant && avant.dateMiseEnVente) || auj,
    dateVente: ["vendu", "envoye", "recu"].includes(statut) ? (jour(v.dateVente) || (avant && avant.dateVente) || auj) : "",
    remise, transporteur, suivi, livreLe: colis ? jour(v.livreLe) : "",
    ...(memeColis && avant.suiviEtat ? { suiviEtat: avant.suiviEtat } : {}),
    titreAnnonce: txt(v.titreAnnonce, 100), texteAnnonce: txt(v.texteAnnonce, 4000) && avecPrixFerme(txt(v.texteAnnonce, 4000), v.prixFerme === true || v.prixFerme === "oui"),
    annonce: lien(v.annonce), annonceEbay: ebayOuErreur(v.annonceEbay), notes: txt(v.notes, 1000),
    // Pour le vendeur seulement, jamais dans une annonce : où l'objet est rangé, et les photos de preuve d'envoi (elles ne
    // s'écrivent que par /api/objets/<id>/preuves, jamais par la fiche).
    rangement: txt(v.rangement, 80).replace(/\s+/g, " "), ...(preuvesDe(avant).length ? { preuves: preuvesDe(avant) } : {}),
    origine: parmi(v.origine, ORIGINES, "origine"), modif: txt(v.modif, 160), particularites: txt(v.particularites, 300),
    // Défauts vus par l'IA sur les photos (film du boîtier déchiré, jaquette pliée…) : repris par la cote et l'annonce.
    defauts: ia.lireDefautsFiche(v.defauts),
    cote: ia.coteDe(v.cote),
    // Promo finie (prix neuf revenu à la normale, voir surveillerNeufs) : gardé tant qu'une nouvelle cote ne voit pas une autre promo.
    ...(avant && avant.neufVerifie ? { neufVerifie: avant.neufVerifie } : {}),
    ...(avant && avant.neufRevenu && !(v.cote && v.cote.neuf && v.cote.neuf.alerte && String(v.cote.date || "") > avant.neufRevenu.date) ? { neufRevenu: avant.neufRevenu } : {}),
    // Fiche du jeu : ma note (0 à 5 étoiles, 0 = pas notée) et le jeu IGDB choisi à la main quand la recherche s'est trompée.
    note: Math.max(0, Math.min(5, Math.round(Number(v.note) || 0))),
    jeuRef: /^\d{1,9}$/.test(String(v.jeuRef || "")) ? String(v.jeuRef) : "",
    ia: !!(v.ia || (avant && avant.ia)),
    photo: !!(avant && photosDe(avant).length),
    photos: ordrePhotos(v.photos, avant),
    // Lots : la composition ne change que par /api/lots (jamais par la fiche), on la reprend telle quelle.
    ...(avant && Array.isArray(avant.articles) ? { articles: avant.articles, theme: avant.theme || null, ...(avant.alerte ? { alerte: avant.alerte } : {}), ...(avant.annonceGeneree ? { annonceGeneree: avant.annonceGeneree } : {}), ...(avant.mosaiqueAFaire ? { mosaiqueAFaire: true } : {}) } : {}),
    // Un article peut être dans plusieurs lots tant qu'il n'est pas vendu (« lots ») ; « lot » est l'ancien champ, à un seul lot.
    ...(lotsIds(avant).length ? { lots: lotsIds(avant) } : {}),
    ...(exLotsIds(avant).length ? { exLots: exLotsIds(avant) } : {}),
    // Lots quittés à la vente de l'article : leurs annonces sont à effacer sur les sites (encart, jusqu'à « C'est fait »)
    ...(avant && Array.isArray(avant.lotsAEffacer) && avant.lotsAEffacer.length ? { lotsAEffacer: avant.lotsAEffacer } : {}),
    // Vues et favoris relevés sur les sites : ils ne s'écrivent que par /api/stats, et suivent le lien de l'annonce.
    ...statsGardees(avant, v),
  };
}
export const DUREES_EBAY = [1, 3, 5, 7, 10];
export function venteEbay(v) {
  if (v.formatEbay !== "enchere") return {};
  const d = Number(v.dureeEbay);
  return { formatEbay: "enchere", departEbay: prix(v.departEbay), dureeEbay: DUREES_EBAY.includes(d) ? d : 7, immediatEbay: prix(v.immediatEbay) };
}
function statsGardees(avant, v) {
  const s = avant && garderStats(avant.stats, lien(v.annonce), ebayOuErreur(v.annonceEbay));
  return s ? { stats: s } : {};
}
/* ===== Ventes envoyées qui traînent en « Vendu » ou « Envoyé » =====
   Un colis met quelques jours, et Le Bon Coin comme eBay versent l'argent quelques jours après la livraison. Une vente
   envoyée (pas en main propre) d'il y a plus de JOURS_RECU jours est donc arrivée : elle passe en « Reçu » toute seule,
   marquée recuAuto pour la distinguer d'une livraison vue chez le transporteur. Les anciennes ventes sont rattrapées
   d'un coup, à la lecture de la liste. */
export const JOURS_RECU = 14;
export function recuEstime(v, quand = new Date()) {
  if (!["vendu", "envoye"].includes(v.statut) || v.remise === "main_propre" || !v.dateVente) return false;
  // statut remis à la main il y a moins de 2 jours (colis encore en route) : on n'y touche pas
  const modif = Date.parse(v.modifie || ""); if (Number.isFinite(modif) && quand - modif < 2 * 864e5) return false;
  return quand - new Date(v.dateVente + "T12:00:00Z") >= JOURS_RECU * 864e5;
}
/* Annonces « prix non négociable » écrites avant que la phrase soit gardée dans le texte : rattrapées au démarrage
   (une seule écriture par fiche, rien ne change ensuite). Ventes conclues laissées telles quelles. */
export function rattraperPrixFerme() {
  const faits = [];
  tx(() => {
    for (const r of db.prepare("SELECT id, user_id, data FROM items").all()) {
      const d = JSON.parse(r.data);
      if (!d.prixFerme || !d.texteAnnonce || VENDU(d.statut)) continue;
      const t = avecPrixFerme(d.texteAnnonce, true);
      if (t === d.texteAnnonce) continue;
      ecrire(r.user_id, { ...d, id: r.id, texteAnnonce: t });
      faits.push({ id: r.id, titre: d.titre, annonce: d.annonce || "" });
    }
  });
  if (faits.length) console.log("Prix non négociable ajouté au texte de " + faits.length + " annonce(s) : " + faits.map((x) => x.titre + (x.annonce ? " (" + x.annonce + ")" : "")).join(" ; "));
  return faits;
}
/* Phrases toutes faites écrites par l'IA avant la correction de décembre 2026 (« Étiquette propre et bien lisible » sur un
   accessoire sans étiquette, « plastique sans jaunissement », « d'origine, testé et fonctionnel » écrit deux fois) : retirées
   une seule fois au démarrage, dans le texte de l'annonce et les notes. Les annonces déjà publiées sur Le Bon Coin (lien
   renseigné) et les ventes conclues ne sont pas touchées : elles sont seulement listées dans le journal. */
const CORRECTION_PHRASES = "phrases-toutes-faites-2026-12";
export function corrigerPhrasesToutesFaites() {
  db.exec("CREATE TABLE IF NOT EXISTS corrections (nom TEXT PRIMARY KEY, at TEXT NOT NULL)");
  if (db.prepare("SELECT 1 FROM corrections WHERE nom = ?").get(CORRECTION_PHRASES)) return null;
  const faits = [], publiees = [];
  tx(() => {
    for (const r of db.prepare("SELECT id, user_id, data FROM items").all()) {
      const d = JSON.parse(r.data);
      if (VENDU(d.statut)) continue;
      const photoEtiquette = (Array.isArray(d.photos) ? d.photos : []).some((p) => p && /[ée]tiquette/i.test(p.legende || ""));
      const o = { sansEtiquette: ia.etiquetteImpossible(d) || (ia.etiquetteIncertaine(d) && !photoEtiquette), etat: d.etat || "" };
      const texte = d.texteAnnonce ? ia.sansPhrasesInventees(d.texteAnnonce, o) : d.texteAnnonce;
      const notes = d.notes ? ia.sansPhrasesInventees(d.notes, { ...o, etat: "" }) : d.notes;
      if (texte === d.texteAnnonce && notes === d.notes) continue;
      if (d.annonce) { publiees.push({ id: r.id, titre: d.titre, annonce: d.annonce }); continue; }
      db.prepare("UPDATE items SET data = ? WHERE id = ? AND user_id = ?").run(JSON.stringify({ ...d, texteAnnonce: texte, notes }), r.id, r.user_id);   // sans changer la date de modification (elle sert aussi d'adresse aux photos)
      faits.push({ id: r.id, titre: d.titre });
    }
    db.prepare("INSERT INTO corrections(nom, at) VALUES (?, ?)").run(CORRECTION_PHRASES, now());
  });
  console.log(`Phrases toutes faites retirées de ${faits.length} fiche(s)${faits.length ? " : " + faits.map((x) => x.titre).join(" ; ") : ""}.` +
    (publiees.length ? ` Laissées telles quelles car déjà publiées sur Le Bon Coin : ${publiees.map((x) => x.titre + " (" + x.annonce + ")").join(" ; ")}.` : ""));
  return { faits, publiees };
}
/* Légendes de photos inventées (« étiquette intacte » sur un Expansion Pak, « pas le Memory Expansion Pak », mauvaise face) :
   corrigées une seule fois au démarrage, dans les légendes et dans le bloc « Photos : » du texte. Même règle que plus haut :
   annonces publiées sur Le Bon Coin et ventes conclues laissées telles quelles, seulement listées dans le journal. */
const CORRECTION_LEGENDES = "legendes-inventees-2026-12-29";   // nom changé à chaque nouvelle règle : repassée une fois (photos illisibles, « côté » → « tranche »)
const BLOC_PHOTOS = /(\n*Photos :\n)((?:\d+\. [^\n]*(?:\n|$))*)/;
export function corrigerLegendes() {
  db.exec("CREATE TABLE IF NOT EXISTS corrections (nom TEXT PRIMARY KEY, at TEXT NOT NULL)");
  if (db.prepare("SELECT 1 FROM corrections WHERE nom = ?").get(CORRECTION_LEGENDES)) return null;
  const faits = [], publiees = [];
  tx(() => {
    for (const r of db.prepare("SELECT id, user_id, data FROM items").all()) {
      const d = JSON.parse(r.data);
      if (VENDU(d.statut)) continue;
      let photos = d.photos;
      if (Array.isArray(d.photos)) {
        const legs = ia.tranchesOpposees(d.photos.map((p) => (p && p.legende ? ia.legendeSure(p.legende, d) : p && p.legende)));
        photos = d.photos.map((p, k) => (p && p.legende ? { ...p, legende: legs[k] } : p));
      }
      const texte = typeof d.texteAnnonce === "string" ? d.texteAnnonce.replace(BLOC_PHOTOS, (_, tete, lignes) => {
        const l = lignes.split("\n").map((x) => { const m = /^(\d+)\. (.*)$/.exec(x); return m ? { n: m[1], t: ia.legendeSure(m[2], d) } : { brut: x }; });
        const t = ia.tranchesOpposees(l.map((x) => x.t ?? ""));
        return tete + l.map((x, k) => (x.brut != null ? x.brut : t[k] ? x.n + ". " + t[k] : null)).filter((x) => x !== null).join("\n");
      }) : d.texteAnnonce;
      if (texte === d.texteAnnonce && JSON.stringify(photos) === JSON.stringify(d.photos)) continue;
      if (d.annonce) { publiees.push({ id: r.id, titre: d.titre, annonce: d.annonce }); continue; }
      db.prepare("UPDATE items SET data = ? WHERE id = ? AND user_id = ?").run(JSON.stringify({ ...d, photos, texteAnnonce: texte }), r.id, r.user_id);   // sans changer la date de modification
      faits.push({ id: r.id, titre: d.titre });
    }
    db.prepare("INSERT INTO corrections(nom, at) VALUES (?, ?)").run(CORRECTION_LEGENDES, now());
  });
  console.log(`Légendes corrigées dans ${faits.length} fiche(s)${faits.length ? " : " + faits.map((x) => x.titre).join(" ; ") : ""}.` +
    (publiees.length ? ` Laissées telles quelles car déjà publiées sur Le Bon Coin : ${publiees.map((x) => x.titre + " (" + x.annonce + ")").join(" ; ")}.` : ""));
  return { faits, publiees };
}
function recusAuto(uid) {
  const l = listItems(uid).filter((v) => recuEstime(v));
  if (l.length) tx(() => { for (const v of l) ecrire(uid, { ...v, statut: "recu", recuAuto: true }); });
  return l.length;
}
/** Relevé de « Mes annonces » ou de Seller Hub : vues et favoris rangés dans les fiches dont le lien correspond, prix
    demandé aligné sur celui de l'annonce en ligne, et annonces encore sans lien rattachées à leur fiche par le titre. */
function enregistrerStats(uid, b) {
  const site = SITES_STATS.includes(b && b.site) ? b.site : "", l = lignesStats(b && b.annonces, site);
  if (!site) fail(400, "Site inconnu.");
  const champ = site === "ebay" ? "annonceEbay" : "annonce", parId = new Map(l.map((x) => [x.id, x]));
  const quand = new Date(), faits = [], liees = [], prixMaj = [];
  tx(() => {
    const lignes = db.prepare("SELECT id, data, updated FROM items WHERE user_id = ?").all(uid).map((r) => ({ id: r.id, modifie: r.updated, d: JSON.parse(r.data) }));
    const enLigne = (d) => ["en_vente", "reserve"].includes(d.statut);
    const dejaLiees = new Set(lignes.map((r) => idAnnonce(site, r.d[champ])).filter(Boolean));
    const libres = lignes.filter((r) => enLigne(r.d) && !r.d[champ]).map((r) => ({ id: r.id, titre: r.d.titre, titreAnnonce: r.d.titreAnnonce, prixDemande: r.d.prixDemande }));
    const asso = associerAnnonces(l.filter((x) => !dejaLiees.has(x.id)), libres);
    for (const { id, modifie, d } of lignes) {
      const nouveau = asso.get(id), url = d[champ] || (nouveau ? nouveau.url : ""), x = url && parId.get(idAnnonce(site, url));
      if (!x) continue;
      let modifiee = false;
      if (nouveau) { d[champ] = url; modifiee = true; liees.push({ id, titre: d.titre || "" }); }
      // le prix affiché sur l'annonce en ligne est celui que voient les acheteurs : la fiche le suit
      if (x.prix != null && enLigne(d) && (d.prixDemande == null || Math.round(d.prixDemande) !== x.prix)) {
        d.histPrix = majHistPrix({ ...d, modifie }, x.prix, quand);
        prixMaj.push({ id, titre: d.titre || "", avant: d.prixDemande ?? null, apres: x.prix });
        d.prixDemande = x.prix; modifiee = true;
      }
      const st = d.stats && typeof d.stats === "object" ? d.stats : {}, avant = st[site];
      const aStats = x.vues != null || x.favoris != null;
      const n = aStats ? majStats(avant, url, x, quand) : null;
      // stats identiques et relevé récent (moins d'une heure) : rien à écrire pour elles
      const statsPareilles = !n || (avant && avant.url === url && avant.vues === n.vues && avant.favoris === n.favoris && quand - new Date(avant.at) < 3600e3);
      if (!statsPareilles) d.stats = { ...st, [site]: n };
      if (!d.histPrix) d.histPrix = majHistPrix({ ...d, modifie }, d.prixDemande, quand);   // fiche d'avant le suivi du prix
      if (statsPareilles && !modifiee) { faits.push(id); continue; }
      // un relevé de stats seul ne compte pas comme une modification de la fiche ; un lien ou un prix repris, si
      if (modifiee) db.prepare("UPDATE items SET data = ?, updated = ? WHERE id = ? AND user_id = ?").run(JSON.stringify(d), now(), id, uid);
      else db.prepare("UPDATE items SET data = ? WHERE id = ? AND user_id = ?").run(JSON.stringify(d), id, uid);
      faits.push(id);
    }
  });
  return { ok: true, site, recus: l.length, maj: faits.length, ids: faits, liees, prix: prixMaj };
}
/* ===== Rareté des jeux, établie automatiquement =====
   Elle vient de l'IA : à la reconnaissance photo, puis de la recherche des prix (plus juste, d'après le marché) ; l'appli
   la renvoie avec la fiche. Une fiche sans rareté (saisie à la main, ou d'avant la rareté) est estimée en arrière-plan.
   Elle suit le jeu : nom, console, région ou contenu changés, elle est estimée à nouveau. */
const cleJeu = (v) => [v.titre, v.plateforme, v.region, v.contenu].map((x) => String(x || "").trim().toLowerCase()).join("|");
function rareteDe(v, avant, titre) {
  let r = parmi(v.rareteJeu, ia.RARETES_JEU, "");
  if (avant && avant.rareteJeu) {
    const memeJeu = cleJeu({ ...v, titre }) === cleJeu(avant), ancienne = avant.rareteV !== ia.RARETE_V;
    // la valeur renvoyée par l'appli est celle déjà enregistrée : gardée pour le même jeu (si elle vient du calcul actuel),
    // sinon estimée à nouveau ; une valeur nouvelle (reconnaissance, cote) est prise telle quelle
    if (r === avant.rareteJeu && (!memeJeu || ancienne)) r = "";
    else if (!r && memeJeu && !ancienne) r = avant.rareteJeu;
  }
  r = ia.rareteVraisemblable(r, { ...v, titre });
  return r ? { rareteJeu: r, rareteV: ia.RARETE_V } : { rareteJeu: "" };
}
const SANS_RARETE = (it) => it && !estLot(it) && !["cartes", "films", "connectes", "autres"].includes(it.categorie) && (!it.rareteJeu || it.rareteV !== ia.RARETE_V) && it.titre && it.rareteEssai !== ia.RARETE_V + "|" + cleJeu(it);
const RARETE_FILE = [], RARETE_EN_COURS = new Set();
let rareteActifs = 0;
export function rareteAuto(uid, id) {
  const k = uid + ":" + id;
  if (RARETE_EN_COURS.has(k) || RARETE_EN_COURS.size > 500) return;
  RARETE_EN_COURS.add(k); RARETE_FILE.push({ uid, id, k }); rareteSuivante();
}
function rareteSuivante() {
  while (rareteActifs < 2 && RARETE_FILE.length) {
    const t = RARETE_FILE.shift(); rareteActifs++;
    (async () => {
      const it = getItem(t.uid, t.id);
      if (!SANS_RARETE(it)) return;
      const r = await ia.estimerRarete(it);
      const r2 = db.prepare("SELECT data FROM items WHERE id = ? AND user_id = ?").get(t.id, t.uid);
      if (!r2) return;
      const d = JSON.parse(r2.data);
      // la fiche a changé pendant l'estimation (autre jeu, ou rareté déjà connue) : on n'y touche pas
      if ((d.rareteJeu && d.rareteV === ia.RARETE_V) || cleJeu(d) !== cleJeu(it)) return;
      // jeu inconnu de l'IA : pas de rareté plutôt qu'une devinette, et pas de nouvel essai tant que le jeu ne change pas
      if (r) { d.rareteJeu = r; d.rareteV = ia.RARETE_V; delete d.rareteEssai; } else { d.rareteJeu = ""; delete d.rareteV; d.rareteEssai = ia.RARETE_V + "|" + cleJeu(d); }   // sans changer la date de modification (elle sert aussi d'adresse aux photos)
      db.prepare("UPDATE items SET data = ? WHERE id = ? AND user_id = ?").run(JSON.stringify(d), t.id, t.uid);
    })().catch((e) => console.error("rareté", e.message)).finally(() => { rareteActifs--; RARETE_EN_COURS.delete(t.k); rareteSuivante(); });
  }
}
/* Prix neuf en promo (Black Friday, soldes) : quand la cote a dit « Pas le moment de vendre », le prix neuf est
   revérifié une fois par jour au plus (30 articles par passage), pendant 60 jours. Dès qu'il est revenu à la normale
   (le prix conseillé repasse sous 80 % du neuf), la fiche le dit et un e-mail prévient le vendeur, une seule fois. */
export async function surveillerNeufs(at = Date.now()) {
  const rows = db.prepare(`SELECT i.id, i.user_id, i.data, u.email FROM items i JOIN users u ON u.id = i.user_id WHERE i.data LIKE '%"alerte":true%'`).all();
  let n = 0;
  for (const r of rows) {
    if (n >= 30) break;
    const d = JSON.parse(r.data), nf = d.cote && d.cote.neuf;
    if (!nf || !nf.alerte || VENDU(d.statut) || d.statut === "retire" || d.neufRevenu) continue;
    if (d.neufVerifie && at - Date.parse(d.neufVerifie) < 20 * 3600e3) continue;
    if (at - Date.parse(d.cote.date) > 60 * 864e5) continue;
    n++;
    const neuf = await ia.prixNeuf(d).catch((e) => { console.error("prix neuf", e.message); return undefined; });
    const r2 = db.prepare("SELECT data FROM items WHERE id = ? AND user_id = ?").get(r.id, r.user_id);
    if (!r2) continue;
    const d2 = JSON.parse(r2.data);
    d2.neufVerifie = new Date(at).toISOString();
    const c = neuf && d2.cote ? ia.coteDe({ ...d2.cote, neuf }) : null;
    if (c && c.neuf) {
      d2.cote = c;
      if (!c.neuf.alerte) {
        d2.neufRevenu = { date: new Date(at).toISOString().slice(0, 10), prix: c.neuf.prix, site: c.neuf.site || "" };
        const nom = [d2.marque && !String(d2.titre).toLowerCase().includes(String(d2.marque).toLowerCase()) ? d2.marque : "", d2.titre].filter(Boolean).join(" ");
        sendMail(r.email, `Les promos sont finies : c'est le moment de vendre ${nom}`, `Bonjour,\n\nBonne nouvelle : le prix neuf de ${nom} est remonté à ${c.neuf.prix} €${c.neuf.site ? " chez " + c.neuf.site : ""}. Ton prix d'occasion${c.conseille != null ? ` (${c.conseille} € conseillés)` : ""} est de nouveau bien en dessous du neuf : les acheteurs vont revenir vers l'occasion.\n\nC'est le bon moment pour le mettre en vente : ${SITE()}/app/?article=${r.id}&onglet=prix\n\nRetroRevente · bonjour@retrorevente.fr · ${SITE()}`).catch((e) => console.error("e-mail prix neuf", e.message));
      }
    }
    db.prepare("UPDATE items SET data = ? WHERE id = ? AND user_id = ?").run(JSON.stringify(d2), r.id, r.user_id);   // sans changer la date de modification
  }
  return n;
}
/* Pour les tests : attend que les estimations en cours soient finies. */
export async function rareteFinie() { while (RARETE_EN_COURS.size) await new Promise((r) => setTimeout(r, 10)); }

/* Lien d'une annonce eBay : https://www.ebay.fr/itm/<numéro> (ou ebay.com, .be, .ch…), ramené à sa forme courte.
   Tout autre lien est refusé (chaîne vide). */
export function lienEbay(v) {
  const t = txt(v, 500);
  if (!t) return "";
  try {
    const u = new URL(/^https?:\/\//i.test(t) ? t : "https://" + t);
    if (!/^https?:$/.test(u.protocol) || u.username || u.password || u.port) return "";
    if (!/^(www\.|m\.)?ebay\.(fr|com|be|ch|ca|de|it|es|co\.uk)$/i.test(u.hostname)) return "";
    const m = /^\/itm\/(?:[^/]+\/)?(\d{9,15})\/?$/.exec(u.pathname) || (/^\/itm\/?$/.test(u.pathname) && /^\d{9,15}$/.test(u.searchParams.get("item") || "") ? [0, u.searchParams.get("item")] : null);
    return m ? `https://www.${u.hostname.replace(/^(www|m)\./i, "").toLowerCase()}/itm/${m[1]}` : "";
  } catch (e) { return ""; }
}
function ebayOuErreur(v) {
  const l = lienEbay(v);
  if (!l && txt(v, 500)) fail(400, "Lien eBay invalide : colle l'adresse de l'annonce, par exemple https://www.ebay.fr/itm/123456789012");
  return l;
}
/* Galerie : item.photos = [{ id, legende }] dans l'ordre d'affichage. « p0 » est la photo historique (fichier <objet>.jpg). */
export const MAX_PHOTOS = 12;
const ORIGINES = ["origine", "non_teste", "modifie", "repro", "hs"];
const photosDe = (it) => (Array.isArray(it.photos) ? it.photos : it.photo ? [{ id: "p0", legende: "" }] : []);
function ordrePhotos(liste, avant) {
  const ex = avant ? photosDe(avant) : [];
  if (!Array.isArray(liste)) return ex;
  const par = new Map(ex.map((x) => [x.id, x])), vus = new Set(), out = [];
  for (const x of liste) { const id = x && String(x.id); if (par.has(id) && !vus.has(id)) { vus.add(id); out.push({ ...par.get(id), legende: txt(x.legende, 200) }); } }
  for (const x of ex) if (!vus.has(x.id)) out.push(x);
  return out;
}
const fichierPhoto = (uid, id, pid) => photoPath(uid, pid === "p0" ? id : id + "-" + pid);
function photosServeur(uid, objet, envoyees) {
  const o = objet && typeof objet === "object" ? objet : {};
  const ids = Array.isArray(o.photoIds) ? o.photoIds.map(String).slice(0, 12) : [];
  if (!/^[a-f0-9]{16}$/.test(String(o.id || "")) || !ids.length) return envoyees;
  const it = getItem(uid, o.id);
  if (!it) return envoyees;
  const connues = new Set(photosDe(it).map((x) => x.id)), l = [];
  for (const pid of ids) {
    const f = connues.has(pid) && fichierPhoto(uid, it.id, pid);
    if (!f || !fs.existsSync(f)) return envoyees;   // une photo manque : on garde l'envoi de l'app, pour que chaque légende reste en face de sa photo
    const d = "data:image/jpeg;base64," + fs.readFileSync(f).toString("base64");
    if (d.length > ia.MAX_PHOTO) return envoyees;
    l.push(d);
  }
  return l;
}
/* Photos de preuve d'un envoi : le jeu, son numéro de série, le colis. Gardées avec la vente en cas de litige, à part de la
   galerie (item.preuves, fichiers <objet>-preuve-<id>.jpg) : ni l'annonce, ni l'extension, ni l'IA, ni les lots ne les lisent.
   La date est celle du serveur, et une preuve ne se remplace pas : elle s'ajoute ou se supprime. */
export const GENRES_PREUVE = ["jeu", "serie", "colis"], MAX_PREUVES = 12;
const preuvesDe = (it) => (it && Array.isArray(it.preuves) ? it.preuves : []);
const fichierPreuve = (uid, id, pid) => fichierPhoto(uid, id, "preuve-" + pid);
const garderPreuves = (uid, id, preuves) => {   // sans changer la date de modification (elle sert aussi d'adresse aux photos)
  const d = JSON.parse(db.prepare("SELECT data FROM items WHERE id = ? AND user_id = ?").get(id, uid).data);
  if (preuves.length) d.preuves = preuves; else delete d.preuves;
  db.prepare("UPDATE items SET data = ? WHERE id = ? AND user_id = ?").run(JSON.stringify(d), id, uid);
};
/** Lot défait : ses preuves d'envoi ne sont pas perdues, son premier article les garde. */
function leguerPreuves(uid, lot) {
  const l = preuvesDe(lot), h = l.length && lot.articles.map((id) => getItem(uid, id)).find(Boolean);
  if (!h) return;
  for (const x of l) { const f = fichierPreuve(uid, lot.id, x.id); if (fs.existsSync(f)) fs.renameSync(f, fichierPreuve(uid, h.id, x.id)); }
  garderPreuves(uid, h.id, [...preuvesDe(h), ...l]);
}
/* Vignette d'une photo (cartes de la liste) : rangée à côté de la photo, refaite dès que la photo est plus récente. */
const fichierVignette = (f) => f.replace(/\.jpg$/, ".v.jpg");
const oterPhoto = (uid, id, pid) => { const f = fichierPhoto(uid, id, pid); fs.rmSync(f, { force: true }); fs.rmSync(fichierVignette(f), { force: true }); };
let vignettesEnPanne = 0;   // service de retouche absent (en local) ou arrêté : la photo entière est servie, nouvel essai une minute plus tard
async function vignetteDe(f) {
  const v = fichierVignette(f);
  try { if (fs.statSync(v).mtimeMs >= fs.statSync(f).mtimeMs) return fs.readFileSync(v); } catch (e) {}
  if (Date.now() < vignettesEnPanne || (process.env.IA_FAKE === "1" && !process.env.DETOURAGE_URL)) return null;
  try {
    const base = (process.env.DETOURAGE_URL || "http://127.0.0.1:7001/detourer").replace(/\/detourer$/, "");
    const r = await fetch(base + "/vignette?cote=640", { method: "POST", body: fs.readFileSync(f), headers: { "Content-Type": "image/jpeg" }, signal: AbortSignal.timeout(8000) });
    if (!r.ok) return null;
    const buf = Buffer.from(await r.arrayBuffer());
    if (buf.length < 4 || buf[0] !== 0xff || buf[1] !== 0xd8) return null;
    const tmp = v + "." + process.pid + ".tmp"; fs.writeFileSync(tmp, buf); fs.renameSync(tmp, v);
    return buf;
  } catch (e) { vignettesEnPanne = Date.now() + 60000; return null; }
}
const itemOut = (r) => { const d = JSON.parse(r.data);
  // rareté d'un calcul plus ancien, en attendant sa nouvelle estimation : déjà ramenée à ce qui est vraisemblable
  if (d.rareteJeu && d.rareteV !== ia.RARETE_V) d.rareteJeu = ia.rareteVraisemblable(d.rareteJeu, d);
  if (d.contenu === "boite" && ia.sansNotice(d.plateforme)) d.contenu = "complet";   // Switch, PS5, Xbox Series : pas de notice papier
  const photos = photosDe(d).map((x) => ({ ...x, legende: ia.affirme(x.legende) })); return { id: r.id, ...d, photos, photo: photos.length > 0, cree: r.created, modifie: r.updated }; };
const listItems = (uid) => db.prepare("SELECT * FROM items WHERE user_id = ? ORDER BY created DESC").all(uid).map(itemOut);
const getItem = (uid, id) => { const r = db.prepare("SELECT * FROM items WHERE user_id = ? AND id = ?").get(uid, String(id)); return r ? itemOut(r) : null; };

/* ===== Lots ===== */
const ID = /^[a-f0-9]{16}$/;
const VENDU = (st) => st === "vendu" || st === "envoye" || st === "recu";
/** Historique du prix demandé d'une fiche sur le point d'être réécrite, d'après ce qui est en base. */
const histPrixDe = (uid, id, prixDemande) => {
  const r = db.prepare("SELECT data, updated FROM items WHERE id = ? AND user_id = ?").get(id, uid);
  return majHistPrix(r && { ...JSON.parse(r.data), modifie: r.updated }, prixDemande);
};
const ecrire = (uid, it) => { const { id, cree: _c, modifie: _m, ...data } = it; data.histPrix = histPrixDe(uid, id, data.prixDemande); db.prepare("UPDATE items SET data = ?, updated = ? WHERE id = ? AND user_id = ?").run(JSON.stringify(data), now(), id, uid); };
const estLot = (it) => Array.isArray(it && it.articles);
/* Un article peut être dans plusieurs lots à la fois tant qu'il n'est pas vendu : il porte la liste de ses lots (« lots »).
   Quand il se vend (à l'unité ou avec un de ses lots), il quitte les autres, et y revient si la vente est annulée (« exLots »). */
const uniques = (...l) => [...new Set(l.flat().filter(Boolean).map(String))];
function lotsIds(it) { return it ? uniques(Array.isArray(it.lots) ? it.lots : [], it.lot || []) : []; }
function exLotsIds(it) { return it ? uniques(Array.isArray(it.exLots) ? it.exLots : [], it.exLot || []) : []; }
const poser = (m, k, l) => { if (l.length) m[k] = l; else delete m[k]; };
const mettreLots = (m, l) => { delete m.lot; poser(m, "lots", uniques(l)); };
const mettreExLots = (m, l) => { delete m.exLot; poser(m, "exLots", uniques(l)); };
const ajouterAuLot = (m, id) => { mettreLots(m, [...lotsIds(m), id]); mettreExLots(m, exLotsIds(m).filter((x) => x !== id)); };
const oterDuLot = (m, id) => mettreLots(m, lotsIds(m).filter((x) => x !== id));
/** Les lots d'un article (ceux qui le contiennent vraiment). */
const lotsDe = (uid, it) => lotsIds(it).map((id) => getItem(uid, id)).filter((l) => estLot(l) && l.articles.includes(it.id));
/** Articles qu'on peut mettre dans un lot : à soi, pas vendus, pas un lot. Un article peut être dans plusieurs lots. */
function articlesPourLot(uid, liste) {
  const l = [...new Set((Array.isArray(liste) ? liste : []).map(String))].filter((x) => ID.test(x));
  if (l.length < MIN_LOT) fail(400, "Choisis au moins 2 articles pour faire un lot.");
  if (l.length > MAX_LOT) fail(400, `${MAX_LOT} articles au plus dans un lot.`);
  return l.map((id) => {
    const it = getItem(uid, id);
    if (!it) fail(404, "Un des articles est introuvable.");
    if (estLot(it)) fail(400, "Un lot ne peut pas contenir un autre lot.");
    if (VENDU(it.statut)) fail(400, `« ${it.titre} » est déjà vendu.`);
    return it;
  });
}
/** Modifie un article ou un lot (fiche, statut, photo) et fait suivre ses lots. */
function modifierObjet(uid, avant, b) {
  const it = nettoyer({ ...avant, ...(b.objet || {}) }, avant);
  const sesLots = estLot(avant) ? [] : lotsDe(uid, avant), lotVendu = sesLots.find((l) => VENDU(l.statut));
  // Article d'un lot vendu : il est parti avec le lot, son statut suit celui du lot.
  if (lotVendu) { it.statut = avant.statut; it.dateVente = avant.dateVente; Object.assign(it, colisDe(avant)); if (!avant.suiviEtat) delete it.suiviEtat; }
  // Passé en vendu sans prix de vente : on reprend le prix demandé, pour que la vente compte dans l'encaissé.
  else if (VENDU(it.statut) && !VENDU(avant.statut) && it.prixVente == null && it.prixDemande != null) it.prixVente = it.prixDemande;
  if (estLot(avant) && b.fermerAlerte) delete it.alerte;
  if (b.lotEfface && it.lotsAEffacer) { it.lotsAEffacer = it.lotsAEffacer.filter((x) => b.lotEfface !== "*" && x.id !== String(b.lotEfface)); if (!it.lotsAEffacer.length) delete it.lotsAEffacer; }
  if (typeof b.photo === "string") {
    const prem = it.photos[0];
    if (b.photo === "") { if (prem) { savePhoto(uid, avant.id, "", prem.id); it.photos = it.photos.slice(1); } }
    else if (prem) savePhoto(uid, avant.id, b.photo, prem.id);
    else { savePhoto(uid, avant.id, b.photo, "p0"); it.photos = [{ id: "p0", legende: "" }]; }
  }
  it.photo = it.photos.length > 0;
  // Lot : la phrase du prix dans l'annonce suit le prix demandé (et la cote actuelle des articles),
  // et chaque ligne d'article porte son prix à l'unité.
  if (estLot(it) && it.texteAnnonce) {
    const membres = it.articles.map((id) => getItem(uid, id)).filter(Boolean);
    const t = majPrixUnitaires(majPhrasePrix(it.texteAnnonce, coteLot(membres).somme, it.prixDemande), membres);
    if (t !== it.texteAnnonce) { if (it.annonceGeneree === it.texteAnnonce) it.annonceGeneree = t; it.texteAnnonce = t; }
  }
  // Article seul : le prix cité dans l'annonce suit le nouveau prix demandé.
  else if (it.texteAnnonce && avant.prixDemande !== it.prixDemande) it.texteAnnonce = majPrixCite(it.texteAnnonce, avant.prixDemande, it.prixDemande);
  it.histPrix = histPrixDe(uid, avant.id, it.prixDemande);
  db.prepare("UPDATE items SET data = ?, updated = ? WHERE id = ? AND user_id = ?").run(JSON.stringify(it), now(), avant.id, uid);
  let lots = [];
  if (estLot(it)) lots = tx(() => suivreLot(uid, { ...it, id: avant.id }, avant));
  // Vendu à l'unité alors que ses lots sont encore en vente : il les quitte tous. Remis en vente : il y revient.
  else if (lotVendu) lots = [];
  else if (sesLots.length && VENDU(it.statut) && !VENDU(avant.statut)) lots = tx(() => sesLots.map((l) => sortirDuLot(uid, getItem(uid, l.id), getItem(uid, avant.id))));
  else if (sesLots.length && !VENDU(it.statut) && valeurArticle(it) !== valeurArticle(avant)) lots = tx(() => sesLots.map((l) => suivrePrix(uid, getItem(uid, l.id), avant)).filter(Boolean));
  else if (exLotsIds(avant).length && VENDU(avant.statut) && !VENDU(it.statut)) lots = tx(() => exLotsIds(avant).map((id) => revenirDansLot(uid, getItem(uid, id), getItem(uid, avant.id))).filter(Boolean));
  // vente annulée : les lots où il est revenu n'ont plus d'annonce à effacer
  if (VENDU(avant.statut) && !VENDU(it.statut)) effaces(uid, avant.id, lots.filter((r) => r.action === "remis").map((r) => r.id));
  // pour un article : « lot » = le premier lot touché (ancienne réponse), « lots » = tous
  return ({ ok: true, objet: getItem(uid, avant.id), ...(lots.length && !estLot(it) ? { lot: lots[0], lots } : {}), ...(lots.length && estLot(it) ? { autresLots: lots } : {}) });
}
/** Le colis d'un lot vendu part avec tous ses articles : ils en portent le suivi. */
const colisDe = (o) => ({ transporteur: o.transporteur || "", suivi: o.suivi || "", livreLe: o.livreLe || "", ...(o.suiviEtat ? { suiviEtat: o.suiviEtat } : {}) });
const poserColis = (m, lot) => { delete m.suiviEtat; Object.assign(m, colisDe(lot)); };
/** Lot vendu : ses articles passent en vendu, le prix et les frais se partagent au prorata de leur valeur.
    Lot remis en vente après une vente : ses articles redeviennent à vendre. Le reste du temps, chaque article garde
    son propre statut : il reste en vente à l'unité tant que le lot n'est pas vendu.
    Les articles du lot vendu quittent les autres lots où ils étaient ; ils y reviennent si la vente du lot est annulée. */
function suivreLot(uid, lot, avant) {
  const vendu = VENDU(lot.statut), etaitVendu = !!(avant && VENDU(avant.statut));
  if (vendu === etaitVendu && !(vendu && avant && (avant.prixVente !== lot.prixVente || avant.frais !== lot.frais || avant.dateVente !== lot.dateVente || avant.statut !== lot.statut || avant.remise !== lot.remise || JSON.stringify(colisDe(avant)) !== JSON.stringify(colisDe(lot))))) return [];
  const membres = lot.articles.map((id) => getItem(uid, id)).filter(Boolean);
  const px = vendu ? repartir(lot.prixVente ?? lot.prixDemande, membres) : [], fr = vendu && lot.frais != null ? repartir(lot.frais, membres) : [];
  membres.forEach((m, i) => {
    if (vendu) { m.statut = lot.statut; m.dateVente = lot.dateVente; m.prixVente = px[i]; m.frais = fr.length ? fr[i] : null; m.remise = lot.remise; poserColis(m, lot); }
    else { m.statut = "en_vente"; m.dateVente = ""; m.prixVente = null; m.frais = null; m.remise = ""; poserColis(m, {}); }
    ecrire(uid, m);
  });
  const autres = [];
  for (const m of membres) {
    if (vendu && !etaitVendu) for (const id of lotsIds(m)) {
      const l = id !== lot.id && getItem(uid, id);
      if (estLot(l) && !VENDU(l.statut) && l.articles.includes(m.id)) autres.push(sortirDuLot(uid, l, getItem(uid, m.id)));
    }
    if (!vendu && etaitVendu) for (const id of exLotsIds(m)) { const r = revenirDansLot(uid, getItem(uid, id), getItem(uid, m.id)); if (r) { autres.push(r); effaces(uid, m.id, [r.id]); } }
  }
  return autres;
}
/* Un article du lot vendu à l'unité quitte le lot : prix du lot recalculé, sa photo retirée, mosaïque à refaire.
   S'il revient en vente (« Annuler »), il y retourne. Le titre et l'annonce écrits par l'appli suivent ; ceux que
   la personne a réécrits restent, et le lot le signale. */
const champsLot = (l) => ({ titre: l.titre, titreAnnonce: l.titreAnnonce, texteAnnonce: l.texteAnnonce, prixDemande: l.prixDemande, theme: l.theme || null });
/** Texte au format de l'annonce sans IA : 1re ligne « <titre> : », puis des lignes « - … », puis les phrases fixes. */
function formatAppli(titre, texte) {
  const l = String(texte || "").split("\n");
  return /^Lot\b/.test(String(titre || "")) && l[0] === `${titre} :` && l.length > 2 && /^- /.test(l[1]) && /Remise en main propre ou envoi soigné, en un seul colis\.$/.test(l[l.length - 1]);
}
function recomposer(uid, lot, ids, theme, ratio, anciens = lot.articles.map((id) => getItem(uid, id)).filter(Boolean)) {
  const nouveaux = ids.map((id) => getItem(uid, id)).filter(Boolean);
  const auto = annonceLotSimple(anciens, lot.prixDemande, lot.theme);
  const c0 = coteLot(anciens, lot.theme), c1 = coteLot(nouveaux, theme);
  let prixDemande = lot.prixDemande == null ? c1.conseille : c0.conseille && c1.conseille ? Math.max(1, rondLot(lot.prixDemande * c1.conseille / c0.conseille)) : lot.prixDemande;
  // le lot était moins cher que ses articles à l'unité : il le reste après l'arrondi
  // un lot ne coûte jamais plus que ses articles à l'unité
  if (c1.somme && prixDemande >= c1.somme && c1.conseille) prixDemande = c1.conseille;
  const neuf = annonceLotSimple(nouveaux, prixDemande, theme);
  // L'annonce est « de l'appli » si c'est la dernière qu'elle a écrite (annonceGeneree), celle qu'elle écrirait pour
  // l'ancienne composition, ou (lots d'avant annonceGeneree) une annonce au format de l'appli : « Lot … : » puis une
  // ligne « - … » par article. Une annonce réécrite à la main ou par l'IA ne change pas : le lot le signale.
  const titreAuto = lot.titre === auto.titre || (lot.titre === lot.titreAnnonce && formatAppli(lot.titreAnnonce, lot.texteAnnonce));
  const annonceAuto = !lot.texteAnnonce || lot.texteAnnonce === lot.annonceGeneree || lot.texteAnnonce === auto.description || formatAppli(lot.titreAnnonce, lot.texteAnnonce);
  return {
    ...lot, articles: nouveaux.map((m) => m.id), theme, prixDemande, ...(ids.length !== lot.articles.length ? { mosaiqueAFaire: true } : {}),
    ...(titreAuto ? { titre: neuf.titre } : {}),
    ...(annonceAuto ? { texteAnnonce: neuf.description, annonceGeneree: neuf.description, titreAnnonce: lot.titreAnnonce === auto.titre || !lot.titreAnnonce || formatAppli(lot.titreAnnonce, lot.texteAnnonce) ? neuf.titre : lot.titreAnnonce } : {}),
    // annonce réécrite (IA ou à la main) : elle reste, mais le prix à l'unité de chaque article suit
    ...(!annonceAuto ? prixUnitairesAJour(lot, nouveaux, prixDemande) : {}),
    _annonceAJour: annonceAuto, _ratio: ratio,
  };
}
/** Les lignes « - … » d'une annonce au format de l'appli (une par article), sans leur prix à l'unité, dans l'ordre alphabétique. */
const lignesArticles = (t) => String(t || "").split("\n").filter((x) => /^- /.test(x)).map(sansPrixLigne).sort();
/** Prix à l'unité et phrase « Vendus séparément, ils valent environ S : le lot est à P. » remis à jour dans l'annonce
    du lot ({} si rien ne change). L'annonce générée suit si c'était la même. */
function prixUnitairesAJour(lot, membres, prixDemande = lot.prixDemande) {
  if (!lot.texteAnnonce) return {};
  const t = majPrixUnitaires(majPhrasePrix(lot.texteAnnonce, coteLot(membres).somme, prixDemande), membres);
  return t === lot.texteAnnonce ? {} : { texteAnnonce: t, ...(lot.annonceGeneree === lot.texteAnnonce ? { annonceGeneree: t } : {}) };
}
/* Remet d'aplomb un lot en vente dont la composition a été abîmée par une ancienne version (article supprimé resté
   dans le lot, même article compté deux fois) ou dont l'annonce de l'appli ne correspond plus aux articles :
   articles dédoublonnés, prix sous la somme des articles, annonce de l'appli réécrite, photo de l'article parti retirée. */
function reparerLot(uid, lot) {
  if (!estLot(lot) || VENDU(lot.statut)) return lot;
  const ids = uniques(lot.articles).filter((id) => { const m = getItem(uid, id); return m && !estLot(m); });
  if (ids.length < MIN_LOT) return lot;
  const membres = ids.map((id) => getItem(uid, id)), c = coteLot(membres, lot.theme);
  const changeIds = ids.length !== lot.articles.length;
  const annonce = formatAppli(lot.titreAnnonce, lot.texteAnnonce) && lignesArticles(lot.texteAnnonce).join("\n") !== lignesArticles(annonceLotSimple(membres, lot.prixDemande, lot.theme).description).join("\n");
  const trop = c.somme > 0 && lot.prixDemande != null && lot.prixDemande >= c.somme;
  if (!changeIds && !annonce && !trop) {
    // seul le prix à l'unité d'un article a changé : l'annonce le reprend
    const px = prixUnitairesAJour(lot, membres);
    if (!px.texteAnnonce) return lot;
    ecrire(uid, { ...lot, ...px });
    return getItem(uid, lot.id);
  }
  const { _annonceAJour, _ratio, ...n } = recomposer(uid, { ...lot, articles: ids }, ids, lot.theme);
  const ph = photosDe(lot), part = ph.filter((x) => x.de && !ids.includes(x.de));
  for (const x of part) oterPhoto(uid, lot.id, x.id);
  const photos = ph.filter((x) => !part.includes(x));
  const l = { ...n, photos, photo: photos.length > 0, ...(changeIds ? { mosaiqueAFaire: true } : {}) };
  ecrire(uid, l);
  return getItem(uid, lot.id);
}
function photoMembre(uid, lot, m) {
  const ph = photosDe(m)[0], f = ph && fichierPhoto(uid, m.id, ph.id);
  if (!f || !fs.existsSync(f)) return null;
  const pid = crypto.randomBytes(4).toString("hex");
  fs.mkdirSync(path.dirname(fichierPhoto(uid, lot.id, pid)), { recursive: true });
  fs.copyFileSync(f, fichierPhoto(uid, lot.id, pid));
  return { id: pid, legende: txt(m.titre, 200), de: m.id };
}
/** Lots dont l'annonce est à effacer sur les sites : notés sur l'article vendu qui les a quittés. */
function aEffacer(m, lot, defait, reste) {
  const e = { id: lot.id, titre: lot.titre, annonce: lot.annonce || "", annonceEbay: lot.annonceEbay || "", ...(defait ? { defait: true } : { reste }) };
  m.lotsAEffacer = [...(Array.isArray(m.lotsAEffacer) ? m.lotsAEffacer : []).filter((x) => x.id !== lot.id), e];
}
function effaces(uid, mid, ids) {
  const m = getItem(uid, mid); if (!m || !Array.isArray(m.lotsAEffacer) || !ids.length) return;
  m.lotsAEffacer = m.lotsAEffacer.filter((x) => !ids.includes(x.id)); if (!m.lotsAEffacer.length) delete m.lotsAEffacer;
  ecrire(uid, m);
}
function sortirDuLot(uid, lot, m) {
  const reste = lot.articles.filter((id) => id !== m.id);
  oterDuLot(m, lot.id); mettreExLots(m, [...exLotsIds(m), lot.id]); aEffacer(m, lot, reste.length < MIN_LOT, reste.length); ecrire(uid, m);
  if (reste.length < MIN_LOT) { defaireLot(uid, lot); return { id: lot.id, titre: lot.titre, action: "defait" }; }
  const avant = champsLot(lot);
  const theme = lot.theme ? { ...lot.theme, complet: false } : null;
  const n = recomposer(uid, lot, reste, theme);
  // sa photo s'en va aussi (les lots d'avant ne notaient pas d'où venait chaque photo : on la reconnaît à sa légende)
  const ph = photosDe(lot), part = ph.filter((x) => x.de === m.id || (!x.de && x.id !== (ph[0] && ph[0].id) && x.legende === m.titre)).slice(0, 1);
  for (const x of part) oterPhoto(uid, lot.id, x.id);
  const photos = ph.filter((x) => !part.includes(x));
  const a = lot.alerte || {};
  const vendus = [...(a.vendus || []).filter((x) => x.id !== m.id), { id: m.id, titre: m.titre, photo: part.length > 0 }];
  const { _annonceAJour, _ratio, ...l } = n;
  ecrire(uid, { ...l, photos, photo: photos.length > 0, alerte: { vendus, annonce: !!a.annonce || !_annonceAJour, avant: a.avant || avant, ancienPrix: a.ancienPrix ?? lot.prixDemande, apres: champsLot(l) } });
  return { id: lot.id, titre: l.titre, action: "retire", prix: l.prixDemande, ancienPrix: lot.prixDemande, annonce: _annonceAJour };
}
/* Le prix d'un article du lot change : le prix du lot suit (même remise), et l'annonce écrite par l'appli aussi. */
function suivrePrix(uid, lot, avantArticle) {
  const anciens = lot.articles.map((id) => (id === avantArticle.id ? avantArticle : getItem(uid, id))).filter(Boolean);
  const { _annonceAJour, _ratio, ...l } = recomposer(uid, lot, lot.articles, lot.theme, null, anciens);
  if (l.prixDemande === lot.prixDemande && l.texteAnnonce === lot.texteAnnonce) return null;
  ecrire(uid, l);
  return { id: lot.id, titre: l.titre, action: "prix", prix: l.prixDemande, ancienPrix: lot.prixDemande, annonce: _annonceAJour };
}
/* Lots écrits avant le prix à l'unité dans l'annonce : rattrapés au démarrage (une seule écriture par lot, rien ne
   change ensuite). Seul le texte de la fiche change ; les annonces déjà publiées sur Le Bon Coin ne sont pas touchées.
   Lots vendus laissés tels quels. */
export function rattraperPrixUnitaires() {
  const faits = [];
  tx(() => {
    for (const r of db.prepare("SELECT id, user_id, data FROM items").all()) {
      const d = JSON.parse(r.data);
      if (!Array.isArray(d.articles) || !d.texteAnnonce || VENDU(d.statut)) continue;
      const px = prixUnitairesAJour(d, d.articles.map((id) => getItem(r.user_id, id)).filter(Boolean));
      if (!px.texteAnnonce) continue;
      ecrire(r.user_id, { ...d, ...px, id: r.id });
      faits.push({ id: r.id, titre: d.titre, annonce: d.annonce || "" });
    }
  });
  if (faits.length) console.log("Prix à l'unité ajoutés à l'annonce de " + faits.length + " lot(s) : " + faits.map((x) => x.titre + (x.annonce ? " (" + x.annonce + ")" : "")).join(" ; "));
  return faits;
}
function revenirDansLot(uid, lot, m) {
  const lid = lot && lot.id;
  if (!estLot(lot) || VENDU(lot.statut) || lot.articles.includes(m.id) || lot.articles.length >= MAX_LOT) { mettreExLots(m, exLotsIds(m).filter((x) => x !== lid)); ecrire(uid, m); return null; }
  ajouterAuLot(m, lot.id); ecrire(uid, m);
  const a = lot.alerte || {}, vendus = (a.vendus || []).filter((x) => x.id !== m.id), dernier = !vendus.length && a.avant;
  const n = recomposer(uid, lot, [...lot.articles, m.id], lot.theme);
  const { _annonceAJour, _ratio, ...l } = n;
  // retour à l'identique (le « Annuler » juste après la vente) : chaque champ que la personne n'a pas touché entre-temps reprend sa valeur d'avant
  if (dernier && a.apres) for (const k of Object.keys(a.avant)) if (JSON.stringify(lot[k] ?? null) === JSON.stringify(a.apres[k] ?? null)) l[k] = a.avant[k];
  const ph = photosDe(lot), np = (a.vendus || []).some((x) => x.id === m.id && x.photo) && ph.length < MAX_PHOTOS ? photoMembre(uid, lot, m) : null;
  const photos = np ? [...ph, np] : ph;
  if (vendus.length) l.alerte = { ...a, vendus, apres: champsLot(l) }; else delete l.alerte;
  ecrire(uid, { ...l, photos, photo: photos.length > 0 });
  return { id: lot.id, titre: l.titre, action: "remis", prix: l.prixDemande };
}
/** Défaire un lot : ses articles redeviennent indépendants (un lot vendu laisse ses articles vendus, avec leur part du prix). */
function defaireLot(uid, lot) {
  leguerPreuves(uid, lot);
  for (const id of lot.articles) { const m = getItem(uid, id); if (m && lotsIds(m).includes(lot.id)) { oterDuLot(m, lot.id); ecrire(uid, m); } }
  db.prepare("DELETE FROM items WHERE id = ? AND user_id = ?").run(lot.id, uid);
  for (const x of photosDe(lot)) oterPhoto(uid, lot.id, x.id);
}
const themeDe = (t) => (t && typeof t === "object" && txt(t.nom, 60) ? { nom: txt(t.nom, 60), type: txt(t.type, 20), complet: t.complet === true } : null);

function savePhoto(uid, id, data, pid = "p0") {
  const f = fichierPhoto(uid, id, pid);
  if (data === "") { fs.rmSync(f, { force: true }); fs.rmSync(fichierVignette(f), { force: true }); return false; }
  const m = /^data:image\/jpeg;base64,([A-Za-z0-9+/=]+)$/.exec(String(data));
  if (!m || data.length > ia.MAX_PHOTO) fail(400, "Photo trop lourde ou illisible.");
  const buf = Buffer.from(m[1], "base64");
  if (jpegCoupe(buf)) fail(400, "La photo est arrivée incomplète. Réessaie.");
  // écriture atomique : un fichier temporaire, puis renommé ; jamais de photo à moitié écrite (coupure, disque plein)
  fs.mkdirSync(path.dirname(f), { recursive: true });
  const tmp = `${f}.${process.pid}.${Date.now().toString(36)}.tmp`;
  try { fs.writeFileSync(tmp, buf); fs.renameSync(tmp, f); } catch (e) { fs.rmSync(tmp, { force: true }); throw e; }
  return true;
}
/** Un JPEG commence par FFD8 et se termine par FFD9 (parfois suivi de quelques octets de remplissage). */
export function jpegCoupe(buf) {
  if (buf.length < 4 || buf[0] !== 0xff || buf[1] !== 0xd8) return false;   // pas un JPEG : rien à vérifier ici
  for (let i = buf.length - 1; i > 0 && i >= buf.length - 256; i--) if (buf[i] === 0xd9 && buf[i - 1] === 0xff) return false;
  return true;
}

/* ===== Quotas ===== */
function quota(u) {
  const r = rights(u), used = usageOf(u.id).ajout || 0;
  return { max: r.quota === Infinity ? null : r.quota, utilise: used, reste: r.quota === Infinity ? null : Math.max(0, r.quota - used) };
}
function needQuota(u) {
  const q = quota(u);
  if (q.reste === 0) fail(402, `Tu as utilisé tes ${q.max} articles de ce mois avec la formule ${rights(u).nom}.`, { quota: true });
}
/* IA : réservée aux formules payantes. En Découverte, un seul essai, pour un seul jeu (voir essai.mjs). */
const MSG_ESSAI_FINI = "Tu as profité de ton article offert avec l'IA. Elle arrive sur tous tes articles avec la version Pro, bientôt disponible.";
function iaAllowed(u, kind, req) {
  if (!allow("ia:" + u.id, 40, 600) || !allow("iaip:" + req.ip, 90, 600)) fail(429, "Trop de demandes à l'IA d'un coup, attends quelques minutes.");
  const r = rights(u), us = usageOf(u.id);
  if (r.id === "gratuit") {
    if (!u.email_ok) fail(403, "Ton premier article avec l'IA est offert : confirme ton adresse e-mail grâce au lien qu'on t'a envoyé, et c'est parti.", { verif: true });
    const refus = ouvrirEssai(u, req);
    if (refus) fail(402, refus, { ia: true });
    const tot = usageTotal(u.id);
    if ((tot[kind] || 0) >= (ESSAI[kind] ?? 0)) fail(402, MSG_ESSAI_FINI, { ia: true });
    if (kind === "identifier") needQuota(u);
    return;
  }
  if (kind === "dialogue") { if ((us.dialogue || 0) >= (r.quota === Infinity ? FAIR_USE * 2 : r.quota * 20 + 30)) fail(429, "Tu as atteint la limite de messages à l'IA pour ce mois."); return; }
  if (kind === "reponse") { if ((us.reponse || 0) >= (r.quota === Infinity ? FAIR_USE : r.quota * 6 + 20)) fail(429, "Tu as atteint la limite de réponses IA pour le moment. Les réponses types restent disponibles."); return; }
  const calls = (us.identifier || 0) + (us.cote || 0) + (us.cadrer || 0);
  const cap = r.quota === Infinity ? FAIR_USE : r.quota * 4 + 6;
  if (calls >= cap) fail(429, "Tu as atteint la limite d'utilisation de l'IA pour ce mois.");
  needQuota(u);
}
/** Où en est l'essai gratuit (pour l'affichage) : null en formule payante. */
function iaEtat(u) {
  if (rights(u).id !== "gratuit") return null;
  if (!u.email_ok) return "verif";
  const tot = usageTotal(u.id);
  if (!essaiOuvert(u.id)) return "dispo";
  return (tot.identifier || 0) >= ESSAI.identifier ? "utilise" : "en_cours";
}

async function envoyerVerif(uid, email) {
  const t = crypto.randomBytes(24).toString("base64url");
  db.prepare("UPDATE users SET verif_token = ? WHERE id = ?").run(crypto.createHash("sha256").update(t).digest("hex"), uid);
  return sendMail(email, "Confirme ton adresse RetroRevente", `Bonjour,\n\nBienvenue sur RetroRevente ! Pour confirmer ton adresse (et profiter de ton essai gratuit de l'IA), ouvre ce lien :\n${SITE()}/app/?verifier=${t}\n\nSi tu n'as pas créé de compte, ignore ce message.\n\nRetroRevente`);
}

/* ===== Bilan (vendus cette année, seuil fiscal) ===== */
function bilan(uid) {
  const items = listItems(uid), an = String(new Date().getFullYear());
  const vendus = items.filter((v) => ["vendu", "envoye", "recu"].includes(v.statut));
  // Seuils de déclaration : seules les ventes passées par une plateforme comptent, pas celles remises en main propre.
  const annee = vendus.filter((v) => (v.dateVente || "").startsWith(an) && v.remise !== "main_propre");
  const somme = (l) => Math.round(l.reduce((a, v) => a + (v.prixVente || 0), 0) * 100) / 100;
  return {
    objets: items.length, enVente: items.filter((v) => v.statut === "en_vente" || v.statut === "reserve").length,
    vendus: vendus.length, encaisse: somme(vendus), net: Math.round(vendus.reduce((a, v) => a + (v.prixVente || 0) - (v.frais || 0), 0) * 100) / 100,
    annee: { an: +an, ventes: annee.length, montant: somme(annee), seuilVentes: SEUIL_VENTES, seuilMontant: SEUIL_MONTANT },
  };
}

function me(u) {
  const r = rights(u);
  return {
    suiviAuto: !!process.env.LAPOSTE_API_KEY,   // l'état des colis La Poste se lit tout seul
    ...(isAdmin(u) ? { admin: true, formuleTest: u.test_plan || "" } : {}),
    email: u.email, cree: u.created, pseudo: u.pseudo || "", nom: u.pseudo || u.email.split("@")[0], avatar: u.avatar || "", lbc: u.lbc || "", adresse: u.adresse || "", vendeur: lireProfil(u.vendeur), teinte: teinteDe(u), emailEnAttente: u.email_until > now() ? u.email_new : "",
    formule: { id: r.id, nom: r.nom, fiscal: r.fiscal, export: r.export, abonnement: u.plan !== "gratuit" ? u.plan : "", statut: u.plan_status, periode: u.plan_period, fin: u.plan_end, pass: u.pass_until, resiliation: u.plan_cancel, retractable: retractableJusqua(u), contrat: u.plan !== "gratuit" || u.achat_at ? contratDe(u) : "" },
    quota: quota(u), usage: usageTotal(u.id), mois: month(), ia: iaEtat(u), emailOk: !!u.email_ok,
    bilan: bilan(u.id), paiement: process.env.PRO_OUVERT === "1" && stripe.stripeReady(), client: !!u.stripe_customer, extension: countExtKeys(u.id),
  };
}

function csv(items) {
  const cols = ["titre", "categorie", "plateforme", "region", "numero", "rarete", "gradation", "edition", "annee", "realisateur", "marque", "batterie", "reinit", "etat", "contenu", "rareteJeu", "statut", "prixAchat", "prixDemande", "prixVente", "frais", "dateMiseEnVente", "dateVente", "remise", "transporteur", "suivi", "livreLe", "lot", "annonce", "annonceEbay", "notes", "rangement"];
  const q = (v) => { const s = v == null ? "" : String(v); return /[";\n\r]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
  return "﻿" + [cols.join(";"), ...items.map((v) => cols.map((c) => q(typeof v[c] === "number" ? String(v[c]).replace(".", ",") : v[c])).join(";"))].join("\r\n");
}

/* ===== Extension navigateur (remplissage du dépôt Le Bon Coin) ===== */
// Le Bon Coin n'a pas d'API publique : l'extension lit ici les annonces prêtes et remplit le formulaire de dépôt
// dans l'onglet de la personne, qui vérifie chaque étape et publie elle-même.
const ETAT_DESC = { neuf: "Neuf.", tres_bon: "Très bon état.", bon: "Bon état.", correct: "État correct.", pieces: "Pour pièces." };
const CONTENU_DESC = { seul: "Cartouche ou disque seul.", boite: "En boîte, sans notice.", complet: "Complet : boîte et notice.", boite_vide: "Boîte seule, sans le jeu." };
// Prix non négociable : une phrase claire dans le texte de l'annonce (une seule fois, même si le texte le dit déjà),
// placée avant la liste des photos. Interrupteur coupé : la phrase ajoutée par l'appli est retirée.
export const PHRASE_PRIX_FERME = "Prix ferme, non négociable.";
const RE_DIT_FERME = /prix (ferme|fixe)|non[ -]n[ée]gociable/i;
const RE_LIGNE_FERME = /^[ \t]*Prix ferme, non n[ée]gociable\.?[ \t]*$/gim;
const RE_PHOTOS_FIN = /\n*Photos :\n(?:\d+\. [^\n]*(?:\n|$))*\s*$/;
export function avecPrixFerme(description, ferme) {
  if (!ferme) {
    if (!RE_LIGNE_FERME.test(String(description || ""))) return description;
    RE_LIGNE_FERME.lastIndex = 0;
    return String(description).replace(RE_LIGNE_FERME, "").replace(/\n{3,}/g, "\n\n").replace(/^\n+/, "").trimEnd();
  }
  const d = String(description || "").trimEnd();
  if (RE_DIT_FERME.test(d)) return d;
  const m = d.match(RE_PHOTOS_FIN), corps = m ? d.slice(0, m.index).trimEnd() : d, photos = m ? "\n\n" + m[0].replace(/^\n+/, "").trimEnd() : "";
  return (corps ? corps + "\n" + PHRASE_PRIX_FERME : PHRASE_PRIX_FERME) + photos;
}
export function annonceLbc(v) {
  const film = v.categorie === "films", connecte = v.categorie === "connectes", objet = connecte || v.categorie === "autres";
  const marque = v.marque && !String(v.titre || "").toLowerCase().includes(String(v.marque).toLowerCase()) ? v.marque : "";
  const nom = film ? [v.titre, formatCourt(v.plateforme), v.edition && v.edition.split(/\s*,\s*/)[0]].filter(Boolean).join(" ")
    : connecte ? [marque, v.titre, v.region, /bo[iî]te/i.test(v.edition || "") ? "avec boîte" : ""].filter(Boolean).join(" ")
    : objet ? [marque, v.titre].filter(Boolean).join(" ")
    : [v.titre, v.plateforme].filter(Boolean).join(" ");
  const base = v.texteAnnonce || (connecte
    ? [...phraseConnecte(v), ETAT_DESC[v.etat] ? ETAT_DESC[v.etat].replace(/\.$/, ", testé et fonctionnel.") : "Testé et fonctionnel.", "Remise en main propre ou envoi."]
    : objet
    ? [[marque, v.titre].filter(Boolean).join(" ") + (v.plateforme ? ` (${v.plateforme.toLowerCase()})` : "") + ".", ETAT_DESC[v.etat], "Remise en main propre ou envoi."]
    : film
    ? [`Film ${v.titre}${v.annee ? ` (${v.annee})` : ""}${v.realisateur ? " de " + v.realisateur : ""}${v.plateforme ? ", en " + v.plateforme : ""}${v.edition ? ", " + editionTexte(v.edition) : ""}.`, v.region ? v.region.replace(/^./, (c) => c.toUpperCase()) + "." : "", ETAT_DESC[v.etat], "Remise en main propre ou envoi."]
    : v.categorie === "cartes"
    ? [`Carte Pokémon ${[v.titre, v.numero].filter(Boolean).join(" ")}${v.plateforme ? ", extension " + v.plateforme : ""}${v.region ? ", en " + v.region.toLowerCase() : ""}.`, v.gradation ? `Carte gradée ${v.gradation}.` : ETAT_DESC[v.etat], "Envoi soigné sous sleeve et toploader, dans une enveloppe rigide.", "Remise en main propre ou envoi."]
    : [[v.titre, v.plateforme].filter(Boolean).join(", ") + ".", ETAT_DESC[v.etat], /switch|ps5|playstation 5|xbox series/i.test(v.plateforme || "") && (v.contenu === "boite" || v.contenu === "complet") ? "Complet en boîte (pas de notice papier sur cette console)." : CONTENU_DESC[v.contenu], "Remise en main propre ou envoi."]).filter(Boolean).join("\n");
  const description = avecPrixFerme(base, v.prixFerme);
  return {
    id: v.id, nom: v.titre, titre: (v.titreAnnonce || nom).slice(0, 100), description,
    prix: v.prixDemande != null ? Math.round(v.prixDemande) : null, ...(v.prixFerme ? { prixFerme: true } : {}),
    categorie: v.categorie, plateforme: v.plateforme, etat: v.etat, contenu: v.contenu,
    ...(v.categorie === "cartes" ? { numero: v.numero || "", region: v.region || "", rarete: v.rarete || "", gradation: v.gradation || "", etatCarte: v.etatCarte || "" } : {}),
    ...(film ? { edition: v.edition || "", annee: v.annee || "", realisateur: v.realisateur || "", region: v.region || "" } : {}),
    ...(objet ? { marque: v.marque || "" } : {}),
    ...(connecte ? { couleur: v.region || "", annee: v.annee || "", fourni: v.edition || "", batterie: v.batterie || "", reinit: v.reinit === "oui" } : {}),
    ...(v.rareteJeu ? { rareteJeu: v.rareteJeu } : {}),
    photo: !!v.photo, photos: photosDe(v).map((x) => x.id), publiee: !!v.annonce, url: v.annonce || "", urlEbay: v.annonceEbay || "", modifie: v.modifie,
  };
}
const annoncePourExtension = (v) => { const a = annonceLbc(v); return { ...a, ebay: annonceEbay(v, a) }; };
/* Annonce au format eBay (lue par l'extension sur la page de mise en vente eBay) : titre de 80 caractères coupé entre
   deux mots, état eBay, caractéristiques, description (envoi suivi plutôt que main propre), prix. Même règles que le
   panneau « Publier sur eBay » de l'appli. */
const ETAT_EBAY = { neuf: "Neuf", tres_bon: "Très bon état", bon: "Bon état", correct: "État acceptable", pieces: "Pour pièces détachées ou ne fonctionne pas" };
const CONTENU_EBAY = { seul: "Jeu seul (loose)", boite: "Jeu et boîte, sans notice", complet: "Jeu, boîte et notice (complet)", boite_vide: "Boîte seule" };
export function titreEbay(t) {
  t = String(t || "").replace(/\s+/g, " ").trim();
  if (t.length <= 80) return t;
  const c = t.slice(0, 81), i = c.lastIndexOf(" ");
  return (i > 40 ? c.slice(0, i) : c.slice(0, 80)).replace(/[\s,;:–-]+$/, "");
}
export function annonceEbay(v, base) {
  const carte = v.categorie === "cartes", film = v.categorie === "films", connecte = v.categorie === "connectes";
  const car = (connecte ? [["Marque", v.marque], ["Modèle", v.titre], ["Type", v.plateforme], ["Couleur", v.region], ["Inclus", fourniTexte(v.edition).replace(/^./, (c) => c.toUpperCase())]]
    : v.categorie === "autres" ? [["Marque", v.marque], ["Modèle", v.titre], ["Type", v.plateforme]]
    : carte ? [["Personnage", v.titre], ["Extension", v.plateforme], ["Numéro", v.numero], ["Rareté", v.rarete], ["Langue", v.region], ["Gradation", v.gradation]]
    : film ? [["Titre du film", v.titre], ["Format", v.plateforme], ["Édition", v.edition], ["Année", v.annee], ["Réalisateur", v.realisateur], ["Langues et zone", v.region]]
    : [[v.categorie === "consoles" ? "Modèle" : "Nom du jeu", v.titre], ["Plateforme", v.plateforme], ["Région", v.region], ["Contenu", CONTENU_EBAY[v.contenu]]]).filter((x) => x[1]);
  return {
    titre: titreEbay(base.titre), etat: ETAT_EBAY[v.etat] || "", caracteristiques: car.map(([nom, valeur]) => ({ nom, valeur: String(valeur).slice(0, 65) })),
    description: String(base.description || "").replace(/Remise en main propre ou envoi( soigné)?(, en un seul colis)?\.?/, (m, s, colis) => `Envoi soigné et rapide, avec suivi${colis ? ", en un seul colis" : ""}.`),
    ...(v.formatEbay === "enchere"
      // Enchère : prix de départ (sinon le prix demandé), durée, prix d'achat immédiat facultatif ; pas d'offres à refuser.
      ? (() => { const depart = v.departEbay != null ? Math.round(v.departEbay) : base.prix, imm = v.immediatEbay != null ? Math.round(v.immediatEbay) : null;
          return { format: "enchere", depart, duree: DUREES_EBAY.includes(Number(v.dureeEbay)) ? Number(v.dureeEbay) : 7, immediat: imm != null && depart != null && imm > depart ? imm : null, prix: null, plancher: null }; })()
      : { format: "fixe", prix: base.prix, plancher: base.prix != null ? (base.prixFerme ? base.prix : Math.min(base.prix, ia.rond(base.prix * 0.85, true))) : null }),
  };
}
// Lots : les noms des jeux qu'ils contiennent (une annonce « Lot Star Wars : 2 jeux » compte pour 2 jeux).
function avecContenu(uid, l) {
  const noms = new Map(listItems(uid).map((v) => [v.id, [v.titre, v.plateforme].filter(Boolean).join(" ")]));
  const aJour = (v) => { if (!v.texteAnnonce) return v; const m = v.articles.map((id) => getItem(uid, id)).filter(Boolean); return { ...v, texteAnnonce: majPrixUnitaires(majPhrasePrix(v.texteAnnonce, coteLot(m).somme, v.prixDemande), m) }; };
  return l.map((v) => (estLot(v) ? { ...annoncePourExtension(aJour(v)), contient: v.articles.map((id) => noms.get(id)).filter(Boolean) } : annoncePourExtension(v)));
}
const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "Authorization, Content-Type", "Access-Control-Allow-Methods": "GET, POST, OPTIONS", "Access-Control-Max-Age": "86400" };

/* ===== Résiliation et rétractation en ligne ===== */
const dateFr = (iso) => new Date(iso).toLocaleDateString("fr-FR", { day: "numeric", month: "long", year: "numeric", timeZone: "Europe/Paris" });
const heureFr = (iso) => new Date(iso).toLocaleString("fr-FR", { day: "numeric", month: "long", year: "numeric", hour: "2-digit", minute: "2-digit", timeZone: "Europe/Paris" }) + " (heure de Paris)";
const OFFRE_NOMS = { vendeur: "Vendeur", collectionneur: "Collectionneur", pass: "Pass Grand ménage" };
function contratDe(u) {
  const [o, per] = String(u.achat_ref || (u.plan + ":" + u.plan_period)).split(":");
  return `RetroRevente ${OFFRE_NOMS[o] || o}${per === "an" ? ", abonnement annuel" : per === "mois" ? ", abonnement mensuel" : ""} — client n° ${u.id}`;
}
// Délai de 14 jours (art. L221-18 et L221-19) ; on accepte jusqu'à 16 jours pleins pour couvrir un délai qui finit un week-end.
function retractableJusqua(u, at = Date.now()) {
  if (!u.achat_at || u.retract_at) return "";
  const lim = Date.parse(u.achat_at) + 16 * 864e5;
  const actif = u.achat_ref.startsWith("pass") ? Date.parse(u.pass_until || 0) > at : ["active", "trialing", "past_due"].includes(u.plan_status);
  return actif && at < lim ? new Date(lim).toISOString() : "";
}
function demande(b, u) {
  const nom = txt(b.nom, 120), email = txt(b.email, 254).toLowerCase() || u.email;
  if (nom.length < 2) fail(400, "Indique ton nom et ton prénom.");
  if (!validEmail(email)) fail(400, "Adresse e-mail invalide.");
  if (b.confirmer !== true) fail(400, "Confirme ta demande.");
  return { nom, email };
}
const trace = (type, u, email, contenu) => db.prepare("INSERT INTO demandes(type, user_id, email, contenu, at) VALUES (?, ?, ?, ?, ?)").run(type, u.id, email, JSON.stringify(contenu), now());
const envoyer = (dest, sujet, texte) => Promise.all([...new Set(dest)].map((to) => sendMail(to, sujet, texte + "\n\nRetroRevente · bonjour@retrorevente.fr · https://retrorevente.fr/cgv/").catch((e) => console.error("e-mail", e.message))));

/* ===== Routeur ===== */
// req : { method, path, headers, ip, body (Buffer) } → { status, json?, body?, headers? }
export async function handleApi(req) {
  const { method, ip } = req, p = req.path;
  const ok = (json, status = 200, headers = {}) => ({ status, json, headers });
  const body = () => { if (!req.body || !req.body.length) return {}; try { return JSON.parse(req.body.toString("utf8")); } catch (e) { fail(400, "Requête illisible."); } };

  // Webhook Stripe : signé, sans cookie.
  if (p === "/api/stripe/webhook" && method === "POST") {
    const raw = req.body.toString("utf8");
    if (!stripe.verify(raw, req.headers["stripe-signature"])) return ok({ error: "Signature invalide." }, 400);
    return ok({ ok: true, r: await stripe.handleEvent(JSON.parse(raw)) });
  }

  // Extension navigateur : clé Bearer (pas de cookie), lecture seule, ouverte à toutes les origines.
  if (p.startsWith("/api/extension/") && p !== "/api/extension/cle") {
    if (method === "OPTIONS") return { status: 204, body: Buffer.alloc(0), headers: CORS };
    if (!allow("ext:" + ip, 600, 3600)) fail(429, "Trop de requêtes, réessaie dans un moment.");
    const eu = extUser(req);
    if (!eu) return { status: 401, json: { error: "Extension déconnectée : reconnecte-la depuis Mon compte sur retrorevente.fr." }, headers: CORS };
    if (p === "/api/extension/annonces" && method === "GET") {
      const l = avecContenu(eu.id, listItems(eu.id).filter((v) => v.statut === "en_vente"));
      const r = rights(eu);
      return { status: 200, json: { email: eu.email, profil: { nom: eu.pseudo || eu.email.split("@")[0], avatar: eu.avatar || "", formule: r.id, formuleNom: r.nom, vendeur: lireProfil(eu.vendeur), adresse: eu.adresse || "" }, annonces: l }, headers: CORS };
    }
    const mx = /^\/api\/extension\/photo\/([a-f0-9]{16})(?:\/(p0|[a-f0-9]{8}))?$/.exec(p);
    if (mx && method === "GET") {
      const it = getItem(eu.id, mx[1]), ph = it ? photosDe(it) : [], x = mx[2] ? ph.find((y) => y.id === mx[2]) : ph[0];
      const f = it && x ? fichierPhoto(eu.id, it.id, x.id) : "";
      if (!it || !f || !fs.existsSync(f)) return { status: 404, json: { error: "Pas de photo." }, headers: CORS };
      return { status: 200, body: fs.readFileSync(f), headers: { ...CORS, "Content-Type": "image/jpeg", "Cache-Control": "private, max-age=600" } };
    }
    // Vues et favoris lus par l'extension sur « Mes annonces » (Le Bon Coin) ou Seller Hub (eBay).
    if (p === "/api/extension/stats" && method === "POST") {
      if (!allow("stats:" + eu.id, 120, 3600)) return { status: 429, json: { error: "Trop de relevés, réessaie dans un moment." }, headers: CORS };
      return { status: 200, json: enregistrerStats(eu.id, body()), headers: CORS };
    }
    if (p === "/api/extension/rempli" && method === "POST") { bump(eu.id, "lbc"); return { status: 200, json: { ok: true }, headers: CORS }; }
    // Lien de l'annonce publiée, repéré par l'extension sur Le Bon Coin : seul champ que la clé peut écrire.
    if (p === "/api/extension/lien" && method === "POST") {
      const b = body(), it = /^[a-f0-9]{16}$/.test(String(b.annonce || "")) ? getItem(eu.id, b.annonce) : null;
      if (!it) return { status: 404, json: { error: "Jeu introuvable." }, headers: CORS };
      // site : « lbc » (par défaut) ou « ebay » ; chaque article a un lien par site.
      const ebay = b.site === "ebay", champ = ebay ? "annonceEbay" : "annonce";
      let url = "";
      if (ebay) url = lienEbay(b.url);
      else try { const x = new URL(String(b.url || "")); if (x.protocol === "https:" && x.hostname === "www.leboncoin.fr" && /^\/ad\/[a-z_]+\/\d{6,}$/.test(x.pathname.replace(/\/$/, ""))) url = "https://www.leboncoin.fr" + x.pathname.replace(/\/$/, ""); } catch (e) {}
      if (!url) return { status: 400, json: { error: ebay ? "Lien d'annonce eBay invalide." : "Lien d'annonce Le Bon Coin invalide." }, headers: CORS };
      // Une annonce = un seul jeu : on ne rattache pas un lien déjà pris par un autre jeu.
      if (listItems(eu.id).some((v) => v.id !== it.id && v[champ] === url)) return { status: 409, json: { error: "Cette annonce est déjà liée à un autre jeu." }, headers: CORS };
      // Prix lu sur « Mes annonces » du Bon Coin (ou eBay) : le prix demandé suit celui de l'annonce en ligne.
      const px = Number(b.prix), nouveauPrix = Number.isFinite(px) && px >= 1 && px <= 100000 ? Math.round(px) : null;
      const prixChange = nouveauPrix != null && (it.prixDemande == null || Math.round(it.prixDemande) !== nouveauPrix);
      if (it[champ] !== url || prixChange) {
        const r = db.prepare("SELECT data FROM items WHERE id = ? AND user_id = ?").get(it.id, eu.id), d = JSON.parse(r.data);
        d[champ] = url;
        if (prixChange) { d.histPrix = histPrixDe(eu.id, it.id, nouveauPrix); d.prixDemande = nouveauPrix; }
        db.prepare("UPDATE items SET data = ?, updated = ? WHERE id = ? AND user_id = ?").run(JSON.stringify(d), now(), it.id, eu.id);
      }
      return { status: 200, json: { ok: true, url, prix: nouveauPrix != null ? nouveauPrix : (it.prixDemande != null ? Math.round(it.prixDemande) : null), prixChange }, headers: CORS };
    }
    /* Vente conclue sur Le Bon Coin (offre acceptée) : les annonces achetées passent en Vendu, le prix réparti au
       prorata de leur prix. Une annonce-lot fait passer ses jeux en Vendu avec elle. */
    if (p === "/api/extension/vendu" && method === "POST") {
      const b = body(), ids = [...new Set((Array.isArray(b.ids) ? b.ids : []).filter((x) => /^[a-f0-9]{16}$/.test(String(x))))].slice(0, 20);
      const l = ids.map((id) => getItem(eu.id, id)).filter((x) => x && !VENDU(x.statut));
      if (!l.length) return { status: 400, json: { error: "Aucun article à passer en vendu." }, headers: CORS };
      const total = prix(b.prix), parts = repartir(total, l);
      const remise = REMISES.includes(b.remise) ? b.remise : "";
      const faits = l.map((x, i) => modifierObjet(eu.id, getItem(eu.id, x.id), { objet: { statut: "vendu", prixVente: parts[i] ?? x.prixDemande, ...(remise ? { remise } : {}) } }).objet);
      return { status: 200, json: { ok: true, vendus: faits.map((o) => ({ id: o.id, titre: o.titre, prixVente: o.prixVente })) }, headers: CORS };
    }
    // Caractéristiques eBay de la page « Terminer votre annonce » : valeurs de la fiche, complétées par l'IA.
    if (p === "/api/extension/specifiques" && method === "POST") {
      if (!allow("spec:" + eu.id, 60, 600)) return { status: 429, json: { error: "Trop de demandes, réessaie dans un moment." }, headers: CORS };
      const b = body(), it = /^[a-f0-9]{16}$/.test(String(b.annonce || "")) ? getItem(eu.id, b.annonce) : null;
      if (!it) return { status: 404, json: { error: "Article introuvable." }, headers: CORS };
      const a = avecContenu(eu.id, [it])[0];
      const fiche = { titre: a.titre, nom: it.titre, categorie: it.categorie, plateforme: it.plateforme, region: it.region, annee: it.annee, marque: it.marque || "", contenu: CONTENU_EBAY[it.contenu] || "", description: a.description, contient: a.contient,
        jeux: estLot(it) ? it.articles.map((id) => getItem(eu.id, id)).filter((x) => x && x.categorie === "jeux").map((x) => x.titre).filter(Boolean) : [],
        nbArticles: estLot(it) ? it.articles.length : 1 };
      const valeurs = await ia.specifiquesEbay(fiche, b.champs);
      return { status: 200, json: { ok: true, valeurs }, headers: CORS };
    }
    // Réponse aux acheteurs proposée par l'IA (messagerie Le Bon Coin ou eBay).
    if (p === "/api/extension/reponse" && method === "POST") {
      if (!allow("rep:" + eu.id, 30, 600)) return { status: 429, json: { error: "Tu as atteint la limite de réponses IA pour le moment. Les réponses types restent disponibles." }, headers: CORS };
      try { iaAllowed(eu, "reponse", req); } catch (e) { if (e instanceof HttpError) return { status: e.status, json: { error: e.message, ...(e.extra || {}) }, headers: CORS }; throw e; }
      const b = body(), it = /^[a-f0-9]{16}$/.test(String(b.annonce || "")) ? getItem(eu.id, b.annonce) : null;
      const tous = avecContenu(eu.id, listItems(eu.id).filter((v) => v.statut === "en_vente" || v.statut === "reserve"));
      // Annonce de lot : ses articles, pour reconnaître un acheteur qui n'en veut qu'une partie (partie-lot.js).
      const membres = it && estLot(it) ? it.articles.map((id) => getItem(eu.id, id)).filter(Boolean).map((v) => ({ id: v.id, titre: v.titre, prix: valeurArticle(v), ferme: !!v.prixFerme, dispo: v.statut === "en_vente" })) : null;
      const out = await ia.repondre(b.conversation, it ? annonceLbc(it) : {}, tous, { membres, lot: b.lot, offre: b.offre, acheteur: b.acheteur, consigne: b.consigne, precedentes: b.precedentes, mesMessages: b.mesMessages, suite: !!b.suite, refuserSansAvis: b.refuserSansAvis !== false, profilAcheteur: b.profilAcheteur, site: b.site === "ebay" ? "ebay" : "lbc", profil: lireProfil(eu.vendeur) });
      bump(eu.id, "reponse");
      return { status: 200, json: { ok: true, ...out }, headers: CORS };
    }
    return { status: 404, json: { error: "Adresse inconnue." }, headers: CORS };
  }

  // Protection CSRF : les requêtes qui modifient doivent venir de notre site (en plus du cookie SameSite=Lax).
  if (method !== "GET" && method !== "HEAD") {
    const origin = req.headers.origin || "";
    if (origin && new URL(origin).host !== req.headers.host) fail(403, "Origine refusée.");
  }

  /* --- comptes --- */
// Page vendeur Le Bon Coin : seulement une adresse https sur leboncoin.fr, sans identifiants ni port.
function lienLbc(v) {
  let t = txt(v, 300);
  if (!t) return "";
  if (!/^https?:\/\//i.test(t)) t = "https://" + t;
  let u; try { u = new URL(t); } catch { fail(400, "Lien Le Bon Coin invalide : colle l'adresse de ta page, par exemple https://www.leboncoin.fr/profile/…"); }
  if (!/(^|\.)leboncoin\.fr$/i.test(u.hostname) || u.username || u.password || u.port) fail(400, "Le lien doit être une adresse leboncoin.fr (ta page vendeur).");
  u.protocol = "https:"; u.hash = "";
  return u.toString().slice(0, 300);
}
// Code postal et ville (ou adresse complète) : Le Bon Coin l'exige au dépôt (« À quelle adresse se trouve le bien ? »).
function adresseVendeur(t) {
  const a = String(t == null ? "" : t).replace(/\s+/g, " ").trim().slice(0, 160);
  if (!/(^|\D)\d{5}(\D|$)/.test(a)) fail(400, "Indique au moins ton code postal (5 chiffres) et ta ville, par exemple « 54000 Nancy » : il sert à remplir l'adresse de tes annonces Le Bon Coin.");
  return a;
}
  if (p === "/api/inscription" && method === "POST") {
    if (!allow("ins:" + ip, 10, 3600) || !allow("insj:" + ip, 20, 86400)) fail(429, "Trop d'inscriptions depuis cette connexion, réessaie plus tard.");
    const b = body(), email = txt(b.email, 254).toLowerCase(), mdp = String(b.motdepasse || "");
    if (!validEmail(email)) fail(400, "Adresse e-mail invalide.");
    if (jetable(email)) fail(400, "Les adresses e-mail jetables ne sont pas acceptées : utilise ta vraie adresse.");
    if (mdp.length < 8) fail(400, "Choisis un mot de passe d'au moins 8 caractères.");
    if (!b.cgv) fail(400, "Accepte les conditions générales pour créer ton compte.");
    const lbc = lienLbc(b.lbc), adresse = adresseVendeur(b.adresse);
    if (db.prepare("SELECT 1 FROM users WHERE email = ?").get(email)) fail(409, "Un compte existe déjà avec cette adresse. Connecte-toi.");
    const r = db.prepare("INSERT INTO users(email, pass, created, cgv_at, cgv_version) VALUES (?, ?, ?, ?, ?)").run(email, hashPass(mdp), now(), now(), CGV_VERSION);
    const uid = Number(r.lastInsertRowid), t = createSession(uid);
    if (lbc) db.prepare("UPDATE users SET lbc = ? WHERE id = ?").run(lbc, uid);
    db.prepare("UPDATE users SET adresse = ? WHERE id = ?").run(adresse, uid);
    const pv = normaliserProfil(b.vendeur);
    if (Object.keys(pv).length) db.prepare("UPDATE users SET vendeur = ? WHERE id = ?").run(JSON.stringify(pv), uid);
    envoyerVerif(uid, email).catch(() => {});
    return ok({ ok: true }, 200, { "Set-Cookie": sessionCookie(t, secure()) });
  }
  if (p === "/api/connexion" && method === "POST") {
    const b = body(), email = txt(b.email, 254).toLowerCase();
    if (!allow("cx:" + ip, 20, 900) || !allow("cxm:" + email, 8, 900)) fail(429, "Trop d'essais. Attends un quart d'heure ou utilise « Mot de passe oublié ».");
    const u = db.prepare("SELECT * FROM users WHERE email = ?").get(email);
    if (!u || !checkPass(String(b.motdepasse || ""), u.pass)) fail(401, "E-mail ou mot de passe incorrect.");
    return ok({ ok: true }, 200, { "Set-Cookie": sessionCookie(createSession(u.id), secure()) });
  }
  if (p === "/api/deconnexion" && method === "POST") { endSession(req); return ok({ ok: true }, 200, { "Set-Cookie": sessionCookie("", secure()) }); }
  if (p === "/api/oubli" && method === "POST") {
    const email = txt(body().email, 254).toLowerCase();
    if (!allow("oubli:" + ip, 5, 3600)) fail(429, "Trop de demandes, réessaie plus tard.");
    const u = validEmail(email) && db.prepare("SELECT * FROM users WHERE email = ?").get(email);
    if (u) await sendMail(u.email, "Ton nouveau mot de passe RetroRevente", `Bonjour,\n\nPour choisir un nouveau mot de passe, ouvre ce lien (valable une heure) :\n${SITE()}/app/?reinitialiser=${makeReset(u.id)}\n\nSi tu n'as rien demandé, ignore ce message.\n\nRetroRevente`);
    return ok({ ok: true });
  }
  if (p === "/api/verifier" && method === "POST") {
    const j = String(body().jeton || ""); if (!/^[A-Za-z0-9_-]{20,64}$/.test(j)) fail(400, "Lien invalide.");
    const h = crypto.createHash("sha256").update(j).digest("hex"), v = db.prepare("SELECT id FROM users WHERE verif_token = ?").get(h);
    if (!v) fail(400, "Ce lien a déjà servi ou n'est plus valable.");
    db.prepare("UPDATE users SET email_ok = 1, verif_token = '' WHERE id = ?").run(v.id);
    return ok({ ok: true });
  }
  if (p === "/api/reinitialiser" && method === "POST") {
    const b = body(), mdp = String(b.motdepasse || "");
    if (mdp.length < 8) fail(400, "Choisis un mot de passe d'au moins 8 caractères.");
    const u = useReset(txt(b.jeton, 100)); if (!u) fail(400, "Ce lien a expiré. Refais une demande.");
    db.prepare("UPDATE users SET pass = ?, email_ok = 1 WHERE id = ?").run(hashPass(mdp), u.id);   // le lien reçu prouve l'adresse
    endAllSessions(u.id);
    return ok({ ok: true }, 200, { "Set-Cookie": sessionCookie(createSession(u.id), secure()) });
  }

  const u = currentUser(req);
  if (!u) fail(401, "Connecte-toi pour continuer.");

  if (p === "/api/moi" && method === "GET") return ok(me(u));
  // Clé de l'extension : créée depuis l'appli (session), transmise à l'extension par la page, révocable.
  if (p === "/api/extension/cle" && method === "POST") {
    if (!allow("extcle:" + u.id, 20, 3600)) fail(429, "Trop de demandes, réessaie plus tard.");
    return ok({ ok: true, cle: createExtKey(u.id) });
  }
  if (p === "/api/extension/cle" && method === "DELETE") return ok({ ok: true, supprimees: endExtKeys(u.id) });
  if (p === "/api/compte/motdepasse" && method === "POST") {
    const b = body();
    if (!checkPass(String(b.ancien || ""), u.pass)) fail(400, "Mot de passe actuel incorrect.");
    if (String(b.nouveau || "").length < 8) fail(400, "Choisis un mot de passe d'au moins 8 caractères.");
    db.prepare("UPDATE users SET pass = ? WHERE id = ?").run(hashPass(String(b.nouveau)), u.id);
    return ok({ ok: true });
  }
  if (p === "/api/compte/profil" && method === "POST") {
    const b = body(), maj = {};
    if (b.pseudo !== undefined) {
      const ps = txt(b.pseudo, 40).replace(/\s+/g, " ");
      if (ps && !/^[\p{L}\p{N} ._'-]{2,40}$/u.test(ps)) fail(400, "Pseudo : 2 à 40 caractères, lettres, chiffres, espaces, points, tirets.");
      maj.pseudo = ps;
    }
    if (b.lbc !== undefined) maj.lbc = lienLbc(b.lbc);
    if (b.adresse !== undefined) maj.adresse = adresseVendeur(b.adresse);
    if (b.teinte !== undefined) {
      if (rights(u).id !== "collectionneur") fail(403, "Le choix de la couleur du site est réservé à la formule Collectionneur.");
      if (!TEINTES.includes(b.teinte)) fail(400, "Couleur inconnue.");
      maj.teinte = b.teinte === "or" ? "" : b.teinte;
    }
    if (b.vendeur !== undefined) { const pv = normaliserProfil(b.vendeur); maj.vendeur = Object.keys(pv).length ? JSON.stringify(pv) : ""; }
    if (b.avatar !== undefined) {
      const a = String(b.avatar || "");
      if (a && (!/^data:image\/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$/.test(a) || a.length > 120000)) fail(400, "Image de profil invalide ou trop lourde.");
      maj.avatar = a;
    }
    for (const [k, v] of Object.entries(maj)) db.prepare(`UPDATE users SET ${k} = ? WHERE id = ?`).run(v, u.id);
    return ok(me(db.prepare("SELECT * FROM users WHERE id = ?").get(u.id)));
  }
  if (p === "/api/verifier/renvoyer" && method === "POST") {
    if (u.email_ok) return ok({ ok: true, deja: true });
    if (!allow("verif:" + u.id, 3, 3600)) fail(429, "Lien déjà renvoyé plusieurs fois : regarde aussi dans les courriers indésirables.");
    if (!(await envoyerVerif(u.id, u.email))) fail(503, "L'envoi d'e-mails est momentanément indisponible, réessaie plus tard.");
    return ok({ ok: true });
  }
  if (p === "/api/compte/email" && method === "POST") {
    const b = body(), email = txt(b.email, 254).toLowerCase();
    if (!checkPass(String(b.motdepasse || ""), u.pass)) fail(400, "Mot de passe incorrect.");
    if (!validEmail(email)) fail(400, "Adresse e-mail invalide.");
    if (email === u.email.toLowerCase()) fail(400, "C'est déjà ton adresse.");
    if (jetable(email)) fail(400, "Les adresses e-mail jetables ne sont pas acceptées.");
    if (db.prepare("SELECT 1 FROM users WHERE email = ?").get(email)) fail(409, "Un compte utilise déjà cette adresse.");
    if (!allow("mail:" + u.id, 5, 3600)) fail(429, "Trop de demandes, réessaie plus tard.");
    const t = crypto.randomBytes(24).toString("base64url"), h = crypto.createHash("sha256").update(t).digest("hex");
    db.prepare("UPDATE users SET email_new = ?, email_token = ?, email_until = ? WHERE id = ?").run(email, h, new Date(Date.now() + 24 * 3600e3).toISOString(), u.id);
    const envoye = await sendMail(email, "Confirme ta nouvelle adresse RetroRevente", `Bonjour,\n\nPour utiliser cette adresse sur RetroRevente, ouvre ce lien (valable 24 heures) :\n${SITE()}/app/?email=${t}\n\nSi tu n'as rien demandé, ignore ce message.\n\nRetroRevente`);
    if (!envoye) {
      // Pas d'envoi d'e-mails configuré : on applique directement (le mot de passe a été vérifié).
      db.prepare("UPDATE users SET email = ?, email_new = '', email_token = '', email_until = '' WHERE id = ?").run(email, u.id);
      return ok({ ok: true, applique: true, moi: me(db.prepare("SELECT * FROM users WHERE id = ?").get(u.id)) });
    }
    sendMail(u.email, "Changement d'adresse demandé", `Bonjour,\n\nUn changement d'adresse vers ${email} a été demandé sur ton compte RetroRevente. Si ce n'est pas toi, change ton mot de passe.\n\nRetroRevente`).catch(() => {});
    return ok({ ok: true, applique: false });
  }
  if (p === "/api/compte/email/confirmer" && method === "POST") {
    const h = crypto.createHash("sha256").update(txt(body().jeton, 100)).digest("hex");
    if (!u.email_token || u.email_token !== h || u.email_until < now()) fail(400, "Ce lien a expiré. Refais la demande depuis ton compte.");
    if (db.prepare("SELECT 1 FROM users WHERE email = ? AND id != ?").get(u.email_new, u.id)) fail(409, "Un compte utilise déjà cette adresse.");
    db.prepare("UPDATE users SET email = email_new, email_new = '', email_token = '', email_until = '', email_ok = 1 WHERE id = ?").run(u.id);
    return ok(me(db.prepare("SELECT * FROM users WHERE id = ?").get(u.id)));
  }
  if (p === "/api/ia/nettoyer" && method === "POST") {
    iaAllowed(u, "nettoyer", req); const b = body(); const jpg = await retoucher(b.photo, b.rotation, rights(u).id === "gratuit"); bump(u.id, "nettoyer"); return ok({ ok: true, photo: jpg });
  }
  if (p === "/api/compte/supprimer" && method === "POST") {
    if (!checkPass(String(body().motdepasse || ""), u.pass)) fail(400, "Mot de passe incorrect.");
    if (u.stripe_sub && ["active", "trialing", "past_due"].includes(u.plan_status)) fail(400, "Résilie d'abord ton abonnement depuis « Gérer mon abonnement ».");
    db.prepare("DELETE FROM users WHERE id = ?").run(u.id);
    fs.rmSync(path.dirname(photoPath(u.id, "x")), { recursive: true, force: true });
    return ok({ ok: true }, 200, { "Set-Cookie": sessionCookie("", secure()) });
  }

  /* --- fiches --- */
  // Vues et favoris relevés par l'app Mac (même format que /api/extension/stats).
  if (p === "/api/stats" && method === "POST") {
    if (!allow("stats:" + u.id, 120, 3600)) fail(429, "Trop de relevés, réessaie dans un moment.");
    return ok(enregistrerStats(u.id, body()));
  }
  if (p === "/api/objets" && method === "GET") { recusAuto(u.id); const t = listItems(u.id); if (t.some((x) => estLot(x) && !VENDU(x.statut))) tx(() => t.forEach((x) => { if (estLot(x)) reparerLot(u.id, x); })); t.filter(SANS_RARETE).slice(0, 8).forEach((x) => rareteAuto(u.id, x.id)); return ok({ objets: t.some((x) => estLot(x)) ? listItems(u.id) : t }); }
  if (p === "/api/objets" && method === "POST") {
    const b = body();
    const id = crypto.randomBytes(8).toString("hex");
    const item = tx(() => {
      needQuota(u);
      const it = nettoyer(b.objet || {}, null);
      it.histPrix = majHistPrix(null, it.prixDemande);
      db.prepare("INSERT INTO items(id, user_id, data, created, updated) VALUES (?, ?, ?, ?, ?)").run(id, u.id, JSON.stringify(it), now(), now());
      bump(u.id, "ajout");
      return it;
    });
    if (typeof b.photo === "string" && b.photo) {
      try { item.photo = savePhoto(u.id, id, b.photo); item.photos = item.photo ? [{ id: "p0", legende: txt(b.legende, 200) }] : []; db.prepare("UPDATE items SET data = ? WHERE id = ?").run(JSON.stringify(item), id); }
      catch (e) { if (!(e instanceof HttpError)) throw e; }
    }
    if (SANS_RARETE(item)) rareteAuto(u.id, id);
    return ok({ ok: true, objet: getItem(u.id, id) });
  }
  const mo = /^\/api\/objets\/([a-f0-9]{16})$/.exec(p);
  if (mo) {
    const avant = getItem(u.id, mo[1]); if (!avant) fail(404, "Article introuvable.");
    if (method === "PUT") { const r = modifierObjet(u.id, avant, body()); if (r && SANS_RARETE(r.objet)) rareteAuto(u.id, avant.id); return ok(r); }
    if (method === "DELETE") {
      if (estLot(avant)) { defaireLot(u.id, avant); return ok({ ok: true }); }
      const sesLots = lotsDe(u.id, avant), lv = sesLots.find((l) => VENDU(l.statut));
      if (lv) fail(409, `Cet article est parti avec le lot « ${lv.titre} » : défais le lot avant de le supprimer.`);
      // supprimé (un doublon, par exemple) : il quitte d'abord ses lots, qui se recalculent
      if (sesLots.length) tx(() => sesLots.forEach(({ id: lid }) => {
        const l = getItem(u.id, lid); if (!estLot(l)) return;
        const reste = l.articles.filter((id) => id !== avant.id);
        if (reste.length < MIN_LOT) return defaireLot(u.id, l);
        const { _annonceAJour, _ratio, ...n } = recomposer(u.id, l, reste, l.theme && !reste.some((id) => (getItem(u.id, id) || {}).titre === avant.titre) ? { ...l.theme, complet: false } : l.theme);
        const ph = photosDe(l), part = ph.filter((x) => x.de === avant.id || (!x.de && x.id !== (ph[0] && ph[0].id) && x.legende === avant.titre)).slice(0, 1);
        for (const x of part) oterPhoto(u.id, l.id, x.id);
        const photos = ph.filter((x) => !part.includes(x));
        ecrire(u.id, { ...n, photos, photo: photos.length > 0 });
      }));
      db.prepare("DELETE FROM items WHERE id = ? AND user_id = ?").run(avant.id, u.id);
      for (const x of photosDe(avant)) oterPhoto(u.id, avant.id, x.id);
      for (const x of preuvesDe(avant)) fs.rmSync(fichierPreuve(u.id, avant.id, x.id), { force: true });
      return ok({ ok: true });
    }
  }
  // Suivi des colis : relit l'état chez La Poste des colis envoyés pas encore livrés (au plus une fois par heure chacun,
  // sauf « force » sur un seul colis), et le fait suivre aux articles d'un lot.
  if (p === "/api/suivis" && method === "POST") {
    const b = body(), force = !!b.force, seuls = Array.isArray(b.ids) ? new Set(b.ids.map(String)) : null;
    const l = listItems(u.id).filter((o) => o.statut === "envoye" && o.suivi && !o.livreLe && suiviAuto(o.transporteur) && !(o.suiviEtat && o.suiviEtat.fini) && (!seuls || seuls.has(o.id)) && (!lotsDe(u.id, o).some((x) => VENDU(x.statut))))
      .filter((o) => (force && seuls) || !o.suiviEtat || Date.now() - Date.parse(o.suiviEtat.maj || 0) > 3600e3).slice(0, 15);
    if (l.length && !allow("suivi:" + u.id, 40, 3600)) fail(429, "Suivi déjà relu plusieurs fois, réessaie dans un moment.");
    const objets = [];
    for (const o of l) {
      let e; try { e = await etatLaPoste(o.suivi); } catch (err) { console.error("suivi", err.message); continue; }
      const suiviEtat = { ...(e || { libelle: "", date: "", livre: false, fini: false }), maj: new Date().toISOString() };
      // Colis livré : l'acheteur l'a reçu, la vente passe en « Reçu ».
      const n = { ...o, suiviEtat, ...(suiviEtat.livre && !o.livreLe ? { livreLe: suiviEtat.date || new Date().toISOString().slice(0, 10), statut: "recu" } : {}) };
      tx(() => { ecrire(u.id, n); if (estLot(n)) for (const id of n.articles) { const m = getItem(u.id, id); if (m && VENDU(m.statut)) { poserColis(m, n); m.statut = n.statut; ecrire(u.id, m); } } });
      objets.push(getItem(u.id, o.id));
    }
    return ok({ objets, auto: !!process.env.LAPOSTE_API_KEY });
  }
  // Galerie : ajouter, remplacer (retouche) ou retirer une photo
  const mg = /^\/api\/objets\/([a-f0-9]{16})\/photos(?:\/(p0|[a-f0-9]{8}))?$/.exec(p);
  if (mg) {
    const avant = getItem(u.id, mg[1]); if (!avant) fail(404, "Article introuvable.");
    const liste = photosDe(avant), b = method === "DELETE" ? {} : body();
    let photos = liste;
    if (method === "POST" && !mg[2]) {
      if (liste.length >= MAX_PHOTOS) fail(400, "12 photos au plus par article.");
      const pid = liste.some((x) => x.id === "p0") || liste.length ? crypto.randomBytes(4).toString("hex") : "p0";
      if (!savePhoto(u.id, avant.id, String(b.photo || ""), pid)) fail(400, "Photo manquante.");
      photos = [...liste, { id: pid, legende: txt(b.legende, 200) }];
    } else if (method === "PUT" && mg[2]) {
      if (!liste.some((x) => x.id === mg[2])) fail(404, "Photo introuvable.");
      if (typeof b.photo === "string" && b.photo) savePhoto(u.id, avant.id, b.photo, mg[2]);
      if (typeof b.legende === "string") photos = liste.map((x) => (x.id === mg[2] ? { ...x, legende: txt(b.legende, 200) } : x));
    } else if (method === "DELETE" && mg[2]) {
      oterPhoto(u.id, avant.id, mg[2]);
      photos = liste.filter((x) => x.id !== mg[2]);
    } else fail(405, "Méthode non prise en charge.");
    const { id: _i, cree: _c, modifie: _m, ...data } = avant;
    // la mosaïque d'un lot vient d'être refaite : elle est à jour
    if (estLot(avant) && b.photo && /articles du lot/.test(String(b.legende || ""))) delete data.mosaiqueAFaire;
    db.prepare("UPDATE items SET data = ?, updated = ? WHERE id = ? AND user_id = ?").run(JSON.stringify({ ...data, photos, photo: photos.length > 0 }), now(), avant.id, u.id);
    return ok({ ok: true, objet: getItem(u.id, avant.id) });
  }
  // Preuves d'envoi : ajouter, voir ou supprimer une photo (le vendeur connecté seulement, jamais la clé de l'extension)
  const mv = /^\/api\/objets\/([a-f0-9]{16})\/preuves(?:\/([a-f0-9]{8}))?$/.exec(p);
  if (mv) {
    const it = getItem(u.id, mv[1]); if (!it) fail(404, "Article introuvable.");
    const liste = preuvesDe(it);
    if (method === "POST" && !mv[2]) {
      const b = body(), genre = parmi(b.genre, GENRES_PREUVE, "");
      if (!genre) fail(400, "Indique ce que montre la photo.");
      if (liste.length >= MAX_PREUVES) fail(400, `${MAX_PREUVES} photos de preuve au plus par vente.`);
      const pid = crypto.randomBytes(4).toString("hex");
      if (!savePhoto(u.id, it.id, String(b.photo || ""), "preuve-" + pid)) fail(400, "Photo manquante.");
      garderPreuves(u.id, it.id, [...liste, { id: pid, genre, le: now() }]);
      return ok({ ok: true, objet: getItem(u.id, it.id) });
    }
    if (!mv[2] || !liste.some((x) => x.id === mv[2])) fail(404, "Photo introuvable.");
    const f = fichierPreuve(u.id, it.id, mv[2]);
    if (method === "GET") {
      if (!fs.existsSync(f)) fail(404, "Photo introuvable.");
      return { status: 200, body: fs.readFileSync(f), headers: { "Content-Type": "image/jpeg", "Cache-Control": "private, no-store" } };
    }
    if (method === "DELETE") {
      garderPreuves(u.id, it.id, liste.filter((x) => x.id !== mv[2])); fs.rmSync(f, { force: true });
      return ok({ ok: true, objet: getItem(u.id, it.id) });
    }
    fail(405, "Méthode non prise en charge.");
  }
  /* --- lots --- */
  if (p === "/api/lots/cote" && method === "POST") {
    const b = body(), ids = (Array.isArray(b.articles) ? b.articles : []).map(String).filter((x) => ID.test(x)).slice(0, MAX_LOT);
    return ok({ ok: true, cote: coteLot(ids.map((id) => getItem(u.id, id)).filter(Boolean), themeDe(b.theme)) });
  }
  if (p === "/api/lots/suggestions" && method === "POST") {
    const b = body(), tous = listItems(u.id);
    // Tous les articles à vendre comptent, même ceux déjà dans un lot (un jeu peut être dans plusieurs lots) ;
    // on ne repropose pas un lot qui existe déjà avec exactement les mêmes articles.
    const existants = new Set(tous.filter((l) => estLot(l) && !VENDU(l.statut)).map((l) => [...l.articles].sort().join(",")));
    const libres = tous.filter((o) => !estLot(o) && !VENDU(o.statut) && o.statut !== "retire");
    let l, parIa = false;
    // Les lots déjà créés sont écartés AVANT de garder les 8 premières idées : sinon, une fois les premières idées
    // devenues des lots, il ne restait plus rien à proposer (« Pas encore d'idée de lot » avec 20 jeux à vendre).
    if (b.ia && libres.length >= MIN_LOT) { iaAllowed(u, "dialogue", req); l = await ia.suggererLots(libres, existants); bump(u.id, "dialogue"); parIa = true; }
    else l = suggestionsLocales(libres, 8, existants);
    const par = new Map(libres.map((o) => [o.id, o]));
    l = l.filter((x) => !existants.has([...x.articles].sort().join(",")));
    return ok({ ok: true, ia: parIa, suggestions: l.map((x) => ({ ...x, cote: coteLot(x.articles.map((id) => par.get(id)).filter(Boolean), { nom: x.theme, type: x.type, complet: x.complet }) })) });
  }
  if (p === "/api/lots" && method === "POST") {
    const b = body(), theme = themeDe(b.theme);
    const id = crypto.randomBytes(8).toString("hex");
    const lot = tx(() => {
      const membres = articlesPourLot(u.id, b.articles), r = resumeLot(membres), c = coteLot(membres, theme);
      const a = annonceLotSimple(membres, c.conseille, theme);
      const it = { ...nettoyer({ titre: a.titre, categorie: r.categorie, plateforme: r.plateforme, etat: r.etat, prixDemande: c.conseille, titreAnnonce: a.titre, texteAnnonce: a.description, statut: "en_vente" }, null), annonceGeneree: a.description, contenu: "", articles: membres.map((m) => m.id), theme };
      it.histPrix = majHistPrix(null, it.prixDemande);
      db.prepare("INSERT INTO items(id, user_id, data, created, updated) VALUES (?, ?, ?, ?, ?)").run(id, u.id, JSON.stringify(it), now(), now());
      for (const m of membres) { ajouterAuLot(m, id); ecrire(u.id, m); }
      return it;
    });
    // Photos du lot : la mosaïque composée par l'appli en premier, puis la première photo de chaque article.
    const photos = [];
    if (typeof b.photo === "string" && b.photo) { try { if (savePhoto(u.id, id, b.photo, "p0")) photos.push({ id: "p0", legende: txt(`Les ${lot.articles.length} articles du lot réunis`, 200) }); } catch (e) { if (!(e instanceof HttpError)) throw e; } }
    for (const mid of lot.articles) {
      if (photos.length >= MAX_PHOTOS) break;
      const m = getItem(u.id, mid), ph = m && photosDe(m)[0], f = ph && fichierPhoto(u.id, m.id, ph.id);
      if (!f || !fs.existsSync(f)) continue;
      const pid = photos.length ? crypto.randomBytes(4).toString("hex") : "p0";
      fs.mkdirSync(path.dirname(fichierPhoto(u.id, id, pid)), { recursive: true });
      fs.copyFileSync(f, fichierPhoto(u.id, id, pid));
      photos.push({ id: pid, legende: txt(m.titre, 200), de: m.id });
    }
    if (photos.length) ecrire(u.id, { ...getItem(u.id, id), photos, photo: true });
    return ok({ ok: true, objet: getItem(u.id, id) });
  }
  const ml = /^\/api\/lots\/([a-f0-9]{16})(\/annonce)?$/.exec(p);
  if (ml) {
    const lot = getItem(u.id, ml[1]); if (!estLot(lot)) fail(404, "Lot introuvable.");
    if (ml[2] && method === "POST" && body().simple) {
      // l'annonce de l'appli pour la composition actuelle, sans l'IA (gratuit)
      const px = prix(body().prixDemande) ?? lot.prixDemande;
      const a = annonceLotSimple(lot.articles.map((id) => getItem(u.id, id)).filter(Boolean), px, lot.theme);
      return ok({ ok: true, ...a });
    }
    if (ml[2] && method === "POST") {
      iaAllowed(u, "dialogue", req);
      const membres = lot.articles.map((id) => getItem(u.id, id)).filter(Boolean);
      const a = await ia.annonceLot(membres, { theme: lot.theme, prixDemande: body().prixDemande ?? lot.prixDemande });
      bump(u.id, "dialogue");
      return ok({ ok: true, ...a });
    }
    if (ml[2]) fail(405, "Méthode non prise en charge.");
    if (method === "DELETE") { defaireLot(u.id, lot); return ok({ ok: true }); }
    if (method === "PUT") {
      if (VENDU(lot.statut)) fail(409, "Ce lot est vendu : sa composition ne change plus.");
      const membres = tx(() => {
        const l = articlesPourLot(u.id, body().articles), garde = new Set(l.map((m) => m.id));
        for (const id of lot.articles) if (!garde.has(id)) { const m = getItem(u.id, id); if (m && lotsIds(m).includes(lot.id)) { oterDuLot(m, lot.id); ecrire(u.id, m); } }
        for (const m of l) if (!lotsIds(m).includes(lot.id)) { ajouterAuLot(m, lot.id); ecrire(u.id, m); }
        // prix, titre et annonce de l'appli suivent la nouvelle composition
        const { _annonceAJour, _ratio, ...it } = recomposer(u.id, lot, l.map((m) => m.id), lot.theme);
        ecrire(u.id, { ...it, mosaiqueAFaire: true });
        return l;
      });
      return ok({ ok: true, objet: getItem(u.id, lot.id), cote: coteLot(membres, lot.theme) });
    }
  }
  const mp = /^\/api\/photo\/([a-f0-9]{16})(?:\/(p0|[a-f0-9]{8}))?$/.exec(p);
  if (mp && method === "GET") {
    const it = getItem(u.id, mp[1]); if (!it) fail(404, "Pas de photo.");
    const ph = photosDe(it), pid = mp[2] || (ph[0] && ph[0].id);
    if (!pid || !ph.some((x) => x.id === pid)) fail(404, "Pas de photo.");
    const f = fichierPhoto(u.id, it.id, pid);
    if (!fs.existsSync(f)) fail(404, "Pas de photo.");
    // ?t=v : vignette des cartes (640 px), la photo entière si elle ne peut pas être faite
    const v = req.query && req.query.get("t") === "v" ? await vignetteDe(f) : null;
    return { status: 200, body: v || fs.readFileSync(f), headers: { "Content-Type": "image/jpeg", "Cache-Control": "private, max-age=600" } };
  }

  /* --- Mode test des formules : uniquement les comptes listés dans ADMIN_EMAILS (vérifié ici, côté serveur) --- */
  if (p === "/api/admin/formule" && method === "POST") {
    if (!isAdmin(u)) fail(404, "Adresse inconnue.");
    const f = String(body().formule || "");
    if (f && !PLANS[f]) fail(400, "Formule inconnue.");
    db.prepare("UPDATE users SET test_plan = ? WHERE id = ?").run(f, u.id);
    return ok({ ok: true, moi: me(db.prepare("SELECT * FROM users WHERE id = ?").get(u.id)) });
  }

  /* --- IA --- */
  if (p === "/api/ia/identifier" && method === "POST") { iaAllowed(u, "identifier", req); const b = body(); const o = await ia.identifier(b.photo, ["films", "connectes"].includes(b.indice) ? b.indice : ""); bump(u.id, "identifier"); return ok({ ok: true, objet: o }); }
  if (p === "/api/ia/legender" && method === "POST") { iaAllowed(u, "legender", req); const b = body(); const tr = [];
    // L'app envoie l'article et ses photos : l'IA lit les fichiers du serveur, pas une copie refaite par l'app
    // (une photo arrivait toute noire et l'annonce disait « Photo entièrement noire, vue impossible à identifier »).
    b.photos = photosServeur(u.id, b.objet, b.photos);
    // Avec « flux », l'avancement (photo N/M, jaunissement) est envoyé au fil de l'eau, puis le résultat.
    if (b.flux) return { status: 200, headers: {}, flux: async (envoi) => {
      try { const l = await ia.legender(b.photos, b.objet || {}, tr, (x) => envoi({ progres: x })); bump(u.id, "legender"); envoi({ fin: true, ok: true, ...l, ...(isAdmin(u) ? { trace: tr } : {}) }); }
      catch (e) { console.error("legender", e && e.message); envoi({ fin: true, error: e instanceof ia.IaError ? e.message : "Le service d'IA est momentanément indisponible, réessaie.", statut: e instanceof ia.IaError ? 422 : 500, ...(isAdmin(u) ? { trace: tr } : {}) }); }
    } };
    let l; try { l = await ia.legender(b.photos, b.objet || {}, tr); } catch (e) { if (isAdmin(u)) e.trace = tr; throw e; } bump(u.id, "legender"); return ok({ ok: true, ...l, ...(isAdmin(u) ? { trace: tr } : {}) }); }
  if (p === "/api/ia/inventaire" && method === "POST") { iaAllowed(u, "identifier", req); const o = await ia.inventaire(body().photo); bump(u.id, "identifier"); return ok({ ok: true, ...o }); }
  // Jaquette, captures, descriptif et notes d'un jeu (IGDB et Wikipédia, gardés en cache).
  if (p === "/api/jeu-infos" && method === "POST") {
    if (!allow("infos:" + u.id, 200, 3600)) fail(429, "Trop de recherches d'infos, réessaie dans un moment.");
    const b = body();
    try { return ok({ ok: true, infos: await infosJeu({ titre: b.titre, plateforme: b.plateforme, ref: b.ref }, ia.traduire) }); }
    catch (e) { console.error("infos jeu", e.message); fail(503, "Les infos du jeu sont momentanément indisponibles."); }
  }
  // Affiche, images, synopsis, réalisateur, casting et notes d'un film (TMDB, Wikidata ou Wikipédia, gardés en cache).
  if (p === "/api/film-infos" && method === "POST") {
    if (!allow("infos:" + u.id, 200, 3600)) fail(429, "Trop de recherches d'infos, réessaie dans un moment.");
    const b = body();
    try { return ok({ ok: true, infos: await infosFilm({ titre: b.titre, annee: b.annee, ref: b.ref }) }); }
    catch (e) { console.error("infos film", e.message); fail(503, "Les infos du film sont momentanément indisponibles."); }
  }
  if (p === "/api/lot-cartes" && method === "POST") return ok({ ok: true, lot: ia.lotCartes(body().cartes) });
  if (p === "/api/ia/cote" && method === "POST") { iaAllowed(u, "cote", req); const ob = body().objet || {}, c = await ia.estimerCote(ob); if (c && c.rarete) { c.rarete = ia.rareteVraisemblable(c.rarete, { ...ob, cote: c }); if (!c.rarete) delete c.rarete; } bump(u.id, "cote"); return ok({ ok: true, cote: c }); }
  // « Je l'achète ou pas ? » : ce que vend l'annonce d'un autre. La cote de chaque article passe ensuite par /api/ia/cote.
  // Réservé aux formules payantes : l'essai gratuit porte sur un article à vendre, il ne doit pas partir ici.
  if (p === "/api/ia/achat" && method === "POST") {
    if (rights(u).id === "gratuit") fail(402, "Vérifier un achat est inclus dans les formules payantes.", { ia: true });
    iaAllowed(u, "achat", req); const o = await ia.lireAnnonceAchat(body()); bump(u.id, "identifier"); return ok({ ok: true, ...o });
  }
  if (p === "/api/ia/dialoguer" && method === "POST") {
    iaAllowed(u, "dialogue", req);
    const b = body(); const out = await ia.dialoguer(b.messages, b.fiche || {}); bump(u.id, "dialogue"); return ok({ ok: true, ...out });
  }
  if (p === "/api/ia/endroit" && method === "POST") { iaAllowed(u, "cadrer", req); const tr = []; const s = await ia.endroit(body().photo, tr); bump(u.id, "cadrer"); return ok({ ok: true, ...s, ...(isAdmin(u) ? { trace: tr } : {}) }); }
  if (p === "/api/ia/cadrer" && method === "POST") { iaAllowed(u, "cadrer", req); const c = await ia.cadrer(body().photo); bump(u.id, "cadrer"); return ok({ ok: true, cadre: c }); }
  if (p === "/api/compter" && method === "POST") { const q = body().quoi; if (q === "lbc" || q === "ebay") bump(u.id, q); return ok({ ok: true }); }

  /* --- export --- */
  if (p === "/api/export.csv" && method === "GET") {
    if (!rights(u).export) fail(402, "L'export est inclus dans la formule Collectionneur.");
    const tous = listItems(u.id), noms = new Map(tous.filter(estLot).map((l) => [l.id, l.titre]));
    // les lots n'ont pas de ligne à eux : leurs articles portent chacun sa part du prix, et le nom du lot
    return { status: 200, body: Buffer.from(csv(tous.filter((o) => !estLot(o)).map((o) => ({ ...o, lot: lotsIds(o).map((id) => noms.get(id)).filter(Boolean).join(" ; ") })))), headers: { "Content-Type": "text/csv; charset=utf-8", "Content-Disposition": `attachment; filename="retrorevente-${new Date().toISOString().slice(0, 10)}.csv"` } };
  }

  /* --- paiement --- */
  if (p === "/api/paiement" && method === "POST") {
    // Version Pro pas encore lancée : aucun paiement tant que PRO_OUVERT n'est pas à 1 sur le serveur.
    if (process.env.PRO_OUVERT !== "1") fail(503, "La version Pro arrive bientôt : aucun paiement pour l'instant.");
    if (!stripe.stripeReady()) fail(503, "Le paiement arrive très bientôt.");
    const b = body(), offre = parmi(b.offre, ["vendeur", "collectionneur", "pass"], ""), periode = b.periode === "an" ? "an" : "mois";
    if (!offre) fail(400, "Offre inconnue.");
    if (offre !== "pass" && u.stripe_sub && ["active", "trialing", "past_due"].includes(u.plan_status)) return ok({ url: await stripe.portal(u) });
    return ok({ url: await stripe.checkout(u, offre, periode) });
  }
  if (p === "/api/portail" && method === "POST") return ok({ url: await stripe.portal(u) });
  // « Résilier votre contrat » (art. L215-1-1 et D215-1 à D215-3 du Code de la consommation).
  if (p === "/api/resilier" && method === "POST") {
    if (!u.stripe_sub || !["active", "trialing", "past_due"].includes(u.plan_status) || u.plan_cancel) fail(400, "Tu n'as pas d'abonnement en cours à résilier.");
    const d = demande(body(), u);
    await stripe.resilier(u);
    const contenu = { ...d, contrat: contratDe(u), fin: u.plan_end };
    trace("resiliation", u, d.email, contenu);
    const quand = heureFr(now()), fin = u.plan_end ? dateFr(u.plan_end) : "";
    await envoyer([d.email, u.email], "Confirmation de ta résiliation", `Bonjour ${d.nom},

Nous avons bien reçu la notification de résiliation de ton contrat le ${quand}.

Contrat : ${contenu.contrat}
Nom : ${d.nom}
Adresse e-mail de confirmation : ${d.email}

Ton abonnement prend fin le ${fin}. Jusqu'à cette date, tu gardes tous les avantages de ta formule ; aucun autre paiement ne sera prélevé. Ensuite, ton compte passe en formule Découverte (gratuite) : tes fiches restent disponibles.`);
    return ok({ ok: true, fin: u.plan_end });
  }
  // « Renoncer au contrat ici » (art. L221-21 et D221-5 du Code de la consommation, depuis le 19 juin 2026).
  if (p === "/api/retractation" && method === "POST") {
    const lim = retractableJusqua(u);
    if (!lim) fail(400, "Le délai de rétractation de 14 jours est terminé pour ton dernier achat.");
    const d = demande(body(), u);
    const contenu = { ...d, contrat: contratDe(u), achat: u.achat_at, montant: u.achat_montant / 100 };
    await stripe.arreter(u);
    const at = now();
    trace("retractation", u, d.email, contenu);
    const jours = Math.max(0, Math.floor((Date.parse(at) - Date.parse(u.achat_at)) / 864e5));   // jours entiers écoulés, arrondi en faveur du client
    const duree = u.achat_ref.endsWith(":an") ? 365 : 30;
    const du = Math.min(u.achat_montant, Math.round(u.achat_montant * jours / duree));
    const rembourse = ((u.achat_montant - du) / 100).toFixed(2).replace(".", ",");
    await envoyer([d.email, u.email], "Accusé de réception de ta rétractation", `Bonjour ${d.nom},

Nous avons bien reçu ta rétractation le ${heureFr(at)}.

Contenu de ta déclaration :
- Nom : ${d.nom}
- Contrat : ${contenu.contrat}, conclu le ${heureFr(u.achat_at)}
- Adresse e-mail pour l'accusé de réception : ${d.email}
- Décision : rétractation du contrat

Ta formule est arrêtée et ton compte repasse en formule Découverte (gratuite). Tes fiches restent disponibles.
${jours ? `Comme tu avais demandé que le service commence tout de suite, le montant correspondant au service déjà fourni (${jours} jour${jours > 1 ? "s" : ""} sur ${duree}) est retenu. ` : ""}Nous te remboursons ${rembourse} € sur le moyen de paiement utilisé, au plus tard dans les 14 jours.`);
    await envoyer([process.env.CONTACT_EMAIL || "bonjour@retrorevente.fr"], `[RetroRevente] Rétractation à rembourser : ${rembourse} €`,
      `Rétractation reçue le ${heureFr(at)}.\nCompte : ${u.email} (n° ${u.id}), client Stripe ${u.stripe_customer || "-"}\nContrat : ${contenu.contrat}, payé ${(u.achat_montant / 100).toFixed(2)} € le ${heureFr(u.achat_at)}\nJours utilisés : ${jours} sur ${duree}\n\nÀ FAIRE sous 14 jours : rembourser ${rembourse} € depuis Stripe (Paiements > ce paiement > Rembourser).`);
    return ok({ ok: true, rembourse });
  }

  fail(404, "Adresse inconnue.");
}
