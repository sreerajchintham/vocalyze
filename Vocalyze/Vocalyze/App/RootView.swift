// MARK: - File Header
// ═══════════════════════════════════════════════════════════════════════════════
// RootView.swift
// Vocalyze
//
// DESCRIPTION:
// The root view that manages the app's main navigation structure.
// Handles onboarding flow, tab navigation, and global state.
//
// NAVIGATION ARCHITECTURE:
// RootView (this file)
// ├── OnboardingView (first-time users)
// └── MainTabView (regular navigation)
//     ├── Tab 1: LibraryView
//     ├── Tab 2: DiscoverView (future)
//     └── Tab 3: SettingsView
//
// PYTHON EQUIVALENT:
// Like a main router in a web framework:
// ```python
// class RootView:
//     def render(self):
//         if not self.has_completed_onboarding():
//             return OnboardingView()
//         return MainTabView()
// ```
// ═══════════════════════════════════════════════════════════════════════════════

import SwiftUI

// MARK: - Root View
/// The root view that determines the app's initial state and navigation.
///
/// ## Responsibilities
/// 1. Check if user has completed onboarding
/// 2. Show appropriate view (onboarding or main app)
/// 3. Manage app-wide state transitions
///
/// ## State Flow
/// ```
/// App Launch
///     │
///     ├── First Launch? ──Yes──► OnboardingView
///     │                              │
///     │                              ▼
///     │                         Complete Onboarding
///     │                              │
///     └── Returning User ◄───────────┘
///              │
///              ▼
///         MainTabView
/// ```
struct RootView: View {
    
    // MARK: - Environment
    
    /// Access to the dependency container.
    ///
    /// ## @EnvironmentObject
    /// This is SwiftUI's dependency injection mechanism.
    /// The object must be provided by a parent view using `.environmentObject()`.
    ///
    /// ## Python Equivalent
    /// Like Flask's `g` or dependency injection:
    /// ```python
    /// @inject
    /// def render(self, container: DependencyContainer):
    ///     # container is automatically injected
    /// ```
    @EnvironmentObject var container: DependencyContainer
    
    // MARK: - State
    
    /// Tracks whether the user has completed onboarding.
    ///
    /// ## @AppStorage
    /// Automatically persists this value to UserDefaults.
    /// When the app restarts, the value is restored.
    ///
    /// ## Python Equivalent
    /// Like a property that auto-saves to a config file:
    /// ```python
    /// @property
    /// def has_completed_onboarding(self) -> bool:
    ///     return self.config.get("hasCompletedOnboarding", False)
    ///
    /// @has_completed_onboarding.setter
    /// def has_completed_onboarding(self, value: bool):
    ///     self.config["hasCompletedOnboarding"] = value
    ///     self.config.save()
    /// ```
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    
    /// Controls whether the now-playing mini player is shown.
    @State private var showMiniPlayer = false
    
    /// Controls whether the reader sheet is shown (from mini player tap).
    /// Must be at RootView level so it persists when mini player hides.
    @State private var showReaderFromMiniPlayer = false
    
    // MARK: - Body
    
    var body: some View {
        ZStack {
            // Main content (onboarding or main app)
            if hasCompletedOnboarding {
                MainTabView()
            } else {
                OnboardingView(onComplete: completeOnboarding)
            }
            
            // Floating mini player (shown when audio is playing)
            if showMiniPlayer {
                VStack {
                    Spacer()
                    MiniPlayerView(showReader: $showReaderFromMiniPlayer)
                        .environmentObject(container.speechService)
                        .environmentObject(container.documentRepository)
                        .environmentObject(container.settingsManager)
                        .padding(.horizontal)
                        .padding(.bottom, 60) // Above tab bar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.3), value: hasCompletedOnboarding)
        .animation(.spring(response: 0.3), value: showMiniPlayer)
        // Listen for speech state changes
        // Hide mini player when in ReaderView (which has its own controls)
        .onReceive(container.speechService.$isSpeaking.combineLatest(container.speechService.$isInReaderView)) { isSpeaking, isInReader in
            withAnimation {
                showMiniPlayer = isSpeaking && !isInReader
            }
        }
        // Sheet for reader view - controlled at RootView level so it persists
        .sheet(isPresented: $showReaderFromMiniPlayer) {
            if let documentId = container.speechService.currentDocumentId,
               let document = container.documentRepository.documents.first(where: { $0.id == documentId }) {
                NavigationStack {
                    ReaderView(document: document)
                        .environmentObject(container.speechService)
                        .environmentObject(container.documentRepository)
                        .environmentObject(container.settingsManager)
                }
            } else {
                // Fallback if document not found
                VStack {
                    Image(systemName: "doc.questionmark")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Document not found")
                        .font(.headline)
                }
                .padding()
            }
        }
    }
    
    // MARK: - Actions
    
    /// Called when user completes onboarding.
    private func completeOnboarding() {
        withAnimation(.spring(response: 0.5)) {
            hasCompletedOnboarding = true
        }
    }
}

// MARK: - Main Tab View
/// The primary navigation structure with tabs.
///
/// ## Tab Bar Navigation
/// Standard iOS pattern - tabs at the bottom for top-level navigation.
/// Each tab maintains its own navigation stack.
///
/// ## Python GUI Equivalent
/// ```python
/// class MainTabView(TabWidget):
///     def __init__(self):
///         self.add_tab(LibraryView(), "Library", icon="books.vertical")
///         self.add_tab(DiscoverView(), "Discover", icon="magnifyingglass")
///         self.add_tab(SettingsView(), "Settings", icon="gearshape")
/// ```
struct MainTabView: View {
    
    /// The currently selected tab.
    ///
    /// ## @State
    /// Local state owned by this view. When this changes, the view re-renders.
    ///
    /// ## Python Equivalent
    /// ```python
    /// class MainTabView:
    ///     def __init__(self):
    ///         self._selected_tab = Tab.LIBRARY
    ///
    ///     @property
    ///     def selected_tab(self):
    ///         return self._selected_tab
    ///
    ///     @selected_tab.setter
    ///     def selected_tab(self, value):
    ///         self._selected_tab = value
    ///         self.refresh()  # Re-render
    /// ```
    @State private var selectedTab: Tab = .library
    
    /// Available tabs in the app.
    enum Tab: String, CaseIterable {
        case library = "Library"
        case discover = "Discover"
        case settings = "Settings"
        
        /// The SF Symbol icon for this tab.
        var icon: String {
            switch self {
            case .library: return "books.vertical"
            case .discover: return "magnifyingglass"
            case .settings: return "gearshape"
            }
        }
        
        /// The filled icon variant (for selected state).
        var selectedIcon: String {
            switch self {
            case .library: return "books.vertical.fill"
            case .discover: return "magnifyingglass"
            case .settings: return "gearshape.fill"
            }
        }
    }
    
    var body: some View {
        TabView(selection: $selectedTab) {
            // Library Tab
            NavigationStack {
                LibraryView()
            }
            .tabItem {
                Label(
                    Tab.library.rawValue,
                    systemImage: selectedTab == .library ? Tab.library.selectedIcon : Tab.library.icon
                )
            }
            .tag(Tab.library)
            
            // Discover Tab (Placeholder for future)
            NavigationStack {
                DiscoverView()
            }
            .tabItem {
                Label(
                    Tab.discover.rawValue,
                    systemImage: selectedTab == .discover ? Tab.discover.selectedIcon : Tab.discover.icon
                )
            }
            .tag(Tab.discover)
            
            // Settings Tab
            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label(
                    Tab.settings.rawValue,
                    systemImage: selectedTab == .settings ? Tab.settings.selectedIcon : Tab.settings.icon
                )
            }
            .tag(Tab.settings)
        }
        .tint(.accentColor) // Tab bar tint color
    }
}

// MARK: - Placeholder Views
// These will be implemented in their respective feature folders

struct DiscoverView: View {
    @EnvironmentObject var repository: DocumentRepository
    
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Quick Actions
                quickActionsSection
                
                // Tips Section
                tipsSection
                
                // Suggested Content
                suggestedContentSection
            }
            .padding()
        }
        .navigationTitle("Discover")
    }
    
    private var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Quick Start")
                .font(.headline)
            
            HStack(spacing: 12) {
                QuickActionCard(
                    icon: "doc.on.clipboard",
                    title: "Paste Text",
                    color: .blue
                )
                
                QuickActionCard(
                    icon: "globe",
                    title: "From URL",
                    color: .green
                )
                
                QuickActionCard(
                    icon: "doc.richtext",
                    title: "PDF",
                    color: .orange
                )
            }
        }
    }
    
    private var tipsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tips")
                .font(.headline)
            
            VStack(spacing: 8) {
                TipRow(
                    icon: "airpods",
                    title: "AirPods Controls",
                    description: "Single tap to play/pause, double tap to skip"
                )
                
                TipRow(
                    icon: "speaker.wave.3",
                    title: "Better Voices",
                    description: "Download enhanced voices in iOS Settings → Accessibility → Spoken Content"
                )
                
                TipRow(
                    icon: "moon.zzz",
                    title: "Sleep Timer",
                    description: "Set a sleep timer in Reader settings to auto-stop playback"
                )
            }
        }
    }
    
    private var suggestedContentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Get Started")
                .font(.headline)
            
            if repository.documents.isEmpty {
                Text("Import your first document to start listening!")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("You have \(repository.documents.count) documents in your library.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct QuickActionCard: View {
    let icon: String
    let title: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
            
            Text(title)
                .font(.caption)
                .fontWeight(.medium)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(color.opacity(0.1))
        .cornerRadius(12)
    }
}

struct TipRow: View {
    let icon: String
    let title: String
    let description: String
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 32)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
                
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            Spacer()
        }
        .padding()
        .background(Color(.systemGray6))
        .cornerRadius(10)
    }
}

// MARK: - Mini Player View
/// A compact player that floats above the tab bar when audio is playing.
struct MiniPlayerView: View {
    @EnvironmentObject var speechService: SpeechService
    @EnvironmentObject var documentRepository: DocumentRepository
    @EnvironmentObject var settingsManager: SettingsManager
    
    /// Binding to parent's sheet state - must be controlled at parent level
    /// because this view gets hidden when reader opens
    @Binding var showReader: Bool
    
    var body: some View {
        HStack(spacing: 16) {
            // Tappable area - opens reader
            HStack(spacing: 16) {
                // Document icon with animated waveform
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.accentColor.opacity(0.1))
                    .frame(width: 50, height: 50)
                    .overlay(
                        Image(systemName: speechService.isPaused ? "pause.fill" : "waveform")
                            .font(.title3)
                            .foregroundStyle(Color.accentColor)
                            .symbolEffect(.variableColor.iterative, isActive: !speechService.isPaused)
                    )
                
                // Scrolling document title
                VStack(alignment: .leading, spacing: 4) {
                    Text("Now Playing")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    
                    // Marquee/scrolling title
                    MarqueeText(
                        text: speechService.currentDocumentTitle.isEmpty 
                            ? "Unknown Document" 
                            : speechService.currentDocumentTitle
                    )
                }
            }
            .contentShape(Rectangle())  // Make entire area tappable
            .onTapGesture {
                settingsManager.selectionHaptic()
                showReader = true
            }
            
            Spacer()
            
            // Play/Pause button
            Button {
                speechService.togglePauseResume()
            } label: {
                Image(systemName: speechService.isPaused ? "play.fill" : "pause.fill")
                    .font(.title2)
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(speechService.isPaused ? "Resume playback" : "Pause playback")
            
            // Stop button
            Button {
                speechService.stop()
            } label: {
                Image(systemName: "xmark")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("Stop playback")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Now playing: \(speechService.currentDocumentTitle.isEmpty ? "Unknown" : speechService.currentDocumentTitle)")
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        )
    }
}

// MARK: - Marquee Text (Scrolling Text)
/// A text view that scrolls horizontally if the text is too long.
/// Uses Task for proper cancellation to avoid memory leaks.
struct MarqueeText: View {
    let text: String
    
    @State private var animate = false
    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var animationTask: Task<Void, Never>?
    
    private var shouldScroll: Bool {
        textWidth > containerWidth
    }
    
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 40) {
                    Text(text)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .fixedSize()
                        .background(
                            GeometryReader { textGeometry in
                                Color.clear.onAppear {
                                    textWidth = textGeometry.size.width
                                    containerWidth = width
                                }
                            }
                        )
                    
                    // Duplicate text for seamless scrolling
                    if shouldScroll {
                        Text(text)
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .offset(x: animate && shouldScroll ? -(textWidth + 40) : 0)
                .animation(
                    shouldScroll 
                        ? .linear(duration: Double(text.count) * 0.15).repeatForever(autoreverses: false)
                        : .default,
                    value: animate
                )
            }
            .scrollDisabled(true)
            .onAppear {
                startAnimation()
            }
            .onDisappear {
                // Cancel pending tasks to prevent memory leaks
                animationTask?.cancel()
                animationTask = nil
            }
            .onChange(of: text) { _, _ in
                restartAnimation()
            }
        }
        .frame(height: 20)
        .clipped()
    }
    
    private func startAnimation() {
        guard shouldScroll else { return }
        animationTask?.cancel()
        animationTask = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
            guard !Task.isCancelled else { return }
            await MainActor.run {
                animate = true
            }
        }
    }
    
    private func restartAnimation() {
        animate = false
        animationTask?.cancel()
        animationTask = Task {
            try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 second
            guard !Task.isCancelled else { return }
            await MainActor.run {
                textWidth = 0 // Reset to recalculate
            }
            try? await Task.sleep(nanoseconds: 900_000_000) // 0.9 more seconds
            guard !Task.isCancelled else { return }
            await MainActor.run {
                animate = true
            }
        }
    }
}

// MARK: - Preview
#Preview {
    RootView()
        .environmentObject(DependencyContainer.preview)
        .environmentObject(SpeechService())
        .environmentObject(DocumentRepository(storage: UserDefaultsStorage()))
        .environmentObject(SettingsManager())
}
