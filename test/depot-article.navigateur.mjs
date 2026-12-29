// Le dépôt ne remplit que l'article demandé, dans un vrai navigateur, sur une page qui imite le dépôt du Bon Coin.
//   node test/depot-article.navigateur.mjs        (hors de `npm test` : il faut Playwright et Chromium)
// 29/12/2026 : baisser le prix d'un jeu modifiait aussi son lot, et c'est le lot qui était déposé à la place du jeu.
import fs from "node:fs";
import path from "node:path";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
let pw;
try { pw = require("playwright"); } catch (e) { pw = require(process.env.PLAYWRIGHT_MODULE || "/opt/node-tools/node_modules/playwright"); }
const ici = path.dirname(new URL(import.meta.url).pathname);
const lire = (f) => fs.readFileSync(path.join(ici, "../extension/" + f), "utf8");
const JEU = "a".repeat(16), LOT = "b".repeat(16), AUTRE = "c".repeat(16);
const art = (id, titre, prix, modifie, publiee = false) => ({ id, titre, nom: titre, description: titre, prix, categorie: "jeux", plateforme: "Nintendo 64", etat: "bon", photo: false, photos: [], publiee, url: "", modifie });
const lot = art(LOT, "Lot 4 jeux N64 : Conker", 310, "2026-12-29T13:00:01Z"), jeu = art(JEU, "Paper Mario", 105, "2026-12-29T13:00:00Z"), autre = art(AUTRE, "Jet Force Gemini", 40, "2026-12-28T10:00:00Z");
const PAGE = `<!doctype html><meta charset=utf-8><body><main><h1>Déposer</h1><label for=t>Titre</label><input id=t name=subject>
<button type=button onclick="window.clics=(window.clics||0)+1">Déposer mon annonce</button></main></body>`;

const nav = await pw.chromium.launch();
async function ouvrir(annonces, aDeposer, hash = "") {
  const p = await nav.newPage();
  await p.route("**/*", (r) => r.fulfill({ contentType: "text/html", body: PAGE }));
  await p.addInitScript(({ annonces, aDeposer }) => {
    const m = { auto: true, continuer: true, prevenir: true, son: false, sonChoix: "muet", ...(aDeposer ? { aDeposer: { at: Date.now(), ...aDeposer } } : {}) };
    window.alertes = [];
    window.chrome = { runtime: { onMessage: { addListener() {} }, getURL: (x) => x, sendMessage: async (x) => { if (x.type === "alerte") window.alertes.push(x); return x.type === "annonces" ? { annonces, profil: {} } : { ok: true }; } },
      storage: { local: { get: async () => ({ ...m }), set: async (o) => { Object.assign(m, o); }, remove: async (k) => { [].concat(k).forEach((c) => delete m[c]); } }, onChanged: { addListener() {} } } };
  }, { annonces, aDeposer });
  const scripts = async () => { await p.addScriptTag({ content: lire("commun.js") }); await p.addScriptTag({ content: lire("lbc.js") }); };
  await p.goto("https://www.leboncoin.fr/deposer-une-annonce" + hash);
  await scripts();
  const lireEtat = async () => { await p.waitForTimeout(5000); return p.evaluate(() => ({ titre: document.getElementById("t").value, article: window.__rrDepotArticle(), alertes: window.alertes.map((a) => [a.titre, a.article]), clics: window.clics || 0 })); };
  return { p, scripts, lireEtat };
}
try {
  // Article demandé présent : c'est lui, même si son lot a été modifié après.
  let e = await (await ouvrir([lot, jeu], { id: JEU, strict: true }, "#rr=" + JEU)).lireEtat();
  assert.equal(e.article, JEU); assert.equal(e.titre, "Paper Mario"); assert.deepEqual(e.alertes, [["À toi de finaliser l'annonce", JEU]]);
  // Repassé Retiré entre-temps (absent de la liste) : rien n'est rempli, surtout pas le lot.
  e = await (await ouvrir([lot], { id: JEU, strict: true }, "#rr=" + JEU)).lireEtat();
  assert.equal(e.article, ""); assert.equal(e.titre, ""); assert.deepEqual(e.alertes, [["Article introuvable", ""]]);
  // Ancien lien encore dans la fiche et « #rr= » perdu en route : toujours le jeu.
  e = await (await ouvrir([lot, { ...jeu, publiee: true }], { id: JEU, strict: true })).lireEtat();
  assert.equal(e.article, JEU); assert.equal(e.titre, "Paper Mario");
  // Autre article demandé sur la page déjà ouverte (seul le # change) : la page repart de zéro, avec le bon.
  const o = await ouvrir([lot, jeu, autre], null, "#rr=" + JEU);
  assert.equal((await o.lireEtat()).article, JEU);
  await Promise.all([o.p.waitForEvent("load"), o.p.evaluate((h) => { location.hash = h; }, "rr=" + AUTRE + "&t=2")]);
  await o.scripts();
  e = await o.lireEtat();
  assert.equal(e.article, AUTRE); assert.equal(e.titre, "Jet Force Gemini");
  assert.equal(e.clics, 0);   // jamais publié tout seul
  console.log("Dépôt du bon article : 4 cas réussis.");
} finally { await nav.close(); }
