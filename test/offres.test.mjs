// Prix non négociable et réponses une phrase par ligne (sans réseau).
import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

process.env.DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), "rr-o-"));
process.env.IA_FAKE = "1";
const { annonceLbc, annonceEbay, avecPrixFerme, PHRASE_PRIX_FERME } = await import("../server/api.mjs");
const { uneLigneParPhrase } = await import("../server/ia.mjs");

const JEU = { id: "a1", titre: "Super Mario 64", plateforme: "Nintendo 64", categorie: "jeux", etat: "bon", contenu: "seul", prixDemande: 45 };

test("prix non négociable : dit à la fin de l'annonce, une seule fois", () => {
  const a = annonceLbc({ ...JEU, prixFerme: true });
  assert.ok(a.description.endsWith("\n" + PHRASE_PRIX_FERME), a.description);
  assert.equal(a.prixFerme, true);
  assert.ok(!annonceLbc(JEU).description.includes(PHRASE_PRIX_FERME));
  assert.equal(annonceLbc(JEU).prixFerme, undefined);
  // Texte qui le dit déjà : pas de doublon.
  assert.equal(avecPrixFerme("Super jeu. Prix ferme.", true), "Super jeu. Prix ferme.");
  assert.equal(avecPrixFerme("Texte libre  ", false), "Texte libre  ");
  const b = annonceLbc({ ...JEU, texteAnnonce: "Mon texte à moi.", prixFerme: true });
  assert.equal(b.description, "Mon texte à moi.\n" + PHRASE_PRIX_FERME);
});

test("prix non négociable sur eBay : refus automatique de toute offre sous le prix", () => {
  const ferme = annonceLbc({ ...JEU, prixFerme: true }), souple = annonceLbc(JEU);
  assert.equal(annonceEbay({ ...JEU, prixFerme: true }, ferme).plancher, 45);
  assert.ok(annonceEbay(JEU, souple).plancher < 45);
  assert.ok(annonceEbay({ ...JEU, prixFerme: true }, ferme).description.includes(PHRASE_PRIX_FERME));
});

test("réponses aux acheteurs : une phrase par ligne", () => {
  assert.equal(uneLigneParPhrase("Bonjour Kevin ! 😊 Merci pour votre offre, mais elle est un peu trop éloignée du prix affiché (45 €). Je préfère le garder pour l'instant ! Belle journée à vous 🙂"),
    "Bonjour Kevin ! 😊\nMerci pour votre offre, mais elle est un peu trop éloignée du prix affiché (45 €).\nJe préfère le garder pour l'instant !\nBelle journée à vous 🙂");
  assert.equal(uneLigneParPhrase("Parfait, ce soir ça me va ! À partir de 18 h, je vous envoie l'adresse 🙂"), "Parfait, ce soir ça me va !\nÀ partir de 18 h, je vous envoie l'adresse 🙂");
  // Pas de coupure au milieu d'une phrase (« M. », montant, minuscule après le point).
  assert.equal(uneLigneParPhrase("Merci M. Dupont, 12.50 € c'est ok."), "Merci M. Dupont, 12.50 € c'est ok.");
  assert.equal(uneLigneParPhrase("Déjà\nsur deux lignes."), "Déjà\nsur deux lignes.");
});

test("prix non négociable : la phrase suit l'interrupteur dans le texte, avant la liste des photos", () => {
  const avec = "Jet Force Gemini, Nintendo 64.\nRemise en main propre ou envoi.\n\nPhotos :\n1. Face avant\n2. Dos";
  const ferme = avecPrixFerme(avec, true);
  assert.equal(ferme, "Jet Force Gemini, Nintendo 64.\nRemise en main propre ou envoi.\n" + PHRASE_PRIX_FERME + "\n\nPhotos :\n1. Face avant\n2. Dos");
  assert.equal(avecPrixFerme(ferme, true), ferme);
  assert.equal(avecPrixFerme(ferme, false), avec);
  assert.equal(avecPrixFerme("Texte.\n" + PHRASE_PRIX_FERME, false), "Texte.");
});

test("prix non négociable : rattrapage des fiches en base et à l'enregistrement", async () => {
  const { db } = await import("../server/db.mjs");
  const { rattraperPrixFerme } = await import("../server/api.mjs");
  db.prepare("INSERT OR IGNORE INTO users (id, email, pass, created) VALUES (900, 'pf@test.fr', 'x', '2026-01-01')").run();
  const ins = db.prepare("INSERT INTO items (id, user_id, data, created, updated) VALUES (?, 900, ?, '2026-01-01', '2026-01-01')");
  ins.run("pf1", JSON.stringify({ titre: "Jet Force Gemini", statut: "en_vente", prixFerme: true, texteAnnonce: "Super jeu.\n\nPhotos :\n1. Face", annonce: "https://www.leboncoin.fr/ad/jeux_video/1" }));
  ins.run("pf2", JSON.stringify({ titre: "Mario", statut: "en_vente", prixFerme: false, texteAnnonce: "Super jeu." }));
  ins.run("pf3", JSON.stringify({ titre: "Zelda", statut: "vendu", prixFerme: true, texteAnnonce: "Vendu." }));
  const faits = rattraperPrixFerme();
  assert.deepEqual(faits.map((x) => x.id), ["pf1"]);
  const lire = (id) => JSON.parse(db.prepare("SELECT data FROM items WHERE id = ?").get(id).data).texteAnnonce;
  assert.equal(lire("pf1"), "Super jeu.\n" + PHRASE_PRIX_FERME + "\n\nPhotos :\n1. Face");
  assert.equal(lire("pf2"), "Super jeu.");
  assert.equal(lire("pf3"), "Vendu.");
  assert.equal(rattraperPrixFerme().length, 0);
});
