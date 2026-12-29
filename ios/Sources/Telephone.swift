// iPhone : l'écran principal. Les mêmes écrans que sur le Mac (Grille, Fiche, Bilan, Trophées, Mon compte),
// rangés en onglets en bas au lieu de la barre latérale, et la fiche qui s'ouvre en plein écran.
import SwiftUI
import WebKit

/// Tout l'écran : Le Bon Coin au fond (caché, il travaille en coulisses), l'app native devant.
struct RacineTelephone: View {
    @ObservedObject var fenetre: Fenetre
    var body: some View {
        let lbc = fenetre.visible == .lbc
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                FondNavigateurs(fenetre: fenetre)
            }
            .safeAreaInset(edge: .top, spacing: 0) { if lbc { BarreLeBonCoin(fenetre: fenetre) } }
            Racine(appli: fenetre.modele)
                .opacity(lbc ? 0 : 1)
                .allowsHitTesting(!lbc)
        }
        .background(FondPage().ignoresSafeArea())
        .animation(.easeInOut(duration: 0.2), value: lbc)
    }
}

/// Au-dessus du Bon Coin montré à l'écran : retour à l'app, page précédente, recharger.
struct BarreLeBonCoin: View {
    @ObservedObject var fenetre: Fenetre
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { fenetre.revenirALApp() } label: { Label("RetroRevente", systemImage: "chevron.left").font(.headline) }
                    .boutonVerre(principal: true)
                Spacer()
                Text("Le Bon Coin").font(.subheadline.weight(.semibold)).foregroundStyle(Color.rrDoux)
                Spacer()
                Button { fenetre.precedente() } label: { Image(systemName: "arrow.uturn.backward") }.boutonVerre()
                Button { fenetre.rechargerPage() } label: { Image(systemName: "arrow.clockwise") }.boutonVerre()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            // Chargement de la page : un trait orange qui avance.
            GeometryReader { g in
                Rectangle().fill(Color.rrAccent).frame(width: g.size.width * fenetre.progression)
                    .opacity(fenetre.progression < 1 ? 1 : 0)
            }.frame(height: 2)
        }
        .background(Color.rrFond)
    }
}

@MainActor
struct AccueilTelephone: View {
    @ObservedObject var appli: Appli
    @State private var onglet = 0
    @State private var filtre: String? = "en_vente"
    @State private var recherche = ""
    @State private var notifs = false

    var body: some View {
        TabView(selection: $onglet) {
            Tab("Articles", systemImage: "square.grid.2x2", value: 0) { articles }
            Tab("Bilan", systemImage: "chart.bar", value: 1) { NavigationStack { page { Bilan(appli: appli) } } }
            Tab("Trophées", systemImage: "trophy", value: 2) { NavigationStack { page { Trophees(appli: appli) } } }
            Tab("Compte", systemImage: "person.crop.circle", value: 3) { NavigationStack { page { MonCompte(appli: appli) } } }
        }
        .tint(Color.rrAccent)
        .overlay {
            if let v = appli.visionneuse, let a = appli.articles.first(where: { $0.id == v.article }) {
                Visionneuse(article: a, index: Binding(get: { appli.visionneuse?.photo }, set: { n in appli.visionneuse = n.map { (v.article, $0) } }))
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: $appli.nouveauOuvert) { Nouveau(appli: appli) }
        .sheet(isPresented: $appli.cartesOuvert) { CartesPhoto(appli: appli) }
        .sheet(isPresented: $appli.achatOuvert) { AchatOuPas(appli: appli).background(Color.rrFond.ignoresSafeArea()) }
        .sheet(item: $appli.depot) { d in FeuilleDepot(appli: appli, depot: d).presentationDetents([.medium, .large]) }
        .sheet(item: $appli.gestion) { g in FeuilleGestion(appli: appli, gestion: g).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $appli.choixDepot) { ChoixDepot(appli: appli) }
        .sheet(isPresented: $notifs) {
            NavigationStack {
                ListeNotifs(appli: appli) { n in notifs = false; ouvrir(n) }
                    .navigationTitle("Notifications").navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
            .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { appli.toutLire() } }
        }
        .onChange(of: appli.compteOuvert) { _, o in if o { onglet = 3; appli.compteOuvert = false } }
        .onChange(of: appli.selection) { _, id in if id != nil { onglet = 0 } }
        .onAppear {
            if let p = appli.page {
                switch p { case "trophees": onglet = 2; case "bilan": onglet = 1; case "compte": onglet = 3; default: filtre = nil }
            }
        }
    }

    /// Un onglet de « Mon espace » : le fond de l'app, sans barre de navigation (l'écran a son propre titre).
    private func page<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().background(FondPage().ignoresSafeArea()).toolbar(.hidden, for: .navigationBar)
    }

    // MARK: Articles

    private var ficheOuverte: Binding<Bool> {
        Binding(get: { appli.selection != nil }, set: { if !$0 { appli.selection = nil } })
    }

    private var articles: some View {
        NavigationStack {
            VStack(spacing: 0) {
                barreHaut
                Grille(appli: appli, articles: appli.visibles(filtre, recherche), titre: titre, filtre: filtre)
            }
            .background(FondPage().ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: ficheOuverte) {
                if let id = appli.selection, let a = appli.articles.first(where: { $0.id == id }) {
                    Fiche(appli: appli, article: a, fermer: { appli.selection = nil }).id(id)
                }
            }
        }
    }
    private var titre: String { filtre.flatMap { f in Libelles.statuts.first { $0.0 == f }?.1 } ?? "Tous mes articles" }

    /// Recherche, filtres (comme la barre latérale du Mac), cloche et Le Bon Coin.
    private var barreHaut: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.rrDoux)
                    TextField("Chercher un article", text: $recherche).textFieldStyle(.plain).submitLabel(.search)
                    if !recherche.isEmpty { Button { recherche = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Color.rrDoux) }
                }
                .padding(.horizontal, 12).padding(.vertical, 9).verre(Capsule())
                Button { notifs = true } label: {
                    Image(systemName: "bell").font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 40)
                        .overlay(alignment: .topTrailing) {
                            let n = appli.notifications.filter { !$0.lue }.count
                            if n > 0 {
                                Text("\(n)").font(.system(size: 10, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                                    .padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(Color.rrAccent))
                            }
                        }
                }.buttonStyle(.plain).verre(Circle(), interactif: true)
                Menu {
                    Button { appli.fenetre?.aller(.annonces) } label: { Label("Mes annonces", systemImage: "list.bullet.rectangle") }
                    Button { appli.fenetre?.allerSurLeSite(.messages) } label: { Label("Messages", systemImage: "bubble.left.and.bubble.right") }
                    Button { appli.fenetre?.aller(.deposer) } label: { Label("Déposer une annonce", systemImage: "paperplane") }
                } label: {
                    Image(systemName: "storefront").font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 40)
                }.buttonStyle(.plain).verre(Circle(), interactif: true)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    puce(nil, "Tous", "square.grid.2x2", appli.visibles(nil).count)
                    ForEach(Libelles.statuts, id: \.0) { s in puce(s.0, s.1, s.2, appli.visibles(s.0).count) }
                }.padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 2)
    }
    private func puce(_ id: String?, _ nom: String, _ symbole: String, _ n: Int) -> some View {
        let actif = filtre == id
        return Button { withAnimation(.snappy) { filtre = id; appli.choix = nil } } label: {
            HStack(spacing: 6) {
                Image(systemName: symbole).font(.system(size: 12, weight: .bold)).foregroundStyle(actif ? Color.white : Color.rrAccent)
                Text(nom).font(.system(size: 14, weight: .semibold))
                Text("\(n)").font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit()).opacity(0.8)
            }
            .foregroundStyle(actif ? Color.white : Color.primary)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background {
                if actif { Capsule().fill(Color.rrDegrade) } else { Capsule().fill(Color.rrCarte).overlay(Capsule().strokeBorder(Color.rrTrait)) }
            }
        }.buttonStyle(.plain)
    }

    /// Une notification touchée : la conversation, l'article ou rien (comme la cloche du Mac).
    private func ouvrir(_ n: NotifRR) {
        switch n.cible {
        case .messages: appli.ouvrirConversation(n.conversation, article: n.article)
        case .article, .depot:
            onglet = 0
            if let a = n.article, appli.parId(a) != nil { appli.selection = a }
        case .aucune: break
        }
    }
}
