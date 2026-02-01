// MARK: - File Header
// ═══════════════════════════════════════════════════════════════════════════════
// VocalyzeApp.swift
// Vocalyze
//
// Created for Production-Grade iOS Development
// Copyright © 2025. All rights reserved.
//
// DESCRIPTION:
// This is the application entry point - equivalent to Python's `if __name__ == "__main__":`
// In SwiftUI, the @main attribute marks where the app begins execution.
//
// ARCHITECTURE:
// This file initializes the dependency injection container and sets up the root view.
// We use the "Composition Root" pattern here - all dependencies are created at the
// top level and passed down through the view hierarchy.
//
// PYTHON EQUIVALENT:
// ```python
// if __name__ == "__main__":
//     container = DependencyContainer()
//     app = Application(container)
//     app.run()
// ```
// ═══════════════════════════════════════════════════════════════════════════════

import SwiftUI
import AVFoundation

// MARK: - App Entry Point
/// The main entry point for the Vocalyze application.
///
/// ## Overview
/// `@main` is an attribute that tells the Swift compiler "start execution here."
/// This is similar to Python's `if __name__ == "__main__":` block.
///
/// ## Architecture Decision
/// We use `@StateObject` to create our dependency container at the app level.
/// This ensures:
/// 1. Dependencies are created once and shared across the entire app
/// 2. The container lives as long as the app runs
/// 3. All child views can access shared services
///
/// ## Python Comparison
/// In Python, you might use a singleton pattern or dependency injection framework:
/// ```python
/// class App:
///     def __init__(self):
///         self.container = DependencyContainer()
///     
///     def run(self):
///         root_view = MainView(self.container)
///         root_view.show()
/// ```
@main
struct VocalyzeApp: App {
    
    // MARK: - Dependencies
    
    /// The dependency injection container that holds all shared services.
    ///
    /// ## Why @StateObject?
    /// - `@StateObject` = "I CREATE and OWN this object"
    /// - The object is created once when the app starts
    /// - It persists for the entire lifetime of the app
    /// - SwiftUI manages its lifecycle automatically
    ///
    /// ## Python Equivalent
    /// ```python
    /// class App:
    ///     def __init__(self):
    ///         self._container = DependencyContainer()  # Created once, owned by App
    /// ```
    @StateObject private var container = DependencyContainer()
    
    /// App delegate adapter for handling app lifecycle events.
    ///
    /// ## Purpose
    /// Some iOS features require an "App Delegate" - a class that responds to
    /// system events like "app launched", "app going to background", etc.
    ///
    /// ## Python Equivalent
    /// Like registering event handlers:
    /// ```python
    /// app.on_launch(handle_launch)
    /// app.on_background(handle_background)
    /// ```
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    // MARK: - Body
    
    /// The root scene of the application.
    ///
    /// ## What is a Scene?
    /// A Scene is a container for your app's UI. On iPhone, you typically have
    /// one scene (the full screen). On iPad/Mac, you might have multiple windows.
    ///
    /// ## Python Equivalent
    /// Think of it as the main window in a GUI framework:
    /// ```python
    /// def build_ui(self):
    ///     window = Window()
    ///     window.set_content(MainView())
    ///     return window
    /// ```
    var body: some Scene {
        WindowGroup {
            // The root view with all dependencies injected via environment
            RootView()
                // Inject the entire container into the environment
                // Child views can access it via @EnvironmentObject
                .environmentObject(container)
                // Inject individual services for convenience
                .environmentObject(container.speechService)
                .environmentObject(container.documentRepository)
                .environmentObject(container.settingsManager)
                .environmentObject(container.importService)
                // Apply global appearance settings
                .onAppear {
                    configureGlobalAppearance()
                }
        }
    }
    
    // MARK: - Configuration
    
    /// Configures global UI appearance settings.
    ///
    /// ## Purpose
    /// Sets up app-wide styling that applies to all screens:
    /// - Navigation bar appearance
    /// - Tab bar appearance
    /// - Tint colors
    ///
    /// ## Python Equivalent
    /// Like setting global CSS or theme variables:
    /// ```python
    /// def configure_theme():
    ///     Theme.set_primary_color("#007AFF")
    ///     Theme.set_navigation_style(NavigationStyle.LARGE_TITLE)
    /// ```
    private func configureGlobalAppearance() {
        // Configure navigation bar
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithDefaultBackground()
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        
        // Configure tab bar
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithDefaultBackground()
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance
    }
}

// MARK: - App Delegate
/// Handles application lifecycle events that require UIKit integration.
///
/// ## Why Do We Need This?
/// Some iOS features (like audio background mode, push notifications) require
/// the older UIKit lifecycle methods. This adapter bridges SwiftUI and UIKit.
///
/// ## Python Equivalent
/// Like implementing lifecycle hooks:
/// ```python
/// class AppDelegate:
///     def on_launch(self, options: dict) -> bool:
///         self.configure_audio_session()
///         return True
/// ```
class AppDelegate: NSObject, UIApplicationDelegate {
    
    /// Called when the application finishes launching.
    ///
    /// ## Purpose
    /// - Configure audio session for background playback
    /// - Set up crash reporting
    /// - Initialize analytics
    /// - Register for push notifications
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Configure audio session for speech playback
        configureAudioSession()
        return true
    }
    
    /// Configures the audio session for text-to-speech playback.
    ///
    /// ## What is an Audio Session?
    /// iOS requires apps to declare how they use audio:
    /// - `.playback` = We play audio (not just system sounds)
    /// - This allows audio to continue when screen is locked
    /// - This allows audio to mix/duck with other apps
    ///
    /// ## Python Equivalent
    /// Like configuring a media player:
    /// ```python
    /// audio_config = AudioConfig(
    ///     category=AudioCategory.PLAYBACK,
    ///     mode=AudioMode.SPOKEN_AUDIO,
    ///     options=[AudioOption.DUCK_OTHERS]
    /// )
    /// AudioSession.configure(audio_config)
    /// ```
    private func configureAudioSession() {
        let audioSession = AVAudioSession.sharedInstance()
        
        // Try multiple configurations, from most feature-rich to most basic
        let configurations: [(AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)] = [
            // First try: Optimal for spoken audio with background playback
            (.playback, .spokenAudio, [.duckOthers, .interruptSpokenAudioAndMixWithOthers]),
            // Fallback 1: Without mixing option
            (.playback, .spokenAudio, [.duckOthers]),
            // Fallback 2: Simple playback (works for background)
            (.playback, .default, []),
            // Fallback 3: Most basic (might not work in background)
            (.ambient, .default, [])
        ]
        
        for (index, config) in configurations.enumerated() {
            do {
                try audioSession.setCategory(config.0, mode: config.1, options: config.2)
                try audioSession.setActive(true)
                
                #if DEBUG
                if index == 0 {
                    print("✅ Audio session configured for background playback")
                    print("   - Category: playback")
                    print("   - Mode: spokenAudio")
                } else {
                    print("✅ Audio session configured (fallback \(index))")
                }
                #endif
                return  // Success! Exit the function
                
            } catch {
                #if DEBUG
                print("⚠️ Audio config \(index) failed: \(error.localizedDescription)")
                #endif
                // Continue to next fallback
            }
        }
        
        // All configurations failed
        print("❌ All audio session configurations failed - background playback may not work")
    }
}
