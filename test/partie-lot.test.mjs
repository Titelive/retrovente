// Demande sur une partie d'un lot : articles reconnus même mal écrits, prix comparé à ces articles et pas au lot entier.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import "../server/partie-lot.js";

const P = globalThis.RRPartieLot;
const LOT = [
  { id: "ck", titre: "Conker's Bad Fur Day", prix: 175 }, { id: "pm", titre: "Paper Mario", prix: 60 },
  { id: "bt", titre: "Banjo-Tooie", prix: 50 }, { id: "sm", titre: "Super Mario 64", prix: 40 },
  { id: "ex", titre: "Expansion Pak", prix: 45 },
];
const DEMANDE = "Bonjour, super jeux !\n\nJe voudrais l'expansion pack, banjo tonie et conker pour 250€. Cette offre vous va ?";
const ids = (t, l = LOT) => { const r = P.lire(t, l); return r && r.ids ? r.ids.slice().sort().join(",") : r && r.tout ? "tout" : null; };

test("message d'un acheteur : trois articles sur cinq, malgré les fautes, et 250 €", () => {
  assert.deepEqual(P.lire(DEMANDE, LOT), { ids: ["ck", "bt", "ex"], offre: 250 });
});

test("articles cités : seulement ceux que le nom désigne sans doute", () => {
  assert.equal(ids("Vous vendez Conker seul ?"), "ck");
  assert.equal(ids("je prends mario 64 à 30 euros"), "sm");
  assert.equal(ids("combien pour paper mario et mario 64 ?"), "pm,sm");
  assert.equal(ids("Je voudrais Mario"), null);                                   // lequel des deux ?
  assert.equal(ids("Je voudrais des jeux Nintendo 64"), null);
  assert.equal(ids("Envoi dans du papier bulle, quel prix ?"), null);             // pas Paper Mario
  assert.equal(ids("Conker est en français ?"), null);                            // une question, pas une demande
  const banjos = [{ id: "a", titre: "Banjo-Kazooie" }, { id: "b", titre: "Banjo-Tooie" }, { id: "c", titre: "Turok" }];
  assert.equal(ids("je prends banjo", banjos), null);
  assert.equal(ids("je prends banjo tonie", banjos), "b");
  assert.equal(ids("je prends banjo kazoie", banjos), "a");
});

test("lot entier, ou tout sauf un article", () => {
  assert.equal(ids("Je vous prends le lot avec Conker et Paper Mario à 300 €"), "tout");
  assert.equal(ids("300 € pour le lot ?"), "tout");
  assert.equal(ids("Je ne veux pas le lot, juste Conker"), "ck");
  assert.equal(ids("Dans le lot, je voudrais Conker"), "ck");
  assert.equal(ids("Je prends tout sauf Paper Mario pour 280 €"), "bt,ck,ex,sm");
  assert.equal(ids("Je prends le lot sans Conker"), "bt,ex,pm,sm");
  assert.equal(ids("Je veux Conker sans boîte"), "ck");
});

test("conversation : le dernier prix complète la demande, tes messages ne comptent pas", () => {
  const f = [{ texte: DEMANDE }, { moi: true, texte: "Je peux vous faire les trois à 280 €." }];
  assert.equal(P.lireFil(f, LOT).offre, 250);
  assert.equal(P.lireFil([...f, { texte: "265 € et je prends ?" }], LOT).offre, 265);
  const o = P.lireFil([...f, { texte: "Offre reçue\nVoici l'offre de Lucas_R12 : 260 €." }], LOT);
  assert.deepEqual([o.ids.length, o.offre, o.officielle], [3, 260, true]);
  assert.equal(P.lireFil([...f, { texte: "Bon, je prends tout le lot à 350 €" }], LOT), null);
  assert.equal(P.lireFil([{ texte: "Voici l'offre de Mick.8 : 200 €" }], LOT), null);
  assert.equal(P.lireFil([{ moi: true, texte: "Je vous fais Conker à 170 €" }], LOT), null);
});

test("conseil : comparé à la somme des articles demandés, puis la poire en deux", () => {
  const l = ["ex", "bt", "ck"].map((i) => LOT.find((a) => a.id === i));
  const c = P.conseiller(l, { offre: 250, part: 0.85, acheteur: "Lucas_R12" });
  assert.deepEqual([c.somme, c.plancher, c.conseil, c.prix], [270, 230, "contre", 260]);
  assert.equal(c.texte, "Bonjour Lucas ! 😊\nMerci beaucoup pour votre offre !\nJe peux vous faire Expansion Pak, Banjo-Tooie et Conker à 260 €.\nEst-ce que ça vous irait ?\nBelle journée à vous 🙂");
  assert.equal(P.conseiller(l, { offre: 260 }).conseil, "accepter");
  // Offre très basse : la moitié du chemin passerait sous le plancher, on s'arrête au plancher.
  assert.equal(P.conseiller(l, { offre: 120 }).prix, 230);
  const sans = P.conseiller(l, { acheteur: "EM54Retro", soir: true });
  assert.deepEqual([sans.conseil, sans.prix], ["prix", 270]);
  assert.ok(sans.texte.startsWith("Bonsoir ! 😊\n") && sans.texte.endsWith("Belle soirée à vous 🙂"));
  // Prix ferme : sur l'article, ou pour tout le compte.
  assert.equal(P.conseiller(l.map((a) => ({ ...a, ferme: a.id === "ck" })), { offre: 250 }).plancher, 260);
  assert.equal(P.conseiller(l, { offre: 250, ferme: true }).prix, 270);
  // Article déjà parti : hors du total, et dit à l'acheteur. Prix inconnu : aucun conseil inventé.
  const parti = P.conseiller(l.map((a) => ({ ...a, dispo: a.id !== "bt" })), { offre: 250 });
  assert.equal(parti.somme, 220); assert.match(parti.texte, /Banjo-Tooie n'est plus disponible\./);
  assert.equal(P.conseiller([{ titre: "Conker", prix: null }], { offre: 100 }).conseil, "");
});

test("le fichier marche seul, sans module ni page (JavaScriptCore dans les apps)", () => {
  const src = readFileSync(new URL("../server/partie-lot.js", import.meta.url), "utf8"), c = vm.createContext({});
  vm.runInContext(src, c);
  assert.equal(vm.runInContext(`RRPartieLot.lire("je prends conker à 100 €", [{id:"1",titre:"Conker"},{id:"2",titre:"Turok"}]).offre`, c), 100);
  assert.match(readFileSync(new URL("../mac/construire.sh", import.meta.url), "utf8"), /server\/partie-lot\.js/);
  assert.match(readFileSync(new URL("../ios/project.yml", import.meta.url), "utf8"), /server\/partie-lot\.js/);
});

test("réponses de l'IA : l'offre sur une partie du lot n'est plus jugée sur le prix du lot", async () => {
  process.env.IA_FAKE = "1";
  const { partieLot, repondre } = await import("../server/ia.mjs");
  const titre = "Lot 5 jeux N64 avec raretés : Conker, Paper Mario, Banjo-Tooie + Expansion Pak";
  const conv = `[Annonce concernée]\nLucas_R12\n5 (12)\n${titre}\n375,00 €\n\n[Conversation]\n${titre}\n375,00 €\n25 décembre 2026\n${DEMANDE}\n02h42`;
  const p = partieLot(conv, LOT, { titre });
  assert.deepEqual([p.noms, p.somme, p.offre, p.prix], [["Conker", "Banjo-Tooie", "Expansion Pak"], 270, 250, 260]);
  const r = await repondre(conv, { titre, prix: 375, categorie: "jeux" }, [], { membres: LOT, acheteur: "Lucas_R12", refuserSansAvis: false });
  assert.equal(r.partie.somme, 270); assert.equal(r.offre, undefined);
  // Mes propres messages citent des jeux : pas une demande de l'acheteur.
  const moi = "Je peux vous faire Conker à 170 €.";
  assert.equal(partieLot(`[Conversation]\nBonjour, toujours disponible ?\n${moi}`, LOT, { titre, mesMessages: [moi] }), null);
  // Offre sur le lot entier : rien ne change.
  const e = await repondre(`[Conversation]\nVoici l'offre de Mick.8 : 250 €.`, { titre, prix: 375, categorie: "jeux" }, [], { membres: LOT, offre: 250, acheteur: "Mick.8", refuserSansAvis: false });
  assert.equal(e.partie, undefined); assert.equal(e.offre.prix, 375);
});
