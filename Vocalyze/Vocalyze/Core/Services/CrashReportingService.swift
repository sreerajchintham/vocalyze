// MARK: - Crash Reporting Service
import Foundation

/// Service for crash reporting and analytics in production.
///
/// ## Why Crash Reporting?
/// Once your app is in the App Store, you can't debug user devices.
/// Crash reporting services collect:
/// - Crash stack traces
/// - Non-fatal errors
/// - User breadcrumbs (what they did before crashing)
/// - Device info (iOS version, device model)
/// - App version info
///
/// ## Available Services
///
/// ### 1. Firebase Crashlytics (Recommended)
/// ```
/// // Add to Package.swift or via CocoaPods:
/// // pod 'Firebase/Crashlytics'
///
/// // In VocalyzeApp.swift:
/// import Firebase
///
/// @main
/// struct VocalyzeApp: App {
///     init() {
///         FirebaseApp.configure()
///     }
/// }
///
/// // Log non-fatal errors:
/// Crashlytics.crashlytics().record(error: error)
///
/// // Add breadcrumbs:
/// Crashlytics.crashlytics().log("User tapped play button")
///
/// // Set user ID (optional):
/// Crashlytics.crashlytics().setUserID("user_123")
/// ```
///
/// ### 2. Sentry (Alternative)
/// ```
/// // Add: pod 'Sentry'
///
/// import Sentry
///
/// SentrySDK.start { options in
///     options.dsn = "YOUR_SENTRY_DSN"
///     options.debug = true // Set to false in production
///     options.enableAutoSessionTracking = true
/// }
///
/// // Capture errors:
/// SentrySDK.capture(error: error)
///
/// // Add breadcrumbs:
/// SentrySDK.addBreadcrumb(Breadcrumb(level: .info, message: "User action"))
/// ```
///
/// ### 3. Apple's Built-in (No Code)
/// - App Store Connect → Your App → Analytics → Crashes
/// - Xcode → Window → Organizer → Crashes
/// - Requires users to opt-in to sharing
/// - ~24 hour delay
///
/// ## Implementation Example
/// This is a wrapper that abstracts the crash reporting service.
/// You can swap implementations without changing app code.

// MARK: - Crash Reporting Protocol
protocol CrashReporter {
    func configure()
    func log(_ message: String)
    func recordError(_ error: Error, userInfo: [String: Any]?)
    func setUserID(_ id: String?)
    func setCustomValue(_ value: Any?, forKey key: String)
}

// MARK: - Production Implementation (Firebase)
/// Production crash reporter using Firebase Crashlytics.
///
/// ## Setup Steps
/// 1. Create Firebase project at https://console.firebase.google.com
/// 2. Add iOS app with your bundle ID
/// 3. Download GoogleService-Info.plist and add to Xcode
/// 4. Add Firebase SDK via SPM or CocoaPods
/// 5. Initialize in app entry point
///
/// ## What Gets Collected
/// - Crash stack traces with line numbers
/// - Non-fatal errors you explicitly log
/// - Breadcrumb logs (last 100)
/// - Device model, OS version, app version
/// - Custom keys you set (e.g., current screen, user ID)
final class FirebaseCrashReporter: CrashReporter {
    
    func configure() {
        // FirebaseApp.configure()
        // Called once at app launch
        #if DEBUG
        print("🔥 Firebase Crashlytics would be configured here (disabled in debug)")
        #endif
    }
    
    func log(_ message: String) {
        // Crashlytics.crashlytics().log(message)
        #if DEBUG
        print("📝 Crashlytics log: \(message)")
        #endif
    }
    
    func recordError(_ error: Error, userInfo: [String: Any]? = nil) {
        // let nsError = error as NSError
        // Crashlytics.crashlytics().record(error: nsError, userInfo: userInfo)
        #if DEBUG
        print("❌ Crashlytics error: \(error.localizedDescription)")
        if let info = userInfo {
            print("   Info: \(info)")
        }
        #endif
    }
    
    func setUserID(_ id: String?) {
        // Crashlytics.crashlytics().setUserID(id)
        #if DEBUG
        print("👤 Crashlytics user ID: \(id ?? "nil")")
        #endif
    }
    
    func setCustomValue(_ value: Any?, forKey key: String) {
        // Crashlytics.crashlytics().setCustomValue(value, forKey: key)
        #if DEBUG
        print("🏷️ Crashlytics [\(key)]: \(String(describing: value))")
        #endif
    }
}

// MARK: - Debug Implementation
/// Debug crash reporter that just prints to console.
final class DebugCrashReporter: CrashReporter {
    func configure() {
        print("🐛 Debug crash reporter configured")
    }
    
    func log(_ message: String) {
        print("📝 [CrashLog] \(message)")
    }
    
    func recordError(_ error: Error, userInfo: [String: Any]?) {
        print("❌ [CrashError] \(error.localizedDescription)")
    }
    
    func setUserID(_ id: String?) {
        print("👤 [CrashUserID] \(id ?? "nil")")
    }
    
    func setCustomValue(_ value: Any?, forKey key: String) {
        print("🏷️ [CrashKey] \(key) = \(String(describing: value))")
    }
}

// MARK: - Crash Reporting Manager
/// Singleton manager for crash reporting.
///
/// ## Usage
/// ```swift
/// // At app launch:
/// CrashReporting.shared.configure()
///
/// // Throughout the app:
/// CrashReporting.shared.log("User opened reader")
/// CrashReporting.shared.recordError(someError)
/// CrashReporting.shared.setCustomValue("ReaderView", forKey: "current_screen")
/// ```
final class CrashReporting {
    @MainActor static let shared = CrashReporting()
    
    private let reporter: CrashReporter
    
    private init() {
        #if DEBUG
        reporter = DebugCrashReporter()
        #else
        reporter = FirebaseCrashReporter()
        #endif
    }
    
    func configure() {
        reporter.configure()
    }
    
    func log(_ message: String) {
        reporter.log(message)
    }
    
    func recordError(_ error: Error, context: String? = nil) {
        var userInfo: [String: Any] = [:]
        if let ctx = context {
            userInfo["context"] = ctx
        }
        reporter.recordError(error, userInfo: userInfo.isEmpty ? nil : userInfo)
    }
    
    func setUserID(_ id: String?) {
        reporter.setUserID(id)
    }
    
    func setScreen(_ screenName: String) {
        reporter.setCustomValue(screenName, forKey: "current_screen")
    }
    
    func setDocumentInfo(id: String?, title: String?) {
        reporter.setCustomValue(id, forKey: "document_id")
        reporter.setCustomValue(title, forKey: "document_title")
    }
}

// MARK: - Integration Guide
//
// ## Step-by-Step Firebase Crashlytics Setup
//
// ### 1. Create Firebase Project
// - Go to https://console.firebase.google.com
// - Click "Add project"
// - Name it (e.g., "Vocalyze")
// - Disable Google Analytics if you don't need it
//
// ### 2. Add iOS App
// - Click "Add app" → iOS
// - Enter your Bundle ID (from Xcode: Target → General → Bundle Identifier)
// - Download GoogleService-Info.plist
// - Drag it into Xcode (check "Copy items if needed")
//
// ### 3. Add Firebase SDK
// Option A: Swift Package Manager
// - File → Add Package Dependencies
// - URL: https://github.com/firebase/firebase-ios-sdk
// - Select "FirebaseCrashlytics"
//
// Option B: CocoaPods
// - Add to Podfile: pod 'Firebase/Crashlytics'
// - Run: pod install
//
// ### 4. Initialize Firebase
//
// ```swift
// import Firebase
//
// @main
// struct VocalyzeApp: App {
//     init() {
//         FirebaseApp.configure()
//     }
//     // ...
// }
// ```
//
// ### 5. Add Build Phase (Required!)
// - Target → Build Phases → + → New Run Script Phase
// - Add: "${PODS_ROOT}/FirebaseCrashlytics/run"
// - Or for SPM: "${BUILD_DIR%Build/\*}SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/run"
//
// ### 6. Force a Test Crash
//
// ```swift
// // Add a button somewhere to test:
// Button("Test Crash") {
//     fatalError("Test crash for Crashlytics")
// }
// ```
//
// ### 7. View Crashes
// - Firebase Console → Crashlytics
// - Takes ~5 minutes to appear after first crash
//
// ## What You'll See in Dashboard
//
// - Crash-free users percentage
// - Crash trends over time
// - Stack traces with line numbers
// - Device/OS distribution
// - App version affected
// - Custom logs and keys you set
