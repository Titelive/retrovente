// RetroRevente pour Mac : l'appli RetroRevente et Le Bon Coin dans une seule fenêtre, avec ce que faisait l'extension
// (remplissage du dépôt, réponses IA aux acheteurs, sons, confettis, synchro des prix et liens), sans Safari ni extension.
import AppKit
import UserNotifications

@MainActor
final class Delegue: NSObject, NSApplicationDelegate, NSMenuItemValidation, UNUserNotificationCenterDelegate {
    var fenetre: Fenetre!

    func applicationDidFinishLaunching(_ n: Notification) {
        fenetre = Fenetre()
        NSApp.mainMenu = Menus.principal(cible: fenetre)
        UNUserNotificationCenter.current().delegate = self
        fenetre.clavier.demarrer()
        fenetre.montrerFenetre()
        MiseAJour.shared.demarrer()
        // macOS 27.3 : une fois, l'explication « Autoriser sans tout ouvrir » (cliquer Annuler sur l'écran d'accès complet).
        Autorisations.montrerUneFoisSiBesoin()
    }
    // Mise à jour téléchargée mais pas encore installée (« Plus tard ») : elle s'installe à la fermeture.
    func applicationWillTerminate(_ n: Notification) { MiseAJour.shared.installer(relancer: false) }
    @objc func chercherMiseAJour(_ s: Any?) { Task { await MiseAJour.shared.verifier(manuel: true) } }
    @objc func basculerRechercheAuto(_ s: Any?) { MiseAJour.shared.rechercheAuto.toggle() }
    @objc func basculerInstallationAuto(_ s: Any?) { MiseAJour.shared.installationAuto.toggle() }
    /// Tickets publics (bugs, idées, questions) sur titelive.me, comme pour les autres apps de Titelive.
    @objc func ouvrirTickets(_ s: Any?) { NSWorkspace.shared.open(URL(string: "https://titelive.me/retrorevente/tickets/")!) }
    @objc func ouvrirSiteRetroRevente(_ s: Any?) { NSWorkspace.shared.open(URL(string: "https://retrorevente.fr")!) }
    @objc func ouvrirTitelive(_ s: Any?) { NSWorkspace.shared.open(URL(string: "https://titelive.me")!) }
    @objc func montrerAutorisations(_ s: Any?) { Autorisations.montrer() }

    // Coches des réglages de mise à jour dans le menu RetroRevente.
    @objc func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(basculerRechercheAuto(_:))?: i.state = MiseAJour.shared.rechercheAuto ? .on : .off
        case #selector(basculerInstallationAuto(_:))?:
            i.state = MiseAJour.shared.installationAuto ? .on : .off
            return MiseAJour.shared.rechercheAuto
        default: break
        }
        return true
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { fenetre.montrerFenetre(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }

    // Clic sur une notification : retour dans l'app.
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler fini: @escaping () -> Void) {
        let info = r.notification.request.content.userInfo
        let cle = info["conversation"] as? String, article = (info["article"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.fenetre.montrerFenetre()
                // Nouveau message ou nouvelle offre : la fiche de l'article s'ouvre sur la conversation.
                if cle != nil { self.fenetre.modele.ouvrirConversation(cle, article: article) }
            }
            fini()
        }
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler fini: @escaping (UNNotificationPresentationOptions) -> Void) {
        fini([.banner, .list])
    }

    @objc func aPropos(_ s: Any?) {
        let verif = MiseAJour.shared.derniereVerification.map { "Dernière recherche de mise à jour : " + $0.formatted(date: .abbreviated, time: .shortened) + "." } ?? ""
        let credits = NSAttributedString(string: "L'appli RetroRevente et Le Bon Coin réunis.\nExtension intégrée : version \(Extension.version).\n\(verif)\nCréé par Titelive · titelive.me",
                                         attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate(ignoringOtherApps: true)
    }
}

@MainActor
enum Menus {
    static func principal(cible f: Fenetre) -> NSMenu {
        let barre = NSMenu()
        func menu(_ titre: String, _ items: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: titre); items.forEach(m.addItem)
            let i = NSMenuItem(title: titre, action: nil, keyEquivalent: ""); i.submenu = m; barre.addItem(i)
            return m
        }
        func item(_ titre: String, _ action: Selector?, _ touche: String = "", _ mod: NSEvent.ModifierFlags = .command, _ cible: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: titre, action: action, keyEquivalent: touche)
            i.keyEquivalentModifierMask = mod; i.target = cible
            return i
        }
        let sep = { NSMenuItem.separator() }
        /// Une action d'un écran (CommandeClavier) : grisée toute seule quand elle n'a pas de sens.
        func cmd(_ titre: String, _ c: CommandeClavier, _ touche: String = "", _ mod: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = item(titre, #selector(Fenetre.commander(_:)), touche, mod, f)
            i.representedObject = c
            return i
        }
        func sous(_ titre: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let i = NSMenuItem(title: titre, action: nil, keyEquivalent: ""), m = NSMenu(title: titre)
            items.forEach(m.addItem); i.submenu = m
            return i
        }
        let effacer = "\u{8}", haut = Clavier.fleche(NSUpArrowFunctionKey), bas = Clavier.fleche(NSDownArrowFunctionKey)
        let gauche = Clavier.fleche(NSLeftArrowFunctionKey), droite = Clavier.fleche(NSRightArrowFunctionKey)
        _ = menu("RetroRevente", [
            item("À propos de RetroRevente", #selector(Delegue.aPropos(_:)), "", [], NSApp.delegate as AnyObject),
            item("Rechercher les mises à jour…", #selector(Delegue.chercherMiseAJour(_:)), "", [], NSApp.delegate as AnyObject),
            item("Rechercher automatiquement les mises à jour", #selector(Delegue.basculerRechercheAuto(_:)), "", [], NSApp.delegate as AnyObject),
            item("Installer automatiquement les mises à jour", #selector(Delegue.basculerInstallationAuto(_:)), "", [], NSApp.delegate as AnyObject), sep(),
            cmd("Réglages et compte…", .rubrique("@compte"), ","),
            cmd("Vacances : mettre mes annonces en pause…", .vacances, "v", [.command, .control]), sep(),
            item("Masquer RetroRevente", #selector(NSApplication.hide(_:)), "h"),
            item("Masquer les autres", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Tout afficher", #selector(NSApplication.unhideAllApplications(_:))), sep(),
            item("Quitter RetroRevente", #selector(NSApplication.terminate(_:)), "q"),
        ])
        _ = menu("Fichier", [
            item("Nouvel article", #selector(Fenetre.nouvelArticle(_:)), "n", .command, f),
            item("Nouvel article à la main", #selector(Fenetre.nouvelArticleMain(_:)), "n", [.command, .shift], f),
            item("Ajouter un film", #selector(Fenetre.nouveauFilm(_:)), "n", [.command, .option], f),
            item("Ajouter des cartes Pokémon", #selector(Fenetre.nouvellesCartes(_:)), "n", [.command, .option, .shift], f), sep(),
            item("Je l'achète ou pas ?", #selector(Fenetre.nouvelAchat(_:)), "j", .command, f), sep(),
            cmd("Composer un lot", .composerLot, "l"),
            cmd("Chercher des idées de lots avec l'IA", .ideesIA, "l", [.command, .control]),
            item("Déposer une annonce…", #selector(Fenetre.allerDeposer(_:)), "d", .command, f), sep(),
            item("Enregistrer la fiche", #selector(Fenetre.enregistrerFiche(_:)), "\r", .command, f), sep(),
            item("Ouvrir RetroRevente sur le site", #selector(Fenetre.siteWeb(_:)), "", .command, f),
            item("Fermer la fenêtre", #selector(NSWindow.performClose(_:)), "w"),
        ])
        _ = menu("Édition", [
            item("Annuler", Selector(("undo:")), "z"), item("Rétablir", Selector(("redo:")), "z", [.command, .shift]), sep(),
            item("Couper", #selector(NSText.cut(_:)), "x"), item("Copier", #selector(NSText.copy(_:)), "c"),
            item("Coller", #selector(NSText.paste(_:)), "v"),
            item("Coller sans mise en forme", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]),
            item("Tout sélectionner", #selector(NSText.selectAll(_:)), "a"),
        ])
        _ = menu("Présentation", [
            cmd("Passer des tuiles à la liste", .affichageSuivant, "l", [.command, .option]),
            sous("Trier", Appli.tris.map { cmd($0.1, .tri($0.0)) } + [sep(), cmd("Tri suivant", .triSuivant, "t", [.command, .option])]),
            sous("Grouper", Appli.groupements.map { cmd($0.1, .groupe($0.0)) } + [sep(), cmd("Groupement suivant", .groupeSuivant, "g", [.command, .option])]), sep(),
            cmd("Onglet suivant", .onglet(1), "\t", .control),
            cmd("Onglet précédent", .onglet(-1), "\t", [.control, .shift]), sep(),
            item("Cacher ou montrer la barre latérale", #selector(Fenetre.basculerBarre(_:)), "s", [.command, .control], f),
            item("Mode clair / sombre", #selector(Fenetre.basculerApparence(_:)), "l", [.command, .shift], f),
            item("Suivre l'apparence de macOS", #selector(Fenetre.suivreApparenceSysteme(_:)), "", [], f), sep(),
            item("Tout actualiser", #selector(Fenetre.rechargerPage(_:)), "r", .command, f), sep(),
            item("Taille réelle", #selector(Fenetre.tailleReelle(_:)), "0", .command, f),
            item("Agrandir", #selector(Fenetre.agrandir(_:)), "+", .command, f),
            item("Réduire", #selector(Fenetre.reduire(_:)), "-", .command, f), sep(),
            item("Plein écran", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        _ = menu("Aller", [
            item("Chercher un article", #selector(Fenetre.chercherArticle(_:)), "k", .command, f), sep(),
            item("Accueil", #selector(Fenetre.allerAccueil(_:)), "1", .command, f),
            cmd("Tous mes articles", .rubrique(nil), "2"),
            cmd("En vente", .rubrique("en_vente"), "3"),
            cmd("Réservés", .rubrique("reserve"), "4"),
            cmd("Vendus", .rubrique("vendu"), "5"),
            cmd("Retirés", .rubrique("retire"), "6"),
            cmd("Trophées", .rubrique("@trophees"), "7"),
            cmd("Bilan des ventes", .rubrique("@bilan"), "8"),
            item("Mon compte RetroRevente", #selector(Fenetre.afficherCompte(_:)), "k", [.command, .shift], f),
            item("Notifications", #selector(Fenetre.montrerNotifications(_:)), "i", [.command, .shift], f), sep(),
            item("Messagerie Le Bon Coin", #selector(Fenetre.allerMessages(_:)), "9", .command, f),
            item("Mes annonces Le Bon Coin", #selector(Fenetre.allerAnnonces(_:)), "a", [.command, .shift], f),
            item("Chercher l'article à déposer", #selector(Fenetre.ouvrirRecherche(_:)), "r", [.command, .option], f), sep(),
            item("Page précédente", #selector(Fenetre.precedente(_:)), "[", .command, f),
            item("Page suivante", #selector(Fenetre.suivante(_:)), "]", .command, f),
        ])
        _ = menu("Article", [
            cmd("Ouvrir la fiche", .ouvrir, "o", [.command, .control]),
            cmd("Article suivant", .voisin(1), bas, [.command, .option]),
            cmd("Article précédent", .voisin(-1), haut, [.command, .option]), sep(),
            sous("Statut", [
                cmd("En vente", .statut("en_vente"), "1", [.command, .option]),
                cmd("Réservé", .statut("reserve"), "2", [.command, .option]),
                cmd("Vendu", .statut("vendu"), "3", [.command, .option]),
                cmd("Envoyé", .statut("envoye"), "4", [.command, .option]),
                cmd("Reçu", .statut("recu"), "5", [.command, .option]),
                cmd("Retiré", .statut("retire"), "6", [.command, .option]),
            ]),
            sous("Catégorie", Libelles.categories.map { cmd($0.1, .categorie($0.0)) }),
            sous("État", Libelles.etats.map { cmd($0.1, .etat($0.0)) }),
            sous("Contenu", Libelles.contenus(pour: "").map { cmd($0.1, .contenu($0.0)) }), sep(),
            cmd("Modifier le prix", .ecrire(.prix), "m", [.command, .shift]),
            cmd("Modifier le titre", .ecrire(.titre), "t", [.command, .control]),
            cmd("Modifier l'annonce", .ecrire(.annonce), "a", [.command, .control]),
            cmd("Écrire une note", .ecrire(.notes), "n", [.command, .control]),
            cmd("Noter où il est rangé", .ecrire(.rangement), "g", [.command, .shift]),
            cmd("Ajouter une preuve d'envoi…", .preuves, "j", [.command, .shift]),
            cmd("Prix ferme ou négociable", .prixFerme, "f", [.command, .shift]), sep(),
            cmd("Suivre le conseil affiché", .suivreConseil, "s", [.command, .option]),
            cmd("Écarter le conseil affiché", .ecarterConseil, "s", [.command, .option, .shift]), sep(),
            cmd("Rédiger l'annonce avec l'IA", .rediger, "r", [.command, .shift]),
            cmd("Estimer la cote", .coter, "c", [.command, .shift]),
            cmd("Prendre la cote comme prix", .prendreCote, "c", [.command, .option]), sep(),
            sous("Le Bon Coin", [
                cmd("Déposer cet article", .deposer, "d", [.command, .shift]),
                cmd("Mettre à jour l'annonce", .mettreAJour, "u", [.command, .shift]),
                cmd("🚀 Supprimer et remettre en ligne moins cher…", .relancerLbc, "u", [.command, .option]),
                cmd("Voir l'annonce", .voirLbc, "b", [.command, .shift]),
                cmd("Relier une annonce déjà en ligne…", .relierLbc, "b", [.command, .option]),
                cmd("Oublier le lien", .oublierLbc),
                cmd("Supprimer l'annonce…", .retirerLbc, effacer, [.command, .option]),
            ]),
            sous("eBay", [
                cmd("Mettre en vente", .vendreEbay, "e", [.command, .shift]),
                cmd("Vendre en achat immédiat", .formatEbay("fixe")), cmd("Vendre aux enchères", .formatEbay("enchere")),
                sous("Durée de l'enchère", [1, 3, 5, 7, 10].map { cmd("\($0) jour\($0 > 1 ? "s" : "")", .dureeEbay($0)) }),
                cmd("Voir l'annonce", .voirEbay, "e", [.command, .option]),
                cmd("Relier une annonce déjà en ligne…", .relierEbay, "e", [.command, .control]),
            ]), sep(),
            cmd("Supprimer l'article…", .supprimer, effacer, [.command, .shift]),
        ])
        _ = menu("Photos", [
            cmd("Voir en grand", .agrandir, "y"), sep(),
            cmd("Ajouter depuis Photos…", .photosApp, "o", [.command, .shift]),
            cmd("Ajouter depuis un dossier…", .photosFichier, "o"), sep(),
            cmd("Retoucher la photo", .retoucher, "i", [.command, .option]),
            cmd("Retoucher toutes les photos", .retoucherTout, "i", [.command, .option, .shift]),
            cmd("Original ou retouchée", .original, "o", [.command, .option]),
            cmd("Tourner d'un quart de tour", .pivoter, "t", [.command, .shift]), sep(),
            cmd("Mettre en premier", .photoEnPremier, "p", [.command, .control]),
            cmd("Déplacer à gauche", .deplacerPhoto(-1), gauche, [.command, .option]),
            cmd("Déplacer à droite", .deplacerPhoto(1), droite, [.command, .option]), sep(),
            cmd("Exporter les photos…", .exporter, "s", [.command, .shift]),
            cmd("Retirer la photo", .retirerPhoto, effacer, [.command, .option, .shift]),
        ])
        _ = menu("Messages", [
            cmd("Répondre à la nouvelle alerte", .repondreAlerte, "\r", [.command, .option]),
            cmd("Alerte : plus tard", .alertePlusTard, "p", [.command, .option]), sep(),
            cmd("Conversation suivante", .conversation(1), bas, [.command, .control]),
            cmd("Conversation précédente", .conversation(-1), haut, [.command, .control]), sep(),
            cmd("Prendre la 1re réponse de l'IA", .proposition(1), "1", [.command, .control]),
            cmd("Prendre la 2e réponse de l'IA", .proposition(2), "2", [.command, .control]),
            cmd("Prendre la 3e réponse de l'IA", .proposition(3), "3", [.command, .control]),
            cmd("Autres idées de réponse", .autresIdees, "r", [.command, .control]),
            cmd("Donner une consigne à l'IA", .consigne, "i", [.command, .control]),
            cmd("Écrire un message", .ecrireMessage, "m", [.command, .control]),
            cmd("Envoyer le message", .envoyer, "\r", [.command, .shift]), sep(),
            cmd("Replier la conversation", .fermerConversation, "w", [.command, .control]),
            cmd("Masquer la conversation", .masquer, "h", [.command, .control]),
            cmd("Bloquer cet acheteur…", .bloquer, "b", [.command, .control]),
            cmd("Supprimer la conversation…", .supprimerConversation, effacer, [.command, .control]), sep(),
            cmd("Relire la messagerie", .relireMessages, "r", [.command, .option, .shift]),
        ])
        let fen = menu("Fenêtre", [
            item("Réduire dans le Dock", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Réduire / agrandir", #selector(NSWindow.performZoom(_:))), sep(),
            item("RetroRevente", #selector(Fenetre.afficherFenetre(_:)), "0", [.command, .option], f),
        ])
        NSApp.windowsMenu = fen
        let aide = menu("Aide", [
            item("Toutes les actions et leurs raccourcis", #selector(Fenetre.toutesLesActions(_:)), "p", [.command, .shift], f), sep(),
            item("Signaler un bug ou proposer une idée…", #selector(Delegue.ouvrirTickets(_:)), "", [], NSApp.delegate as AnyObject),
            item("Autoriser sans tout ouvrir (macOS 27.3)…", #selector(Delegue.montrerAutorisations(_:)), "", [], NSApp.delegate as AnyObject), sep(),
            item("Site de RetroRevente", #selector(Delegue.ouvrirSiteRetroRevente(_:)), "", [], NSApp.delegate as AnyObject),
            item("Les apps de Titelive (titelive.me)", #selector(Delegue.ouvrirTitelive(_:)), "", [], NSApp.delegate as AnyObject),
        ])
        NSApp.helpMenu = aide
        return barre
    }
}

let app = NSApplication.shared
let delegue = MainActor.assumeIsolated { Delegue() }
app.delegate = delegue
app.setActivationPolicy(.regular)
app.run()
