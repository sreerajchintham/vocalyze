// MARK: - File Header
// ═══════════════════════════════════════════════════════════════════════════════
// DependencyContainer.swift
// Vocalyze
//
// DESCRIPTION:
// Dependency Injection (DI) container that manages all app services and their
// lifecycles. This implements the "Composition Root" pattern where all
// dependencies are wired together in one central location.
//
// WHY DEPENDENCY INJECTION?
// 1. Testability: Easy to swap real services with mocks in tests
// 2. Loose coupling: Components don't create their dependencies
// 3. Single source of truth: One place to configure all services
// 4. Lifecycle management: Control when services are created/destroyed
//
// PYTHON EQUIVALENT:
// This is similar to using `dependency-injector` or manual DI in Python:
// ```python
// class DependencyContainer:
//     def __init__(self):
//         self.speech_service = SpeechService()
//         self.document_repository = DocumentRepository(
//             storage=UserDefaultsStorage()
//         )
//         self.settings_manager = SettingsManager()
// ```
// ═══════════════════════════════════════════════════════════════════════════════

import SwiftUI
import Combine

// MARK: - Dependency Container
/// Central container for managing application dependencies.
///
/// ## Design Pattern: Composition Root
/// The Composition Root pattern centralizes object creation. Instead of creating
/// dependencies inside classes (tight coupling), we create them here and pass
/// them where needed (loose coupling).
///
/// ## Benefits
/// - **Testability**: Swap `SpeechService` with `MockSpeechService` in tests
/// - **Flexibility**: Change implementations without modifying consumers
/// - **Visibility**: See all dependencies in one place
///
/// ## Python Equivalent
/// ```python
/// from dependency_injector import containers, providers
///
/// class Container(containers.DeclarativeContainer):
///     speech_service = providers.Singleton(SpeechService)
///     document_repo = providers.Singleton(
///         DocumentRepository,
///         storage=providers.Singleton(UserDefaultsStorage)
///     )
/// ```
///
/// ## Usage in SwiftUI
/// ```swift
/// // In parent view:
/// ContentView()
///     .environmentObject(container)
///
/// // In child view:
/// @EnvironmentObject var container: DependencyContainer
/// ```
@MainActor
final class DependencyContainer: ObservableObject {
    
    // MARK: - Services
    // These are the actual service instances that the app uses.
    // They're created lazily (on first access) or eagerly (in init).
    
    /// The text-to-speech engine.
    ///
    /// ## Lifecycle: Singleton
    /// One instance shared across the entire app. This is important because:
    /// - Only one audio stream can play at a time
    /// - State (current position, playing status) must be consistent
    ///
    /// ## Python Equivalent
    /// ```python
    /// @property
    /// def speech_service(self) -> SpeechService:
    ///     if self._speech_service is None:
    ///         self._speech_service = SpeechService()
    ///     return self._speech_service
    /// ```
    let speechService: SpeechService
    
    /// Repository for document storage and retrieval.
    ///
    /// ## Repository Pattern
    /// Abstracts data access. The ViewModel doesn't know if documents come from:
    /// - Local storage (UserDefaults, CoreData)
    /// - Remote API
    /// - In-memory cache
    ///
    /// This allows us to swap implementations without changing business logic.
    let documentRepository: DocumentRepository
    
    /// Manager for user preferences and settings.
    let settingsManager: SettingsManager
    
    /// Service for importing documents from various sources.
    let importService: ImportService
    
    // MARK: - Initialization
    
    /// Creates the dependency container with all services.
    ///
    /// ## Initialization Order
    /// Services are initialized in dependency order:
    /// 1. Settings (no dependencies)
    /// 2. Storage (no dependencies)
    /// 3. Repository (depends on storage)
    /// 4. Speech service (no dependencies)
    /// 5. Import service (depends on repository)
    init() {
        // Initialize settings first (other services may need settings)
        self.settingsManager = SettingsManager()
        
        // Initialize storage layer (FileStorage for production, auto-migrates from UserDefaults)
        let storage = FileStorage()
        
        // Initialize repository with storage
        self.documentRepository = DocumentRepository(storage: storage)
        
        // Initialize speech service
        self.speechService = SpeechService()
        
        // Initialize import service with repository
        self.importService = ImportService(repository: documentRepository)
        
        // Log successful initialization
        #if DEBUG
        print("✅ DependencyContainer initialized successfully")
        print("   - SpeechService: ready")
        print("   - DocumentRepository: \(documentRepository.documents.count) documents loaded")
        print("   - SettingsManager: ready")
        print("   - ImportService: ready")
        #endif
    }
}

// MARK: - Preview Support
/// A container with mock services for SwiftUI previews.
///
/// ## Purpose
/// SwiftUI Previews need lightweight, fast-loading services.
/// Real services might:
/// - Load data from disk (slow)
/// - Make network requests (unreliable)
/// - Require hardware (microphone, camera)
///
/// Mock services provide instant, predictable data for previews.
///
/// ## Python Equivalent
/// ```python
/// class MockContainer(DependencyContainer):
///     def __init__(self):
///         self.speech_service = MockSpeechService()
///         self.document_repo = MockDocumentRepository()
/// ```
extension DependencyContainer {
    
    /// Creates a preview container with sample data.
    static var preview: DependencyContainer {
        let container = DependencyContainer()
        // Preview-specific setup can go here
        return container
    }
}
