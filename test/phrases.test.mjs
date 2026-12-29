// Annonces : pas de phrase toute faite inventée par l'IA (étiquette, « sans jaunissement », doublons). Sans réseau.
import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

process.env.DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), "rr-p-"));
process.env.IA_FAKE = "1";
const { sansPhrasesInventees, etiquetteImpossible, etiquetteIncertaine } = await import("../server/ia.mjs");
const { corrigerPhrasesToutesFaites } = await import("../server/api.mjs");
const { db } = await import("../server/db.mjs");

const PAK = `Memory Expansion Pak sur Nintendo 64, version japonaise (NTSC-J, NUS-007).
Accessoire seul, d'origine, testé et fonctionnel, sans boîte ni notice.
Étiquette propre et bien lisible, plastique sans jaunissement.
Accessoire d'origine (pas une copie), testé et fonctionnel.
Remise en main propre ou envoi.
Prix ferme, non négociable.

Photos :
1. Vue de face : texte moulé net
2. Connecteur : contacts propres`;

test("Expansion Pak : ni étiquette, ni « sans jaunissement », ni doublon ; prix ferme et photos gardés", () => {
  const v = { titre: "Memory Expansion Pak", categorie: "accessoires", plateforme: "Nintendo 64", etat: "tres_bon" };
  assert.ok(etiquetteImpossible(v));
  assert.equal(sansPhrasesInventees(PAK, { sansEtiquette: true, etat: "tres_bon" }), `Memory Expansion Pak sur Nintendo 64, version japonaise (NTSC-J, NUS-007).
Accessoire seul, d'origine, testé et fonctionnel, sans boîte ni notice.
Très bon état.
Remise en main propre ou envoi.
Prix ferme, non négociable.

Photos :
1. Vue de face : texte moulé net
2. Connecteur : contacts propres`);
});

test("cartouche : l'étiquette reste, l'absence de jaunissement n'est jamais affirmée", () => {
  const t = "Conker's Bad Fur Day sur Nintendo 64.\nÉtiquette propre et bien lisible, cartouche en bon état, plastique non jauni.\nRemise en main propre ou envoi.";
  assert.equal(sansPhrasesInventees(t, { etat: "bon" }), "Conker's Bad Fur Day sur Nintendo 64.\nÉtiquette propre et bien lisible, cartouche en bon état.\nRemise en main propre ou envoi.");
  // un jaunissement réel, lui, est dit
  assert.equal(sansPhrasesInventees("Plastique légèrement jauni.", {}), "Plastique légèrement jauni.");
  assert.ok(!etiquetteImpossible({ categorie: "jeux", plateforme: "Nintendo 64" }));
  assert.ok(etiquetteImpossible({ categorie: "jeux", plateforme: "PlayStation 2" }));
  assert.ok(etiquetteImpossible({ categorie: "consoles", plateforme: "Nintendo 64" }));
  assert.ok(etiquetteIncertaine({ categorie: "accessoires", titre: "Rumble Pak" }) && !etiquetteImpossible({ categorie: "accessoires", titre: "Rumble Pak" }));
});

test("ligne d'état retirée : l'état de la fiche n'est pas répété s'il est déjà dit", () => {
  assert.equal(sansPhrasesInventees("Jeu.\nBon état général.\nÉtiquette propre, plastique sans jaunissement.\nRemise.", { sansEtiquette: true, etat: "bon" }), "Jeu.\nBon état général.\nRemise.");
  assert.equal(sansPhrasesInventees("A.\nA.\nB.", {}), "A.\nB.");
});

test("fiches en base : corrigées une fois, sans toucher aux annonces publiées ni aux ventes", () => {
  db.prepare("INSERT OR IGNORE INTO users (id, email, pass, created) VALUES (901, 'ph@test.fr', 'x', '2026-01-01')").run();
  const ins = db.prepare("INSERT INTO items (id, user_id, data, created, updated) VALUES (?, 901, ?, '2026-01-01', '2026-01-01')");
  const pak = { titre: "Memory Expansion Pak", categorie: "accessoires", plateforme: "Nintendo 64", etat: "tres_bon", statut: "en_vente", prixFerme: true, texteAnnonce: PAK, notes: "Étiquette bien lisible, aucune rayure notable sur la photo, pas de boîte ni de notice." };
  ins.run("ph1", JSON.stringify(pak));
  ins.run("ph2", JSON.stringify({ ...pak, titre: "Expansion Pak publié", annonce: "https://www.leboncoin.fr/ad/consoles/123" }));
  ins.run("ph3", JSON.stringify({ ...pak, titre: "Expansion Pak vendu", statut: "vendu" }));
  ins.run("ph4", JSON.stringify({ titre: "Rumble Pak", categorie: "accessoires", statut: "en_vente", texteAnnonce: "Rumble Pak.\nÉtiquette propre.\nRemise.", photos: [{ id: "p0", legende: "Vue de face : étiquette propre" }] }));
  const r = corrigerPhrasesToutesFaites();
  assert.deepEqual(r.faits.map((x) => x.id), ["ph1"]);
  assert.deepEqual(r.publiees.map((x) => x.id), ["ph2"]);
  const lire = (id) => JSON.parse(db.prepare("SELECT data FROM items WHERE id = ?").get(id).data);
  assert.ok(!/tiquette|jaunissement/.test(lire("ph1").texteAnnonce.split("Photos :")[0]));
  assert.equal(lire("ph1").texteAnnonce.match(/testé et fonctionnel/g).length, 1);
  assert.ok(lire("ph1").texteAnnonce.includes("Prix ferme, non négociable."));
  assert.equal(lire("ph1").notes, "Aucune rayure notable sur la photo, pas de boîte ni de notice.");
  assert.equal(lire("ph2").texteAnnonce, PAK);
  assert.equal(lire("ph3").texteAnnonce, PAK);
  assert.equal(lire("ph4").texteAnnonce, "Rumble Pak.\nÉtiquette propre.\nRemise.");
  assert.equal(corrigerPhrasesToutesFaites(), null);   // une seule fois
});

test("légendes : ni étiquette inventée, ni « pas le … », et les bonnes faces de l'Expansion Pak", async () => {
  const { legendeSure } = await import("../server/ia.mjs");
  const { corrigerLegendes } = await import("../server/api.mjs");
  const pak = { titre: "Memory Expansion Pak", categorie: "accessoires", plateforme: "Nintendo 64" };
  assert.equal(legendeSure("Dos : étiquette intacte, plastique propre", pak), "Face avant : plastique propre");
  assert.equal(legendeSure("Dessus : coque noire à fentes de ventilation, sans défaut", pak), "Dos : coque noire à fentes de ventilation, sans défaut");
  assert.equal(legendeSure("Face avant : support rouge perforé, pas le Memory Expansion Pak", pak), "Dessus");
  assert.equal(legendeSure("Connecteur : aucun défaut relevé sur les contacts", pak), "Connecteur : aucun défaut relevé sur les contacts");
  assert.equal(legendeSure("Connecteur : plastique noir en bon état", pak), "Tranche : plastique noir en bon état");
  // on dit « tranche », pas « côté »
  assert.equal(legendeSure("Côté droit : plastique noir, sans rayure", {}), "Tranche droite : plastique noir, sans rayure");
  assert.equal(legendeSure("Vue de côté : sans défaut", {}), "Tranche : sans défaut");
  assert.equal(legendeSure("Face avant : logo sur le côté", {}), "Face avant : logo sur la tranche");
  const { tranchesOpposees } = await import("../server/ia.mjs");
  assert.deepEqual(tranchesOpposees(["Tranche : plastique noir", "Tranche droite : sans rayure"]), ["Tranche gauche : plastique noir", "Tranche droite : sans rayure"]);
  assert.deepEqual(tranchesOpposees(["Tranche : a", "Tranche : b"]), ["Tranche : a", "Tranche : b"]);
  // une cartouche garde son étiquette, et « pas une rayure » n'est pas un objet nié
  assert.equal(legendeSure("Face avant : étiquette propre", { categorie: "jeux", plateforme: "Nintendo 64" }), "Face avant : étiquette propre");
  assert.equal(legendeSure("Manette, face avant : pas une rayure", { categorie: "accessoires" }), "Manette, face avant : pas une rayure");

  db.prepare("INSERT OR IGNORE INTO users (id, email, pass, created) VALUES (902, 'lg@test.fr', 'x', '2026-01-01')").run();
  const ins = db.prepare("INSERT INTO items (id, user_id, data, created, updated) VALUES (?, 902, ?, '2026-01-01', '2026-01-01')");
  const texte = "Memory Expansion Pak.\nRemise en main propre ou envoi.\nPrix ferme, non négociable.\n\nPhotos :\n1. Dos : étiquette intacte, plastique propre\n2. Face avant : support rouge perforé, pas le Memory Expansion Pak\n3. Connecteur : plastique noir en bon état\n4. Connecteur : aucun défaut relevé sur les contacts\n5. Tranche droite : plastique noir, sans rayure ni défaut";
  const d = { ...pak, statut: "en_vente", prixFerme: true, texteAnnonce: texte, photos: [{ id: "p0", legende: "Dos : étiquette intacte, plastique propre" }, { id: "p1", legende: "Face avant : support rouge perforé, pas le Memory Expansion Pak" }] };
  ins.run("lg1", JSON.stringify(d));
  ins.run("lg2", JSON.stringify({ ...d, annonce: "https://www.leboncoin.fr/ad/consoles/9" }));
  const r = corrigerLegendes();
  assert.deepEqual(r.faits.map((x) => x.id).filter((id) => id.startsWith("lg")), ["lg1"]);
  assert.deepEqual(r.publiees.map((x) => x.id).filter((id) => id.startsWith("lg")), ["lg2"]);
  const lu = JSON.parse(db.prepare("SELECT data FROM items WHERE id = 'lg1'").get().data);
  assert.deepEqual(lu.photos.map((p) => p.legende), ["Face avant : plastique propre", "Dessus"]);
  assert.equal(lu.texteAnnonce, "Memory Expansion Pak.\nRemise en main propre ou envoi.\nPrix ferme, non négociable.\n\nPhotos :\n1. Face avant : plastique propre\n2. Dessus\n3. Tranche gauche : plastique noir en bon état\n4. Connecteur : aucun défaut relevé sur les contacts\n5. Tranche droite : plastique noir, sans rayure ni défaut");
  assert.equal(JSON.parse(db.prepare("SELECT data FROM items WHERE id = 'lg2'").get().data).texteAnnonce, texte);
  assert.equal(corrigerLegendes(), null);
});

test("photo illisible, « côté » → « tranche », mention d'origine gardée (Jet Force Gemini)", async () => {
  const { legendeSure, sansPhrasesInventees, enTranche, avecOrigine } = await import("../server/ia.mjs");
  const jeu = { titre: "Jet Force Gemini", categorie: "jeux", plateforme: "Nintendo 64", origine: "origine" };
  assert.equal(legendeSure("Photo entièrement noire, vue impossible à identifier", jeu), "");
  assert.equal(legendeSure("Face avant : étiquette illisible", jeu), "Face avant : étiquette illisible");   // un vrai défaut reste
  assert.equal(legendeSure("Tranche gauche : petite rayure sur le côté de la cartouche", jeu), "Tranche gauche : petite rayure sur la tranche de la cartouche");
  assert.equal(enTranche("Remise à côté de Nancy"), "Remise à côté de Nancy");
  const t = "Jet Force Gemini.\nRemise en main propre ou envoi.\nPrix ferme, non négociable.\n\nPhotos :\n1. Face avant : étiquette propre\n6. Photo entièrement noire, vue impossible à identifier";
  assert.equal(sansPhrasesInventees(t, {}), "Jet Force Gemini.\nRemise en main propre ou envoi.\nPrix ferme, non négociable.\n\nPhotos :\n1. Face avant : étiquette propre");
  assert.equal(avecOrigine("Jet Force Gemini.\nCartouche seule, en très bon état.\nRemise en main propre ou envoi.\nPrix ferme, non négociable.", jeu),
    "Jet Force Gemini.\nCartouche seule, en très bon état.\nCartouche d'origine, testée et fonctionnelle.\nRemise en main propre ou envoi.\nPrix ferme, non négociable.");
  assert.equal(avecOrigine("Jeu en loose : cartouche seule, d'origine, testée et fonctionnelle.", jeu), "Jeu en loose : cartouche seule, d'origine, testée et fonctionnelle.");
  assert.equal(avecOrigine("Carte.", { categorie: "cartes" }), "Carte.");
});
