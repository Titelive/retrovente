// Photo, note et nombre d'avis de l'acheteur, lus dans l'encadré de la messagerie, dans un vrai navigateur.
//   node test/profil-acheteur.navigateur.mjs        (hors de `npm test` : il faut Playwright et Chromium)
// Pages fictives, d'après la mise en page du Bon Coin : aucun vrai acheteur.
import fs from "node:fs";
import path from "node:path";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
let pw;
try { pw = require("playwright"); } catch (e) { pw = require(process.env.PLAYWRIGHT_MODULE || "/opt/node-tools/node_modules/playwright"); }
const ici = path.dirname(new URL(import.meta.url).pathname);
const lire = (f) => fs.readFileSync(path.join(ici, "../extension/" + f), "utf8");

const page = ({ avatar, note = "", apropos = true, annonce = true, description = "Jeu en bon état" }) => `<!doctype html><meta charset=utf-8><body style="margin:0"><main style="display:flex">
<div style="width:280px">Conversations</div>
<div style="width:600px">${apropos ? "<div><p>À propos de cet acheteur</p><p>Nord</p><p>Membre depuis mai 2015</p></div>" : ""}
<div style="display:flex"><div style="background:#eee;border-radius:12px;padding:8px;width:220px">Bonjour, est-il toujours disponible ? Je suis intéressé.</div></div>
<form><textarea placeholder="Écrivez votre message"></textarea><button type=button>Envoyer</button></form></div>
<div style="width:300px"><div style="display:flex">${avatar}<div><p>Testeur59</p>${note}</div></div><p>Dernière activité il y a 8 minutes</p>
${annonce ? `<div style="display:flex"><img src="https://img.leboncoin.fr/annonce.jpg" style="width:80px;height:80px;border-radius:8px"><div><p>Jeu de test</p><p>40 €</p></div></div><p>${description}</p>` : ""}</div></main></body>`;
const PHOTO = '<img src="https://img.leboncoin.fr/avatar.jpg" style="width:56px;height:56px;border-radius:50%">';
const CADRE = '<span style="display:block;width:56px;height:56px;border-radius:9999px;overflow:hidden"><img src="https://img.leboncoin.fr/avatar.jpg" style="width:100%;height:100%"></span>';
const LETTRE = '<div style="width:56px;height:56px;border-radius:50%;background:purple">T</div>';
const NOTE = '<div style="display:flex"><span>★</span><span>4,8</span><span>(46)</span></div>';
const A = "https://img.leboncoin.fr/avatar.jpg";
const CAS = [
  ["photo ronde et note", { avatar: PHOTO, note: "<p>5 (7)</p>" }, { nom: "Testeur59", avatar: A, note: 5, avis: 7 }],
  ["photo dans un cadre rond, note en morceaux", { avatar: CADRE, note: NOTE }, { nom: "Testeur59", avatar: A, note: 4.8, avis: 46 }],
  ["initiale, beaucoup d'avis", { avatar: LETTRE, note: "<p>4,9 (1 315)</p>" }, { nom: "Testeur59", avatar: "", note: 4.9, avis: 1315 }],
  ["en ligne", { avatar: PHOTO, note: "<p>En ligne</p><p>5 (46)</p>" }, { nom: "Testeur59", avatar: A, note: 5, avis: 46 }],
  ["aucun avis, « 5 (2) » dans la description", { avatar: LETTRE, description: "5 (2)" }, { nom: "Testeur59", avatar: "", note: null, avis: 0 }],
  ["fiche pas encore chargée : on ne dit pas « aucun avis »", { avatar: LETTRE, apropos: false, annonce: false }, { nom: "Testeur59", avatar: "", note: null, avis: null }],
];

const nav = await pw.chromium.launch();
try {
  for (const [titre, options, attendu] of CAS) {
    const p = await nav.newPage();
    await p.route("**/*", (r) => r.fulfill(r.request().resourceType() === "document" ? { contentType: "text/html", body: page(options) } : { status: 404, body: "" }));
    await p.addInitScript(() => { window.__rrNatif = true; window.chrome = { runtime: { onMessage: { addListener() {} }, sendMessage: async () => ({}), getURL: (x) => x }, storage: { local: { get: async () => ({}), set: async () => {} }, onChanged: { addListener() {} } } }; });
    await p.goto("https://www.leboncoin.fr/messages/id/1");
    await p.addScriptTag({ content: lire("commun.js") });
    await p.addScriptTag({ content: lire("lbc.js") });
    const f = await p.evaluate(() => window.rrMessagerie.fil());
    const { inscription, moisInscrit, verdict, ...lu } = f.profil;
    assert.deepEqual(lu, attendu, titre);
    if (options.apropos !== false) { assert.equal(inscription, "mai 2015", titre); assert.ok(moisInscrit > 100, titre); }
    // Règle de refus : aucun avis = douteux ; illisible ou bon profil = rien.
    assert.equal(verdict && verdict.raison, attendu.avis === 0 ? "aucune_note" : null, titre);
    assert.ok(f.messages.some((m) => /toujours disponible/.test(m.texte)), titre);
    await p.close();
  }
  console.log("Profil de l'acheteur : photo, note et avis lus dans " + CAS.length + " cas.");
} finally { await nav.close(); }
