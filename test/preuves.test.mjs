// Preuves d'envoi et rangement : gardés avec la vente, pour le vendeur seulement, jamais dans une annonce.
import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

process.env.DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), "rr-preuves-"));
process.env.IA_FAKE = "1";
const { handleApi, HttpError, annonceLbc, annonceEbay } = await import("../server/api.mjs");

const PHOTO = "data:image/jpeg;base64," + Buffer.from("fausse image").toString("base64");
const PREUVE = "data:image/jpeg;base64," + Buffer.from("colis de Paul").toString("base64");
async function call(method, p, body, h = {}) {
  try {
    return await handleApi({ method, path: p, query: new URLSearchParams(), headers: { host: "retrorevente.fr", ...h }, ip: "10.1.0.1", body: Buffer.from(body ? JSON.stringify(body) : "") });
  } catch (e) { if (e instanceof HttpError) return { status: e.status, json: { error: e.message } }; throw e; }
}
async function compte(email) {
  const r = await call("POST", "/api/inscription", { email, motdepasse: "motdepasse123", cgv: true, adresse: "54000 Nancy" });
  assert.equal(r.status, 200, JSON.stringify(r.json));
  return { cookie: /rr_session=([^;]+)/.exec(r.headers["Set-Cookie"])[0] };
}
const creer = async (c, objet, photo = PHOTO) => (await call("POST", "/api/objets", { objet, photo }, c)).json.objet;
const lire = async (c, id) => (await call("GET", "/api/objets", null, c)).json.objets.find((x) => x.id === id);
const fichiers = () => fs.readdirSync(path.join(process.env.DATA_DIR, "photos"), { recursive: true }).map(String).filter((f) => f.includes("preuve"));

const alice = await compte("alice@exemple.fr"), bob = await compte("bob@exemple.fr");

test("rangement : gardé par les anciennes apps, jamais dans l'annonce ni dans ce que lit l'extension", async () => {
  const o = await creer(alice, { titre: "Paper Mario", plateforme: "Nintendo 64", prixDemande: 45, rangement: "  boîte   3 " });
  assert.equal(o.rangement, "boîte 3");
  // une app qui ne connaît pas ce champ enregistre la fiche : il reste
  await call("PUT", "/api/objets/" + o.id, { objet: { prixDemande: 40 } }, alice);
  await call("POST", `/api/objets/${o.id}/preuves`, { genre: "jeu", photo: PREUVE }, alice);
  const n = await lire(alice, o.id), a = annonceLbc(n);
  assert.equal(n.rangement, "boîte 3");
  assert.doesNotMatch(JSON.stringify([a, annonceEbay(n, a)]), /boîte 3|preuve|rangement/);
  const cle = (await call("POST", "/api/extension/cle", null, alice)).json.cle, ext = { authorization: "Bearer " + cle };
  const l = await call("GET", "/api/extension/annonces", null, ext);
  assert.equal(l.status, 200);
  assert.ok(l.json.annonces.some((x) => x.id === o.id));
  assert.doesNotMatch(JSON.stringify(l.json), /boîte 3|preuve|rangement/);
  // la clé de l'extension ne lit pas non plus la photo
  const pid = n.preuves[0].id;
  assert.equal((await call("GET", `/api/extension/photo/${o.id}/${pid}`, null, ext)).status, 404);
  assert.equal((await call("GET", `/api/objets/${o.id}/preuves/${pid}`, null, ext)).status, 401);
});

test("preuves : à part des photos, datées, privées, gardées quand la vente avance", async () => {
  const o = await creer(alice, { titre: "GoldenEye", plateforme: "Nintendo 64", prixDemande: 30 });
  assert.equal((await call("POST", `/api/objets/${o.id}/preuves`, { genre: "autre", photo: PREUVE }, alice)).status, 400);
  assert.equal((await call("POST", `/api/objets/${o.id}/preuves`, { genre: "colis" }, alice)).status, 400);
  for (const genre of ["jeu", "serie", "colis"]) assert.equal((await call("POST", `/api/objets/${o.id}/preuves`, { genre, photo: PREUVE }, alice)).status, 200);
  let n = await lire(alice, o.id);
  assert.deepEqual(n.preuves.map((x) => x.genre), ["jeu", "serie", "colis"]);
  assert.ok(n.preuves.every((x) => Math.abs(Date.now() - Date.parse(x.le)) < 60000), "date du serveur");
  assert.equal(n.photos.length, 1, "la galerie de l'annonce ne bouge pas");
  assert.equal(n.modifie, o.modifie);
  const url = `/api/objets/${o.id}/preuves/${n.preuves[2].id}`;
  assert.equal((await call("GET", url, null, alice)).body.toString(), "colis de Paul");
  assert.equal((await call("GET", url)).status, 401);
  assert.equal((await call("GET", url, null, bob)).status, 404);
  assert.equal((await call("GET", `/api/photo/${o.id}/${n.preuves[2].id}`, null, alice)).status, 404, "pas une photo de la galerie");
  // la fiche ne peut ni les effacer ni en inventer ; vendu puis envoyé : elles restent
  await call("PUT", "/api/objets/" + o.id, { objet: { statut: "vendu", preuves: [] } }, alice);
  await call("PUT", "/api/objets/" + o.id, { objet: { statut: "envoye", preuves: [{ id: "00000000", genre: "jeu", le: "2020-01-01" }] } }, alice);
  await call("POST", `/api/objets/${o.id}/photos`, { photo: PHOTO }, alice);
  n = await lire(alice, o.id);
  assert.equal(n.preuves.length, 3);
  assert.equal(n.photos.length, 2);
  await call("DELETE", url, null, alice);
  assert.equal((await lire(alice, o.id)).preuves.length, 2);
  assert.equal(fichiers().filter((f) => f.includes(o.id)).length, 2);
  await call("DELETE", "/api/objets/" + o.id, null, alice);
  assert.equal(fichiers().filter((f) => f.includes(o.id)).length, 0, "article supprimé : ses preuves aussi");
});

test("lot : ses preuves n'y entrent pas depuis les articles, et survivent quand on le défait", async () => {
  const a = await creer(alice, { titre: "Mario Kart 64", plateforme: "Nintendo 64", prixDemande: 30, rangement: "boîte 5" });
  const b = await creer(alice, { titre: "Lylat Wars", plateforme: "Nintendo 64", prixDemande: 20 });
  await call("POST", `/api/objets/${a.id}/preuves`, { genre: "serie", photo: PREUVE }, alice);
  const lot = (await call("POST", "/api/lots", { articles: [a.id, b.id] }, alice)).json.objet;
  assert.ok(!lot.preuves);
  assert.doesNotMatch(lot.texteAnnonce, /boîte 5/);
  await call("POST", `/api/objets/${lot.id}/preuves`, { genre: "colis", photo: PREUVE }, alice);
  await call("PUT", "/api/objets/" + lot.id, { objet: { statut: "vendu" } }, alice);
  assert.equal((await lire(alice, lot.id)).preuves.length, 1);
  await call("DELETE", "/api/objets/" + lot.id, null, alice);
  const n = await lire(alice, a.id);
  assert.deepEqual(n.preuves.map((x) => x.genre), ["serie", "colis"]);
  assert.equal((await call("GET", `/api/objets/${a.id}/preuves/${n.preuves[1].id}`, null, alice)).status, 200);
});
