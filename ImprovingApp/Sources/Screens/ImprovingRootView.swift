import SwiftUI
import UIKit

// MARK: - Active Tab Visibility Environment Key (Pauses hidden .repeatForever animations on offscreen tabs)

private struct IsTabActiveKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    var isTabActive: Bool {
        get { self[IsTabActiveKey.self] }
        set { self[IsTabActiveKey.self] = newValue }
    }
}

/// Isolated observable state for the floating bottom bar & quick-actions sheet.
/// Mutating `isCollapsed` on scroll or toggling `quickMenuOpen` ONLY re-renders the floating chrome —
/// NEVER `ImprovingRootView` or any mounted tab screen!
@MainActor
@Observable
final class BottomBarChromeState {
    var isCollapsed: Bool = false
    var quickMenuOpen: Bool = false
    var tabSwitcherExpanded: Bool = false
}

/// Isolated reference-type router for the 4 persistent tab `NavigationStack`s.
/// Because each tab host holds only `(store, router, chrome)` reference identities and conforms to `Equatable`,
/// switching `selectedTab` flips `.opacity`/`.zIndex` instantaneously with ZERO cross-tab `body` re-evaluations!
@MainActor
@Observable
final class RootTabRouter {
    var selectedTab: MainTab = .hoy
    var mountedTabs: Set<MainTab> = [.hoy]
    var hoyPath: [OverlayRoute] = []
    var diarioPath: [OverlayRoute] = []
    var fitnessPath: [OverlayRoute] = []
    var biologiaPath: [OverlayRoute] = []
    var amigosPath: [OverlayRoute] = []
    var trainingLoadTab: TrainingLoadTab = .cardio
    var cardioRoute: CardioMetricRoute = .activitiesDuration

    var activePath: [OverlayRoute] {
        switch selectedTab {
        case .hoy: return hoyPath
        case .diario: return diarioPath
        case .fitness: return fitnessPath
        case .biologia: return biologiaPath
        case .amigos: return amigosPath
        }
    }

    var currentOverlay: OverlayRoute { activePath.last ?? .none }

    func setActivePath(_ routes: [OverlayRoute]) {
        switch selectedTab {
        case .hoy: hoyPath = routes
        case .diario: diarioPath = routes
        case .fitness: fitnessPath = routes
        case .biologia: biologiaPath = routes
        case .amigos: amigosPath = routes
        }
    }

    func selectTab(_ tab: MainTab, chrome: BottomBarChromeState, store: ImprovingStore) {
        if !mountedTabs.contains(tab) {
            mountedTabs.insert(tab)
        }
        if selectedTab == tab {
            if !activePath.isEmpty {
                setActivePath([])
            }
        } else {
            selectedTab = tab
        }
        if chrome.quickMenuOpen { chrome.quickMenuOpen = false }
        if chrome.isCollapsed { chrome.isCollapsed = false }
        store.dismissMetricCalendar()
    }

    func push(_ route: OverlayRoute, chrome: BottomBarChromeState, store: ImprovingStore) {
        if route == .askBevel && !store.isAIEnabled { return }
        if chrome.quickMenuOpen { chrome.quickMenuOpen = false }
        if chrome.isCollapsed { chrome.isCollapsed = false }
        if chrome.tabSwitcherExpanded { chrome.tabSwitcherExpanded = false }
        if activePath.last != route {
            var next = activePath
            next.append(route)
            setActivePath(next)
        }
    }

    func pop(chrome: BottomBarChromeState) {
        if chrome.isCollapsed { chrome.isCollapsed = false }
        var next = activePath
        if !next.isEmpty {
            next.removeLast()
            setActivePath(next)
        }
    }

    func stripAskBevelFromAllPaths() {
        if hoyPath.contains(.askBevel) { hoyPath.removeAll { $0 == .askBevel } }
        if diarioPath.contains(.askBevel) { diarioPath.removeAll { $0 == .askBevel } }
        if fitnessPath.contains(.askBevel) { fitnessPath.removeAll { $0 == .askBevel } }
        if biologiaPath.contains(.askBevel) { biologiaPath.removeAll { $0 == .askBevel } }
        if amigosPath.contains(.askBevel) { amigosPath.removeAll { $0 == .askBevel } }
    }
}

/// Enables native iOS interactive edge-swipe back gesture when custom screen headers hide the system nav bar.
private struct InteractivePopGestureEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        let vc = PopEnablerController()
        vc.view.backgroundColor = .clear
        return vc
    }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    private final class PopEnablerController: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            if let nav = navigationController {
                nav.interactivePopGestureRecognizer?.isEnabled = true
                nav.interactivePopGestureRecognizer?.delegate = nil
            }
        }
    }
}

struct ImprovingRootView: View {
    @Environment(ImprovingStore.self) var store
    @ObservedObject private var themeSettings = ThemeSettings.shared

    @State private var router = RootTabRouter()
    @State private var chrome = BottomBarChromeState()
    @State private var showLaunchSplash: Bool = true

    // Quick Action 1-tap sheets (P7!)
    @State private var showQuickNoteSheet: Bool = false
    @State private var quickNoteDraft: String = ""
    @State private var showQuickScaleSheet: Bool = false
    @State private var showQuickWorkoutSheet: Bool = false

    var body: some View {
        ZStack(alignment: .bottom) {
            BevelColors.canvas.ignoresSafeArea()

            if !store.userProfile.onboardingCompleted {
                OnboardingExperienceView(
                    initialProfile: store.userProfile,
                    healthAuthorized: store.healthKitAuthorized,
                    healthStatusText: store.healthKitLastSyncText,
                    onConnectAppleHealth: { store.connectAndSyncAppleHealth() },
                    onFinish: { completedProfile in
                        withAnimation(.easeInOut(duration: 0.35)) {
                            store.completeOnboarding(completedProfile)
                        }
                    }
                )
                .transition(.opacity)
            } else {
                ZStack(alignment: .bottom) {
                    // Per-tab persistent NavigationStacks wrapped in isolated Equatable hosts:
                    // tapping any bottom tab flips visibility instantaneously without re-evaluating hidden tabs!
                    ZStack {
                        TabVisibilitySlot(tab: .hoy, router: router) {
                            HoyTabHost(store: store, router: router, chrome: chrome)
                                .equatable()
                        }
                        TabVisibilitySlot(tab: .diario, router: router) {
                            DiarioTabHost(store: store, router: router, chrome: chrome)
                                .equatable()
                        }
                        TabVisibilitySlot(tab: .fitness, router: router) {
                            FitnessTabHost(store: store, router: router, chrome: chrome)
                                .equatable()
                        }
                        TabVisibilitySlot(tab: .biologia, router: router) {
                            BiologiaTabHost(store: store, router: router, chrome: chrome)
                                .equatable()
                        }
                        TabVisibilitySlot(tab: .amigos, router: router) {
                            AmigosTabHost(store: store, router: router, chrome: chrome)
                                .equatable()
                        }
                    }
                    .onVerticalScrollCollapse {
                        if chrome.tabSwitcherExpanded {
                            chrome.tabSwitcherExpanded = false
                        }
                        if !chrome.quickMenuOpen && router.currentOverlay != .askBevel && !chrome.isCollapsed {
                            chrome.isCollapsed = true
                        }
                    }

                    QuickActionsOverlayHost(
                        store: store,
                        router: router,
                        chrome: chrome,
                        onQuickJournalNote: {
                            chrome.quickMenuOpen = false
                            quickNoteDraft = store.journalNote()
                            showQuickNoteSheet = true
                        },
                        onLogScale: {
                            chrome.quickMenuOpen = false
                            showQuickScaleSheet = true
                        },
                        onLogWorkout: {
                            chrome.quickMenuOpen = false
                            showQuickWorkoutSheet = true
                        }
                    )
                    .zIndex(15)

                    FloatingPillBottomBarHost(store: store, router: router, chrome: chrome)
                        .zIndex(20)
                }
            }

            MetricCalendarOverlayHost(store: store)
                .zIndex(40)

            if showLaunchSplash {
                LaunchMotionGraphicOverlay(isOnboardingNext: !store.userProfile.onboardingCompleted) {
                    withAnimation(.easeOut(duration: 0.35)) {
                        showLaunchSplash = false
                    }
                }
                .zIndex(50)
            }
        }
        .preferredColorScheme(themeSettings.isDarkMode ? .dark : .light)
        .task {
            // Silently warm heavy pure-data caches in yielded slices while launch splash runs
            // so the very first tap on Hoy, Diario, Fitness, or Biología renders instantaneously at 120 FPS!
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await store.prewarmTabDataCachesStaggered()
        }
        .onAppear {
            guard !AppBiometricLockManager.shared.isLocked else { return }
            if let req = store.pendingDeepLinkRoute {
                handlePendingDeepLink(req)
            } else if let buffered = LocalNotificationManager.shared.consumePendingLaunchRoute() {
                store.handleDeepLinkRoute(buffered.route, dateIso: buffered.dateIso)
                if let req = store.pendingDeepLinkRoute {
                    handlePendingDeepLink(req)
                }
            }
        }
        .onChange(of: store.pendingDeepLinkRoute, initial: true) { _, req in
            guard !AppBiometricLockManager.shared.isLocked, let req else { return }
            handlePendingDeepLink(req)
        }
        .onChange(of: AppBiometricLockManager.shared.isLocked) { wasLocked, isNowLocked in
            if wasLocked && !isNowLocked, let req = store.pendingDeepLinkRoute {
                handlePendingDeepLink(req)
            }
        }
        .onChange(of: store.coachAIEngine) { _, newEngine in
            if newEngine == .disabled {
                router.stripAskBevelFromAllPaths()
            }
        }
        .sheet(isPresented: $showQuickNoteSheet) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 14) {
                    Text(store.isAIEnabled ? "Nota rápida para \(store.dateLabel) (visible para tu Coach IA)" : "Nota rápida para \(store.dateLabel)")
                        .font(ImprovingFont.caption(13))
                        .foregroundColor(BevelColors.textSecondary)
                    TextEditor(text: $quickNoteDraft)
                        .font(ImprovingFont.body(15))
                        .foregroundColor(BevelColors.textPrimary)
                        .scrollContentBackground(.hidden)
                        .padding(12)
                        .frame(minHeight: 130)
                        .background(RoundedRectangle(cornerRadius: 16).fill(BevelColors.card))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                    Button {
                        store.setJournalNote(quickNoteDraft)
                        AppHaptics.success()
                        showQuickNoteSheet = false
                    } label: {
                        Text("Guardar nota del día")
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(BevelColors.emeraldEnd))
                    }
                    Spacer()
                }
                .padding(16)
                .background(BevelColors.canvas.ignoresSafeArea())
                .navigationTitle("Nota del Diario")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Cerrar") { showQuickNoteSheet = false }
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showQuickScaleSheet) {
            ManualScaleLoggerSheet(store: store, onClose: { showQuickScaleSheet = false })
        }
        .sheet(item: Binding(
            get: { store.pendingLaunchRoutine },
            set: { store.pendingLaunchRoutine = $0 }
        )) { routine in
            StrengthSessionLoggerSheet(store: store, routine: routine, onClose: { store.pendingLaunchRoutine = nil })
        }
        .sheet(isPresented: $showQuickWorkoutSheet) {
            StrengthSessionLoggerSheet(store: store, routine: nil, onClose: { showQuickWorkoutSheet = false })
        }
        .fullScreenCover(isPresented: Binding(
            get: { store.showLiveWorkoutModal },
            set: { store.showLiveWorkoutModal = $0 }
        )) {
            LiveStrengthVbtScreen(store: store, onClose: { store.showLiveWorkoutModal = false })
        }
        .sheet(isPresented: Binding(
            get: { store.showHelioLiveWorkoutModal },
            set: { store.showHelioLiveWorkoutModal = $0 }
        )) {
            HelioLiveWorkoutSheet(
                store: store,
                controller: store.helioLiveWorkout,
                helioTelemetry: store.helioTelemetry,
                whoopTelemetry: store.liveBleTelemetry
            )
        }
    }

    private func handlePendingDeepLink(_ req: DeepLinkRequest) {
        LocalNotificationManager.shared.clearPendingLaunchRoute()
        showLaunchSplash = false
        chrome.quickMenuOpen = false
        chrome.isCollapsed = false
        chrome.tabSwitcherExpanded = false
        showQuickNoteSheet = false
        showQuickScaleSheet = false
        showQuickWorkoutSheet = false
        store.pendingLaunchRoutine = nil

        switch req.destination {
        case .hoy:
            if let iso = req.dateIso { store.selectDate(iso: iso) } else { store.selectDayOffset(0) }
            router.selectedTab = .hoy
            router.mountedTabs.insert(.hoy)
            router.hoyPath = []
        case .diario:
            if let iso = req.dateIso { store.selectDate(iso: iso) } else { store.selectDayOffset(0) }
            router.selectedTab = .diario
            router.mountedTabs.insert(.diario)
            router.diarioPath = []
        case .fitness:
            router.selectedTab = .fitness
            router.mountedTabs.insert(.fitness)
            router.fitnessPath = []
        case .biologia:
            router.selectedTab = .biologia
            router.mountedTabs.insert(.biologia)
            router.biologiaPath = []
        case .amigos:
            router.selectedTab = .amigos
            router.mountedTabs.insert(.amigos)
            router.amigosPath = []
        case .nutricion:
            if let iso = req.dateIso { store.selectDate(iso: iso) } else { store.selectDayOffset(0) }
            router.selectedTab = .hoy
            router.mountedTabs.insert(.hoy)
            router.hoyPath = [.nutricion]
        case .sueno:
            if let iso = req.dateIso { store.selectDate(iso: iso) } else { store.selectDayOffset(0) }
            router.selectedTab = .hoy
            router.mountedTabs.insert(.hoy)
            router.hoyPath = [.suenoDetail]
        case .esfuerzo:
            if let iso = req.dateIso { store.selectDate(iso: iso) } else { store.selectDayOffset(0) }
            router.selectedTab = .hoy
            router.mountedTabs.insert(.hoy)
            router.hoyPath = [.esfuerzo]
        case .workoutDetail:
            router.selectedTab = .hoy
            router.mountedTabs.insert(.hoy)
            if let wid = req.workoutId,
               store.selectWorkoutById(wid, preferredDateIso: req.dateIso) {
                router.hoyPath = [.esfuerzo, .workoutDetail]
            } else {
                if let iso = req.dateIso { store.selectDate(iso: iso) } else { store.selectDayOffset(0) }
                router.hoyPath = [.esfuerzo]
            }
        case .liveWorkout:
            store.openLiveWorkout()
        case .dispositivos:
            router.setActivePath([.dispositivos])
        case .askBevel:
            if store.isAIEnabled {
                router.setActivePath([.askBevel])
            }
        }
        store.pendingDeepLinkRoute = nil
    }
}

// MARK: - Isolated Per-Tab Visibility Slot & Equatable Tab Hosts (Zero Cross-Tab Re-Evaluation!)

private struct TabVisibilitySlot<Content: View>: View {
    let tab: MainTab
    var router: RootTabRouter
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isSelected = (router.selectedTab == tab)
        let isMounted = isSelected || router.mountedTabs.contains(tab)
        if isMounted {
            content()
                .opacity(isSelected ? 1 : 0)
                .allowsHitTesting(isSelected)
                .zIndex(isSelected ? 1 : 0)
                .environment(\.isTabActive, isSelected)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isSelected)
        }
    }
}

private struct HoyTabHost: View, Equatable {
    let store: ImprovingStore
    let router: RootTabRouter
    let chrome: BottomBarChromeState

    static func == (lhs: HoyTabHost, rhs: HoyTabHost) -> Bool {
        lhs.store === rhs.store && lhs.router === rhs.router && lhs.chrome === rhs.chrome
    }

    var body: some View {
        let pathBinding = Binding<[OverlayRoute]>(
            get: { router.hoyPath },
            set: { router.hoyPath = $0 }
        )
        NavigationStack(path: pathBinding) {
            HoyScreen(
                store: store,
                onNavigate: { route in
                    if route == .trainingLoad { router.trainingLoadTab = .cardio }
                    router.push(route, chrome: chrome, store: store)
                },
                onSelectHealthMetric: { kind in
                    store.selectedHealthMetric = kind
                    router.push(.healthMetricDetail, chrome: chrome, store: store)
                },
                onOpenWorkout: { w in
                    store.selectWorkout(w)
                    router.push(.workoutDetail, chrome: chrome, store: store)
                }
            )
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: OverlayRoute.self) { route in
                RootOverlayDestinationView(route: route, store: store, router: router, chrome: chrome)
                    .toolbar(.hidden, for: .navigationBar)
                    .background(InteractivePopGestureEnabler())
            }
        }
    }
}

private struct DiarioTabHost: View, Equatable {
    let store: ImprovingStore
    let router: RootTabRouter
    let chrome: BottomBarChromeState

    static func == (lhs: DiarioTabHost, rhs: DiarioTabHost) -> Bool {
        lhs.store === rhs.store && lhs.router === rhs.router && lhs.chrome === rhs.chrome
    }

    var body: some View {
        let pathBinding = Binding<[OverlayRoute]>(
            get: { router.diarioPath },
            set: { router.diarioPath = $0 }
        )
        NavigationStack(path: pathBinding) {
            DiarioScreen(store: store, onNavigate: { router.push($0, chrome: chrome, store: store) })
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: OverlayRoute.self) { route in
                    RootOverlayDestinationView(route: route, store: store, router: router, chrome: chrome)
                        .toolbar(.hidden, for: .navigationBar)
                        .background(InteractivePopGestureEnabler())
                }
        }
    }
}

private struct FitnessTabHost: View, Equatable {
    let store: ImprovingStore
    let router: RootTabRouter
    let chrome: BottomBarChromeState

    static func == (lhs: FitnessTabHost, rhs: FitnessTabHost) -> Bool {
        lhs.store === rhs.store && lhs.router === rhs.router && lhs.chrome === rhs.chrome
    }

    var body: some View {
        let pathBinding = Binding<[OverlayRoute]>(
            get: { router.fitnessPath },
            set: { router.fitnessPath = $0 }
        )
        NavigationStack(path: pathBinding) {
            FitnessScreen(
                store: store,
                onNavigate: { route in
                    if route == .trainingLoad { router.trainingLoadTab = .cardio }
                    router.push(route, chrome: chrome, store: store)
                },
                onOpenTrainingLoad: { t in
                    router.trainingLoadTab = t
                    router.push(.trainingLoad, chrome: chrome, store: store)
                },
                onOpenCardioMetric: { c in
                    router.cardioRoute = c
                    router.push(.cardioMetricDetail, chrome: chrome, store: store)
                },
                onOpenWorkout: { w in
                    store.selectWorkout(w)
                    router.push(.workoutDetail, chrome: chrome, store: store)
                }
            )
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: OverlayRoute.self) { route in
                RootOverlayDestinationView(route: route, store: store, router: router, chrome: chrome)
                    .toolbar(.hidden, for: .navigationBar)
                    .background(InteractivePopGestureEnabler())
            }
        }
    }
}

private struct BiologiaTabHost: View, Equatable {
    let store: ImprovingStore
    let router: RootTabRouter
    let chrome: BottomBarChromeState

    static func == (lhs: BiologiaTabHost, rhs: BiologiaTabHost) -> Bool {
        lhs.store === rhs.store && lhs.router === rhs.router && lhs.chrome === rhs.chrome
    }

    var body: some View {
        let pathBinding = Binding<[OverlayRoute]>(
            get: { router.biologiaPath },
            set: { router.biologiaPath = $0 }
        )
        NavigationStack(path: pathBinding) {
            BiologiaScreen(
                store: store,
                onSelectHealthMetric: { kind in
                    store.selectedHealthMetric = kind
                    router.push(.healthMetricDetail, chrome: chrome, store: store)
                },
                onOpenBodyMetric: { bodyKind in
                    store.selectedBodyMetric = bodyKind
                    router.push(.bodyCompositionDetail, chrome: chrome, store: store)
                },
                onOpenVo2Max: {
                    router.cardioRoute = .vo2Max
                    router.push(.cardioMetricDetail, chrome: chrome, store: store)
                },
                onOpenCardioMetric: { c in
                    router.cardioRoute = c
                    router.push(.cardioMetricDetail, chrome: chrome, store: store)
                },
                onNavigate: { router.push($0, chrome: chrome, store: store) }
            )
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: OverlayRoute.self) { route in
                RootOverlayDestinationView(route: route, store: store, router: router, chrome: chrome)
                    .toolbar(.hidden, for: .navigationBar)
                    .background(InteractivePopGestureEnabler())
            }
        }
    }
}

private struct AmigosTabHost: View, Equatable {
    let store: ImprovingStore
    let router: RootTabRouter
    let chrome: BottomBarChromeState

    static func == (lhs: AmigosTabHost, rhs: AmigosTabHost) -> Bool {
        lhs.store === rhs.store && lhs.router === rhs.router && lhs.chrome === rhs.chrome
    }

    var body: some View {
        let pathBinding = Binding<[OverlayRoute]>(
            get: { router.amigosPath },
            set: { router.amigosPath = $0 }
        )
        NavigationStack(path: pathBinding) {
            AmigosScreen(store: store)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: OverlayRoute.self) { route in
                    RootOverlayDestinationView(route: route, store: store, router: router, chrome: chrome)
                        .toolbar(.hidden, for: .navigationBar)
                        .background(InteractivePopGestureEnabler())
                }
        }
    }
}

// MARK: - Isolated Chrome & Overlay Hosts (Never Invalidate Mounted Tabs!)

private struct FloatingPillBottomBarHost: View {
    var store: ImprovingStore
    var router: RootTabRouter
    var chrome: BottomBarChromeState

    var body: some View {
        let overlay = router.currentOverlay
        ZStack(alignment: .bottom) {
            if overlay == .none && chrome.tabSwitcherExpanded && store.bottomBarStyle == .morphingIsland {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                            chrome.tabSwitcherExpanded = false
                        }
                    }
            }

            if overlay == .none {
                FloatingPillBottomBar(
                    selectedTab: router.selectedTab,
                    visibleTabs: store.visibleTabs,
                    style: store.bottomBarStyle,
                    isQuickMenuOpen: chrome.quickMenuOpen,
                    isCollapsed: chrome.isCollapsed,
                    isExpanded: chrome.tabSwitcherExpanded,
                    isAIEnabled: store.isAIEnabled,
                    onSelectTab: { tab in
                        router.selectTab(tab, chrome: chrome, store: store)
                    },
                    onSetExpanded: { expanded in
                        chrome.tabSwitcherExpanded = expanded
                    },
                    onToggleQuickMenu: {
                        chrome.isCollapsed = false
                        chrome.tabSwitcherExpanded = false
                        withAnimation { chrome.quickMenuOpen.toggle() }
                    },
                    onOpenAskBevel: {
                        chrome.tabSwitcherExpanded = false
                        store.startNewCleanChat()
                        router.push(.askBevel, chrome: chrome, store: store)
                    },
                    onExpand: {
                        chrome.isCollapsed = false
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: overlay)
    }
}

private struct QuickActionsOverlayHost: View {
    var store: ImprovingStore
    var router: RootTabRouter
    var chrome: BottomBarChromeState
    let onQuickJournalNote: () -> Void
    let onLogScale: () -> Void
    let onLogWorkout: () -> Void

    var body: some View {
        if chrome.quickMenuOpen && router.currentOverlay != .askBevel {
            QuickActionsOverlaySheet(
                hydrationTodayMl: Int(store.totalHydrationTodayMl.rounded()),
                isAIEnabled: store.isAIEnabled,
                onDismiss: { chrome.quickMenuOpen = false },
                onCaptureFoodAI: {
                    store.pendingNutritionLaunchMode = .camera
                    router.push(.nutricion, chrome: chrome, store: store)
                },
                onScanBarcode: {
                    store.pendingNutritionLaunchMode = .barcode
                    router.push(.nutricion, chrome: chrome, store: store)
                },
                onDescribeFoodAI: {
                    store.pendingNutritionLaunchMode = .standard
                    router.push(.nutricion, chrome: chrome, store: store)
                },
                onAddWater250ml: {
                    store.addNutrientAmount(key: "Hidratación", amount: 250)
                },
                onOpenAskBevel: {
                    store.startNewCleanChat()
                    router.push(.askBevel, chrome: chrome, store: store)
                },
                onQuickJournalNote: onQuickJournalNote,
                onLogScale: onLogScale,
                onLogWorkout: onLogWorkout,
                onOpenWeeklyReview: {
                    router.push(.weeklyReview, chrome: chrome, store: store)
                },
                onOpenDevices: {
                    router.push(.dispositivos, chrome: chrome, store: store)
                },
                onOpenLiveWorkout: {
                    chrome.quickMenuOpen = false
                    store.openLiveWorkout()
                }
            )
        }
    }
}

private struct MetricCalendarOverlayHost: View {
    var store: ImprovingStore

    var body: some View {
        if let calPresentation = store.metricCalendarPresentation {
            AnchoredMetricCalendarOverlay(
                store: store,
                presentation: calPresentation,
                onDismissFinished: {
                    store.clearMetricCalendarPresentationIfMatching(calPresentation.id)
                }
            )
            .id(calPresentation.id)
        }
    }
}

private struct RootOverlayDestinationView: View {
    let route: OverlayRoute
    var store: ImprovingStore
    var router: RootTabRouter
    var chrome: BottomBarChromeState

    private func push(_ r: OverlayRoute) {
        router.push(r, chrome: chrome, store: store)
    }

    private func pop() {
        router.pop(chrome: chrome)
    }

    var body: some View {
        switch route {
        case .none:
            EmptyView()
        case .esfuerzo:
            EsfuerzoScreen(
                store: store,
                onBack: { pop() },
                onOpenTrend: { item in
                    store.selectedTrendItem = item
                    push(.trendMetricDetail)
                },
                onOpenWorkout: { w in
                    store.selectWorkout(w)
                    push(.workoutDetail)
                }
            )
        case .recuperacion:
            RecuperacionScreen(
                store: store,
                onBack: { pop() },
                onSelectHealthMetric: { kind in
                    store.selectedHealthMetric = kind
                    push(.healthMetricDetail)
                },
                onOpenSleepSession: { push(.sleepSessionDetail) },
                onOpenTrend: { item in
                    store.selectedTrendItem = item
                    push(.trendMetricDetail)
                }
            )
        case .suenoDetail:
            SuenoDetailScreen(
                store: store,
                onBack: { pop() },
                onOpenSleepNeed: { push(.sleepNeedDetail) },
                onOpenSleepSession: { push(.sleepSessionDetail) },
                onOpenTrend: { item in
                    if item.id == "s_dur" {
                        store.selectedHealthMetric = .sleepDuration
                        push(.healthMetricDetail)
                    } else {
                        store.selectedTrendItem = item
                        push(.trendMetricDetail)
                    }
                }
            )
        case .sleepSessionDetail:
            SleepSessionDetailScreen(
                store: store,
                onBack: { pop() },
                onOpenSleepNeed: { push(.sleepNeedDetail) }
            )
        case .sleepNeedDetail:
            SleepNeedDetailScreen(store: store, onBack: { pop() })
        case .estres:
            EstresScreen(
                store: store,
                onBack: { pop() },
                onOpenTrend: { item in
                    store.selectedTrendItem = item
                    push(.trendMetricDetail)
                },
                onOpenWorkout: { wk in
                    store.selectedWorkoutItem = wk
                    push(.workoutDetail)
                }
            )
        case .estresMentalFisico:
            EstresMentalFisicoScreen(store: store, onBack: { pop() })
        case .energia:
            EnergiaScreen(
                store: store,
                onBack: { pop() },
                onOpenSleepSession: { push(.sleepSessionDetail) },
                onOpenWorkout: { wk in
                    store.selectedWorkoutItem = wk
                    push(.workoutDetail)
                }
            )
        case .nutricion:
            NutricionScreen(
                store: store,
                onBack: { pop() },
                onOpenNutrient: { key in
                    store.selectedNutrientKey = key
                    push(.nutrientDetail)
                },
                onOpenTrends: { tab in
                    store.selectedNutritionTrendTab = tab
                    push(.nutritionTrends)
                }
            )
        case .nutrientDetail:
            NutrientDetailScreen(store: store, onBack: { pop() }, onAskCoach: store.isAIEnabled ? { push(.askBevel) } : nil)
        case .nutritionTrends:
            NutritionTrendsDetailScreen(
                store: store,
                initialTab: store.selectedNutritionTrendTab,
                onBack: { pop() }
            )
        case .journalInsights:
            JournalInsightsScreen(store: store, onBack: { pop() })
        case .healthMetricDetail:
            HealthMetricDetailScreen(store: store, onBack: { pop() })
        case .trendMetricDetail:
            if let trend = store.selectedTrendItem {
                TrendMetricDetailScreen(store: store, trend: trend, onBack: { pop() })
            } else {
                HealthMetricDetailScreen(store: store, onBack: { pop() })
            }
        case .trainingLoad:
            TrainingLoadDetailScreen(store: store, initialTab: router.trainingLoadTab, onBack: { pop() })
        case .cardioMetricDetail:
            CardioMetricDetailScreen(
                store: store,
                route: router.cardioRoute,
                onBack: { pop() },
                onOpenWorkout: { w in
                    store.selectWorkout(w)
                    push(.workoutDetail)
                }
            )
        case .workoutDetail:
            if let workout = store.selectedWorkoutItem {
                WorkoutDetailScreen(store: store, workout: workout, onBack: { pop() })
            } else {
                CardioMetricDetailScreen(store: store, route: router.cardioRoute, onBack: { pop() })
            }
        case .bodyCompositionDetail:
            BodyCompositionDetailScreen(
                store: store,
                kind: store.selectedBodyMetric,
                onBack: { pop() }
            )
        case .bioLongevityMetricDetail:
            BioLongevityMetricDetailScreen(
                store: store,
                kind: store.selectedBioLongevityMetric,
                onBack: { pop() },
                onOpenSleepDetail: { push(.suenoDetail) }
            )
        case .weeklyReview:
            WeeklyReviewScreen(
                store: store,
                onBack: { pop() },
                onAskCoach: { push(.askBevel) }
            )
        case .allCategories:
            AllCategoriesDirectoryScreen(
                store: store,
                onBack: { pop() },
                onNavigate: { route in
                    if route == .trainingLoad { router.trainingLoadTab = .cardio }
                    push(route)
                },
                onSelectHealthMetric: { kind in
                    store.selectedHealthMetric = kind
                    push(.healthMetricDetail)
                },
                onOpenCardioMetric: { c in
                    router.cardioRoute = c
                    push(.cardioMetricDetail)
                },
                onOpenBodyMetric: { b in
                    store.selectedBodyMetric = b
                    push(.bodyCompositionDetail)
                },
                onOpenNutrient: { key in
                    store.selectedNutrientKey = key
                    push(.nutrientDetail)
                },
                onSelectMainTab: { tab in
                    router.selectTab(tab, chrome: chrome, store: store)
                }
            )
        case .askBevel:
            AskBevelScreen(store: store, onClose: { pop() }, onOpenSettings: { push(.dispositivos) })
        case .dispositivos:
            DispositivosScreen(store: store, onBack: { pop() }, onNavigate: { push($0) })
        case .settingsProfile:
            SettingsProfileScreen(store: store, onBack: { pop() })
        case .settingsPhysiology:
            SettingsPhysiologyCalibrationScreen(store: store, onBack: { pop() }, onOpenSensors: { push(.settingsSensors) })
        case .settingsSensors:
            SettingsSensorsHubScreen(store: store, onBack: { pop() }, onNavigate: { push($0) })
        case .settingsWhoop:
            SettingsWhoopScreen(store: store, onBack: { pop() })
        case .settingsHelio:
            SettingsHelioScreen(store: store, onBack: { pop() })
        case .settingsAppleHealth:
            SettingsAppleHealthScreen(store: store, onBack: { pop() }, onNavigate: { push($0) })
        case .settingsShortcuts:
            SettingsShortcutsScreen(store: store, onBack: { pop() })
        case .settingsAI:
            SettingsAIScreen(store: store, onBack: { pop() })
        case .settingsNotifications:
            SettingsNotificationsScreen(store: store, onBack: { pop() })
        case .settingsIntegrations:
            SettingsIntegrationsScreen(store: store, onBack: { pop() })
        case .settingsAppearance:
            SettingsAppearanceScreen(store: store, onBack: { pop() }, onReturnToRoot: { router.setActivePath([]) })
        case .settingsDataStorage:
            SettingsDataStorageScreen(store: store, onBack: { pop() })
        }
    }
}

// MARK: - Choreographed App Icon Motion Graphic Intro (1:1 Android Motion Fidelity)

private struct LaunchMotionGraphicOverlay: View {
    let isOnboardingNext: Bool
    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dotScale: CGFloat = 0.0
    @State private var rippleProgress: CGFloat = 0.0
    @State private var trackProgress: CGFloat = 0.0
    @State private var arcSweep: CGFloat = 0.0
    @State private var tileElevation: CGFloat = 0.0
    @State private var sheenProgress: CGFloat = -0.6
    @State private var wordmarkProgress: CGFloat = 0.0
    @State private var exitAlpha: Double = 1.0
    @State private var finished: Bool = false

    private func triggerFinish() {
        guard !finished else { return }
        finished = true
        onFinished()
    }

    var body: some View {
        let isDark = BevelColors.isDarkMode
        ZStack {
            RadialGradient(
                colors: isDark
                    ? [Color(hex: 0x162420), Color(hex: 0x11151B), BevelColors.canvas]
                    : [Color.white, Color(hex: 0xF3F8F5), BevelColors.canvas],
                center: .center,
                startRadius: 10,
                endRadius: 520
            )
            .ignoresSafeArea()

            // Ambient emerald halo + dual concentric biometric sonar ripples
            Canvas { ctx, sz in
                let center = CGPoint(x: sz.width / 2, y: sz.height / 2)
                let maxR = min(sz.width, sz.height) / 2

                let glowAlpha = min(max(0.16 * Double(tileElevation), 0), 0.16)
                if glowAlpha > 0.005 {
                    let grad = Gradient(colors: [BevelColors.greenPrimary.opacity(glowAlpha), .clear])
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: center.x - maxR * 0.95, y: center.y - maxR * 0.95, width: maxR * 1.9, height: maxR * 1.9)),
                        with: .radialGradient(grad, center: center, startRadius: 0, endRadius: maxR * 0.95)
                    )
                }

                let r1 = rippleProgress
                if r1 > 0.01 && r1 < 0.99 {
                    let rad = maxR * (0.16 + 0.80 * r1)
                    var p = Path()
                    p.addEllipse(in: CGRect(x: center.x - rad, y: center.y - rad, width: rad * 2, height: rad * 2))
                    ctx.stroke(p, with: .color(BevelColors.greenPrimary.opacity(Double(1 - r1) * 0.34)), lineWidth: max(3.5 * (1 - r1 * 0.55), 1))
                }

                let r2 = min(max((rippleProgress - 0.18) / 0.82, 0), 1)
                if r2 > 0.01 && r2 < 0.99 {
                    let rad = maxR * (0.14 + 0.72 * r2)
                    var p = Path()
                    p.addEllipse(in: CGRect(x: center.x - rad, y: center.y - rad, width: rad * 2, height: rad * 2))
                    ctx.stroke(p, with: .color(Color(hex: 0x38D9B5).opacity(Double(1 - r2) * 0.24)), lineWidth: max(2.4 * (1 - r2 * 0.5), 1))
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 26) {
                ZStack {
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: 0x161E24), Color(hex: 0x0F151A)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 132, height: 132)
                        .overlay(
                            RoundedRectangle(cornerRadius: 34, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
                        )
                        .shadow(color: BevelColors.greenPrimary.opacity(0.28 * Double(tileElevation)), radius: 26, y: 12)
                        .scaleEffect(0.84 + 0.16 * tileElevation)
                        .opacity(Double(tileElevation))

                    Canvas { ctx, sz in
                        let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
                        let r: CGFloat = 38

                        if trackProgress > 0.01 {
                            var track = Path()
                            track.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * Double(trackProgress)), clockwise: false)
                            ctx.stroke(track, with: .color(Color.white.opacity(0.11)), style: StrokeStyle(lineWidth: 10.5, lineCap: .round))
                        }

                        if arcSweep > 0.01 {
                            var arc = Path()
                            arc.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 275 * Double(arcSweep)), clockwise: false)
                            ctx.stroke(
                                arc,
                                with: .linearGradient(
                                    Gradient(colors: [Color(hex: 0x4ADE80), Color(hex: 0x10B981), Color(hex: 0x38D9B5)]),
                                    startPoint: CGPoint(x: 0, y: 0),
                                    endPoint: CGPoint(x: sz.width, y: sz.height)
                                ),
                                style: StrokeStyle(lineWidth: 10.5, lineCap: .round)
                            )
                        }
                    }
                    .frame(width: 132, height: 132)

                    Circle()
                        .fill(BevelColors.greenPrimary)
                        .frame(width: 14, height: 14)
                        .scaleEffect(dotScale)
                        .shadow(color: BevelColors.greenPrimary.opacity(0.7), radius: 8)

                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.22), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: 60, height: 180)
                    .rotationEffect(.degrees(24))
                    .offset(x: sheenProgress * 160)
                    .mask(RoundedRectangle(cornerRadius: 34, style: .continuous).frame(width: 132, height: 132))
                }

                VStack(spacing: 6) {
                    Text("Improving")
                        .font(ImprovingFont.displayLarge(30))
                        .foregroundColor(BevelColors.textPrimary)
                        .tracking(0.6)
                    Text("BIOMETRÍA REAL · RENDIMIENTO INTELIGENTE")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.greenPrimary.opacity(0.9))
                }
                .opacity(Double(wordmarkProgress))
                .offset(y: (1 - wordmarkProgress) * 10)
            }
        }
        .opacity(exitAlpha)
        .onAppear {
            if reduceMotion {
                dotScale = 1; trackProgress = 1; arcSweep = 1; tileElevation = 1; wordmarkProgress = 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    withAnimation(.easeOut(duration: 0.25)) { exitAlpha = 0 }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { triggerFinish() }
                }
                return
            }

            withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) {
                dotScale = 1.0
                tileElevation = 1.0
            }
            withAnimation(.easeOut(duration: 1.05)) {
                rippleProgress = 1.0
            }
            withAnimation(.easeOut(duration: 0.42).delay(0.14)) {
                trackProgress = 1.0
            }
            withAnimation(.spring(response: 0.62, dampingFraction: 0.80).delay(0.24)) {
                arcSweep = 1.0
            }
            withAnimation(.easeInOut(duration: 0.68).delay(0.55)) {
                sheenProgress = 1.15
            }
            withAnimation(.easeOut(duration: 0.42).delay(0.40)) {
                wordmarkProgress = 1.0
            }

            let hold: Double = isOnboardingNext ? 1.10 : 1.18
            DispatchQueue.main.asyncAfter(deadline: .now() + hold) {
                withAnimation(.easeOut(duration: 0.32)) {
                    exitAlpha = 0.0
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) {
                    triggerFinish()
                }
            }
        }
    }
}
