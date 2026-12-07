// Numéros de suivi lus dans un vrai navigateur, sur des pages qui imitent Seller Hub › Commandes et le détail d'une
// commande (eBay), les transactions et une conversation (Le Bon Coin), et une réponse JSON.
//   node test/suivi.navigateur.mjs        (hors de `npm test` : il faut Playwright et Chromium)
import fs from "node:fs";
import path from "node:path";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
let pw;
try { pw = require("playwright"); } catch (e) { pw = require(process.env.PLAYWRIGHT_MODULE || "/opt/node-tools/node_modules/playwright"); }
const ici = path.dirname(new URL(import.meta.url).pathname);
const page0 = fs.readFileSync(path.join(ici, "../extension/stats-page.js"), "utf8"), suivi = fs.readFileSync(path.join(ici, "../extension/suivi.js"), "utf8");

const PAGES = {
  // eBay Seller Hub : une ligne par commande, le numéro dans un lien de suivi ou en texte ; une commande pas encore envoyée.
  "https://www.ebay.fr/sh/ord/": `<table><tbody>
    <tr><td><a href="https://www.ebay.fr/itm/123456789012">Super Mario 64</a></td><td>Commande 12-34567-89012</td><td>Colissimo<br><a href="https://www.ebay.fr/ship/trk/tracking-details?tId=6A12345678901&itemId=123456789012">6A12345678901</a></td></tr>
    <tr><td><a href="https://www.ebay.fr/itm/zelda/123456789013?x=1">Zelda</a></td><td>Expédiée</td><td><div>Numéro de suivi</div><div>XY 123 456 789 FR</div><div>La Poste</div></td></tr>
    <tr><td><a href="https://www.ebay.fr/itm/123456789014">Kirby</a></td><td>À expédier</td><td><button>Ajouter le numéro de suivi</button></td></tr>
  </tbody></table>`,
  // eBay : détail d'une commande, le numéro loin du lien de l'annonce.
  "https://www.ebay.fr/mesh/ord/details?orderid=1": `<header><a href="/itm/223344556677">Banjo-Kazooie N64</a></header><main><section><h2>Livraison</h2><p>Mondial Relay</p><p>Numéro de suivi : 48291734</p></section><p>Total 45,00 EUR</p></main>`,
  // Le Bon Coin : deux transactions, chacune avec son numéro ; une troisième remise en main propre.
  "https://www.leboncoin.fr/compte/part/mes-transactions": `<ul>
    <li><a href="/ad/jeux_video/2934567890"><h3>Conker's Bad Fur Day</h3></a><p>Vendu 120 €</p><p>Colissimo · N° de suivi 6A98765432109</p></li>
    <li><a href="/ad/consoles/2934567891"><h3>Game Boy Color</h3></a><p>Envoyé avec Mondial Relay</p><a href="https://www.mondialrelay.fr/suivi-de-colis/?NumeroExpedition=87654321&CodePostal=54000">Suivre le colis</a></li>
    <li><a href="/ad/jeux_video/2934567892"><h3>Perfect Dark</h3></a><p>Remis en main propre</p></li>
  </ul>`,
  // Le Bon Coin : conversation avec l'acheteur, l'annonce en haut, le message du Bon Coin plus bas.
  "https://www.leboncoin.fr/messages/id/abc": `<aside><a href="https://www.leboncoin.fr/ad/jeux_video/2934567893">F-Zero X</a><p>25 €</p></aside>
    <div><p>Bonjour, il est toujours disponible ?</p><p>Votre colis a été déposé. Suivi du colis (Shop2Shop) : XR123456789TS</p><p>Il y a 2 jours</p><p>Merci, numéro de suivi bien reçu !</p></div>`,
  // Le Bon Coin : la page ne montre rien, tout est dans la réponse JSON de l'API.
  "https://www.leboncoin.fr/compte/part/mes-ventes": `<main><p>Chargement…</p></main><script>setTimeout(function(){fetch("/api/transactions/v1/sales").then(function(r){return r.json()})},50)</script>`,
};
const JSON_LBC = { sales: [
  { id: 991, item: { list_id: 2934567894, subject: "Mario Kart 64" }, delivery: { provider: "Mondial Relay", tracking_number: "12345670" } },
  { id: 992, item: { list_id: 2934567895, subject: "Pokémon Snap" }, delivery: { provider: "Colissimo", tracking: { number: "6A55555555551" } } },
  { id: 993, items: [{ id: 2934567896 }, { id: 2934567897 }], parcel: { carrier: "Chronopost", parcel_number: "XR987654321TS" } },
  { id: 994, item: { list_id: 2934567898 }, delivery: { provider: "Colissimo" } },
] };

const nav = await pw.chromium.launch();
try {
  const ctx = await nav.newContext();
  await ctx.route("https://www.leboncoin.fr/**", (r) => /api\/transactions/.test(r.request().url())
    ? r.fulfill({ contentType: "application/json", body: JSON.stringify(JSON_LBC) })
    : r.fulfill({ contentType: "text/html", body: "<!doctype html><meta charset=utf-8><body>" + PAGES[r.request().url()] + "</body>" }));
  await ctx.route("https://www.ebay.fr/**", (r) => r.fulfill({ contentType: "text/html", body: "<!doctype html><meta charset=utf-8><body>" + PAGES[r.request().url()] + "</body>" }));
  await ctx.addInitScript(page0);
  const p = await ctx.newPage();
  const lire = async (url, n) => {
    await p.goto(url); await p.addScriptTag({ content: suivi });
    if (n) await p.waitForFunction((k) => RR_SUIVI.tout().colis.length >= k, n, { timeout: 5000 }).catch(() => {});
    const l = await p.evaluate(() => RR_SUIVI.tout().colis.sort((a, b) => a.id.localeCompare(b.id)));
    console.log(url, JSON.stringify(l));
    return l;
  };

  assert.deepEqual(await lire("https://www.ebay.fr/sh/ord/"), [
    { id: "123456789012", numero: "6A12345678901", transporteur: "colissimo" },
    { id: "123456789013", numero: "XY123456789FR", transporteur: "la poste" },
  ]);
  assert.deepEqual(await lire("https://www.ebay.fr/mesh/ord/details?orderid=1"), [{ id: "223344556677", numero: "48291734", transporteur: "mondial relay" }]);
  assert.deepEqual(await lire("https://www.leboncoin.fr/compte/part/mes-transactions"), [
    { id: "2934567890", numero: "6A98765432109", transporteur: "colissimo" },
    { id: "2934567891", numero: "87654321", transporteur: "mondial relay" },
  ]);
  assert.deepEqual(await lire("https://www.leboncoin.fr/messages/id/abc"), [{ id: "2934567893", numero: "XR123456789TS", transporteur: "shop2shop" }]);
  assert.deepEqual(await lire("https://www.leboncoin.fr/compte/part/mes-ventes", 4), [
    { id: "2934567894", numero: "12345670", transporteur: "Mondial Relay" },
    { id: "2934567895", numero: "6A55555555551", transporteur: "Colissimo" },
    { id: "2934567896", numero: "XR987654321TS", transporteur: "Chronopost" },
    { id: "2934567897", numero: "XR987654321TS", transporteur: "Chronopost" },
  ]);
  // Ce qui n'est pas un numéro de suivi
  assert.deepEqual(await p.evaluate(() => [RR_SUIVI.numero("20261207"), RR_SUIVI.numero("ABCDEFGHI"), RR_SUIVI.numero("00000000"), RR_SUIVI.numero("6a 123 456 789 01")]), ["", "", "", "6A12345678901"]);
  assert.deepEqual(await p.evaluate(() => RR_SUIVI.numerosDuTexte("Suivi par 12 personnes\nSuivi : 3 vues\nNuméro de suivi :\n6A 123 456 789 01 Colissimo")), ["6A12345678901"]);
  console.log("ok");
} finally { await nav.close(); }
