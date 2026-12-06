// Profil de l'acheteur Le Bon Coin : note, évaluations, inscription, et refus poli des profils douteux (sans réseau).
import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

process.env.DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), "rr-a-"));
process.env.IA_FAKE = "1";
const { profilAcheteur, jugerAcheteur, refusProfil, repondre } = await import("../server/ia.mjs");

const NOW = new Date("2026-12-06T12:00:00Z");
const conv = (entete, apropos) => `[Annonce concernée]\n${entete}\nSuper Mario RPG Switch\n35 €\n\n[Conversation]\nÀ propos de cet acheteur\nSarthe\n${apropos}\nAujourd'hui\nBonjour, il est toujours dispo ?\nil y a 2 min`;
const JEU = { titre: "Super Mario RPG Switch", plateforme: "Switch", categorie: "jeux", prix: 35 };

test("profil lu : note, évaluations, inscription et transactions", () => {
  const p = profilAcheteur(conv("Mick.8\n4,8 (46)", "Membre depuis janvier 2019\n4 transactions réalisées avec la Transaction sécurisée leboncoin"), NOW);
  assert.deepEqual(p, { note: 4.8, avis: 46, inscription: "janvier 2019", moisInscrit: 95, transactions: 4 });
  assert.equal(jugerAcheteur(p), null);
  assert.equal(profilAcheteur("Kevin : je vous prends Conker", NOW), null);   // sans encadré : on ne sait pas
  assert.equal(jugerAcheteur(null), null);
});

test("profils à décliner : aucune note, inscription très récente, moins de 4,5/5, moins de 5 évaluations", () => {
  const j = (e, a) => jugerAcheteur(profilAcheteur(conv(e, a), NOW));
  assert.equal(j("Mathsangor", "Membre depuis août 2021").raison, "aucune_note");
  assert.equal(j("Mathsangor", "Membre depuis août 2021").niveau, "douteux");
  assert.equal(j("Neuf\n5 (12)", "Membre depuis novembre 2026").raison, "recent");
  assert.equal(j("Neuf\n5 (12)", "Membre depuis le 2 décembre 2026").raison, "recent");
  assert.equal(j("Neuf\n5 (12)", "Membre depuis 3 jours").raison, "recent");
  assert.equal(j("Ancien\n5 (12)", "Membre depuis août 2026"), null);   // 4 mois : plus « très récent »
  assert.equal(j("Moyen\n4,3 (30)", "Membre depuis mai 2017").raison, "note_basse");
  assert.equal(j("Moyen\n4,3 (30)", "Membre depuis mai 2017").texte, "Note trop basse : 4,3/5 (moins de 4,5)");
  assert.equal(j("carter054\n5 (4)", "Membre depuis novembre 2015").raison, "peu_avis");
  assert.equal(j("Pile\n4,5 (5)", "Membre depuis novembre 2015"), null);   // pile sur les seuils : accepté
});

test("refus poli adapté à la raison, et l'IA ne propose que ça", async () => {
  const midi = new Date("2026-11-27T11:00:00Z");
  assert.match(refusProfil({ raison: "aucune_note" }, "le jeu", midi)[0].texte, /comptes ayant déjà plusieurs avis\. Ce n'est vraiment rien de personnel/);
  assert.match(refusProfil({ raison: "recent" }, "le jeu", midi)[0].texte, /^Bonjour, et merci beaucoup[\s\S]*inscrits depuis un moment[\s\S]*Belle journée à vous 🙂$/);
  assert.match(refusProfil({ raison: "note_basse" }, "le jeu", midi)[1].texte, /^Après réflexion, je préfère réserver ce jeu à des comptes avec beaucoup d'avis très positifs/);
  const r = await repondre(conv("Moyen\n4,3 (30)", "Membre depuis mai 2017"), JEU, [], { acheteur: "Moyen" });
  assert.equal(r.intention, "profil_faible");
  assert.equal(r.acheteur.decliner, true);
  assert.equal(r.acheteur.profil.note, 4.3);
  assert.ok(r.reponses.every((x) => x.approche === "couper_court"));
  assert.equal(r.reponses[0].fixe, true);
  // Règle coupée par le vendeur, ou consigne donnée : réponses normales, le profil reste affiché.
  const off = await repondre(conv("Moyen\n4,3 (30)", "Membre depuis mai 2017"), JEU, [], { acheteur: "Moyen", refuserSansAvis: false });
  assert.notEqual(off.intention, "profil_faible");
  assert.equal(off.acheteur.verdict.raison, "note_basse");
  // Bon profil : réponses normales, profil renvoyé pour l'affichage.
  const ok = await repondre(conv("Mick.8\n4,9 (46)", "Membre depuis janvier 2019"), JEU, [], { acheteur: "Mick.8" });
  assert.equal(ok.acheteur.profil.avis, 46);
  assert.equal(ok.acheteur.decliner, undefined);
});
