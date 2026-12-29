// App Mac : elle embarque les scripts de l'extension et remplace background.js par Swift (mac/Sources/Actions.swift).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const lire = (p) => readFileSync(new URL("../" + p, import.meta.url), "utf8");

test("chaque action de background.js est reprise par l'app Mac", () => {
  const fond = lire("extension/background.js");
  const bloc = fond.slice(fond.indexOf("var ACTIONS = {"), fond.indexOf("RR.runtime.onMessage.addListener"));
  const actions = [...bloc.matchAll(/^  (\w+): async function/gm)].map((m) => m[1]);
  assert.ok(actions.length >= 10, "actions trouvées : " + actions.join(", "));
  const swift = lire("mac/Sources/Actions.swift");
  for (const a of actions) assert.match(swift, new RegExp(`case "${a}"`), `action « ${a} » absente de l'app Mac`);
});

test("les scripts injectés par l'app Mac restent valides (pont + extension dans un bloc)", () => {
  const e = (p) => lire("extension/" + p);
  assert.doesNotThrow(() => new Function(lire("mac/pont.js").replace("__RR_CONFIG__", "{}")));
  assert.doesNotThrow(() => new Function("if (true) {\n" + e("commun.js") + "\n" + e("lbc.js") + "\n}"));
  assert.doesNotThrow(() => new Function("if (true) {\n" + e("commun.js") + "\n" + e("appli.js") + "\n}"));
});

test("le pont fournit les API d'extension utilisées par les scripts", () => {
  const pont = lire("mac/pont.js");
  const utilisees = new Set();
  for (const f of ["commun.js", "lbc.js", "appli.js", "popup.js"])
    for (const m of lire("extension/" + f).matchAll(/RR\.(storage\.local|runtime)\.(\w+)/g)) utilisees.add(m[2]);
  for (const nom of utilisees) assert.match(pont, new RegExp(`\\b${nom}:`), `browser.*.${nom} manque dans mac/pont.js`);
});

test("vues et favoris : l'app embarque stats.js et stats-page.js, valides seuls (vue cachée, sans pont)", () => {
  const e = (p) => lire("extension/" + p);
  assert.doesNotThrow(() => new Function(e("stats.js")));
  assert.doesNotThrow(() => new Function(e("stats-page.js")));
  const c = lire("mac/construire.sh");
  for (const f of ["stats.js", "stats-page.js"]) assert.match(c, new RegExp("extension/" + f.replace(".", "\\.")), f + " absent de construire.sh");
  assert.match(lire("mac/Sources/Stats.swift"), /Extension\.texte\("stats\.js"\)/);
});

test("améliorations communes aux apps de Titelive : signature, thème, mises à jour titelive.me, tickets, macOS 27.3", () => {
  const s = (f) => lire("mac/Sources/" + f);
  // Signature en verre en bas à gauche, avec la photo de Titelive intégrée au code.
  assert.match(s("Vues.swift"), /\.titeliveSignature\(appName: "RetroRevente"/);
  assert.match(s("TiteliveSignature.swift"), /buymeacoffee\.com\/titelive/);
  assert.match(s("TiteliveAvatar.swift"), /base64 = """/);
  // Bouton de thème en un clic, avec le menu Automatique / Clair / Sombre et ⇧⌘L.
  assert.match(s("Fenetre.swift"), /ajouterMenu/);
  assert.match(s("Fenetre.swift"), /circle\.lefthalf\.filled/);
  // Mises à jour : titelive.me d'abord, et seulement une app de la même équipe Apple.
  assert.match(s("MiseAJour.swift"), /"https:\/\/titelive\.me\/retrorevente\/telecharger\/"/);
  assert.match(s("MiseAJour.swift"), /equipe\(app\) == moi/);
  assert.match(lire("mac/publier-mise-a-jour.sh"), /retrorevente\/telecharger/);
  // Signature Developer ID, runtime renforcé, notarisation et droits (Photos).
  const c = lire("mac/construire.sh"), p = lire("mac/publier-mise-a-jour.sh");
  assert.match(c, /--options runtime --timestamp --entitlements mac\/RetroRevente\.entitlements/);
  assert.match(lire("mac/RetroRevente.entitlements"), /photos-library/);
  assert.match(p, /Developer ID Application: Julien Schouller \(FGXU3MTVF3\)/);
  assert.match(p, /notarytool submit .*--keychain-profile/);
  assert.match(p, /stapler staple/);
  assert.match(p, /spctl -a -vv/);
  // Tickets sur titelive.me et explication de l'écran d'accès complet de macOS 27.3.
  assert.match(s("main.swift"), /titelive\.me\/retrorevente\/tickets\//);
  assert.match(s("Autorisations.swift"), /Allow System & App Protection Override/);
  assert.match(s("Autorisations.swift"), /clique \*\*Annuler\*\*/);
});

test("messagerie : une alerte de message ne survit pas à la lecture et n'alerte qu'une fois", () => {
  const m = lire("mac/Sources/Messagerie.swift");
  const lue = m.slice(m.indexOf("private func marquerLue("), m.indexOf("func masquer("));
  assert.match(lue, /oublierAlerte\(c\.cle\)/, "ouvrir une conversation doit retirer son alerte");
  const non = m.slice(m.indexOf("private func marquerNonLus("), m.indexOf("private func notifier("));
  assert.match(non, /oublierAlerte\(a\.cle\)/, "une conversation lue ailleurs doit retirer son alerte");
  assert.match(non, /c\.recent/, "un vieux message ne doit pas déclencher d'alerte");
  assert.match(m, /forKey: "conversationsNotifiees"/, "les messages déjà signalés sont gardés d'un lancement à l'autre");
  const signaler = m.slice(m.indexOf("private func signalerSiAcheteur("), m.indexOf("private func notifier("));
  assert.match(signaler, /dernierMoi/, "ton propre dernier message ne doit pas faire d'alerte");
  assert.match(signaler, /dernierAutoSansOffre/, "un message automatique du Bon Coin (hors offre) ne doit pas faire d'alerte");
  assert.match(non, /aSignaler\.append\(c\)/, "l'alerte passe par la vérification de l'auteur");
});

test("clavier : aucun raccourci de menu en double, et chaque commande est traitée", () => {
  const menus = lire("mac/Sources/main.swift"), vus = new Map();
  const re = /\b(?:cmd|item)\("([^"]+)", (?:#selector\(.*?\(_:\)\)|Selector\(\("\w+:"\)\)|\.\w+(?:\((?:[^()]|\([^()]*\))*\))?), ("[^"]*"|effacer|haut|bas|gauche|droite)(?:, (\[[^\]]*\]|\.\w+))?/g;
  for (const [, titre, touche, mod = ".command"] of menus.matchAll(re)) {
    if (touche === '""') continue;
    const cle = (mod.match(/\w+/g) || []).sort().join("+") + " " + touche;
    assert.ok(!vus.has(cle), `« ${titre} » et « ${vus.get(cle)} » ont le même raccourci (${cle})`);
    vus.set(cle, titre);
  }
  assert.ok(vus.size >= 90, "raccourcis trouvés : " + vus.size);
  // Une commande déclarée doit être exécutée quelque part (fenêtre, fiche ou messages).
  const modele = lire("mac/Sources/Modele.swift");
  const bloc = modele.slice(modele.indexOf("enum CommandeClavier"), modele.indexOf("final class Appli: ObservableObject"));
  const noms = [...bloc.matchAll(/^    case (.*)$/gm)].flatMap((m) => m[1].replace(/\([^)]*\)/g, "").split(",").map((x) => x.trim()));
  const fiche = lire("mac/Sources/Vues.swift"), clavier = lire("mac/Sources/Clavier.swift"), msg = lire("mac/Sources/MessagesFiche.swift");
  const executions = [fiche, clavier.slice(clavier.indexOf("func executer(")), msg].join("\n");
  for (const n of noms) assert.match(executions, new RegExp(`case [^\\n]*\\.${n}\\b`), `commande « ${n} » jamais exécutée`);
});

test("envoi confirmé par Le Bon Coin : article Envoyé, sans alerte ni bulle", () => {
  const v = lire("mac/Sources/Ventes.swift"), m = lire("mac/Sources/Messagerie.swift"), f = lire("mac/Sources/MessagesFiche.swift");
  const motif = v.slice(v.indexOf("func estEnvoi(")).match(/#"(.+?)"#/)[1];
  const envoi = (t) => new RegExp(motif, "i").test(t.normalize("NFD").replace(/\p{M}/gu, "").replace(/’/g, "'"));
  assert.ok(envoi("Nous avons bien pris en compte l'envoi de la commande. Le colis sera livré dans un délai de 3 à 5 jours ouvrés."));
  assert.ok(envoi("Nous avons bien pris en compte l’envoi de la commande."));
  assert.ok(envoi("Commande envoyée"));
  for (const t of ["Bonjour, l'envoi est possible ?", "Vous avez envoyé la commande ?", "Colis livré"]) assert.ok(!envoi(t), t);
  assert.ok(v.indexOf("if estEnvoi(texte) { return .envoye }") < v.indexOf("return .vendu }"), "l'envoi se lit avant la vente");
  assert.match(m, /Appli\.estEnvoi\(s\) \|\| Appli\.estSuivi\(s\) \|\| s\.range/, "message automatique : pas d'alerte");
  assert.match(m, /ancienLu \|\| ConversationLbc\.autoLbc\(c\.apercu\)/, "message automatique : pas de rond non lu");
  assert.match(f, /ForEach\(Array\(m\.fil\.affiches/, "absent du fil affiché");
  assert.match(f, /fermerAlertes\(\)[\s\S]*?cancelAction/, "l'alerte se ferme avec la croix ou Échap");
});

test("messages de suivi du Bon Coin : reconnus tels qu'ils arrivent dans le fil, à droite, avec titre et lien", () => {
  const v = lire("mac/Sources/Ventes.swift"), m = lire("mac/Sources/Messagerie.swift");
  const motif = v.slice(v.indexOf("func estRappelEnvoi(")).match(/#"(.+?)"#/)[1];
  const net = (t) => t.normalize("NFD").replace(/\p{M}/gu, "").replace(/’/g, "'");
  const suivi = (t) => new RegExp(motif, "i").test(net(t)) || /nous avons bien pris en compte l'envoi/i.test(net(t));
  for (const t of ["Retrouvez aussi votre QR code dans votre boite mail ou votre détail de transaction.\nTrouver un point de dépôt",
    "Avez-vous envoyé le colis ?\nIl vous reste encore 24 heures pour confirmer l'envoi. Passé ce délai, l'achat sera annulé.",
    "Commande envoyée !\nNous avons bien pris en compte l'envoi de la commande. Le colis sera livré dans un délai de 3 à 5 jours ouvrés.\nSuivre mon colis"]) assert.ok(suivi(t), t);
  for (const t of ["Je vais essayer d’envoyer l’Expansion Pak à midi. Sinon, ça sera ce soir ! 🙂", "Top !", "Avez-vous envoyé le colis ?", "Commande envoyée ce matin !", "Offre reçue\nVoici l'offre de Bab : 40 €"]) assert.ok(!suivi(t), t);
  const ranger = m.slice(m.indexOf("static func ranger("), m.indexOf("struct ReponseIA"));
  assert.match(ranger, /\|\| Appli\.estSuivi\(m\.texte\) \{ m\.genre = \.auto \}/, "reconnu quel que soit le côté");
});

test("envoi suivi d'un message de l'acheteur : le fil des ventes est relu en coulisses", () => {
  const m = lire("mac/Sources/Messagerie.swift"), v = lire("mac/Sources/Ventes.swift");
  const r = m.slice(m.indexOf("private func relireVente("), m.indexOf("/// Le dernier clic gagne"));
  assert.match(r, /!c\.nonLu/, "un message non lu n'est jamais ouvert en coulisses");
  assert.match(r, /memeAcheteur\(f, c\)/, "le fil doit être celui de la conversation demandée");
  assert.match(r, /"reserve", "vendu"\] \+ \(c\.recent \? \["en_vente"\]/, "un article resté En vente est relu aussi, si l'échange est récent");
  assert.match(v, /s == \.envoye \? \["en_vente", "reserve", "vendu"\]/, "un article déjà Vendu passe en Envoyé");
});

test("conseils : règles écrites, chacune a son bouton et son action, et rien ne part tout seul", () => {
  const regles = lire("mac/Sources/ReglesConseils.swift"), vues = lire("mac/Sources/Vues.swift"), conseils = lire("mac/Sources/Conseils.swift");
  const genres = regles.match(/enum GenreConseil[^{]*\{\s*case ([^\n}]+)/)[1].split(",").map((g) => g.trim());
  assert.ok(genres.length >= 8, "genres trouvés : " + genres.join(", "));
  const suivre = vues.slice(vues.indexOf("func suivreConseil("), vues.indexOf("// MARK: Actions au clavier"));
  for (const g of genres) {
    assert.match(conseils, new RegExp(`case \\.${g}: \\(bouton`), `conseil « ${g} » sans bouton`);
    assert.match(suivre, new RegExp(`\\.${g}\\b`), `conseil « ${g} » sans action`);
  }
});

test("moins de couleurs : trois teintes, chacune a un sens", () => {
  const vues = lire("mac/Sources/Vues.swift");
  assert.match(vues, /enum Teinte[^{]*\{[\s\S]{0,200}?case orange, vert, jaune\b/);
  assert.doesNotMatch(vues, /Teinte\.rubrique/);
});

test("article retiré : se republie d'un clic, sans que son ancienne annonce le retire à nouveau", () => {
  const vues = lire("mac/Sources/Vues.swift"), liste = lire("mac/Sources/Liste.swift");
  assert.match(vues, /var publiable: Bool \{ \["en_vente", "retire"\]/);
  assert.doesNotMatch(vues, /disabled\([^)\n]*article\.statut != "en_vente"/, "un bouton de publication reste grisé pour un article retiré");
  assert.match(vues, /func mettreStatut[\s\S]{0,200}annonceMorte\(appli\) \{ article\.annonce = "" \}/);
  assert.match(liste, /a\.statut == "retire", a\.annonceMorte\(self\) \{ corps\["annonce"\] = "" \}/);
});

test("publier : toujours avec les valeurs affichées dans la fiche, enregistrées d'abord", () => {
  const vues = lire("mac/Sources/Vues.swift"), champs = lire("mac/Sources/Brocante.swift");
  // Un seul dépôt direct de la fiche, après enregistrement ; l'autre part de l'article renvoyé par le serveur.
  assert.deepEqual(vues.match(/appli\.deposer\([^)]*\)/g).sort(), ["appli.deposer(article)", "appli.deposer(r)"]);
  assert.match(vues, /func deposerArticle\(\) async \{ if await preparerPublication\(\) \{ appli\.deposer\(article\)/);
  assert.match(vues, /func preparerPublication[\s\S]{0,250}await enregistrer\(\)\s+return !aEnregistrer/);
  assert.match(vues, /func mettreSurEbay[\s\S]{0,300}preparerPublication\(\)/);
  assert.match(vues, /func enregistrer\(\) async \{\s+accorder\(\)/, "le prix cité dans le texte suit avant l'enregistrement");
  // Le prix est pris à chaque frappe : le champ du système attendait Entrée.
  assert.doesNotMatch(vues, /TextField\([^\n]*value: b/);
  assert.match(champs, /onChange\(of: texte\)[^\n]*valeur = v/);
});

test("zones de texte : à la taille de leur contenu", () => {
  for (const f of ["Vues", "MessagesFiche", "Espace", "Liste"]) assert.doesNotMatch(lire(`mac/Sources/${f}.swift`), /TextEditor\(/, `${f} : utiliser ZoneTexte`);
});

test("remettre en ligne moins cher : l'ancienne annonce a disparu avant tout nouveau dépôt, et rien ne part sans accord", () => {
  const r = lire("mac/Sources/Relance.swift"), vues = lire("mac/Sources/Vues.swift"), gestion = lire("mac/Sources/Gestion.swift"), modele = lire("mac/Sources/Modele.swift"), coulisses = lire("mac/Sources/Coulisses.swift");
  // Un seul dépôt, par le chemin commun (Appli.deposer), et seulement après une liste lue en entier depuis la suppression.
  assert.equal(r.match(/\.deposer\(/g).length, 1);
  assert.doesNotMatch(r, /deposerEnCoulisses|publierEnCoulisses/);
  assert.match(r, /l\.date > quand, !l\.ids\.contains\(r\.numero\) \{ await remettreEnLigne\(r\)/);
  assert.equal(r.match(/remettreEnLigne\(/g).length, 2, "un seul appel, plus la fonction");
  // Le nouveau prix est enregistré avant le dépôt ; le lien n'est oublié qu'une fois l'annonce disparue.
  assert.match(r, /n\.annonce = ""[^\n]*n\.prixDemande = r\.prix[\s\S]*?modele\.enregistrer\(n\)[\s\S]*?modele\.deposer\(e\)/);
  assert.equal(r.match(/\.annonce = ""/g).length, 1);
  assert.match(r, /guard let e else[\s\S]*?modele\.oublierDepot\(r\.id\)[\s\S]*?modele\.deposer\(e\)/, "oublié après l'enregistrement, avant le dépôt");
  // Annuler oublie la suite ; réessayer ne supprime pas deux fois.
  assert.match(modele, /if gestion == nil, oldValue != nil \{ relance = nil;/);
  assert.match(coulisses, /if let r = modele\.relance \{ reprendreRelance\(r, a\); return \}/);
  assert.match(gestion, /g\.action == \.supprimer, let r = modele\.relance, r\.id == g\.id \{ retraitFait\(g, r\); return \}/);
  // La suppression ne part que de la feuille de confirmation.
  assert.equal(vues.match(/relancerEnCoulisses\(/g).length, 1);
  assert.match(vues, /FeuilleRelance\([\s\S]{0,200}relancer: \{ p in Task \{ await relancer\(p\) \} \}/);
});

test("dépôt : jamais un autre article, jamais deux fois sans accord", () => {
  const s = (f) => lire("mac/Sources/" + f), c = s("Coulisses.swift");
  // Toute la protection est dans l'unique porte d'entrée du dépôt.
  const entree = c.slice(c.indexOf("func deposerEnCoulisses"), c.indexOf("private func confirmerDoublon"));
  assert.match(entree, /depotRecent\(a\)[\s\S]*confirmerDoublon/);
  assert.match(c, /"strict": true/);
  // Le dépôt est retenu avant le clic, et la page doit être remplie avec l'article de la feuille.
  const pub = c.slice(c.indexOf("func publierEnCoulisses"), c.indexOf("func verifierCoulisses"));
  assert.ok(pub.indexOf("noterDepot") > 0 && pub.indexOf("noterDepot") < pub.indexOf("callAsyncJavaScript"));
  const js = c.slice(c.indexOf("static let jsPublier"), c.indexOf("static let jsPayant"));
  assert.ok(js.indexOf('return "autre"') > 0 && js.indexOf('return "autre"') < js.indexOf("b.click()"));
  // Retirer une annonce permet de la remettre en ligne tout de suite.
  assert.match(s("Gestion.swift"), /g\.action == \.supprimer \{\s*modele\.oublierDepot/);
});

test("preuves d'envoi et rangement : jamais envoyés à l'IA qui rédige, ni mêlés aux photos de l'annonce", () => {
  const m = lire("mac/Sources/Modele.swift"), p = lire("mac/Sources/Preuves.swift");
  const rediger = m.slice(m.indexOf("func rediger("), m.indexOf("func estimerCote("));
  assert.doesNotMatch(rediger, /rangement|preuves/);
  const envoi = m.slice(m.indexOf("var envoi: [String: Any]"), m.indexOf("var publiee: Bool"));
  assert.match(envoi, /"rangement": rangement/, "le rangement est enregistré avec la fiche");
  assert.doesNotMatch(envoi, /preuves/, "les preuves ne passent que par leur propre adresse");
  assert.doesNotMatch(p, /ajouterPhoto\(|urlPhoto\(|Phototheque\./, "une preuve n'entre pas dans la galerie, et reste dans Photos");
  assert.match(lire("mac/Sources/Ventes.swift"), /texte \+= rappelRangement\(cibles\)/, "la vente rappelle où il est rangé");
});

test("relancer un acheteur : tout est proposé, rien ne part sans le clic « Envoyer »", () => {
  const r = lire("mac/Sources/RelanceAcheteurs.swift"), regles = lire("mac/Sources/ReglesAcheteurs.swift"), m = lire("mac/Sources/Messagerie.swift"), f = lire("mac/Sources/MessagesFiche.swift");
  assert.doesNotMatch(r + regles, /envoyer\(\)|appelPage|rrMessagerie/, "aucun envoi depuis les relances");
  // Le message préparé n'est posé qu'une fois la bonne conversation lue, et rien ne part pendant qu'elle s'ouvre.
  assert.match(m, /if let t = pret, !fil\.messages\.isEmpty, FilLbc\.memeAcheteur\(fil, c\)[^\n]*brouillon = t/);
  assert.match(m, /func envoyer\(\) async \{[\s\S]{0,400}?!filCharge/);
  assert.match(f, /peutEnvoyer: Bool \{[^\n]*!m\.filCharge/);
  // Ni l'acheteur qui s'est désisté, ni un compte bloqué, ni un profil que la règle décline.
  assert.match(r, /relances\.acheteurs\[a\.id\] != messagerie\.cleStable\(c\)/);
  assert.match(r, /niveau == nil/);
});

test("vacances : une vraie pause, seulement les annonces de l'app, jamais un retrait ni un dépôt", () => {
  const v = lire("mac/Sources/Vacances.swift"), verif = lire("mac/Sources/Verif.swift"), conseils = lire("mac/Sources/Conseils.swift"), modele = lire("mac/Sources/Modele.swift");
  assert.doesNotMatch(v, /supprimerEnCoulisses|deposer|changerStatut|enregistrer\(/);
  // L'annonce est retenue dès le clic, et un article qui n'est plus en vente n'est pas réactivé.
  assert.match(v, /if action == \.pause \{ etat\?\.enPause\[id\] = /);
  assert.match(v, /a\.statut != "en_vente" \{ laissees\.append/);
  // Une annonce en pause n'est pas une annonce disparue.
  assert.match(verif, /func annonceMorte[^\n]*!appli\.enPause\(self\)/);
  assert.match(modele, /func annonceSupprimee[\s\S]{0,300}!enPause\(a\)/);
  // Les jours de vacances ne comptent pas, et il n'y a pas de conseil de prix pendant l'absence.
  assert.match(conseils, /f\.jours = joursEnVente/);
  assert.match(conseils, /f\.joursDepuisPrix = [^\n]*joursEnVente/);
  assert.match(conseils, /!vacances\.absent \|\| \$0\.genre == \.envoyer/);
});

test("grilles : chaque rangée remplit la largeur, aucune rangée centrée", () => {
  const e = lire("mac/Sources/Explorer.swift"), l = lire("mac/Sources/Liste.swift");
  assert.match(e, /func parRangee[\s\S]{0,250}n \/ r \+ \(\$0 < n % r \? 1 : 0\)/);
  assert.match(e, /Equilibre\.parRangee\(l\.count, colonnes\)/);
  assert.match(l, /func noterRangees[\s\S]{0,120}Rangee\.decouper\(l, colonnes\)/, "les flèches du clavier suivent les rangées affichées");
});

test("grilles : pas de carte seule sous les autres, rangées de l'accueil oubliées en partant, traits violets", () => {
  const e = lire("mac/Sources/Explorer.swift"), c = lire("mac/Sources/Clavier.swift");
  assert.match(e, /func seule\(/);
  assert.match(e, /func noter[\s\S]{0,120}appli\.rubrique == "@accueil"/, "l'accueil qui s'efface ne remplace pas les rangées affichées");
  assert.match(c, /m\.colonnes/, "haut et bas suivent aussi un petit groupe calé à gauche");
  for (const f of ["Vues", "MessagesFiche"]) assert.doesNotMatch(lire(`mac/Sources/${f}.swift`), /Divider\(\)(?!\.overlay\(Color\.rrTrait\))/, "jamais de trait gris");
});
