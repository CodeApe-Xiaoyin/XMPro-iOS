import SwiftUI

@main
public struct XMProApp: App {
    @StateObject private var vm = MainViewModel()

    public init() {
        URLCache.shared = URLCache(
            memoryCapacity: 512 * 1024,
            diskCapacity: 20 * 1024 * 1024,
            diskPath: "xmpro_url_cache"
        )
    }

    public var body: some Scene {
        WindowGroup {
            RootShellView(vm: vm)
        }
    }
}

public struct RootShellView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var nowPlayingZoomNS

    private var preferredScheme: ColorScheme? {
        switch vm.themeMode {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private var effectiveDark: Bool {
        switch vm.themeMode {
        case "light": return false
        case "dark": return true
        default: return systemScheme == .dark
        }
    }

    private var resolvedScheme: ColorScheme {
        effectiveDark ? .dark : .light
    }

    private var activePalette: AppPalette {
        AppPalette.make(seedArgb: vm.seedColor, dark: effectiveDark, oled: vm.oledBlack)
    }

    public var body: some View {
        ZStack(alignment: .top) {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                modernTabShell
            } else {
                legacyGlassTabShell
            }
            #else
            legacyGlassTabShell
            #endif

            // Top Toast overlay (clear of iOS 26 Liquid Glass TabBar & MiniPlayer)
            if !vm.playerOpen, let toast = vm.toastMessage {
                ToastBanner(message: toast)
                    .padding(.top, 10)
                    .zIndex(90)
                    .allowsHitTesting(false)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(AppAnimation.quick, value: vm.toastMessage)
        .environment(\.palette, activePalette)
        .tint(activePalette.primary)
        .preferredColorScheme(preferredScheme)
        .fullScreenCover(isPresented: $vm.playerOpen) {
            nowPlayingPresentedView
        }
        .sheet(isPresented: $vm.accountSheetOpen) {
            NavigationStack {
                SettingsRootView(vm: vm)
                    .navigationDestination(for: AppRoute.self) { route in
                        routeDestination(route)
                    }
            }
            .environment(\.palette, activePalette)
            .tint(activePalette.primary)
            .preferredColorScheme(preferredScheme)
        }
        .sheet(isPresented: $vm.addUrlSheetOpen) {
            AddUrlAlbumSheet(vm: vm)
                .environment(\.palette, activePalette)
                .tint(activePalette.primary)
                .preferredColorScheme(preferredScheme)
        }
        .onChange(of: vm.destination) { newDest in
            if (newDest == .listening || newDest == .library) && vm.signedIn {
                Task { await vm.refreshHistory() }
            }
        }
        .onChange(of: scenePhase) { phase in
            // IMPORTANT: Do NOT destroy NavigationStack / ScrollView on backgrounding
            // so the user's scroll position and navigation path stay 100% intact.
            // Instead, purge bitmaps, cap AVPlayer forward buffer, and relieve heap pages.
            switch phase {
            case .background:
                vm.onAppBackgrounded()
            case .inactive:
                vm.onAppInactive()
            case .active:
                vm.onAppForegrounded()
            @unknown default:
                break
            }
        }
    }

    @ViewBuilder
    private var nowPlayingPresentedView: some View {
        let sheet = PlayerFullSheet(vm: vm)
            .environment(\.palette, activePalette)
            .tint(activePalette.primary)

        if #available(iOS 18.0, *) {
            sheet
                .navigationTransition(.zoom(sourceID: "now-playing-surface", in: nowPlayingZoomNS))
        } else {
            sheet
        }
    }

    // MARK: - iOS 26+ Native TabView + Liquid Glass + Bottom Accessory

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var modernTabShell: some View {
        TabView(selection: $vm.destination) {
            Tab(MainDestination.home.title, systemImage: MainDestination.home.activeIcon, value: MainDestination.home) {
                NavigationStack(path: $vm.homePath) {
                    HomeView(vm: vm)
                        .navigationDestination(for: AppRoute.self) { route in
                            routeDestination(route)
                        }
                }
            }

            Tab(MainDestination.listening.title, systemImage: MainDestination.listening.activeIcon, value: MainDestination.listening) {
                NavigationStack(path: $vm.listeningPath) {
                    ListeningView(vm: vm)
                        .navigationDestination(for: AppRoute.self) { route in
                            routeDestination(route)
                        }
                }
            }

            Tab(MainDestination.library.title, systemImage: MainDestination.library.activeIcon, value: MainDestination.library) {
                NavigationStack(path: $vm.libraryPath) {
                    LibraryView(vm: vm)
                        .navigationDestination(for: AppRoute.self) { route in
                            routeDestination(route)
                        }
                }
            }

            Tab(MainDestination.search.title, systemImage: MainDestination.search.activeIcon, value: MainDestination.search, role: .search) {
                NavigationStack(path: $vm.searchPath) {
                    SearchTabView(vm: vm)
                        .navigationDestination(for: AppRoute.self) { route in
                            routeDestination(route)
                        }
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(
            MiniPlayerAccessoryModifier(
                vm: vm,
                resolvedScheme: resolvedScheme,
                zoomNS: nowPlayingZoomNS
            )
        )
    }
    #endif

    // MARK: - iOS 16–25 Custom LiquidLens GlassTabBar + Preserved NavigationStacks

    private var legacyGlassTabShell: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                NavigationStack(path: $vm.homePath) {
                    HomeView(vm: vm)
                        .navigationDestination(for: AppRoute.self) { route in
                            routeDestination(route)
                        }
                }
                .opacity(vm.destination == .home ? 1 : 0)
                .allowsHitTesting(vm.destination == .home)
                .zIndex(vm.destination == .home ? 1 : 0)

                NavigationStack(path: $vm.listeningPath) {
                    ListeningView(vm: vm)
                        .navigationDestination(for: AppRoute.self) { route in
                            routeDestination(route)
                        }
                }
                .opacity(vm.destination == .listening ? 1 : 0)
                .allowsHitTesting(vm.destination == .listening)
                .zIndex(vm.destination == .listening ? 1 : 0)

                NavigationStack(path: $vm.libraryPath) {
                    LibraryView(vm: vm)
                        .navigationDestination(for: AppRoute.self) { route in
                            routeDestination(route)
                        }
                }
                .opacity(vm.destination == .library ? 1 : 0)
                .allowsHitTesting(vm.destination == .library)
                .zIndex(vm.destination == .library ? 1 : 0)

                NavigationStack(path: $vm.searchPath) {
                    SearchTabView(vm: vm)
                        .navigationDestination(for: AppRoute.self) { route in
                            routeDestination(route)
                        }
                }
                .opacity(vm.destination == .search ? 1 : 0)
                .allowsHitTesting(vm.destination == .search)
                .zIndex(vm.destination == .search ? 1 : 0)
            }
            .animation(AppAnimation.quick, value: vm.destination)

            VStack(spacing: 8) {
                if vm.playingTitle != nil {
                    legacyMiniPlayer
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                GlassTabBar(selection: $vm.destination) { tab in
                    withAnimation(AppAnimation.spring) {
                        vm.popToRoot(for: tab)
                    }
                }
            }
            .padding(.bottom, 8)
            .animation(AppAnimation.spring, value: vm.playingTitle != nil)
            .zIndex(30)
        }
    }

    @ViewBuilder
    private var legacyMiniPlayer: some View {
        let bar = MiniPlayerBar(vm: vm, style: .legacyOverlay)
        if #available(iOS 18.0, *) {
            bar.matchedTransitionSource(id: "now-playing-surface", in: nowPlayingZoomNS)
        } else {
            bar
        }
    }

    @ViewBuilder
    private func routeDestination(_ route: AppRoute) -> some View {
        switch route {
        case .album(let id, let seed):
            AlbumView(vm: vm, albumId: id, seedAlbum: seed)
        case .customAlbum(let id):
            CustomAlbumView(vm: vm, albumId: id)
        case .collection(let spec):
            CollectionBrowseView(vm: vm, spec: spec)
        case .user(let uid):
            UserPageView(vm: vm, uid: uid)
        }
    }
}

#if compiler(>=6.2)
/// Keeps `TabView` identity stable while conditionally attaching iOS 26's native
/// `.tabViewBottomAccessory` only when a track is loaded (Kumone #35 & #57 pattern).
@available(iOS 26.0, *)
private struct MiniPlayerAccessoryModifier: ViewModifier {
    @ObservedObject var vm: MainViewModel
    let resolvedScheme: ColorScheme
    let zoomNS: Namespace.ID

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content
                .tabViewBottomAccessory(isEnabled: vm.playingTrack != nil) {
                    accessoryBody
                }
        } else if vm.playingTrack != nil {
            content
                .tabViewBottomAccessory {
                    accessoryBody
                }
        } else {
            content
        }
    }

    private var accessoryBody: some View {
        MiniPlayerBar(vm: vm, style: .nativeAccessory)
            .environment(\.colorScheme, resolvedScheme)
            .matchedTransitionSource(id: "now-playing-surface", in: zoomNS)
    }
}
#endif
