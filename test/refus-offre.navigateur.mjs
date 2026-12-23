// Refus de l'offre après la réponse automatique, dans un vrai navigateur, sur une page qui imite la messagerie du Bon Coin.
//   node test/refus-offre.navigateur.mjs        (hors de `npm test` : il faut Playwright et Chromium)
import fs from "node:fs";
import path from "node:path";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
let pw;
try { pw = require("playwright"); } catch (e) { pw = require(process.env.PLAYWRIGHT_MODULE || "/opt/node-tools/node_modules/playwright"); }
const ici = path.dirname(new URL(import.meta.url).pathname);
const lire = (f) => fs.readFileSync(path.join(ici, "../extension/" + f), "utf8");

// cas : « direct » (un clic suffit), « dialogue » (confirmation), « inerte » (le bouton ne fait rien), « close » (offre expirée).
const PAGE = (cas, montant) => `<!doctype html><meta charset=utf-8><body style="margin:0"><main style="display:flex">
<div style="width:280px">Conversations</div><div style="width:500px"><div>Offre reçue<br>Voici l'offre de VeloFan59 : ${montant} €.<br>Vous avez 48 heures pour accepter.</div>
${cas === "close" ? "" : `<div id=choix><button id=non>Refuser l'offre</button><button id=oui>Accepter ${montant} €</button></div>`}
<form><textarea placeholder="Écrivez votre message"></textarea><button type=button>Envoyer</button></form></div></main>
<script>window.clics = [];
var fini = function () { document.getElementById("choix").remove(); };
var non = document.getElementById("non"), oui = document.getElementById("oui");
if (oui) oui.onclick = function () { clics.push("accepter"); };
if (non) non.onclick = function () { clics.push("refuser"); if ("${cas}" === "direct") setTimeout(fini, 300);
  if ("${cas}" === "dialogue") { var d = document.createElement("div"); d.setAttribute("role", "dialog"); d.innerHTML = "Refuser cette offre ? <button>Annuler</button><button>Refuser</button>"; document.body.append(d);
    d.children[0].onclick = function () { clics.push("annuler"); d.remove(); }; d.children[1].onclick = function () { clics.push("confirmer"); d.remove(); fini(); }; } };
</script></body>`;

const nav = await pw.chromium.launch();
const jouer = async (cas, montant, plafond) => {
  const p = await nav.newPage();
  await p.route("**/*", (r) => r.fulfill({ contentType: "text/html", body: PAGE(cas, montant) }));
  await p.addInitScript(() => { window.__rrNatif = true; window.chrome = { runtime: { onMessage: { addListener() {} }, sendMessage: async () => ({}), getURL: (x) => x }, storage: { local: { get: async () => ({}), set: async () => {} }, onChanged: { addListener() {} } } }; });
  await p.goto("https://www.leboncoin.fr/messages/id/1");
  await p.addScriptTag({ content: lire("commun.js") });
  await p.addScriptTag({ content: lire("lbc.js") });
  const r = await p.evaluate((x) => window.rrMessagerie.refuserOffre(x), plafond);
  const clics = await p.evaluate(() => window.clics);
  await p.close();
  return { r, clics };
};
try {
  assert.deepEqual(await jouer("direct", "110", 175), { r: { ok: true, montant: 110 }, clics: ["refuser"] });
  assert.deepEqual(await jouer("dialogue", "1 110,50", 1500), { r: { ok: true, montant: 1110.5 }, clics: ["refuser", "confirmer"] });
  // Offre au prix, ou au-dessus du seuil : aucun clic.
  assert.deepEqual(await jouer("direct", "175", 175), { r: { erreur: "offre au-dessus du seuil", montant: 175 }, clics: [] });
  assert.deepEqual(await jouer("close", "110", 175), { r: { close: true }, clics: [] });
  // Le bouton est resté là : jamais annoncé comme refusé.
  const i = await jouer("inerte", "110", 175);
  assert.equal(i.r.ok, undefined); assert.equal(i.r.erreur, "refus non confirmé"); assert.deepEqual(i.clics, ["refuser"]);
  console.log("Refus de l'offre : 5 cas réussis.");
} finally { await nav.close(); }
