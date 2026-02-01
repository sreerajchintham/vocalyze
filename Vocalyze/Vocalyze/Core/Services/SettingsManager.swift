// MARK: - File Header
// ═══════════════════════════════════════════════════════════════════════════════
// SettingsManager.swift
// Vocalyze
//
// DESCRIPTION:
// Manages user preferences and app settings with automatic persistence.
// Uses @AppStorage for automatic UserDefaults synchronization.
//
// PYTHON EQUIVALENT:
// ```python
// import json
// from pathlib import Path
//
// class SettingsManager:
//     def __init__(self, config_path: Path = None):
//         self._config_path = config_path or Path.home() / ".speechify" / "settings.json"
//         self._settings = self._load_settings()
//
//     def _load_settings(self) -> dict:
//         if self._config_path.exists():
//             return json.loads(self._config_path.read_text())
//         return self._default_settings()
//
//     def _save_settings(self):
//         self._config_path.parent.mkdir(parents=True, exist_ok=True)
//         self._config_path.write_text(json.dumps(self._settings, indent=2))
//
//     @property
//     def playback_rate(self) -> float:
//         return self._settings.get("playback_rate", 0.5)
//
//     @playback_rate.setter
//     def playback_rate(self, value: float):
//         self._settings["playback_rate"] = value
//         self._save_settings()
// ```
// ═══════════════════════════════════════════════════════════════════════════════

import Foundation
import SwiftUI
import AVFoundation

// MARK: - Settings Manager
/// Manages user preferences and app settings.
///
/// ## @AppStorage
/// Properties marked with `@AppStorage` are automatically:
/// - Persisted to UserDefaults
/// - Restored on app launch
/// - Synchronized across app extensions (if using app groups)
///
/// When you set a value, it's automatically saved. No manual save needed!
///
/// ## Thread Safety
/// `@MainActor` ensures all property access happens on the main thread.
@MainActor
final class SettingsManager: ObservableObject, SettingsManagerProtocol {
    
    // MARK: - Speech Settings
    
    /// Identifier of the user's preferred voice.
    ///
    /// ## @AppStorage Explained
    /// `@AppStorage("key")` creates a property that:
    /// 1. Reads from UserDefaults with key "key"
    /// 2. Writes to UserDefaults when changed
    /// 3. Notifies SwiftUI views to update
    ///
    /// It's like a Python property with automatic persistence:
    /// ```python
    /// @property
    /// def preferred_voice_id(self):
    ///     return self.user_defaults.get("preferredVoiceId")
    ///
    /// @preferred_voice_id.setter
    /// def preferred_voice_id(self, value):
    ///     self.user_defaults["preferredVoiceId"] = value
    ///     self.user_defaults.sync()
    ///     self.notify_observers()
    /// ```
    @AppStorage("preferredVoiceId") var preferredVoiceId: String?
    
    /// Default playback rate (0.0 to 1.0).
    ///
    /// ## Why Double instead of Float?
    /// @AppStorage only supports specific types: Bool, Int, Double, String, URL, Data.
    /// Float is NOT supported, so we use Double and convert when needed.
    @AppStorage("defaultPlaybackRate") var defaultPlaybackRate: Double = Double(AVSpeechUtteranceDefaultSpeechRate)
    
    /// Whether to automatically scroll to keep current word visible.
    @AppStorage("autoScrollEnabled") var autoScrollEnabled: Bool = true
    
    /// Whether to highlight the current word during playback.
    @AppStorage("highlightCurrentWord") var highlightCurrentWord: Bool = true
    
    // MARK: - Appearance Settings
    
    /// Selected color scheme (light/dark/system).
    ///
    /// ## Storing Enums
    /// `@AppStorage` works with `RawRepresentable` enums.
    /// The enum's raw value (String) is stored, not the enum itself.
    @AppStorage("colorScheme") var colorScheme: AppColorScheme = .system
    
    /// App accent color.
    @AppStorage("accentColorName") var accentColorName: String = "blue"
    
    /// Font size multiplier (1.0 = default).
    @AppStorage("fontSizeMultiplier") var fontSizeMultiplier: Double = 1.0
    
    /// Reading theme for the reader view (light/sepia/dark/midnight).
    @AppStorage("readingTheme") var readingTheme: ReadingTheme = .light
    
    /// Line spacing multiplier for reader (1.0 = default, 1.5 = 150%).
    @AppStorage("lineSpacingMultiplier") var lineSpacingMultiplier: Double = 1.4
    
    /// Reader font family name.
    @AppStorage("readerFontFamily") var readerFontFamily: String = "Georgia"
    
    // MARK: - Playback Settings
    
    /// Whether to continue playback when app goes to background.
    @AppStorage("backgroundPlaybackEnabled") var backgroundPlaybackEnabled: Bool = true
    
    /// Whether to pause when headphones are disconnected.
    @AppStorage("pauseOnHeadphonesDisconnect") var pauseOnHeadphonesDisconnect: Bool = true
    
    /// Sleep timer duration in minutes (0 = disabled).
    @AppStorage("sleepTimerMinutes") var sleepTimerMinutes: Int = 0
    
    // MARK: - Interaction Settings
    
    /// Whether haptic feedback is enabled.
    @AppStorage("hapticFeedbackEnabled") var hapticFeedbackEnabled: Bool = true
    
    /// Skip interval in seconds for forward/backward buttons.
    @AppStorage("skipIntervalSeconds") var skipIntervalSeconds: Int = 15
    
    // MARK: - Onboarding
    
    /// Whether the user has completed onboarding.
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding: Bool = false
    
    /// Number of times the app has been launched.
    @AppStorage("launchCount") var launchCount: Int = 0
    
    // MARK: - Initialization
    
    init() {
        // Increment launch count
        launchCount += 1
        
        #if DEBUG
        print("⚙️ SettingsManager initialized (launch #\(launchCount))")
        #endif
    }
    
    // MARK: - Computed Properties
    
    /// The preferred voice object.
    var preferredVoice: AVSpeechSynthesisVoice? {
        guard let id = preferredVoiceId else { return nil }
        return AVSpeechSynthesisVoice.speechVoices().first { $0.identifier == id }
    }
    
    /// Skip interval in characters (for text navigation).
    var skipIntervalCharacters: Int {
        // Approximate: 150 words/min, 5 chars/word = 750 chars/min = 12.5 chars/sec
        skipIntervalSeconds * 13
    }
    
    // MARK: - Methods
    
    /// Reset all settings to defaults.
    ///
    /// ## Implementation
    /// We can't just set properties to nil because @AppStorage
    /// requires concrete default values. Instead, we set each
    /// property to its intended default.
    func resetToDefaults() {
        preferredVoiceId = nil
        defaultPlaybackRate = Double(AVSpeechUtteranceDefaultSpeechRate)
        autoScrollEnabled = true
        highlightCurrentWord = true
        colorScheme = .system
        accentColorName = "blue"
        fontSizeMultiplier = 1.0
        backgroundPlaybackEnabled = true
        pauseOnHeadphonesDisconnect = true
        sleepTimerMinutes = 0
        hapticFeedbackEnabled = true
        skipIntervalSeconds = 15
        readingTheme = .light
        lineSpacingMultiplier = 1.4
        readerFontFamily = "Georgia"
        
        #if DEBUG
        print("⚙️ Settings reset to defaults")
        #endif
    }
    
    /// Provide haptic feedback if enabled.
    ///
    /// ## Haptic Types
    /// - `.success`: Positive confirmation
    /// - `.warning`: Attention needed
    /// - `.error`: Something went wrong
    /// - `.selection`: Item selected
    func haptic(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard hapticFeedbackEnabled else { return }
        
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(type)
    }
    
    /// Provide selection haptic feedback.
    func selectionHaptic() {
        guard hapticFeedbackEnabled else { return }
        
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }
}

// MARK: - Reading Theme
/// Theme options for the reader view, optimized for comfortable reading.
enum ReadingTheme: String, CaseIterable, Identifiable {
    case light = "light"
    case sepia = "sepia"
    case dark = "dark"
    case midnight = "midnight"
    
    var id: String { rawValue }
    
    var displayName: String {
        switch self {
        case .light: return "Light"
        case .sepia: return "Sepia"
        case .dark: return "Dark"
        case .midnight: return "Midnight"
        }
    }
    
    var icon: String {
        switch self {
        case .light: return "sun.max.fill"
        case .sepia: return "book.fill"
        case .dark: return "moon.fill"
        case .midnight: return "moon.stars.fill"
        }
    }
    
    /// Background color for the theme
    var backgroundColor: Color {
        switch self {
        case .light: return Color(red: 1.0, green: 1.0, blue: 1.0)
        case .sepia: return Color(red: 0.98, green: 0.95, blue: 0.87)
        case .dark: return Color(red: 0.15, green: 0.15, blue: 0.17)
        case .midnight: return Color(red: 0.05, green: 0.05, blue: 0.08)
        }
    }
    
    /// Primary text color for the theme
    var textColor: Color {
        switch self {
        case .light: return Color(red: 0.1, green: 0.1, blue: 0.1)
        case .sepia: return Color(red: 0.3, green: 0.25, blue: 0.18)
        case .dark: return Color(red: 0.9, green: 0.9, blue: 0.9)
        case .midnight: return Color(red: 0.75, green: 0.75, blue: 0.8)
        }
    }
    
    /// Secondary text color (for metadata, etc.)
    var secondaryTextColor: Color {
        switch self {
        case .light: return Color(red: 0.4, green: 0.4, blue: 0.4)
        case .sepia: return Color(red: 0.5, green: 0.45, blue: 0.38)
        case .dark: return Color(red: 0.6, green: 0.6, blue: 0.6)
        case .midnight: return Color(red: 0.5, green: 0.5, blue: 0.55)
        }
    }
    
    /// Accent color for highlights and controls
    var accentColor: Color {
        switch self {
        case .light: return Color(red: 0.2, green: 0.5, blue: 0.9)
        case .sepia: return Color(red: 0.7, green: 0.45, blue: 0.2)
        case .dark: return Color(red: 0.4, green: 0.7, blue: 1.0)
        case .midnight: return Color(red: 0.5, green: 0.6, blue: 0.9)
        }
    }
    
    /// Word highlight background color
    var highlightColor: Color {
        switch self {
        case .light: return Color.yellow.opacity(0.6)
        case .sepia: return Color.orange.opacity(0.4)
        case .dark: return Color.yellow.opacity(0.4)
        case .midnight: return Color.blue.opacity(0.4)
        }
    }
    
    /// Surface color for cards and controls
    var surfaceColor: Color {
        switch self {
        case .light: return Color(red: 0.97, green: 0.97, blue: 0.98)
        case .sepia: return Color(red: 0.95, green: 0.91, blue: 0.82)
        case .dark: return Color(red: 0.2, green: 0.2, blue: 0.22)
        case .midnight: return Color(red: 0.1, green: 0.1, blue: 0.13)
        }
    }
    
    /// Divider color
    var dividerColor: Color {
        switch self {
        case .light: return Color(red: 0.9, green: 0.9, blue: 0.9)
        case .sepia: return Color(red: 0.85, green: 0.8, blue: 0.7)
        case .dark: return Color(red: 0.3, green: 0.3, blue: 0.32)
        case .midnight: return Color(red: 0.15, green: 0.15, blue: 0.18)
        }
    }
}
