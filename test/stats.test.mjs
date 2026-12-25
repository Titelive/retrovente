// Vues et favoris des annonces : lecture des liens, historique, conservation.
import { test } from "node:test";
import assert from "node:assert/strict";
import { idAnnonce, lignesStats, majStats, garderStats, evolution, associerAnnonces, lienLu, majHistPrix } from "../server/stats.mjs";

test("identifiant de l'annonce dans son lien", () => {
  assert.equal(idAnnonce("lbc", "https://www.leboncoin.fr/ad/jeux_video/2874512345"), "2874512345");
  assert.equal(idAnnonce("lbc", "https://www.leboncoin.fr/ad/consoles/2874512345?x=1"), "2874512345");
  assert.equal(idAnnonce("lbc", "https://www.leboncoin.fr/recherche?q=12345678"), "");
  assert.equal(idAnnonce("ebay", "https://www.ebay.fr/itm/123456789012"), "123456789012");
  assert.equal(idAnnonce("ebay", "https://www.ebay.fr/itm/super-mario-64/123456789012?hash=x"), "123456789012");
});

test("lignes reçues nettoyées", () => {
  const l = lignesStats([{ id: "2874512345", vues: "12", favoris: 3 }, { id: "12", vues: 1 }, { id: "2874512346" }, { id: "2874512347", vues: -1, favoris: 2 }, null]);
  assert.deepEqual(l, [{ id: "2874512345", vues: 12, favoris: 3 }, { id: "2874512347", vues: null, favoris: 2 }]);
});

test("historique : une valeur par jour, évolution sur 7 jours", () => {
  const u = "https://www.leboncoin.fr/ad/jeux_video/2874512345";
  let e = majStats(null, u, { vues: 10, favoris: 1 }, new Date("2026-11-10T10:00:00Z"));
  e = majStats(e, u, { vues: 20, favoris: 2 }, new Date("2026-11-18T10:00:00Z"));
  e = majStats(e, u, { vues: 25, favoris: null }, new Date("2026-11-18T18:00:00Z"));
  assert.equal(e.hist.length, 2);
  assert.equal(e.favoris, 2);   // valeur absente : la précédente est gardée
  e = majStats(e, u, { vues: 40, favoris: 5 }, new Date("2026-11-24T10:00:00Z"));
  assert.deepEqual(evolution(e, 7, new Date("2026-11-24T12:00:00Z")), { vues: 15, favoris: 3, depuis: "2026-11-18" });
  // lien changé : on repart de zéro
  const n = majStats(e, u + "9", { vues: 1, favoris: 0 }, new Date("2026-11-24T11:00:00Z"));
  assert.equal(n.hist.length, 1);
});

test("stats gardées seulement pour le lien en place", () => {
  const s = { lbc: { url: "https://www.leboncoin.fr/ad/jeux_video/1234567", vues: 3 }, ebay: { url: "https://www.ebay.fr/itm/123456789012", vues: 4 } };
  assert.deepEqual(garderStats(s, "https://www.leboncoin.fr/ad/jeux_video/1234567", ""), { lbc: s.lbc });
  assert.equal(garderStats(s, "", ""), null);
});

test("lignes avec titre, prix et lien ; lien d'un autre site refusé", () => {
  const l = lignesStats([{ id: "2874512345", prix: "45", titre: "  Zelda  Ocarina ", url: "https://www.leboncoin.fr/ad/jeux_video/2874512345/" }, { id: "2874512346", titre: "x", url: "https://evil.fr/ad/a/2874512346" }]);
  assert.deepEqual(l, [{ id: "2874512345", vues: null, favoris: null, prix: 45, titre: "Zelda Ocarina", url: "https://www.leboncoin.fr/ad/jeux_video/2874512345" }]);
  assert.equal(lienLu("ebay", "https://www.ebay.fr/itm/mario/123456789012?x", "123456789012"), "https://www.ebay.fr/itm/123456789012");
  assert.equal(lienLu("lbc", "https://www.leboncoin.fr/ad/jeux_video/111111111", "222222222"), "");
});

test("annonces rattachées par le titre : paires nettes seulement", () => {
  const u = (n) => "https://www.leboncoin.fr/ad/jeux_video/" + n;
  const fiches = [{ id: "a", titre: "Super Mario Galaxy", prixDemande: 30 }, { id: "b", titre: "Super Mario Galaxy 2", prixDemande: 35 }, { id: "c", titre: "Kirby 64" }];
  const r = associerAnnonces([
    { id: "1000001", titre: "Super Mario Galaxy 2 Wii", prix: 35, url: u(1000001) },
    { id: "1000002", titre: "Kirby 64 The Crystal Shards", prix: 50, url: u(1000002) },
    { id: "1000003", titre: "Donkey Kong 64", prix: 20, url: u(1000003) },
  ], fiches);
  assert.equal(r.get("b").id, "1000001"); assert.equal(r.get("c").id, "1000002"); assert.equal(r.has("a"), false);
  // deux fiches identiques pour une annonce : on ne devine pas
  assert.equal(associerAnnonces([{ id: "1000004", titre: "Mario Kart 64", url: u(1000004) }], [{ id: "x", titre: "Mario Kart 64" }, { id: "y", titre: "Mario Kart 64" }]).size, 0);
});

test("prix demandé : une entrée par changement, départ à la dernière modification de la fiche", () => {
  const q = new Date("2026-12-25T10:00:00Z");
  assert.deepEqual(majHistPrix(null, 45, q), [{ j: "2026-12-25", p: 45 }]);
  assert.deepEqual(majHistPrix(null, null, q), []);
  // fiche d'avant le suivi : son prix tient depuis sa dernière modification, rien n'est supposé avant
  const vieille = { prixDemande: 185, modifie: "2026-12-10T08:00:00Z" };
  assert.deepEqual(majHistPrix(vieille, 185, q), [{ j: "2026-12-10", p: 185 }]);
  const h = majHistPrix(vieille, 175, q);
  assert.deepEqual(h, [{ j: "2026-12-10", p: 185 }, { j: "2026-12-25", p: 175 }]);
  // même jour : la dernière valeur ; remis comme avant : plus de changement
  assert.deepEqual(majHistPrix({ histPrix: h }, 170, q).at(-1), { j: "2026-12-25", p: 170 });
  assert.deepEqual(majHistPrix({ histPrix: h }, 185, q), [{ j: "2026-12-10", p: 185 }]);
});
