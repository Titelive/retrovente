// Retrait d'une annonce depuis l'app Mac, dans un vrai navigateur, sur une copie de la fenêtre « Supprimer l'annonce » du Bon Coin
// (relevée le 25/12/2026 : bouton « Valider » dans un <footer>, puis la raison une fois l'annonce retirée).
//   node test/retrait-annonce.navigateur.mjs        (hors de `npm test` : il faut Playwright et Chromium)
import fs from "node:fs";
import path from "node:path";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
let pw;
try { pw = require("playwright"); } catch (e) { pw = require(process.env.PLAYWRIGHT_MODULE || "/opt/node-tools/node_modules/playwright"); }
const ici = path.dirname(new URL(import.meta.url).pathname);
const swift = fs.readFileSync(path.join(ici, "../mac/Sources/Gestion.swift"), "utf8");
const moteur = swift.match(/static let jsGestion = """\n([\s\S]*?)\n    """/)[1].replaceAll("\\\\", "\\");

// cas : « ok », « erreur » (Le Bon Coin répond par une erreur), « deja » (annonce déjà supprimée), « autre » (fenêtre sans rapport).
const PAGE = (cas) => `<!doctype html><meta charset=utf-8><body><main><h1>Conker</h1><button id=s>Supprimer l’annonce</button></main>
<footer><button onclick="clics.push('bas de page')">Valider</button></footer>
<script>window.clics = [];
var d; function ouvrir(h) { if (d) d.remove(); d = document.createElement("div"); d.setAttribute("role", "dialog"); d.innerHTML = h + '<button aria-label="Fermer">x</button>'; document.body.append(d); }
function raison() { ouvrir('<header><h2>Pourquoi supprimez-vous votre annonce ?</h2></header><p>Votre annonce sera supprimée dans quelques minutes</p>' +
  ["Vendu sur leboncoin", "Vendu autrement", "Je ne souhaite plus vendre", "Autre raison"].map(function (t) { return '<label><input type=radio name=r value="' + t + '">' + t + '</label>'; }).join("") + '<footer><button id=v>Valider</button></footer>');
  document.getElementById("v").onclick = function () { clics.push("raison : " + (d.querySelector(":checked") || {}).value); d.remove(); }; }
document.getElementById("s").onclick = function () { clics.push("supprimer");
  if ("${cas}" === "autre") return ouvrir('<p>Recevez nos bons plans</p><footer><button onclick="clics.push(\\'bons plans\\')">Valider</button></footer>');
  ouvrir('<header><h2>Supprimer l’annonce</h2></header><p>Êtes-vous sûr de vouloir supprimer l’annonce ci-dessous ?</p><div id=e></div><footer><button id=v>Valider</button></footer>');
  var v = document.getElementById("v"); v.onclick = function () { clics.push("valider"); v.disabled = true;
    setTimeout(function () { if ("${cas}" === "ok") return raison(); v.disabled = false;
      document.getElementById("e").innerHTML = '<p class="text-error">' + ("${cas}" === "deja" ? "Cette annonce a déjà été supprimée." : "Une erreur est survenue.") + '</p>'; }, 250); }; };
</script></body>`;

const nav = await pw.chromium.launch();
const jouer = async (cas, vendu = false) => {
  const p = await nav.newPage();
  await p.route("**/*", (r) => r.fulfill({ contentType: "text/html", body: PAGE(cas) }));
  await p.goto("https://www.leboncoin.fr/ad/jeux_video/1");
  const etats = []; let apres = false;
  for (let i = 0; i < 12; i++) {   // la veille de l'app : un passage à la fois, jusqu'à la fin ou l'aide
    const e = await p.evaluate(([js, q]) => new Function("p", js)(q), [moteur, { action: "supprimer", vendu, final: true, apres }]);
    if (e === "envoye") apres = true;
    if (etats.at(-1) !== e) etats.push(e);
    if (e === "fait" || e.startsWith("aide")) break;
    await p.waitForTimeout(100);
  }
  const clics = await p.evaluate(() => window.clics);
  await p.close();
  return { fin: etats.at(-1), clics };
};
try {
  assert.deepEqual(await jouer("ok"), { fin: "fait", clics: ["supprimer", "valider", "raison : Je ne souhaite plus vendre"] });
  assert.deepEqual(await jouer("ok", true), { fin: "fait", clics: ["supprimer", "valider", "raison : Vendu sur leboncoin"] });
  assert.deepEqual(await jouer("erreur"), { fin: "aide:refus", clics: ["supprimer", "valider"] });
  assert.deepEqual(await jouer("deja"), { fin: "fait", clics: ["supprimer", "valider"] });
  // Une fenêtre sans rapport avec la suppression, ou le bas de page du site : jamais validés.
  assert.deepEqual(await jouer("autre"), { fin: "attente", clics: ["supprimer"] });
  console.log("Retrait d'une annonce : 5 cas réussis.");
} finally { await nav.close(); }
