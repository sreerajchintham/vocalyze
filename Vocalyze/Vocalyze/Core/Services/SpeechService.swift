// MARK: - File Header
// ═══════════════════════════════════════════════════════════════════════════════
// SpeechService.swift
// Vocalyze
//
// DESCRIPTION:
// Production-grade text-to-speech service using AVFoundation.
// This is the core engine that converts text to spoken audio.
//
// ARCHITECTURE:
// ┌─────────────────────────────────────────────────────────────────────────────┐
// │                           SpeechService                                     │
// │  ┌─────────────────┐    ┌─────────────────┐    ┌─────────────────┐         │
// │  │ AVSpeechSynth   │───►│ AVAudioSession  │───►│ System Audio    │         │
// │  │ (Text→Speech)   │    │ (Audio Config)  │    │ (Output)        │         │
// │  └────────┬────────┘    └─────────────────┘    └─────────────────┘         │
// │           │                                                                 │
// │           ▼                                                                 │
// │  ┌─────────────────┐                                                        │
// │  │ Delegate        │ ← Callbacks for speech events                          │
// │  │ (willSpeak,     │   (current word, start, stop, etc.)                   │
// │  │  didFinish)     │                                                        │
// │  └─────────────────┘                                                        │
// └─────────────────────────────────────────────────────────────────────────────┘
//
// PYTHON EQUIVALENT:
// ```python
// import pyttsx3
// from typing import Callable, Optional
//
// class SpeechService:
//     def __init__(self):
//         self.engine = pyttsx3.init()
//         self.engine.setProperty('rate', 150)
//         self._is_speaking = False
//
//     def speak(self, text: str, on_word: Callable[[str], None] = None):
//         self._is_speaking = True
//         if on_word:
//             self.engine.connect('started-word', on_word)
//         self.engine.say(text)
//         self.engine.runAndWait()
//         self._is_speaking = False
// ```
// ═══════════════════════════════════════════════════════════════════════════════

import Foundation
import AVFoundation
import Combine
import MediaPlayer  // For MPRemoteCommandCenter (AirPods/Bluetooth) and MPNowPlayingInfoCenter (Lock Screen)

// MARK: - Speech Service
/// Production-grade text-to-speech service.
///
/// ## Overview
/// `SpeechService` wraps Apple's `AVSpeechSynthesizer` to provide:
/// - Text-to-speech playback
/// - Play/Pause/Stop controls
/// - Speed adjustment
/// - Voice selection
/// - Word-by-word progress tracking
///
/// ## Thread Safety
/// The `@MainActor` attribute ensures all property access and method calls
/// happen on the main thread, preventing race conditions with UI updates.
///
/// ## Reactive Updates
/// As an `ObservableObject`, this service can be observed by SwiftUI views.
/// `@Published` properties trigger automatic UI updates when changed.
///
/// ## Python Equivalent
/// ```python
/// from dataclasses import dataclass, field
/// from typing import List, Optional, Callable
/// import pyttsx3
///
/// @dataclass
/// class SpeechService:
///     _engine: Any = field(default_factory=pyttsx3.init)
///     _is_speaking: bool = False
///     _is_paused: bool = False
///     _rate: float = 0.5
///     _current_word: str = ""
///     _current_position: int = 0
///     _observers: List[Callable] = field(default_factory=list)
///
///     def add_observer(self, callback: Callable):
///         self._observers.append(callback)
///
///     def _notify_observers(self):
///         for callback in self._observers:
///             callback(self)
/// ```
@MainActor
final class SpeechService: NSObject, ObservableObject, SpeechServiceProtocol {
    
    // MARK: - Published Properties (Observable State)
    
    /// Whether the service is currently speaking.
    ///
    /// ## @Published
    /// When this property changes, any SwiftUI view observing this object
    /// will automatically re-render. This is similar to:
    ///
    /// ```python
    /// @property
    /// def is_speaking(self):
    ///     return self._is_speaking
    ///
    /// @is_speaking.setter
    /// def is_speaking(self, value):
    ///     self._is_speaking = value
    ///     self.notify_observers()  # Trigger UI update
    /// ```
    @Published private(set) var isSpeaking: Bool = false
    
    /// Whether playback is paused.
    @Published private(set) var isPaused: Bool = false
    
    /// Playback rate (0.0 to 1.0, where 0.5 is normal speed).
    ///
    /// ## Rate Mapping
    /// AVSpeechUtterance uses a non-linear scale:
    /// - 0.0 = Very slow
    /// - 0.5 = Normal
    /// - 1.0 = Very fast
    ///
    /// NOTE: Do NOT add didSet here - it causes crashes with @Published.
    /// Clamping is done in setRate() instead.
    @Published var rate: Float = AVSpeechUtteranceDefaultSpeechRate
    
    /// The word currently being spoken.
    @Published private(set) var currentWord: String = ""
    
    /// Current character position in the text (relative to full text).
    @Published private(set) var currentPosition: Int = 0
    
    /// The full text being spoken (for progress calculation).
    @Published private(set) var currentText: String = ""
    
    /// Starting offset when speaking from a position (for progress calculation).
    private var startingOffset: Int = 0
    
    // MARK: - UI Update Debouncing (Performance Optimization)
    /// Internal position tracking (updated on every word, not debounced).
    /// Used for accurate seeking/jumping.
    private var _internalPosition: Int = 0
    private var _internalWord: String = ""
    
    /// Debounce timer for UI updates - reduces main thread load
    private var uiUpdateTimer: Timer?
    
    /// Minimum interval between UI updates (in seconds)
    /// Higher = better performance, lower = smoother highlighting
    private let uiUpdateInterval: TimeInterval = 0.15  // ~6-7 updates per second instead of ~20+
    
    /// Available voices for text-to-speech.
    @Published private(set) var availableVoices: [AVSpeechSynthesisVoice] = []
    
    /// The currently selected voice.
    @Published var selectedVoice: AVSpeechSynthesisVoice?
    
    /// Error message if something goes wrong.
    @Published private(set) var errorMessage: String?
    
    /// Whether the user is in a view with full playback controls (hides mini player).
    /// Set to true by ReaderView, false when leaving.
    @Published var isInReaderView: Bool = false
    
    /// The title of the document currently being played (for mini player display).
    @Published var currentDocumentTitle: String = ""
    
    /// The ID of the document currently being played (for navigation from mini player).
    @Published var currentDocumentId: UUID?
    
    // MARK: - Private Properties
    
    /// The underlying speech synthesizer.
    ///
    /// ## What is AVSpeechSynthesizer?
    /// Apple's built-in text-to-speech engine. It handles:
    /// - Converting text to audio
    /// - Managing audio playback
    /// - Providing callbacks for speech events
    private let synthesizer = AVSpeechSynthesizer()
    
    /// Cancellables for Combine subscriptions.
    ///
    /// ## What is Combine?
    /// Apple's reactive framework (like RxPython or reactive extensions).
    /// We use it to manage subscriptions that need cleanup.
    private var cancellables = Set<AnyCancellable>()
    
    /// Queue for preparing utterances without blocking the main thread.
    private let preparationQueue = DispatchQueue(label: "com.speechify.preparation")
    
    /// Whether playback was interrupted by another app (e.g., YouTube starting audio).
    /// Used to auto-resume when the interruption ends.
    private var wasPlayingBeforeInterruption: Bool = false
    
    /// GUARDRAIL: Tracks if remote commands are already registered.
    /// This is CRITICAL to prevent the Speechify bug where multiple handlers
    /// cause multiple audio sources to play when tapping AirPods.
    /// We register ONCE in init and never again.
    private var remoteCommandsRegistered: Bool = false
    
    /// Timer for updating now playing progress on lock screen.
    /// 
    /// ## Why `nonisolated(unsafe)`?
    /// In Swift 6, `deinit` is always nonisolated (can run on any thread).
    /// `Timer` is not `Sendable`, so accessing it from nonisolated context is an error.
    /// We use `nonisolated(unsafe)` because:
    /// 1. All other access to this property is via @MainActor methods (safe)
    /// 2. We need to clean up the timer in `deinit` to prevent leaks
    /// 3. We manually ensure thread-safe access patterns
    private nonisolated(unsafe) var nowPlayingTimer: Timer?
    
    /// Timer for sleep functionality (auto-stop after X minutes).
    ///
    /// ## Why `nonisolated(unsafe)`?
    /// Same reasoning as `nowPlayingTimer` - needed for cleanup in nonisolated `deinit`
    /// while maintaining @MainActor isolation for all other access.
    private nonisolated(unsafe) var sleepTimer: Timer?
    
    /// Time remaining on sleep timer (for UI display).
    @Published private(set) var sleepTimerRemaining: TimeInterval = 0
    
    // MARK: - Initialization
    
    /// Creates a new speech service.
    ///
    /// ## Setup Steps
    /// 1. Call super.init() (required for NSObject)
    /// 2. Configure the synthesizer delegate
    /// 3. Load available voices
    /// 4. Set default voice
    /// 5. Register for audio interruption notifications
    override init() {
        super.init()
        setupSynthesizer()
        loadVoices()
        setupAudioInterruptionHandling()
        setupHeadphoneRouteChangeHandling()
        setupRemoteCommandCenter()
        setupBackgroundHandling()
        
        #if DEBUG
        print("🔊 SpeechService initialized")
        print("   - Available voices: \(availableVoices.count)")
        print("   - Selected voice: \(selectedVoice?.name ?? "None")")
        print("   - Remote commands: registered")
        print("   - Headphone monitoring: active")
        #endif
    }
    
    deinit {
        // Clean up notification observer
        NotificationCenter.default.removeObserver(self)
        // Clean up timers
        nowPlayingTimer?.invalidate()
        nowPlayingTimer = nil
        sleepTimer?.invalidate()
        sleepTimer = nil
        // Clear now playing info
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
    
    // MARK: - Setup Methods
    
    /// Configures the speech synthesizer.
    private func setupSynthesizer() {
        // Set self as delegate to receive speech events
        synthesizer.delegate = self
    }
    
    /// Sets up handling for audio interruptions from other apps.
    ///
    /// ## How It Works
    /// When another app (YouTube, Spotify, etc.) starts playing audio, iOS sends
    /// an interruption notification. We pause playback and remember we were playing.
    /// When the interruption ends, we can optionally resume.
    ///
    /// ## Why This Matters
    /// Without this, our audio might:
    /// - Continue playing over other audio (bad UX)
    /// - Stop permanently when interrupted (also bad UX)
    ///
    /// ## Python Equivalent
    /// ```python
    /// def setup_interruption_handling(self):
    ///     audio_session.on_interruption(self.handle_interruption)
    /// ```
    private func setupAudioInterruptionHandling() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )
        
        #if DEBUG
        print("🔊 Audio interruption handling configured")
        #endif
    }
    
    /// Handles audio interruption notifications from iOS.
    ///
    /// ## Interruption Types
    /// - `.began` - Another app started using audio (pause our playback)
    /// - `.ended` - The interruption ended (optionally resume)
    ///
    /// ## Example Scenarios
    /// - User opens YouTube → We pause
    /// - YouTube video ends → We can resume
    /// - Phone call comes in → We pause
    /// - Call ends → We can resume
    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }
        
        Task { @MainActor in
            switch type {
            case .began:
                // Another app started using audio - pause if we're playing
                if isSpeaking && !isPaused {
                    wasPlayingBeforeInterruption = true
                    pause()
                    #if DEBUG
                    print("🔊 Audio interrupted - pausing playback")
                    #endif
                }
                
            case .ended:
                // Interruption ended - check if we should resume
                if let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                    
                    // Re-activate audio session after interruption
                    activateAudioSessionForPlayback()
                    
                    // Only auto-resume if iOS says we should AND we were playing before
                    if options.contains(.shouldResume) && wasPlayingBeforeInterruption {
                        resume()
                        #if DEBUG
                        print("🔊 Audio interruption ended - resuming playback")
                        #endif
                    }
                } else if wasPlayingBeforeInterruption {
                    // Even if no options, try to re-activate and resume
                    activateAudioSessionForPlayback()
                    resume()
                    #if DEBUG
                    print("🔊 Audio interruption ended (no options) - resuming playback")
                    #endif
                }
                wasPlayingBeforeInterruption = false
                
            @unknown default:
                break
            }
        }
    }
    
    // MARK: - Headphone Route Change Handling
    
    /// Sets up detection for when headphones are disconnected.
    ///
    /// ## Use Case
    /// When user unplugs headphones or Bluetooth disconnects, audio would start
    /// playing through the speaker. This is bad UX in public. We pause instead.
    ///
    /// ## How It Works
    /// iOS sends `AVAudioSession.routeChangeNotification` when audio route changes.
    /// We check if it's an "old device unavailable" reason (headphones unplugged).
    private func setupHeadphoneRouteChangeHandling() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange),
            name: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance()
        )
    }
    
    /// Handles audio route changes (headphones connected/disconnected).
    @objc private func handleRouteChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
            return
        }
        
        Task { @MainActor in
            switch reason {
            case .oldDeviceUnavailable:
                // Headphones were unplugged - pause to prevent speaker blare
                if isSpeaking && !isPaused {
                    pause()
                    #if DEBUG
                    print("🎧 Headphones disconnected - pausing playback")
                    #endif
                }
                
            case .newDeviceAvailable:
                #if DEBUG
                print("🎧 New audio device connected")
                #endif
                // Could optionally auto-resume here, but that might be unexpected
                
            default:
                break
            }
        }
    }
    
    // MARK: - Background Handling
    
    /// Optimize timers when app goes to background/foreground.
    ///
    /// ## Why This Matters
    /// Running timers in the background wastes battery.
    /// We pause the Now Playing timer when backgrounded and resume on foreground.
    private func setupBackgroundHandling() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppWillResignActive),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
    }
    
    /// Tracks if we should auto-resume when app returns to foreground
    /// (in case iOS stopped speech while backgrounded)
    private var shouldResumeOnForeground = false
    private var lastKnownPosition: Int = 0
    private var lastKnownText: String = ""
    
    @objc private func handleAppWillResignActive() {
        // IMPORTANT: Update Now Playing info one final time before backgrounding
        // This ensures the lock screen shows correct info
        if isSpeaking {
            updateNowPlayingInfo()
            
            // Save state in case iOS stops speech while backgrounded
            shouldResumeOnForeground = true
            lastKnownPosition = _internalPosition > 0 ? _internalPosition : currentPosition
            lastKnownText = currentText
        }
        
        // Pause the Now Playing timer to save battery
        // (audio still plays in background, just timer pauses)
        nowPlayingTimer?.invalidate()
        nowPlayingTimer = nil
        
        #if DEBUG
        print("📱 App backgrounding")
        print("   - isSpeaking: \(isSpeaking)")
        print("   - isPaused: \(isPaused)")
        print("   - savedPosition: \(lastKnownPosition)")
        #endif
    }
    
    @objc private func handleAppDidBecomeActive() {
        #if DEBUG
        print("📱 App active")
        print("   - shouldResumeOnForeground: \(shouldResumeOnForeground)")
        print("   - synthesizer.isSpeaking: \(synthesizer.isSpeaking)")
        #endif
        
        // Re-activate audio session
        activateAudioSessionForPlayback()
        
        // Check if we should be playing but speech was stopped by iOS
        if shouldResumeOnForeground && !synthesizer.isSpeaking && !lastKnownText.isEmpty {
            #if DEBUG
            print("🔄 Resuming speech from position \(lastKnownPosition)")
            #endif
            
            // Resume from where we left off
            speak(lastKnownText, from: lastKnownPosition)
        } else if isSpeaking && !isPaused {
            // Just update timer and info
            startNowPlayingTimer()
            updateNowPlayingInfo()
        }
        
        shouldResumeOnForeground = false
    }
    
    // MARK: - Sleep Timer
    
    /// Start a sleep timer that stops playback after the specified minutes.
    ///
    /// - Parameter minutes: Duration in minutes (0 to cancel)
    func setSleepTimer(minutes: Int) {
        // Cancel existing timer
        sleepTimer?.invalidate()
        sleepTimer = nil
        
        guard minutes > 0 else {
            sleepTimerRemaining = 0
            #if DEBUG
            print("😴 Sleep timer cancelled")
            #endif
            return
        }
        
        let totalSeconds = TimeInterval(minutes * 60)
        sleepTimerRemaining = totalSeconds
        
        // Update countdown every second
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                
                self.sleepTimerRemaining -= 1
                
                if self.sleepTimerRemaining <= 0 {
                    self.sleepTimer?.invalidate()
                    self.sleepTimer = nil
                    self.sleepTimerRemaining = 0
                    
                    // Stop playback when timer expires
                    if self.isSpeaking {
                        self.stop()
                        #if DEBUG
                        print("😴 Sleep timer expired - stopping playback")
                        #endif
                    }
                }
            }
        }
        
        #if DEBUG
        print("😴 Sleep timer set for \(minutes) minutes")
        #endif
    }
    
    /// Formatted string for sleep timer remaining (e.g., "15:30")
    var sleepTimerDisplay: String? {
        guard sleepTimerRemaining > 0 else { return nil }
        
        let minutes = Int(sleepTimerRemaining) / 60
        let seconds = Int(sleepTimerRemaining) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    /// Cancel the sleep timer.
    func cancelSleepTimer() {
        setSleepTimer(minutes: 0)
    }
    
    // MARK: - Remote Command Center (AirPods/Bluetooth Controls)
    
    /// Sets up remote command handlers for AirPods, Bluetooth headphones, car systems, etc.
    ///
    /// ## CRITICAL GUARDRAIL
    /// This method can only be called ONCE. The `remoteCommandsRegistered` flag prevents
    /// multiple registrations, which would cause the Speechify bug where multiple audio
    /// sources play simultaneously when tapping AirPods.
    ///
    /// ## Supported Commands
    /// - Play/Pause toggle (single tap on AirPods)
    /// - Play (from lock screen)
    /// - Pause (from lock screen)
    /// - Skip forward 15 seconds (double tap forward)
    /// - Skip backward 15 seconds (double tap back)
    ///
    /// ## Python Equivalent
    /// ```python
    /// def setup_remote_commands(self):
    ///     if self._commands_registered:
    ///         return  # GUARDRAIL: Only register once!
    ///     
    ///     command_center = RemoteCommandCenter.shared()
    ///     command_center.on_play(self.resume)
    ///     command_center.on_pause(self.pause)
    ///     self._commands_registered = True
    /// ```
    private func setupRemoteCommandCenter() {
        // GUARDRAIL: Prevent multiple registrations (causes Speechify bug)
        guard !remoteCommandsRegistered else {
            #if DEBUG
            print("⚠️ Remote commands already registered - skipping (this is intentional)")
            #endif
            return
        }
        
        let commandCenter = MPRemoteCommandCenter.shared()
        
        // Play command (from lock screen "play" button or Siri)
        commandCenter.playCommand.isEnabled = true
        commandCenter.playCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            Task { @MainActor in
                if self.isPaused {
                    self.resume()
                }
            }
            return .success
        }
        
        // Pause command (from lock screen "pause" button)
        commandCenter.pauseCommand.isEnabled = true
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            Task { @MainActor in
                if self.isSpeaking && !self.isPaused {
                    self.pause()
                }
            }
            return .success
        }
        
        // Toggle play/pause (single tap on AirPods, play/pause button on headphones)
        commandCenter.togglePlayPauseCommand.isEnabled = true
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            Task { @MainActor in
                self.togglePlayPause()
            }
            return .success
        }
        
        // Skip forward (double tap forward on AirPods, or skip button)
        commandCenter.skipForwardCommand.isEnabled = true
        commandCenter.skipForwardCommand.preferredIntervals = [15]  // 15 seconds
        commandCenter.skipForwardCommand.addTarget { [weak self] event in
            guard let self = self else { return .commandFailed }
            let seconds = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in
                self.skipForward(seconds: seconds)
            }
            return .success
        }
        
        // Skip backward (double tap back on AirPods, or skip button)
        commandCenter.skipBackwardCommand.isEnabled = true
        commandCenter.skipBackwardCommand.preferredIntervals = [15]  // 15 seconds
        commandCenter.skipBackwardCommand.addTarget { [weak self] event in
            guard let self = self else { return .commandFailed }
            let seconds = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in
                self.skipBackward(seconds: seconds)
            }
            return .success
        }
        
        // Stop command (for completeness)
        commandCenter.stopCommand.isEnabled = true
        commandCenter.stopCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            Task { @MainActor in
                self.stop()
            }
            return .success
        }
        
        // Mark as registered to prevent duplicate handlers
        remoteCommandsRegistered = true
        
        #if DEBUG
        print("🎧 Remote command center configured")
        print("   - Play/Pause: enabled")
        print("   - Skip forward/back: 15 seconds")
        #endif
    }
    
    /// Toggles between play and pause states.
    /// Called by AirPods single tap and other play/pause buttons.
    func togglePlayPause() {
        if isPaused {
            resume()
        } else if isSpeaking {
            pause()
        }
    }
    
    /// Skips forward by the specified number of seconds.
    /// Called by AirPods double-tap forward.
    func skipForward(seconds: TimeInterval) {
        guard !currentText.isEmpty else { return }
        
        // Estimate characters per second (rough: ~15 characters per second at normal rate)
        let charsPerSecond = 15.0 * Double(rate / AVSpeechUtteranceDefaultSpeechRate)
        let charsToSkip = Int(seconds * charsPerSecond)
        
        let newPosition = min(currentPosition + charsToSkip, currentText.count - 1)
        
        if newPosition > currentPosition {
            // Restart from new position
            let textToSpeak = String(currentText.dropFirst(newPosition))
            stop()
            speak(textToSpeak)
            startingOffset = newPosition
            currentPosition = newPosition
            
            #if DEBUG
            print("⏩ Skipped forward \(Int(seconds))s to position \(newPosition)")
            #endif
        }
    }
    
    /// Skips backward by the specified number of seconds.
    /// Called by AirPods double-tap backward.
    func skipBackward(seconds: TimeInterval) {
        guard !currentText.isEmpty else { return }
        
        // Estimate characters per second
        let charsPerSecond = 15.0 * Double(rate / AVSpeechUtteranceDefaultSpeechRate)
        let charsToSkip = Int(seconds * charsPerSecond)
        
        let newPosition = max(currentPosition - charsToSkip, 0)
        
        // Restart from new position
        let textToSpeak = String(currentText.dropFirst(newPosition))
        stop()
        speak(textToSpeak)
        startingOffset = newPosition
        currentPosition = newPosition
        
        #if DEBUG
        print("⏪ Skipped backward \(Int(seconds))s to position \(newPosition)")
        #endif
    }
    
    // MARK: - Now Playing Info (Lock Screen Display)
    
    /// Updates the Now Playing info shown on the lock screen and Control Center.
    ///
    /// ## What Gets Displayed
    /// - Document title
    /// - "Author" (shows "Audiobook" or actual author if available)
    /// - Progress bar showing current position
    /// - Playback rate
    ///
    /// ## When To Call
    /// - When starting playback
    /// - When pausing/resuming
    /// - Periodically during playback (via timer)
    /// - When stopping
    func updateNowPlayingInfo() {
        var nowPlayingInfo = [String: Any]()
        
        // Title - use document title or fallback
        nowPlayingInfo[MPMediaItemPropertyTitle] = currentDocumentTitle.isEmpty ? "Audiobook" : currentDocumentTitle
        
        // Artist/Author
        nowPlayingInfo[MPMediaItemPropertyArtist] = "Vocalyze"
        
        // Media type
        nowPlayingInfo[MPMediaItemPropertyMediaType] = MPMediaType.audioBook.rawValue
        
        // Duration (estimate based on character count)
        // Rough estimate: 15 characters per second at normal rate
        let estimatedDuration = Double(currentText.count) / 15.0
        nowPlayingInfo[MPMediaItemPropertyPlaybackDuration] = estimatedDuration
        
        // Current position
        let currentTime = Double(currentPosition) / 15.0
        nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        
        // Playback rate (0 if paused, actual rate if playing)
        let playbackRate = (isSpeaking && !isPaused) ? Double(rate / AVSpeechUtteranceDefaultSpeechRate) : 0.0
        nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = playbackRate
        
        // Default playback rate (for calculating time when scrubbing)
        nowPlayingInfo[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0
        
        // Apply to system
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
    }
    
    /// Starts a timer to periodically update Now Playing info.
    /// This keeps the lock screen progress bar moving smoothly.
    private func startNowPlayingTimer() {
        // Invalidate existing timer
        nowPlayingTimer?.invalidate()
        
        // Update every 5 seconds
        nowPlayingTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateNowPlayingInfo()
            }
        }
    }
    
    /// Stops the Now Playing update timer.
    private func stopNowPlayingTimer() {
        nowPlayingTimer?.invalidate()
        nowPlayingTimer = nil
    }
    
    /// Clears the Now Playing info from lock screen.
    private func clearNowPlayingInfo() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        stopNowPlayingTimer()
    }
    
    /// Loads available voices from the system.
    ///
    /// ## Voice Quality Tiers (iOS)
    /// - `.default` - Basic, robotic (always available)
    /// - `.enhanced` - Better quality (must download in Settings)
    /// - `.premium` - Best/Siri-quality (must download in Settings)
    ///
    /// Users can download better voices at:
    /// Settings → Accessibility → Spoken Content → Voices
    private func loadVoices() {
        // Get all system voices
        let allVoices = AVSpeechSynthesisVoice.speechVoices()
        
        // Filter to English voices and sort by quality (best first)
        availableVoices = allVoices
            .filter { $0.language.hasPrefix("en") }
            .sorted { voice1, voice2 in
                // Premium > Enhanced > Default
                if voice1.quality != voice2.quality {
                    return voice1.quality.rawValue > voice2.quality.rawValue
                }
                return voice1.name < voice2.name
            }
        
        // Set default voice with preference: Premium > Enhanced > Default
        // Premium quality (iOS 16+)
        if let premiumVoice = availableVoices.first(where: { $0.quality.rawValue >= 3 }) {
            selectedVoice = premiumVoice
            #if DEBUG
            print("   🌟 Selected premium voice: \(premiumVoice.name)")
            #endif
        }
        // Enhanced quality
        else if let enhancedVoice = availableVoices.first(where: { $0.quality == .enhanced }) {
            selectedVoice = enhancedVoice
            #if DEBUG
            print("   ✨ Selected enhanced voice: \(enhancedVoice.name)")
            #endif
        }
        // Default quality
        else {
            selectedVoice = availableVoices.first
            #if DEBUG
            print("   ⚠️ No enhanced voices found. Download better voices in Settings → Accessibility → Spoken Content → Voices")
            #endif
        }
    }
    
    /// Returns the quality label for a voice
    func qualityLabel(for voice: AVSpeechSynthesisVoice) -> String {
        switch voice.quality.rawValue {
        case 3...: return "Premium"  // Siri-quality
        case 2: return "Enhanced"
        default: return "Default"
        }
    }
    
    /// Returns voices grouped by quality
    var voicesByQuality: [(quality: String, voices: [AVSpeechSynthesisVoice])] {
        let premium = availableVoices.filter { $0.quality.rawValue >= 3 }
        let enhanced = availableVoices.filter { $0.quality == .enhanced }
        let standard = availableVoices.filter { $0.quality == .default }
        
        var groups: [(String, [AVSpeechSynthesisVoice])] = []
        if !premium.isEmpty { groups.append(("Premium (Best)", premium)) }
        if !enhanced.isEmpty { groups.append(("Enhanced", enhanced)) }
        if !standard.isEmpty { groups.append(("Default", standard)) }
        return groups
    }
    
    /// Check if user has any high-quality voices installed
    var hasHighQualityVoices: Bool {
        availableVoices.contains { $0.quality.rawValue >= 2 }
    }
    
    // MARK: - Public Methods
    
    /// Start speaking the given text.
    ///
    /// ## Implementation
    /// 1. Stop any current speech
    /// 2. Create an utterance (speech script)
    /// 3. Configure rate and voice
    /// 4. Start speaking
    ///
    /// ## Python Equivalent
    /// ```python
    /// def speak(self, text: str):
    ///     self.stop()
    ///     self.current_text = text
    ///     self.current_position = 0
    ///
    ///     utterance = Utterance(text)
    ///     utterance.rate = self.rate
    ///     utterance.voice = self.selected_voice
    ///
    ///     self.synthesizer.speak(utterance)
    ///     self._is_speaking = True
    /// ```
    ///
    /// - Parameter text: The text to speak.
    func speak(_ text: String) {
        // Stop any current speech
        stop()
        
        // Validate input
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Cannot speak empty text"
            return
        }
        
        // Store the text
        currentText = text
        currentPosition = 0
        startingOffset = 0  // Reset offset when starting from beginning
        errorMessage = nil
        
        // Create utterance
        let utterance = AVSpeechUtterance(string: text)
        
        // Configure utterance
        utterance.rate = rate
        utterance.pitchMultiplier = 1.0  // Normal pitch
        utterance.volume = 1.0           // Full volume
        utterance.preUtteranceDelay = 0.1  // Small delay before starting
        utterance.postUtteranceDelay = 0.1 // Small delay after finishing
        
        // Set voice
        if let voice = selectedVoice {
            utterance.voice = voice
        }
        
        // Start speaking
        synthesizer.speak(utterance)
        isSpeaking = true
        isPaused = false
        
        // Update lock screen / Control Center
        updateNowPlayingInfo()
        startNowPlayingTimer()
        
        #if DEBUG
        print("🔊 Speaking: \"\(text.prefix(50))...\"")
        #endif
    }
    
    /// Speak from a specific position in the text.
    ///
    /// - Parameters:
    ///   - text: The full text.
    ///   - position: The character position to start from.
    func speak(_ text: String, from position: Int) {
        #if DEBUG
        print("🔊 speak(from: \(position)) called, text length: \(text.count)")
        #endif
        
        guard position >= 0 && position < text.count else {
            #if DEBUG
            print("⚠️ Invalid position, speaking from beginning")
            #endif
            speak(text)
            return
        }
        
        // Store the FULL text for progress calculation
        currentText = text
        
        // Remember the starting position offset
        startingOffset = position
        currentPosition = position
        
        // Initialize internal position to prevent reset on pause
        _internalPosition = position
        _internalWord = ""
        
        #if DEBUG
        print("🔊 Extracting remaining text from position \(position)...")
        #endif
        
        // Get text from position to end for speaking
        let startIndex = text.index(text.startIndex, offsetBy: position)
        let remainingText = String(text[startIndex...])
        
        #if DEBUG
        print("🔊 Extracted \(remainingText.count) chars, calling speakInternal...")
        #endif
        
        // Speak only the remaining text
        speakInternal(remainingText)
    }
    
    /// Internal method to speak text without resetting currentText.
    private func speakInternal(_ text: String) {
        // Stop any current speech
        synthesizer.stopSpeaking(at: .immediate)
        
        // Validate input
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Cannot speak empty text"
            #if DEBUG
            print("❌ Cannot speak empty text")
            #endif
            return
        }
        
        errorMessage = nil
        
        // IMPORTANT: Activate audio session before starting speech
        // This is critical for background playback and Control Center integration
        activateAudioSessionForPlayback()
        
        // Create utterance
        let utterance = AVSpeechUtterance(string: text)
        
        // Configure utterance
        utterance.rate = rate
        utterance.pitchMultiplier = 1.0
        utterance.volume = 1.0
        utterance.preUtteranceDelay = 0.0  // Reduced delay for quicker start
        utterance.postUtteranceDelay = 0.0
        
        // Set voice
        if let voice = selectedVoice {
            utterance.voice = voice
            #if DEBUG
            print("🎤 Using voice: \(voice.name)")
            #endif
        } else {
            #if DEBUG
            print("⚠️ No voice selected, using system default")
            #endif
        }
        
        #if DEBUG
        print("🔊 Starting speech: \"\(text.prefix(50))...\" (rate: \(rate))")
        #endif
        
        // Update state BEFORE starting speech
        isSpeaking = true
        isPaused = false
        
        // Update lock screen / Control Center BEFORE speech starts
        // This ensures the Now Playing info is visible immediately
        updateNowPlayingInfo()
        startNowPlayingTimer()
        
        // Start speaking
        synthesizer.speak(utterance)
    }
    
    /// Activates the audio session for speech playback.
    /// This is critical for background playback and Control Center integration.
    private func activateAudioSessionForPlayback() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            
            // Category: .playback - allows audio to play when app is in background
            // Mode: .spokenAudio - optimized for speech, auto-pauses others and resumes after
            // Options: .duckOthers - lower volume of other audio instead of pausing completely
            try audioSession.setCategory(
                .playback,
                mode: .spokenAudio,
                options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
            )
            
            // Activate the session - notifyOthersOnDeactivation tells other apps when we're done
            try audioSession.setActive(true, options: [])
            
            #if DEBUG
            print("✅ Audio session activated for background playback")
            print("   - Category: playback")
            print("   - Mode: spokenAudio")
            print("   - Options: duckOthers, interruptSpokenAudioAndMixWithOthers")
            #endif
        } catch {
            #if DEBUG
            print("⚠️ Audio session activation error: \(error.localizedDescription)")
            #endif
            
            // Fallback: try simpler configuration
            do {
                let audioSession = AVAudioSession.sharedInstance()
                try audioSession.setCategory(.playback)
                try audioSession.setActive(true)
                
                #if DEBUG
                print("✅ Audio session activated (fallback mode)")
                #endif
            } catch {
                #if DEBUG
                print("❌ Audio session fallback failed: \(error.localizedDescription)")
                #endif
            }
        }
    }
    
    /// Pause current playback.
    ///
    /// ## Pause Boundary
    /// `.word` = Pause at the end of the current word
    /// `.immediate` = Pause immediately (might cut off mid-word)
    func pause() {
        guard isSpeaking && !isPaused else { return }
        
        synthesizer.pauseSpeaking(at: .word)
        isPaused = true
        
        // Flush any pending UI updates so position is accurate
        flushUIUpdate()
        
        // Update lock screen (shows paused state)
        stopNowPlayingTimer()
        updateNowPlayingInfo()
        
        #if DEBUG
        print("⏸️ Paused at position \(currentPosition)")
        #endif
    }
    
    /// Resume paused playback.
    func resume() {
        guard isPaused else { return }
        
        synthesizer.continueSpeaking()
        isPaused = false
        
        // Update lock screen (shows playing state)
        updateNowPlayingInfo()
        startNowPlayingTimer()
        
        #if DEBUG
        print("▶️ Resumed from position \(currentPosition)")
        #endif
    }
    
    /// Toggle between pause and resume.
    func togglePauseResume() {
        if isPaused {
            resume()
        } else if isSpeaking {
            pause()
        }
    }
    
    /// Stop playback completely.
    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        
        // Cancel any pending UI update timer
        uiUpdateTimer?.invalidate()
        uiUpdateTimer = nil
        
        isSpeaking = false
        isPaused = false
        currentWord = ""
        
        // Clear lock screen info
        clearNowPlayingInfo()
        
        #if DEBUG
        print("⏹️ Stopped")
        #endif
    }
    
    /// Skip forward by a number of characters.
    ///
    /// - Parameter characters: Number of characters to skip (default: 500).
    func skipForward(by characters: Int = 500) {
        let newPosition = min(currentPosition + characters, currentText.count)
        seekTo(position: newPosition)
    }
    
    /// Skip backward by a number of characters.
    ///
    /// - Parameter characters: Number of characters to skip (default: 500).
    func skipBackward(by characters: Int = 500) {
        let newPosition = max(currentPosition - characters, 0)
        seekTo(position: newPosition)
    }
    
    /// Seek to a specific position.
    ///
    /// - Parameter position: The character position to seek to.
    func seekTo(position: Int) {
        guard !currentText.isEmpty else { return }
        
        let clampedPosition = max(0, min(position, currentText.count - 1))
        
        // Stop current speech
        let wasPlaying = isSpeaking && !isPaused
        stop()
        
        // If was playing, restart from new position
        if wasPlaying {
            speak(currentText, from: clampedPosition)
        } else {
            currentPosition = clampedPosition
        }
    }
    
    /// Flag to prevent crashes during rate/voice changes.
    /// When true, we're in the middle of a restart - ignore new requests and delegate callbacks.
    private var isRestarting = false
    
    /// Pending rate to apply after current restart completes.
    private var pendingRate: Float?
    
    /// Set the speaking rate.
    ///
    /// ## Simple & Safe Approach
    /// AVSpeechSynthesizer crashes when stopped/restarted rapidly, so we:
    /// 1. Update the rate immediately (for UI display)
    /// 2. Do NOT restart current speech (to avoid crashes)
    /// 3. The new rate applies on next play, or user can pause/resume
    ///
    /// - Parameter newRate: Rate from 0.0 (slowest) to 1.0 (fastest).
    func setRate(_ newRate: Float) {
        // Clamp to valid range first
        let clampedRate = max(AVSpeechUtteranceMinimumSpeechRate,
                              min(newRate, AVSpeechUtteranceMaximumSpeechRate))
        
        // Notify SwiftUI that we're about to change
        objectWillChange.send()
        
        // Update the rate (already clamped, safe to set directly)
        rate = clampedRate
        
        #if DEBUG
        let displayRate = clampedRate / AVSpeechUtteranceDefaultSpeechRate
        print("🎚️ Rate set to \(String(format: "%.2fx", displayRate))")
        #endif
        
        // If currently speaking, restart with new rate
        guard isSpeaking else { return }
        
        // If already restarting, queue this rate for later
        if isRestarting {
            pendingRate = clampedRate
            #if DEBUG
            print("🎚️ Rate queued (restart in progress)")
            #endif
            return
        }
        
        // Restart playback with new rate
        restartPlayback()
    }
    
    /// Safely restart playback with current rate/voice settings.
    /// Uses long delays to avoid AVSpeechSynthesizer crashes.
    private func restartPlayback() {
        guard isSpeaking, !isRestarting else { return }
        
        isRestarting = true
        pendingRate = nil
        
        // Capture current state BEFORE stopping
        let savedText = currentText
        let savedPosition = currentPosition
        _ = startingOffset
        let wasPaused = isPaused
        
        #if DEBUG
        print("🔄 Restarting playback at position \(savedPosition)...")
        #endif
        
        // Stop current speech
        synthesizer.stopSpeaking(at: .immediate)
        
        // IMPORTANT: Long delay to let AVSpeechSynthesizer fully clean up
        // This is the key to avoiding EXC_BAD_ACCESS crashes
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self else { return }
            
            // Restore state
            // IMPORTANT: startingOffset must be savedPosition (where we're restarting from)
            // because the new utterance's character positions are relative to its start
            self.startingOffset = savedPosition  // This is the key fix!
            self.currentPosition = savedPosition
            self.currentText = savedText
            
            // Get remaining text from current position
            let remainingText: String
            if savedPosition < savedText.count {
                let startIndex = savedText.index(savedText.startIndex, offsetBy: savedPosition)
                remainingText = String(savedText[startIndex...])
            } else {
                remainingText = savedText
            }
            
            // Create new utterance with current rate
            let utterance = AVSpeechUtterance(string: remainingText)
            utterance.rate = self.rate
            utterance.voice = self.selectedVoice
            utterance.pitchMultiplier = 1.0
            utterance.volume = 1.0
            
            // Start speaking
            self.synthesizer.speak(utterance)
            self.isSpeaking = true
            self.isPaused = false
            
            #if DEBUG
            let displayRate = self.rate / AVSpeechUtteranceDefaultSpeechRate
            print("🔄 Restarted at \(String(format: "%.2fx", displayRate))")
            #endif
            
            // Wait for speech to stabilize before clearing flag
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self = self else { return }
                
                self.isRestarting = false
                
                // Restore paused state if needed
                if wasPaused {
                    self.pause()
                }
                
                // Check if there's a pending rate change
                if let pending = self.pendingRate {
                    self.pendingRate = nil
                    #if DEBUG
                    print("🎚️ Applying queued rate...")
                    #endif
                    self.setRate(pending)
                }
            }
        }
    }
    
    /// Set the voice.
    ///
    /// - Parameter voice: The voice to use.
    func setVoice(_ voice: AVSpeechSynthesisVoice) {
        objectWillChange.send()
        selectedVoice = voice
        
        #if DEBUG
        print("🎤 Voice set to \(voice.name)")
        #endif
        
        // If currently speaking, restart with new voice
        guard isSpeaking, !isRestarting else { return }
        
        restartPlayback()
    }
    
    // MARK: - Computed Properties
    
    /// Progress as a percentage (0.0 to 1.0).
    var progress: Double {
        guard currentText.count > 0 else { return 0 }
        return Double(currentPosition) / Double(currentText.count)
    }
    
    /// Playback rate formatted for display (e.g., "1.0x").
    var rateDisplayString: String {
        // Map AVSpeech rate to user-friendly multiplier
        // AVSpeech: 0.5 = normal = 1.0x
        let multiplier = rate / AVSpeechUtteranceDefaultSpeechRate
        return String(format: "%.1fx", multiplier)
    }
    
    /// Whether playback can be resumed.
    var canResume: Bool {
        isPaused
    }
    
    /// Whether playback can be paused.
    var canPause: Bool {
        isSpeaking && !isPaused
    }
}

// MARK: - AVSpeechSynthesizerDelegate
/// Extension implementing speech synthesizer delegate methods.
///
/// ## Delegate Pattern
/// The delegate pattern is common in Apple frameworks. It's similar to
/// callbacks or event handlers in Python:
///
/// ```python
/// class SpeechDelegate:
///     def on_start(self, utterance):
///         pass
///
///     def on_finish(self, utterance):
///         pass
///
///     def on_word(self, character_range, utterance):
///         pass
/// ```
///
/// ## Crash Prevention
/// All delegate methods check `isRestarting` to ignore callbacks
/// that occur during rate/voice changes. This prevents `EXC_BAD_ACCESS`
/// crashes caused by race conditions.
extension SpeechService: AVSpeechSynthesizerDelegate {
    
    /// Called when speech begins.
    ///
    /// ## Thread Safety
    /// Delegate methods may be called on any thread, so we dispatch
    /// to main thread for @Published property updates.
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didStart utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in
            // Ignore if we're in the middle of changing rate/voice
            guard !self.isRestarting else {
                #if DEBUG
                print("🎙️ Ignoring didStart (changing playback)")
                #endif
                return
            }
            
            self.isSpeaking = true
            self.isPaused = false
            
            #if DEBUG
            print("🎙️ Speech started")
            #endif
        }
    }
    
    /// Called when speech finishes.
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in
            // Ignore if we're in the middle of changing rate/voice
            guard !self.isRestarting else {
                #if DEBUG
                print("✅ Ignoring didFinish (changing playback)")
                #endif
                return
            }
            
            self.isSpeaking = false
            self.isPaused = false
            self.currentWord = ""
            
            #if DEBUG
            print("✅ Speech finished")
            #endif
        }
    }
    
    /// Called when speech is paused.
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didPause utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in
            guard !self.isRestarting else { return }
            self.isPaused = true
        }
    }
    
    /// Called when speech resumes.
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didContinue utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in
            guard !self.isRestarting else { return }
            self.isPaused = false
        }
    }
    
    /// Called when speech is cancelled.
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in
            // Ignore if we're in the middle of changing rate/voice
            // (cancellation is expected during rate/voice changes)
            guard !self.isRestarting else {
                #if DEBUG
                print("⏹️ Ignoring didCancel (changing playback)")
                #endif
                return
            }
            
            self.isSpeaking = false
            self.isPaused = false
        }
    }
    
    /// Called before each word is spoken.
    ///
    /// ## Word Tracking
    /// This is the key callback for word highlighting. It provides:
    /// - `characterRange`: Position and length of the word in the text
    /// - `utterance`: The full utterance being spoken
    ///
    /// ## Python Equivalent
    /// ```python
    /// def on_word(self, char_range: Range, utterance: Utterance):
    ///     word = utterance.text[char_range.start:char_range.end]
    ///     self.current_word = word
    ///     self.current_position = char_range.start
    ///     self.notify_observers()
    /// ```
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString characterRange: NSRange,
        utterance: AVSpeechUtterance
    ) {
        let text = utterance.speechString
        
        // Convert NSRange to Swift Range
        guard let range = Range(characterRange, in: text) else { return }
        
        let word = String(text[range])
        let position = characterRange.location
        
        Task { @MainActor in
            // Ignore if we're in the middle of changing rate/voice
            guard !self.isRestarting else { return }
            
            // Store internally (always accurate, not debounced)
            self._internalWord = word
            self._internalPosition = self.startingOffset + position
            
            // Start/restart debounce timer for UI updates
            // This prevents flooding the main thread with updates
            self.scheduleUIUpdate()
        }
    }
    
    // MARK: - UI Update Debouncing
    
    /// Schedule a debounced UI update to prevent main thread flooding.
    /// Instead of updating @Published properties on every word (~20+ times/sec),
    /// we batch updates to ~6-7 times per second.
    private func scheduleUIUpdate() {
        // If timer already scheduled, let it fire naturally
        guard uiUpdateTimer == nil else { return }
        
        // Schedule update after debounce interval
        uiUpdateTimer = Timer.scheduledTimer(withTimeInterval: uiUpdateInterval, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                
                // Update published properties (triggers SwiftUI re-render)
                self.currentWord = self._internalWord
                self.currentPosition = self._internalPosition
                
                // Clear timer so next update can be scheduled
                self.uiUpdateTimer = nil
            }
        }
    }
    
    /// Force an immediate UI update (used when stopping/pausing).
    private func flushUIUpdate() {
        uiUpdateTimer?.invalidate()
        uiUpdateTimer = nil
        
        // Only sync if we have actual internal state
        // (prevents resetting to 0 if no speech callbacks have fired yet)
        if !_internalWord.isEmpty {
            currentWord = _internalWord
        }
        if _internalPosition > 0 {
            currentPosition = _internalPosition
        }
    }
}
