// Les étiquettes « Bab a écrit : » et « Vous avez écrit : » du Bon Coin ne sont pas des messages, dans un vrai navigateur.
//   node test/etiquettes-messages.navigateur.mjs        (hors de `npm test` : il faut Playwright et Chromium)
import fs from "node:fs";
import path from "node:path";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
let pw;
try { pw = require("playwright"); } catch (e) { pw = require(process.env.PLAYWRIGHT_MODULE || "/opt/node-tools/node_modules/playwright"); }
const ici = path.dirname(new URL(import.meta.url).pathname);
const lire = (f) => fs.readFileSync(path.join(ici, "../extension/" + f), "utf8");

const bulle = (moi, etiquette, texte) => `<div style="display:flex;justify-content:${moi ? "flex-end" : "flex-start"}"><div>${etiquette}
<div style="background:${moi ? "#fdd" : "#eee"};border-radius:12px;padding:8px;width:220px">${texte}</div></div></div>`;
const PAGE = `<!doctype html><meta charset=utf-8><body style="margin:0"><main style="display:flex">
<div style="width:280px">Conversations</div><div style="width:600px">
${bulle(false, "<span>Bab a écrit :</span>", "Bonjour,<br><br>Le jeu est encore dispo ?")}
${bulle(true, "<span>Vous avez écrit&nbsp;:</span>", "Bonjour !<br>Oui, le jeu est toujours disponible.")}
${bulle(false, "<span><!-- -->Bab<!-- --> a écrit :</span>", "Vous avez écrit :<br>« boîte incluse », c'est bien ça ?")}
<form><textarea placeholder="Écrivez votre message"></textarea><button type=button>Envoyer</button></form></div></main></body>`;

const nav = await pw.chromium.launch();
try {
  const p = await nav.newPage();
  await p.route("**/*", (r) => r.fulfill({ contentType: "text/html", body: PAGE }));
  await p.addInitScript(() => { window.__rrNatif = true; window.chrome = { runtime: { onMessage: { addListener() {} }, sendMessage: async () => ({}), getURL: (x) => x }, storage: { local: { get: async () => ({}), set: async () => {} }, onChanged: { addListener() {} } } }; });
  await p.goto("https://www.leboncoin.fr/messages/id/1");
  await p.addScriptTag({ content: lire("commun.js") });
  await p.addScriptTag({ content: lire("lbc.js") });
  const r = await p.evaluate(() => window.rrMessagerie.fil());
  assert.deepEqual(r.messages.map((m) => [m.cote, m.texte]), [
    ["lui", "Bonjour,\nLe jeu est encore dispo ?"],
    ["moi", "Bonjour !\nOui, le jeu est toujours disponible."],
    ["lui", "Vous avez écrit :\n« boîte incluse », c'est bien ça ?"],   // vraie citation : gardée
  ]);
  console.log("Étiquettes des messages : écartées, la citation est gardée.");
} finally { await nav.close(); }
