// Vacances : pause et réactivation, dans un vrai navigateur, sur une copie de « Mes annonces » du Bon Coin
// (relevée le 29/12/2026 : « Mettre en pause », « Réactiver l'annonce », « Annonce mise en pause », barre « Pause / Réactiver » en haut).
// La fenêtre de confirmation n'a pas été vue sur le vrai site : les deux cas, avec et sans, sont essayés.
//   node test/vacances.navigateur.mjs        (hors de `npm test` : il faut Playwright et Chromium)
import fs from "node:fs";
import path from "node:path";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
let pw;
try { pw = require("playwright"); } catch (e) { pw = require(process.env.PLAYWRIGHT_MODULE || "/opt/node-tools/node_modules/playwright"); }
const ici = path.dirname(new URL(import.meta.url).pathname);
const swift = fs.readFileSync(path.join(ici, "../mac/Sources/Vacances.swift"), "utf8");
const moteur = swift.match(/static let js = """\n([\s\S]*?)\n    """/)[1].replaceAll("\\\\", "\\");

// annonces : [numéro, titre, en pause ?] ; cas : « direct », « fenetre », « payant », « bloque » (le clic ne fait rien), « autre » (fenêtre sans rapport).
const PAGE = (annonces, cas) => `<!doctype html><meta charset=utf-8><body><main><h1>Mes annonces</h1><p>En ligne (${annonces.length}) Expirées (0)</p>
<div><input type=checkbox><button onclick="clics.push('barre pause')">Pause</button><button onclick="clics.push('barre réactiver')">Réactiver</button><button onclick="clics.push('barre supprimer')">Supprimer</button></div>
<section id=l></section></main>
<script>window.clics = []; var A = ${JSON.stringify(annonces)}, d;
function ouvrir(h) { if (d) d.remove(); d = document.createElement("div"); d.setAttribute("role", "dialog"); d.innerHTML = h; document.body.append(d); }
function dessiner() { document.getElementById("l").innerHTML = A.map(function (a, i) { return '<article><a href="/ad/jeux_video/' + a[0] + '"><h2>' + a[1] + '</h2></a><p>45 €</p><button>Vendez plus vite</button>' +
  (a[2] ? '<button class=b data-i=' + i + '>Réactiver l’annonce</button><p>Annonce mise en pause</p>' : '<button class=b data-i=' + i + '>Mettre en pause</button><button>Modifier gratuitement</button>') +
  '<button aria-label="Supprimer" onclick="clics.push(\\'supprimer\\')">x</button></article>'; }).join("");
  document.querySelectorAll(".b").forEach(function (b) { b.onclick = function () { var a = A[b.dataset.i]; clics.push((a[2] ? "réactiver " : "pause ") + a[0]);
    var faire = function () { if (d) { d.remove(); d = null; } setTimeout(function () { a[2] = !a[2]; dessiner(); }, 60); };
    if ("${cas}" === "direct") return faire(); if ("${cas}" === "bloque") return;
    if ("${cas}" === "autre") return ouvrir('<p>Recevez nos bons plans</p><button onclick="clics.push(\\'bons plans\\')">Valider</button>');
    ouvrir('<h2>' + (a[2] ? 'Réactiver votre annonce ?' : 'Mettre votre annonce en pause ?') + '</h2>' + ("${cas}" === "payant" ? '<p>Payer 2,99 €</p>' : '') + '<button>Annuler</button><button id=v>Confirmer</button>');
    document.getElementById("v").onclick = function () { clics.push("confirmer"); faire(); }; }; }); }
dessiner();
</script></body>`;

// Le relevé de « Mes annonces » (Stats.swift) lit aussi quelles annonces sont en pause.
const stats = fs.readFileSync(path.join(ici, "../mac/Sources/Stats.swift"), "utf8");
const releve = stats.match(/let js = """\n([\s\S]*?)\n        """/)[1].replaceAll("\\\\", "\\");
const nav = await pw.chromium.launch();
const lirePauses = async (annonces) => {
  const p = await nav.newPage();
  await p.route("**/*", (r) => r.fulfill({ contentType: "text/html", body: PAGE(annonces, "direct") }));
  await p.goto("https://www.leboncoin.fr/compte/part/mes-annonces");
  const r = JSON.parse(await p.evaluate((js) => (0, eval)(js), releve)); await p.close();
  return r.pause;
};
const jouer = async (annonces, cas, action, ids = []) => {
  const p = await nav.newPage();
  await p.route("**/*", (r) => r.fulfill({ contentType: "text/html", body: PAGE(annonces, cas) }));
  await p.goto("https://www.leboncoin.fr/compte/part/mes-annonces");
  const cliques = []; let attendue = "", fin = "", r, titres = [];
  for (let i = 0; i < 40; i++) {   // les passages de l'app
    r = JSON.parse(await p.evaluate(([js, q]) => new Function("p", js)(q), [moteur, { action, ids, cliques, attendue }]));
    if (r.etat === "aide") { fin = "aide"; break; }
    if (attendue) { if (r.faites.includes(attendue)) attendue = ""; }
    else if (r.etat === "clic") { cliques.push(r.id); titres.push(r.titre); attendue = r.id; }
    else { fin = "fini"; break; }
    await p.waitForTimeout(40);
  }
  const clics = await p.evaluate(() => window.clics);
  await p.close();
  return { fin, clics, titres, enLigne: r.enLigne, vues: r.vues?.length };
};
const LISTE = [["3000000001", "Banjo", false], ["3000000002", "Conker", true], ["3000000003", "Paper Mario", false]];
try {
  // Pause : seulement celles en ligne, jamais les boutons de la barre du haut ni « Supprimer ».
  assert.deepEqual(await jouer(LISTE, "direct", "pause"), { fin: "fini", clics: ["pause 3000000001", "pause 3000000003"], titres: ["Banjo", "Paper Mario"], enLigne: 3, vues: 3 });
  assert.deepEqual((await jouer(LISTE, "fenetre", "pause")).clics, ["pause 3000000001", "confirmer", "pause 3000000003", "confirmer"]);
  // Reprise : seulement celles de l'app, pas celle que la personne avait mise en pause.
  const pausees = LISTE.map(([a, b]) => [a, b, true]);
  assert.deepEqual((await jouer(pausees, "direct", "reprise", ["3000000001", "3000000003"])).clics, ["réactiver 3000000001", "réactiver 3000000003"]);
  assert.deepEqual((await jouer(pausees, "fenetre", "reprise", ["3000000003"])).clics, ["réactiver 3000000003", "confirmer"]);
  assert.deepEqual((await jouer(LISTE, "direct", "reprise", ["3000000001"])).clics, [], "déjà réactivée à la main");
  // Une seule annonce : la barre du haut touche la même carte, elle n'est pas cliquée.
  assert.deepEqual((await jouer([LISTE[0]], "direct", "pause")).clics, ["pause 3000000001"]);
  // Rien à payer, rien d'inconnu à valider, et un clic sans effet n'est pas répété.
  assert.deepEqual(await jouer(LISTE, "payant", "pause").then((r) => [r.fin, r.clics]), ["aide", ["pause 3000000001"]]);
  assert.deepEqual(await jouer(LISTE, "autre", "pause").then((r) => [r.fin, r.clics]), ["", ["pause 3000000001"]]);
  assert.deepEqual(await jouer(LISTE, "bloque", "pause").then((r) => [r.fin, r.clics]), ["", ["pause 3000000001"]]);
  assert.equal((await jouer([], "direct", "pause")).enLigne, 0);
  // Pauses mises à la main : la bonne annonce seulement, même avec deux annonces en tout.
  assert.deepEqual(await lirePauses(LISTE), ["3000000002"]);
  assert.deepEqual(await lirePauses(LISTE.slice(0, 2)), ["3000000002"]);
  assert.deepEqual(await lirePauses([LISTE[0]]), []);
  console.log("Vacances : 13 cas réussis.");
} finally { await nav.close(); }
