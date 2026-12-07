// Lots : plusieurs articles de Mes articles vendus ensemble, dans une seule annonce.
// Le lot est lui-même un article (photos, annonce, prix, statut) qui porte la liste de ses articles (« articles ») ;
// chaque article du lot porte l'identifiant de son lot (« lot »). Fonctions pures, testées dans test/lots.test.mjs.

export const MIN_LOT = 2, MAX_LOT = 30;
// En dessous de ce prix, un article se vend mieux dans un lot qu'à l'unité (même seuil que les cartes et les films).
export const PRIX_PETIT = 5;
// Port moyen d'un petit colis (Mondial Relay, Colissimo point retrait) : ce que l'acheteur économise par envoi évité.
export const PORT_MOYEN = 4.5;

const num = (v) => (v == null || v === "" || !isFinite(+v) ? null : +v);
/** Valeur d'un article à l'unité : son prix affiché, sinon le prix conseillé de sa cote. */
// Le prix affiché d'abord : c'est ce que l'acheteur paierait à l'unité (la cote ne sert que si aucun prix n'est fixé).
export const valeurArticle = (o) => num(o && o.prixDemande) ?? num(o && o.cote && o.cote.conseille);

/** Remise conseillée selon la taille du lot : l'acheteur gagne du temps et des frais de port, il attend un geste.
    Chaque article en plus fait monter la remise, de moins en moins vite, jusqu'à 15 % : au-delà, on brade
    (un gros lot se vend déjà bien, et l'acheteur n'économise que le port). Voir aussi remiseValeur. */
const REMISES = [0.1, 0.1, 0.1, 0.12, 0.13, 0.14];
export const REMISE_MAX = 0.15;
export function remiseLot(n) { return n < REMISES.length ? REMISES[Math.max(0, n)] : REMISE_MAX; }
/** Des articles qui valent cher : la remise reste proche du port que l'acheteur économise (plus 5 points de geste),
    sans descendre sous 5 %. 17 jeux pour 819 € : 72 € de port économisés, soit 9 % + 5 = 14 % (et non 25 %). */
export function remiseValeur(n, somme) { return somme > 0 ? Math.max(0.05, Math.round(((n - 1) * PORT_MOYEN / somme + 0.05) * 100) / 100) : 1; }
// Prix ronds : à l'euro sous 10 €, puis par 5, puis par 10 à partir de 100 €.
const sousLot = (x) => (x < 20 ? Math.max(1, Math.floor(x)) : Math.floor(x / (x >= 100 ? 10 : 5)) * (x >= 100 ? 10 : 5));
// au-dessous de 20 €, à l'euro près (arrondir 17 € à 15 € ferait une remise de 17 % au lieu de 5 %)
export const rondLot = (x) => { if (x == null || !isFinite(x)) return null; if (x < 20) return Math.max(1, Math.round(x)); const pas = x >= 100 ? 10 : 5; return Math.round(x / pas) * pas; };

/** Cote d'un lot : somme à l'unité, ajustement conseillé, prix conseillé et prix pour vendre vite.
    theme : { nom, type, complet } quand le lot a une cohérence (licence, série, studio) :
    - un lot à thème plaît aux collectionneurs : la remise baisse de 5 points ;
    - une série complète sur son support part vite : remise de 5 % seulement ;
    - un lot fait surtout de petits articles (moins de 5 €) garde sa remise : c'est le volume qui le vend. */
export function coteLot(articles, theme = null) {
  const l = (Array.isArray(articles) ? articles : []).filter(Boolean);
  const vals = l.map(valeurArticle), connus = vals.filter((v) => v != null);
  const somme = Math.round(connus.reduce((a, v) => a + v, 0) * 100) / 100;
  const petits = vals.filter((v) => v != null && v < PRIX_PETIT).length;
  const parTaille = remiseLot(l.length), parValeur = remiseValeur(l.length, somme), base = Math.min(parTaille, parValeur), raisons = [];
  let ajust = -base;
  // Les raisons s'affichent telles quelles ; **…** = les mots importants, mis en gras par l'appli.
  raisons.push(`Lot de ${l.length} : **−${Math.round(base * 100)} %**, l'acheteur paie **un seul envoi** au lieu de ${l.length}.`);
  if (parValeur < parTaille) raisons.push(`Des articles qui valent cher : la remise reste proche des **${Math.round((l.length - 1) * PORT_MOYEN)} € de port** que l'acheteur économise, inutile de brader.`);
  if (theme && theme.complet) {
    // série complète : elle part vite auprès des collectionneurs, une petite remise suffit (mais le lot reste moins cher qu'à l'unité)
    ajust = -0.05;
    raisons.push(`${theme.nom ? "**" + theme.nom + "** : s" : "S"}érie **complète**, recherchée par les collectionneurs : la remise descend à **5 %**.`);
  } else if (theme && theme.nom && !["support", "petits prix"].includes(theme.type) && petits * 2 < l.length) {
    // (un lot « même console » ou « petits prix » n'est pas un thème de collection : il garde toute sa remise)
    ajust = Math.min(-0.05, Math.round((ajust + 0.05) * 100) / 100);
    raisons.push(`Lot à thème (**${theme.nom}**) : il attire **les collectionneurs**, la remise baisse à **${Math.round(-ajust * 100)} %**.`);
  }
  if (petits * 2 >= l.length && l.length >= 3 && !(theme && theme.complet)) raisons.push(`**${petits} article${petits > 1 ? "s" : ""}** ${petits > 1 ? "valent" : "vaut"} **moins de ${PRIX_PETIT} €** : seul${petits > 1 ? "s" : ""}, ${petits > 1 ? "ils partiraient" : "il partirait"} mal, en lot ${petits > 1 ? "ils trouvent" : "il trouve"} **preneur**.`);
  // Un lot coûte toujours moins cher que ses articles à l'unité : si l'arrondi dépasse la somme, on arrondit en dessous.
  const px = (k) => { if (!somme) return null; const x = somme * (1 + k); let v = rondLot(x); if (v >= somme) v = sousLot(x); return Math.max(PRIX_PETIT, v); };
  return {
    n: l.length, somme, ajust, remise: -ajust,
    conseille: px(ajust),
    rapide: px(ajust - 0.1),
    sansPrix: l.length - connus.length,
    petits, raisons,
    port: Math.round((l.length - 1) * PORT_MOYEN),
    theme: theme && theme.nom ? { nom: String(theme.nom).slice(0, 60), type: theme.type || "", complet: !!theme.complet } : null,
  };
}

/** Partage un montant (prix de vente, frais) entre les articles, au prorata de leur valeur, au centime près. */
export function repartir(total, articles) {
  const l = Array.isArray(articles) ? articles : [];
  if (total == null || !l.length) return l.map(() => null);
  const c = Math.round(total * 100), vals = l.map(valeurArticle), connus = vals.filter((v) => v != null && v > 0);
  const moy = connus.length ? connus.reduce((a, v) => a + v, 0) / connus.length : 1;
  const poids = vals.map((v) => (v != null && v > 0 ? v : moy)), tot = poids.reduce((a, v) => a + v, 0);
  const parts = poids.map((p) => Math.floor((c * p) / tot));
  let reste = c - parts.reduce((a, v) => a + v, 0);
  // les centimes restants vont aux articles qui pèsent le plus
  const ordre = poids.map((p, i) => i).sort((a, b) => poids[b] - poids[a]);
  for (let k = 0; reste > 0; k = (k + 1) % ordre.length, reste--) parts[ordre[k]]++;
  return parts.map((x) => x / 100);
}

const NOMS = { jeux: ["jeu", "jeux"], consoles: ["console", "consoles"], accessoires: ["accessoire", "accessoires"], cartes: ["carte Pokémon", "cartes Pokémon"], films: ["film", "films"], autres: ["objet", "objets"] };
const ORDRE_ETAT = ["neuf", "tres_bon", "bon", "correct", "pieces"];
const FORMAT_COURT = { "Blu-Ray 4K UHD": "4K UHD", "Blu-Ray 4K UHD + Blu-Ray": "4K UHD" };
const et = (l) => (l.length < 2 ? l.join("") : l.slice(0, -1).join(", ") + " et " + l[l.length - 1]);

/** Ce que le lot a en commun : catégorie la plus présente, support commun, état le moins bon (on reste honnête). */
export function resumeLot(articles) {
  const l = articles.filter(Boolean), par = {};
  for (const o of l) par[o.categorie || "jeux"] = (par[o.categorie || "jeux"] || 0) + 1;
  const cats = Object.keys(par).sort((a, b) => par[b] - par[a] || Object.keys(NOMS).indexOf(a) - Object.keys(NOMS).indexOf(b));
  const supp = (o) => (o.categorie === "films" ? FORMAT_COURT[o.plateforme] || o.plateforme || "" : o.categorie === "cartes" ? "" : o.plateforme || "").trim();
  const s0 = supp(l[0] || {}), commun = s0 && l.every((o) => supp(o).toLowerCase() === s0.toLowerCase()) ? s0 : "";
  const etats = l.map((o) => ORDRE_ETAT.indexOf(o.etat)).filter((i) => i >= 0);
  return { categorie: cats[0] || "autres", par, cats, plateforme: commun, etat: etats.length ? ORDRE_ETAT[Math.max(...etats)] : "" };
}

/* ===== Titre accrocheur : les articles rares ou recherchés d'abord =====
   Sur Le Bon Coin, on cherche un jeu par son nom : un titre qui cite Conker's Bad Fur Day et Paper Mario se trouve,
   « Lot de 11 jeux » non. Les vedettes sont les articles marqués rares (champ « rarete ») et ceux qui valent nettement
   plus que les autres. Un accessoire recherché (Expansion Pak, Transfer Pak…) est cité à part, après « + ». */
const COURT = { "Nintendo 64": "N64", "PlayStation": "PS1", "PlayStation 1": "PS1", "PlayStation 2": "PS2", "PlayStation 3": "PS3", "PlayStation 4": "PS4", "PlayStation 5": "PS5", "Game Boy Advance": "GBA" };
const TITRE_MAX = 100, VEDETTE_MIN = 20;
/** Rareté d'un jeu ou d'un accessoire : 2 très rare, 1 rare ou recherché, 0 sinon (les cartes ont leur propre rareté). */
export function rangRarete(o) {
  if (!o || o.categorie === "cartes") return 0;
  const r = String(o.rarete || "").toLowerCase();
  return /tr[eè]s rare|ultra|extr[eê]mement|introuvable/.test(r) ? 2 : /rare|recherch|culte|collector/.test(r) ? 1 : 0;
}
/** Nom court pour un titre : « The Legend of Zelda: Majora's Mask » → « Majora's Mask », « Kirby 64: The Crystal Shards » → « Kirby 64 ». */
export function nomCourt(t) {
  let n = String(t || "").replace(/\s+/g, " ").trim().replace(/^the legend of zelda\s*[:-]\s*/i, "").replace(/^the legend of /i, "");
  if (/^conker'?s bad fur day$/i.test(n)) return "Conker";
  const i = n.indexOf(":");
  if (i > 0) n = n.length > 24 && i >= 5 ? n.slice(0, i) : n.slice(0, i) + n.slice(i + 1);
  return n.replace(/\s+/g, " ").trim();
}
/** Les vedettes du lot, de la plus rare à la moins chère : rareté d'abord, puis valeur. */
export function vedettesLot(articles) {
  const l = articles.filter((o) => o && o.categorie !== "consoles"), vals = l.map(valeurArticle).filter((v) => v != null && v > 0).sort((a, b) => a - b);
  // plus cher que l'article médian du lot (et 20 € au moins) ; un accessoire de 20 € et plus est déjà recherché
  const med = vals.length ? vals[Math.floor(vals.length / 2)] : 0, seuil = Math.max(VEDETTE_MIN, med);
  return l.filter((o) => rangRarete(o) > 0 || (o.categorie === "accessoires" ? (valeurArticle(o) ?? 0) >= VEDETTE_MIN : (valeurArticle(o) ?? 0) > seuil))
    .sort((a, b) => rangRarete(b) - rangRarete(a) || (valeurArticle(b) ?? 0) - (valeurArticle(a) ?? 0));
}

/** Titre du lot : « Lot de 3 jeux Nintendo 64 », « Lot de 5 films Blu-Ray », « Lot Nintendo 64 : 1 console et 4 jeux ».
    Avec des vedettes : « Lot 11 jeux N64 : Conker's Bad Fur Day, Paper Mario, Banjo-Tooie + Expansion Pak ».
    Jamais « Lot N64 » seul pour des jeux : on croirait la console dedans. */
export function titreLot(articles, theme = null) {
  const r = resumeLot(articles), n = articles.filter(Boolean).length;
  const v = n >= 3 ? vedettesLot(articles) : [];
  if (v.length) {
    const acc = v.filter((o) => o.categorie === "accessoires"), jeux = v.filter((o) => o.categorie !== "accessoires");
    const par = { ...r.par }; for (const o of acc) par.accessoires--;
    const parts = r.cats.filter((c) => par[c] > 0).map((c) => `${par[c]} ${NOMS[c] ? NOMS[c][par[c] > 1 ? 1 : 0] : "objets"}`);
    const plat = r.plateforme ? " " + (COURT[r.plateforme] || r.plateforme) : "";
    // plusieurs vedettes : c'est le lot qui a des raretés, pas un seul de ses articles
    const tete = `Lot ${theme && theme.nom && !["petits prix", "support"].includes(theme.type) ? theme.nom + (theme.complet ? " (série complète)" : "") + " " : ""}${et(parts)}${plat}${v.length >= 2 ? " avec raretés" : ""}`;
    const plus = acc.length ? " + " + et(acc.map((o) => nomCourt(o.titre))) : "";
    // autant de vedettes que le titre en tient (100 caractères sur Le Bon Coin), les plus rares d'abord
    for (let k = jeux.length; k >= 0; k--) {
      const t = `${tete} : ${jeux.slice(0, k).map((o) => nomCourt(o.titre)).join(", ")}${plus}`.replace(" : + ", " + ");
      if (t.length <= TITRE_MAX && (k || plus)) return t;
    }
  }
  const part = (c) => `${r.par[c]} ${NOMS[c] ? NOMS[c][r.par[c] > 1 ? 1 : 0] : "objets"}`;
  // Lot à thème : le thème d'abord, c'est lui qu'on cherche sur Le Bon Coin (« Lot Banjo », « Lot Rareware »).
  if (theme && theme.nom && !["petits prix", "support"].includes(theme.type)) return `Lot ${theme.nom}${theme.complet ? " (série complète)" : ""} : ${et(r.cats.map(part))}${r.plateforme ? " " + r.plateforme : ""}`.slice(0, 100);
  // « Lot Nintendo 64 : … » seulement avec une console dedans ; sinon « Lot 11 jeux et 1 accessoire Nintendo 64 »
  const t = r.cats.length === 1 ? `Lot de ${part(r.cats[0])}${r.plateforme ? " " + r.plateforme : ""}` : r.par.consoles ? `Lot${r.plateforme ? " " + r.plateforme : ""} : ${et(r.cats.map(part))}` : `Lot ${et(r.cats.map(part))}${r.plateforme ? " " + r.plateforme : ""}`;
  return (n ? t : "Lot").slice(0, 100);
}

const ETAT_TXT = { neuf: "neuf", tres_bon: "très bon état", bon: "bon état", correct: "état correct", pieces: "pour pièces" };
const CONT_TXT = { seul: "loose", boite: "en boîte sans notice", complet: "complet en boîte", boite_vide: "boîte seule" };
const eur = (x) => (Number.isInteger(x) ? String(x) : x.toFixed(2).replace(".", ",")) + " €";

/** Une ligne par article dans la description : « Super Mario 64 (Nintendo 64), complet en boîte, très bon état ». */
export function ligneArticle(o, commun = "") {
  const film = o.categorie === "films", carte = o.categorie === "cartes";
  const supp = film ? FORMAT_COURT[o.plateforme] || o.plateforme : carte ? [o.numero, o.plateforme].filter(Boolean).join(", ") : o.plateforme;
  const nom = o.titre + (supp && supp.toLowerCase() !== String(commun).toLowerCase() ? ` (${supp})` : "");
  const det = [film && o.edition ? o.edition.split(/\s*,\s*/)[0] : "", carte ? o.gradation : "", !film && !carte ? CONT_TXT[o.contenu] : "", ETAT_TXT[o.etat]].filter(Boolean);
  return nom + (det.length ? ", " + det.join(", ") : "");
}

/* ===== Prix à l'unité dans l'annonce du lot =====
   Chaque ligne d'article se termine par son prix à l'unité : « - Banjo-Kazooie (Nintendo 64), loose, bon état : 20 € ».
   C'est le prix demandé de l'article (sinon le prix conseillé de sa cote), celui que l'acheteur paierait à l'unité :
   il voit d'un coup d'œil ce que vaut chaque article et ce que le lot lui fait gagner. */
/** Prix à l'unité d'un article, ou null s'il n'en a pas. */
export const prixUnitaire = (o) => { const v = valeurArticle(o); return v != null && v > 0 ? Math.round(v * 100) / 100 : null; };
const RE_PRIX_LIGNE = /\s*(?::|—|–|-)\s*\d+(?:[,.]\d{1,2})?\s*€\s*$/;
/** Ligne d'article sans son prix à l'unité (pour comparer deux annonces sans tenir compte des prix). */
export const sansPrixLigne = (ligne) => String(ligne || "").replace(RE_PRIX_LIGNE, "");
const cleTitre = (t) => norm(t).replace(/[^a-z0-9]+/g, " ").trim();
/** Met le prix à l'unité au bout de chaque ligne « - … » de l'annonce : ajouté, corrigé s'il a changé, retiré si
    l'article n'a plus de prix. Chaque ligne est rattachée à l'article dont le nom y figure (le plus long l'emporte :
    « Mario Kart 64 » plutôt que « Mario Kart »), un article par ligne. Une ligne sans article reconnu reste telle quelle. */
export function majPrixUnitaires(texte, articles) {
  const t = String(texte || ""), l = (Array.isArray(articles) ? articles : []).filter(Boolean);
  if (!t || !l.length) return t;
  const restants = l.map((o) => ({ o, cles: [...new Set([cleTitre(o.titre), cleTitre(nomCourt(o.titre))])].filter((k) => k.length >= 3) }));
  return t.split("\n").map((ligne) => {
    const m = /^(\s*[-•*]\s+)(.*)$/.exec(ligne);
    if (!m || !restants.length) return ligne;
    const corps = sansPrixLigne(m[2]).trimEnd(), k = " " + cleTitre(corps) + " ";
    let i = -1, lg = 0;
    restants.forEach((r, j) => { for (const c of r.cles) if (c.length > lg && k.includes(" " + c + " ")) { i = j; lg = c.length; } });
    if (i < 0) return ligne;
    const p = prixUnitaire(restants.splice(i, 1)[0].o);
    return m[1] + corps + (p != null ? " : " + eur(p) : "");
  }).join("\n");
}

/** La phrase « Vendus séparément, ils valent environ S : le lot est à P. » suit la cote et le prix actuels du lot
    (le prix change après l'écriture de l'annonce). Lot plus cher que ses articles : la phrase disparaît. */
const PHRASE_PRIX = /Vendus séparément, ils valent environ [^\n]*? : le lot est à [^\n]*?€\./;
export function majPhrasePrix(texte, somme, prixLot) {
  const t = String(texte || "");
  if (!PHRASE_PRIX.test(t)) return t;
  const ph = somme && prixLot && prixLot < somme ? `Vendus séparément, ils valent environ ${eur(Math.round(somme))} : le lot est à ${eur(prixLot)}.` : "";
  return t.replace(PHRASE_PRIX, ph).replace(/\n{3,}/g, "\n\n").trim();
}

/** Article seul : le prix cité dans l'annonce (« 20 € », « 20€ », « 20,00 € ») suit le prix demandé quand il change.
    Seul l'ancien prix exact est remplacé : les autres montants du texte ne bougent pas. Même règle dans l'app Mac
    (Article.avecPrixCite) et sur le site (prixCite). */
export function majPrixCite(texte, ancien, nouveau) {
  const t = String(texte || ""), a = num(ancien), n = num(nouveau);
  if (!t || a == null || n == null || a === n || a <= 0 || n <= 0) return t;
  const chiffres = (x) => (Number.isInteger(x) ? String(x) : x.toFixed(2).replace(".", ","));
  const motif = Number.isInteger(a) ? `${a}(?:[,.]00?)?` : `${Math.trunc(a)}[,.]${chiffres(a).split(",")[1].replace(/0$/, "")}0?`;
  return t.replace(new RegExp(`(^|[^\\d,.])${motif}(?=\\s?€)`, "g"), (m, avant) => avant + chiffres(n));
}

/** Annonce du lot sans l'IA : liste des articles, valeur à l'unité, un seul envoi. Sert aussi de secours à l'IA. */
/** « Les raretés du lot : Paper Mario, Conker's Bad Fur Day et Banjo-Tooie, avec l'Expansion Pak. » (2 vedettes au moins) */
function raretes(l) {
  const v = l.length >= 3 ? vedettesLot(l) : [];
  if (v.length < 2) return "";
  const jeux = v.filter((o) => o.categorie !== "accessoires").map((o) => o.titre), acc = v.filter((o) => o.categorie === "accessoires").map((o) => o.titre);
  return `Les raretés du lot : ${et(jeux.length ? jeux : acc)}${jeux.length && acc.length ? `, avec ${acc.length > 1 ? "les accessoires" : "l'accessoire"} ${et(acc)}` : ""}.`;
}
export function annonceLotSimple(articles, prixLot, theme = null) {
  const l = articles.filter(Boolean), r = resumeLot(l), c = coteLot(l);
  const titre = titreLot(l, theme);
  const retro = l.every((o) => ["jeux", "consoles", "accessoires"].includes(o.categorie || "jeux"));
  const desc = [
    `${titre}${l.length <= 40 ? " :" : "."}`,
    ...l.slice(0, 40).map((o) => { const p = prixUnitaire(o); return "- " + ligneArticle(o, r.plateforme) + (p != null ? " : " + eur(p) : ""); }),
    "",
    raretes(l),
    theme && theme.complet ? `La série complète${r.plateforme ? " sur " + r.plateforme : ""}, réunie dans un seul lot.` : "",
    retro && l.every((o) => (o.origine || "origine") === "origine") ? "Tout est d'origine, testé et fonctionnel." : "",
    c.somme && prixLot && prixLot < c.somme ? `Vendus séparément, ils valent environ ${eur(Math.round(c.somme))} : le lot est à ${eur(prixLot)}.` : "",
    "Remise en main propre ou envoi soigné, en un seul colis.",
  ].filter((x, i, a) => x !== "" || (i > 0 && a[i - 1] !== ""));
  return { titre, description: desc.join("\n").replace(/\n{3,}/g, "\n\n").trim() };
}

/* ===== Lots proposés par thème =====
   Sans l'IA : mots en commun dans les titres (Zelda, Banjo, Star Wars…), quelques studios et lignées connus
   (Rareware, GoldenEye et Perfect Dark…), puis les petits prix d'une même catégorie. L'IA, elle, connaît
   toutes les licences, séries, studios et héritiers spirituels (voir ia.suggererLots). */
const VIDES = new Set("the of and for les des une aux avec dans pour sur edition édition collector collection version deluxe ultimate remastered definitive complete game games jeu jeux pack super new nouvelle plus edition hd remaster limited limitée steelbook coffret world adventure adventures".split(" "));
const norm = (t) => String(t || "").toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "");
// Studios et lignées : nom du thème, type, motifs des titres. Une liste courte et sûre ; l'IA complète.
export const THEMES_CONNUS = [
  { nom: "Rareware", type: "studio", re: /banjo|conker|goldeneye|golden eye|perfect dark|donkey kong (country|64)|diddy kong|jet force gemini|blast corps|killer instinct|battletoads|viva pinata|kameo|grabbed by the ghoulies|star fox adventures|r\.?c\.? pro-?am|snake rattle/ },
  { nom: "GoldenEye et Perfect Dark", type: "lignée", re: /goldeneye|golden eye|perfect dark/ },
  { nom: "Naughty Dog", type: "studio", re: /crash bandicoot|crash team racing|jak (and|&|et) daxter|jak (ii|2|3|x)|uncharted|the last of us/ },
  { nom: "Insomniac Games", type: "studio", re: /spyro|ratchet|resistance|sunset overdrive/ },
  { nom: "Star Wars", type: "licence", re: /star wars|lego star wars|rogue squadron|shadows of the empire|knights of the old republic|jedi|battlefront|clone wars/ },
  { nom: "Marvel", type: "univers", re: /marvel|spider-?man|x-?men|avengers|iron man|wolverine|hulk|captain america|guardians of the galaxy|deadpool|fantastic four|venom/ },
  { nom: "Disney", type: "univers", re: /disney|pixar|kingdom hearts|toy story|mickey|donald|aladdin|le roi lion|the lion king|epic mickey|monstres et cie|ratatouille|cars\b|frozen|la reine des neiges/ },
];
const mots = (t) => [...new Set(norm(t).split(/[^a-z0-9]+/).filter((w) => w.length >= 4 && !/^\d+$/.test(w) && !VIDES.has(w)))];
/* Clés de série d'un titre : ses mots distinctifs, et chaque paire de mots qui se suivent (« star wars », « final fantasy »). */
function clesSerie(t) {
  const w = norm(t).split(/[^a-z0-9]+/).filter((x) => x && !["the", "of", "and", "le", "la", "les", "de", "du", "des", "a"].includes(x));
  const cles = new Set(w.filter((x) => x.length >= 4 && !/^\d+$/.test(x) && !VIDES.has(x) && !COMMUNS.has(x)));
  for (let i = 0; i + 1 < w.length; i++) if (w[i].length >= 3 && w[i + 1].length >= 3 && !/^\d+$/.test(w[i]) && !/^\d+$/.test(w[i + 1]) && !VIDES.has(w[i]) && !VIDES.has(w[i + 1])) cles.add(w[i] + " " + w[i + 1]);
  return [...cles];
}
/* Mots trop courants dans les titres pour faire une série à eux seuls : « Lylat Wars » n'est pas un Star Wars,
   « Dark Souls » n'est pas un Perfect Dark. Ils ne comptent qu'accolés à un autre mot (« Star Wars », « Final Fantasy »). */
const COMMUNS = new Set(("wars war star stars quest racing racer racers rally party kart tour legend legends legendary heroes hero story stories battle battles fighter fighters fighting " +
  "soccer football tennis golf sports sport olympic olympics island islands kingdom kingdoms land lands chronicles saga mission missions force forces strike championship " +
  "cup league master masters dark light evil final fantasy grand theft auto metal gear street streets need speed call duty monster monsters hunter hunters house dead silent hill " +
  "tomb raider ninja ninjas turtles dragon dragons ball age empire empires city night knight knights blood black white green gold golden silver crystal ruby sapphire emerald " +
  "kids junior baby little mega ultra hyper extreme turbo rush jump dance live man army space galaxy planet time zone world worlds ghost ghosts zero resident king kings " +
  "queen prince princess lord lords mega shadow shadows dream dreams magic power powers rock road crazy wild fire water earth wind storm thunder iron steel attack " +
  "revenge return returns rise rising fall origins origin collection trilogy anniversary").split(" "));
/** Un nom de thème fait d'un seul mot courant (« Wars », « Star ») : ce n'est pas une vraie série. */
export const themeDouteux = (nom) => { const w = norm(nom).trim().split(/[^a-z0-9]+/).filter(Boolean); return w.length === 1 && COMMUNS.has(w[0]); };
const cap = (w) => w.charAt(0).toUpperCase() + w.slice(1);

/** Lots proposés à partir des articles à vendre. Renvoie au plus `max` idées, sans celles dont les articles
    forment déjà un lot (`exclure` : ensemble des listes d'identifiants triées et jointes par des virgules). */
export function suggestionsLocales(articles, max = 6, exclure = null) {
  const l = articles.filter(Boolean), out = [], vus = new Set(exclure || []);
  const ajouter = (nom, type, ids, raison) => {
    const k = [...ids].sort().join(",");
    if (ids.length < MIN_LOT || vus.has(k)) return;
    vus.add(k); out.push({ theme: nom, type, articles: ids.slice(0, MAX_LOT), complet: false, raison });
  };
  // 1. Séries : un mot rare en commun dans les titres (Zelda, Banjo, Mario Kart…). Les mots qui donnent le même groupe sont réunis (« Star Wars »). En premier : à composition égale, la série est plus parlante que le studio.
  const par = new Map();
  for (const o of l) for (const w of clesSerie(o.titre)) { if (!par.has(w)) par.set(w, []); par.get(w).push(o); }
  const groupes = new Map();
  for (const [w, g] of par) {
    if (g.length < MIN_LOT || g.length > Math.max(3, l.length * 0.6)) continue;   // un mot partout n'est pas un thème
    const k = g.map((o) => o.id).sort().join(",");
    if (!groupes.has(k)) groupes.set(k, { mots: [], g });
    groupes.get(k).mots.push(w);
  }
  for (const { mots: ws, g } of [...groupes.values()].sort((a, b) => b.g.length - a.g.length)) {
    // le nom : la paire de mots si elle existe (« Star Wars »), sinon les mots dans l'ordre du titre
    const t0 = norm(g[0].titre), paire = ws.filter((w) => w.includes(" ")).sort((a, b) => t0.indexOf(a) - t0.indexOf(b))[0];
    const nom = paire ? paire.split(" ").map(cap).join(" ") : ws.sort((a, b) => t0.indexOf(a) - t0.indexOf(b)).slice(0, 3).map(cap).join(" ");
    ajouter(nom, "série", g.map((o) => o.id), `${g.length} ${nom} : une série se vend mieux réunie.`);
  }
  // 2. Studios, licences et lignées connus
  for (const t of THEMES_CONNUS) {
    const ids = l.filter((o) => t.re.test(norm(o.titre))).map((o) => o.id);
    ajouter(t.nom, t.type, ids, t.type === "studio" ? `Des jeux du studio ${t.nom} : les fans les cherchent ensemble.` : t.type === "lignée" ? "La même lignée de jeux : qui aime l'un veut l'autre." : `L'univers ${t.nom} réuni dans une seule annonce.`);
  }
  // 3. Petits prix d'une même catégorie (moins de 5 € : seuls, ils partent mal)
  const NOM_CAT = { jeux: "jeux", consoles: "consoles", accessoires: "accessoires", cartes: "cartes Pokémon", films: "films", autres: "objets" };
  for (const c of Object.keys(NOM_CAT)) {
    const g = l.filter((o) => (o.categorie || "jeux") === c && valeurArticle(o) != null && valeurArticle(o) < PRIX_PETIT);
    ajouter(`Les ${NOM_CAT[c]} à petit prix`, "petits prix", g.map((o) => o.id), `Moins de ${PRIX_PETIT} € pièce : seuls, ils coûtent presque autant en port qu'ils ne rapportent.`);
  }
  // 4. Un même support (au moins 3 jeux)
  const supp = new Map();
  for (const o of l) { const s = (o.categorie === "cartes" ? "" : o.plateforme || "").trim(); if (s && o.categorie !== "consoles") { const k = s.toLowerCase(); if (!supp.has(k)) supp.set(k, { s, g: [] }); supp.get(k).g.push(o); } }
  for (const { s, g } of [...supp.values()].sort((a, b) => b.g.length - a.g.length)) if (g.length >= 3) ajouter(`${g[0].categorie === "films" ? "Films" : "Jeux"} ${s}`, "support", g.map((o) => o.id), `${g.length} articles ${s} : un lot pour qui vient d'acheter la console.`);
  return out.slice(0, max);
}
