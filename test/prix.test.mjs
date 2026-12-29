import { test } from "node:test";
import assert from "node:assert/strict";
import { calculerCote, medianePonderee, poidsContenu } from "../server/prix.mjs";

// Le cas qui a fait naître ce calcul : Jet Force Gemini N64, cartouche seule en très bon état.
const JFG = [
  { site: "eBay.fr", titre: "Jet Force Gemini N64 EUR", prix: 19.9, date: "2026-11-19", url: "https://www.ebay.fr/itm/1", type: "vente", etat: "tres_bon", contenu: "seul" },
  { site: "eBay.fr", titre: "Rareware Jet Force Gemini", prix: 12.78, date: "2026-10-26", url: "https://www.ebay.fr/itm/2", type: "vente", etat: "bon", contenu: "boite" },
  { site: "Leboncoin", titre: "Jet force gemini n64 (vendue)", prix: 10, date: "2026-11-19", url: "https://www.leboncoin.fr/ad/1", type: "vente", etat: "tres_bon", contenu: "seul" },
  { site: "Leboncoin", titre: "Jet force gemini n64 (en ligne)", prix: 19, date: "2026-11-19", url: "https://www.leboncoin.fr/ad/2", type: "annonce", etat: "bon", contenu: "seul" },
  { site: "PriceCharting", titre: "Jet Force Gemini PAL (loose)", prix: 6.53, date: "2026-11-19", url: "https://www.pricecharting.com/x", type: "cote", contenu: "seul" },
];
const AUJ = new Date("2026-11-19");

test("cote : prix conseillé et vendre vite dans la fourchette, annonce en ligne à part", () => {
  const c = calculerCote(JFG, { etat: "tres_bon", contenu: "seul" }, AUJ);
  assert.deepEqual([c.bas, c.haut, c.probable, c.conseille, c.rapide], [6.53, 19.9, 10, 11, 9]);
  assert.ok(c.bas <= c.rapide && c.rapide < c.conseille && c.conseille <= c.haut);
  const ann = c.releves.find((r) => r.type === "annonce");
  assert.equal(ann.compte, false);
  // le texte Méthode reprend les chiffres affichés
  for (const x of ["6,53 €", "19,90 €", "10 €", "11 €", "9 €", "n'est pas comptée"]) assert.ok(c.methode.replace(/\u00a0/g, " ").includes(x), x);
});

test("cote : un relevé trop différent de l'objet est écarté et le texte le dit", () => {
  const c = calculerCote(JFG, { etat: "bon", contenu: "boite" }, AUJ);
  assert.equal(c.releves.find((r) => r.type === "cote").compte, false);
  assert.deepEqual([c.bas, c.haut, c.probable], [10, 19.9, 12.78]);
  assert.match(c.methode, /1 prix est écarté/);
});

test("cote : sans vente conclue, on part des annonces moins 15 %", () => {
  const c = calculerCote([JFG[3]], { etat: "bon", contenu: "seul" }, AUJ);
  assert.equal(c.probable, 16.15);
  assert.ok(c.conseille <= c.haut);
  assert.match(c.methode, /aucune vente conclue/);
});

test("cote : médiane pondérée et poids du contenu", () => {
  assert.equal(medianePonderee([{ prix: 10, poids: 1 }, { prix: 20, poids: 1 }]), 15);
  assert.equal(medianePonderee([{ prix: 10, poids: 1 }, { prix: 20, poids: 3 }]), 20);
  assert.equal(poidsContenu("seul", "complet"), poidsContenu("complet", "seul"));
  assert.equal(calculerCote([], {}), null);
});

// GoldenEye 007 : une vente eBay à 25 €, une cote à 24 €, des annonces en ligne à 25 et 30 €.
test("cote : marge de négociation sous le prix médian des annonces concurrentes (GoldenEye 007)", () => {
  const R = [
    { site: "eBay France", titre: "GoldenEye 007 cartouche", prix: 25, date: "2026-03-29", url: "https://www.ebay.fr/itm/g1", type: "vente", etat: "bon", contenu: "seul" },
    { site: "Le Bon Coin", titre: "GoldenEye 007 bon état", prix: 25, date: "2026-11-19", url: "https://www.leboncoin.fr/ad/g1", type: "annonce", etat: "bon", contenu: "seul" },
    { site: "Le Bon Coin", titre: "GoldenEye 007 PAL", prix: 30, date: "2026-11-19", url: "https://www.leboncoin.fr/ad/g2", type: "annonce", contenu: "seul" },
    { site: "Le Bon Coin", titre: "GoldenEye 007 sans boîte", prix: 30, date: "2026-11-19", url: "https://www.leboncoin.fr/ad/g3", type: "annonce", etat: "tres_bon", contenu: "seul" },
    { site: "PriceCharting", titre: "GoldenEye 007 PAL loose", prix: 24, date: "2026-11-19", url: "https://www.pricecharting.com/g", type: "cote", contenu: "seul" },
  ];
  const c = calculerCote(R, { etat: "bon", contenu: "seul" }, AUJ);
  assert.deepEqual([c.bas, c.haut, c.probable, c.conseille, c.rapide], [24, 25, 25, 28, 24]);
  assert.equal(c.releves.filter((r) => r.compte).length, 2);
  assert.match(c.methode, /annonces encore en ligne .* ne sont pas comptées/);
});

test("cote : un résumé trop long est coupé à la fin d'une phrase ou d'un mot", async () => {
  const { coupe: phrase } = await import("../server/ia.mjs");
  const long = "Le prix dépend de la boîte. " + "Et aussi de l'étiquette et du fait que la cartouche soit d'origine ".repeat(10);
  assert.equal(phrase(long, 50), "Le prix dépend de la boîte.");
  const sansPoint = "mot ".repeat(50);
  assert.ok(phrase(sansPoint, 41).endsWith("mot…"));
});

// Majora's Mask : une cote à 75 €, des annonces de 50 à 85 €. Le conseillé ne doit pas monter au plafond des annonces.
test("cote : avec une seule cote, le conseillé reste près d'elle et sous les annonces concurrentes (Majora's Mask)", () => {
  const R = [
    { site: "PrixRetro", titre: "Argus Majora's Mask", prix: 75, date: "2026-11-20", url: "https://prixretro.test/1", type: "cote", contenu: "seul" },
    { site: "Le Bon Coin", titre: "Cartouche dorée", prix: 75, url: "https://lbc.test/1", type: "annonce", contenu: "seul" },
    { site: "Le Bon Coin", titre: "Cartouche seule", prix: 80, url: "https://lbc.test/2", type: "annonce", contenu: "seul" },
    { site: "Le Bon Coin", titre: "Nintendo 64", prix: 50, url: "https://lbc.test/3", type: "annonce" },
    { site: "Le Bon Coin", titre: "TBE, sauvegardes", prix: 85, url: "https://lbc.test/4", type: "annonce", etat: "tres_bon", contenu: "seul" },
  ];
  const c = calculerCote(R, { etat: "tres_bon", contenu: "seul" }, new Date("2026-11-20"));
  assert.deepEqual([c.probable, c.conseille, c.rapide], [75, 80, 64]);
  assert.match(c.methode.replace(/\u00a0/g, " "), /prix médian des annonces concurrentes \(80 €\)/);
});

// Jet Force Gemini (29/12/2026) : nom et console remplis, et pourtant « Pas assez de prix trouvés ».
const JET = { titre: "Jet Force Gemini", categorie: "jeux", plateforme: "Nintendo 64", region: "PAL EUR", etat: "tres_bon", contenu: "seul" };
const PAGE = "https://www.pricecharting.com/game/pal-nintendo-64/jet-force-gemini";
const TROUVE = { type: "web_search_tool_result", content: [{ url: PAGE }, { url: "https://www.ebay.fr/itm/123?hash=item1" }] };
const BON = { releves: [{ site: "PriceCharting", titre: "Jet Force Gemini PAL", prix: 9, type: "cote", contenu: "seul", url: PAGE }, { site: "eBay", titre: "Jet Force Gemini N64", prix: 12, type: "vente", contenu: "seul", url: "https://www.ebay.fr/itm/123" }], bas: 9, haut: 12, resume: "La boîte change tout.", sources: [PAGE] };
const texte = (x) => ({ type: "text", text: typeof x === "string" ? x : JSON.stringify(x) });
async function jouer(reponses, objet = JET) {
  const { estimerCote } = await import("../server/ia.mjs");
  const vrai = globalThis.fetch, avant = process.env.IA_FAKE, erreurs = console.error, appels = [];
  process.env.IA_FAKE = "0"; process.env.ANTHROPIC_API_KEY = "test"; console.error = () => {};
  globalThis.fetch = async (u, o) => {
    appels.push(JSON.parse(o.body)); const r = reponses[Math.min(appels.length, reponses.length) - 1];
    if (r instanceof Error) throw r;
    return new Response(JSON.stringify(r), { status: 200 });
  };
  try { return { cote: await estimerCote(objet), appels }; } catch (e) { return { e, appels }; }
  finally { globalThis.fetch = vrai; console.error = erreurs; if (avant === undefined) delete process.env.IA_FAKE; else process.env.IA_FAKE = avant; delete process.env.ANTHROPIC_API_KEY; }
}

test("cote : une vente dont l'adresse n'a pas les mêmes paramètres reste comptée", async () => {
  const { cote, appels } = await jouer([{ stop_reason: "end_turn", content: [TROUVE, texte({ ...BON, bas: null, haut: null })] }]);
  assert.equal(appels.length, 1); assert.equal(cote.releves.length, 2); assert.equal(cote.haut, 12);
});
test("cote : des prix aux adresses mal recopiées donnent une fourchette, sans lien douteux", async () => {
  const faux = BON.releves.map((r, i) => ({ ...r, url: "https://exemple.test/page-" + i }));
  const { cote } = await jouer([{ stop_reason: "end_turn", content: [TROUVE, texte({ ...BON, releves: faux, bas: null, haut: null })] }]);
  assert.equal(cote.bas, 9); assert.equal(cote.haut, 12); assert.equal(cote.releves.length, 0); assert.match(cote.methode, /vérif/);
});
test("cote : une recherche mise en pause est reprise telle quelle", async () => {
  const pause = [{ type: "server_tool_use", id: "s1", name: "web_search", input: {} }];
  const { cote, appels } = await jouer([{ stop_reason: "pause_turn", content: pause }, { stop_reason: "end_turn", content: [TROUVE, texte(BON)] }]);
  assert.equal(cote.releves.length, 2); assert.deepEqual(appels[1].messages.at(-1), { role: "assistant", content: pause });
});
test("cote : une réponse en phrases ou coupée est redemandée en JSON, sans perdre les pages trouvées", async () => {
  for (const [stop_reason, t] of [["end_turn", "J'ai trouvé des prix de 9 à 12 €."], ["max_tokens", '{"releves": [{"site": "eBay", "pri']]) {
    const { cote, appels } = await jouer([{ stop_reason, content: [TROUVE, texte(t)] }, { stop_reason: "end_turn", content: [texte(BON)] }]);
    assert.equal(appels.length, 2); assert.equal(appels[1].tool_choice.type, "none"); assert.equal(cote.releves.length, 2);
  }
});
test("cote : rien trouvé ou délai dépassé, une seconde recherche large prend le relais", async () => {
  const vide = { stop_reason: "end_turn", content: [texte({ releves: [], bas: null, haut: null })] }, bon = { stop_reason: "end_turn", content: [TROUVE, texte(BON)] };
  assert.equal((await jouer([vide, bon])).cote.haut, 12);
  assert.equal((await jouer([Object.assign(new Error("délai"), { name: "TimeoutError" }), bon])).cote.haut, 12);
});
test("cote : introuvable, le message ne demande jamais une console déjà remplie", async () => {
  const vide = { stop_reason: "end_turn", content: [texte({ releves: [], bas: null, haut: null })] };
  const a = await jouer([vide]); assert.equal(a.appels.length, 2); assert.doesNotMatch(a.e.message, /Précise|Indique/);
  assert.match((await jouer([vide], { ...JET, plateforme: "" })).e.message, /console/);
});
