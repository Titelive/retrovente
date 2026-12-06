// Prix modifié d'un double-clic dans « Mes articles », dans un vrai navigateur.
//   node test/prix-double-clic.navigateur.mjs            (Chromium)
//   node test/prix-double-clic.navigateur.mjs webkit     (WebKit)
// Hors de `npm test` : il faut Playwright et un navigateur.
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { DatabaseSync } from "node:sqlite";

const require = createRequire(import.meta.url);
let pw;
try { pw = require("playwright"); } catch (e) { pw = require(process.env.PLAYWRIGHT_MODULE || "/opt/node-tools/node_modules/playwright"); }
const moteur = process.argv[2] || "chromium";
const ici = path.dirname(new URL(import.meta.url).pathname);
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), "rr-prix-"));
const PORT = 20000 + Math.floor(Math.random() * 20000);
const BASE = `http://127.0.0.1:${PORT}`;
const serveur = spawn(process.execPath, ["--no-warnings", path.join(ici, "../server/server.mjs")], {
  env: { ...process.env, PORT: String(PORT), HOST: "127.0.0.1", DATA_DIR: DATA, IA_FAKE: "1", COOKIE_INSECURE: "1" }, stdio: ["ignore", "ignore", "inherit"],
});
const fin = (code) => { serveur.kill(); fs.rmSync(DATA, { recursive: true, force: true }); process.exit(code); };
for (let i = 0; i < 50; i++) { try { if ((await fetch(BASE + "/__health")).ok) break; } catch (e) {} await new Promise((r) => setTimeout(r, 100)); }

let ok = 0, ko = 0;
async function etape(nom, f) {
  try { await f(); ok++; console.log("  ✔ " + nom); } catch (e) { ko++; console.log("  ✘ " + nom + "\n    " + (e && e.stack || e).split("\n").slice(0, 4).join("\n    ")); }
}

const nav = await pw[moteur].launch();
console.log(`Prix au double-clic, ${moteur} ${nav.version()}`);
try {
  const page = await (await nav.newContext({ viewport: { width: 1300, height: 900 } })).newPage();
  const erreursJs = [];
  page.on("pageerror", (e) => erreursJs.push(e.message));
  await page.goto(BASE + "/app/");
  const email = "prix@test.fr";
  await page.evaluate((e) => fetch("/api/inscription", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ email: e, motdepasse: "motdepasse123", cgv: true, adresse: "54000 Nancy" }) }), email);
  const base = new DatabaseSync(path.join(DATA, "retrorevente.db"));
  base.prepare("UPDATE users SET email_ok = 1, plan = 'collectionneur', plan_status = 'active' WHERE email = ?").run(email);
  base.close();
  const ids = await page.evaluate(async () => {
    const post = (b) => fetch("/api/objets", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ objet: b }) }).then((r) => r.json()).then((j) => j.objet.id);
    return { dk: await post({ titre: "Donkey Kong 64", plateforme: "Nintendo 64", prixDemande: "30" }), pm: await post({ titre: "Paper Mario", plateforme: "Nintendo Switch" }) };
  });
  const objet = (id) => page.evaluate((id) => fetch("/api/objets").then((r) => r.json()).then((j) => j.objets.find((o) => o.id === id)), id);
  await page.goto(BASE + "/app/");
  const px = (id) => page.locator(`#liste .jeu[data-id="${id}"] .px`);
  await px(ids.dk).waitFor();

  await etape("double-clic puis Entrée : le nouveau prix est enregistré, la fiche ne s'ouvre pas", async () => {
    await px(ids.dk).dblclick();
    const i = px(ids.dk).locator("input");
    assert.equal(await i.inputValue(), "30");
    await i.fill("25,5");
    if (process.env.CAPTURE) for (const t of ["light", "dark"]) { await page.evaluate((t) => document.documentElement.setAttribute("data-theme", t), t); await page.locator(`#liste .jeu[data-id="${ids.dk}"]`).screenshot({ path: `${process.env.CAPTURE}/prix-${t}.png` }); }
    await i.press("Enter");
    await page.waitForFunction((id) => document.querySelector(`#liste .jeu[data-id="${id}"] .px`).textContent.includes("25,5"), ids.dk);
    assert.equal((await objet(ids.dk)).prixDemande, 25.5);
    await page.waitForTimeout(400);
    assert.equal(await page.locator("#fiche").isHidden(), true);
  });
  await etape("Échap annule", async () => {
    await px(ids.dk).dblclick();
    const i = px(ids.dk).locator("input");
    await i.fill("99"); await i.press("Escape");
    assert.equal(await i.count(), 0);
    assert.match(await px(ids.dk).textContent(), /25,5/);
    await page.waitForTimeout(300);
    assert.equal((await objet(ids.dk)).prixDemande, 25.5);
  });
  await etape("un article sans prix (tiret) reçoit son premier prix", async () => {
    assert.equal((await px(ids.pm).textContent()).trim(), "—");
    await px(ids.pm).dblclick();
    const i = px(ids.pm).locator("input");
    assert.equal(await i.inputValue(), "");
    await i.fill("40"); await i.press("Enter");
    await page.waitForFunction((id) => /40/.test(document.querySelector(`#liste .jeu[data-id="${id}"] .px`).textContent), ids.pm);
    assert.equal((await objet(ids.pm)).prixDemande, 40);
  });
  await etape("champ vidé : l'article repasse sans prix", async () => {
    await px(ids.pm).dblclick();
    await px(ids.pm).locator("input").fill(""); await px(ids.pm).locator("input").press("Enter");
    await page.waitForFunction((id) => document.querySelector(`#liste .jeu[data-id="${id}"] .px`).textContent.trim() === "—", ids.pm);
    assert.equal((await objet(ids.pm)).prixDemande ?? null, null);
  });
  await etape("un prix invalide est refusé sans rien enregistrer", async () => {
    await px(ids.dk).dblclick();
    const i = px(ids.dk).locator("input");
    await i.fill("abc"); await i.press("Enter");
    assert.equal(await i.count(), 1);
    await i.press("Escape");
    assert.equal((await objet(ids.dk)).prixDemande, 25.5);
  });
  await etape("un simple clic sur le prix ouvre toujours la fiche", async () => {
    await px(ids.dk).click();
    await page.locator("#fiche").waitFor({ state: "visible", timeout: 3000 });
  });
  await etape("aucune erreur JavaScript", async () => assert.deepEqual(erreursJs, []));
} finally {
  await nav.close();
  console.log(`${ok} réussi(s), ${ko} échoué(s)`);
  fin(ko ? 1 : 0);
}
