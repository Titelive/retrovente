// RetroRevente pour iPhone : le même compte, les mêmes données et les mêmes écrans que l'app Mac
// (code partagé dans mac/Sources), avec Le Bon Coin qui travaille en coulisses.
import SwiftUI
import UserNotifications

@main
struct RetroReventeApp: App {
    @UIApplicationDelegateAdaptor(Delegue.self) private var delegue
    var body: some Scene {
        WindowGroup {
            RacineTelephone(fenetre: delegue.fenetre)
        }
    }
}

@MainActor
final class Delegue: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    let fenetre = Fenetre()

    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // Touche sur une notification : la fiche de l'article s'ouvre sur la conversation.
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler fini: @escaping () -> Void) {
        let info = r.notification.request.content.userInfo
        let cle = info["conversation"] as? String, article = (info["article"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if cle != nil { self.fenetre.modele.ouvrirConversation(cle, article: article) }
            }
            fini()
        }
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler fini: @escaping (UNNotificationPresentationOptions) -> Void) {
        fini([.banner, .list])
    }
}
