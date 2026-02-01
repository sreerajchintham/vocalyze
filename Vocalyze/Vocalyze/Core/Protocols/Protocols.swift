// MARK: - File Header
// ═══════════════════════════════════════════════════════════════════════════════
// Protocols.swift
// Vocalyze
//
// DESCRIPTION:
// Defines protocols (interfaces) for the application's services.
// Protocols enable dependency injection and testability.
//
// WHAT IS A PROTOCOL?
// A protocol is like an interface or abstract base class (ABC) in Python.
// It defines WHAT methods a type must have, but not HOW they're implemented.
//
// PYTHON EQUIVALENT:
// ```python
// from abc import ABC, abstractmethod
//
// class SpeechServiceProtocol(ABC):
//     @abstractmethod
//     def speak(self, text: str) -> None:
//         pass
//
//     @abstractmethod
//     def stop(self) -> None:
//         pass
// ```
//
// BENEFITS:
// 1. Testability: Create MockSpeechService that conforms to SpeechServiceProtocol
// 2. Flexibility: Swap implementations without changing consumers
// 3. Documentation: Protocols serve as contracts/documentation
// 4. Compilation safety: Compiler ensures all required methods exist
// ═══════════════════════════════════════════════════════════════════════════════

import Foundation
import AVFoundation

// MARK: - Speech Service Protocol
/// Protocol defining the interface for text-to-speech services.
///
/// ## Purpose
/// Any class that provides text-to-speech functionality must implement this protocol.
/// This allows us to:
/// - Use a real implementation in production
/// - Use a mock implementation in tests
/// - Swap implementations without changing ViewModel code
///
/// ## Python Equivalent
/// ```python
/// from abc import ABC, abstractmethod
/// from typing import List, Optional
///
/// class SpeechServiceProtocol(ABC):
///     @property
///     @abstractmethod
///     def is_speaking(self) -> bool:
///         """Whether audio is currently playing."""
///         pass
///
///     @abstractmethod
///     def speak(self, text: str) -> None:
///         """Start speaking the given text."""
///         pass
///
///     @abstractmethod
///     def pause(self) -> None:
///         """Pause playback."""
///         pass
///
///     @abstractmethod
///     def resume(self) -> None:
///         """Resume playback."""
///         pass
///
///     @abstractmethod
///     def stop(self) -> None:
///         """Stop playback completely."""
///         pass
/// ```
///
/// ## @MainActor
/// Marked @MainActor because implementations use @Published properties
/// which require main thread access for UI synchronization.
@MainActor
protocol SpeechServiceProtocol: ObservableObject {
    
    // MARK: State Properties
    /// Whether the service is currently speaking.
    var isSpeaking: Bool { get }
    
    /// Whether playback is paused.
    var isPaused: Bool { get }
    
    /// Current playback rate (0.0 to 1.0).
    var rate: Float { get set }
    
    /// The word currently being spoken.
    var currentWord: String { get }
    
    /// Current character position in the text.
    var currentPosition: Int { get }
    
    // MARK: Voice Properties
    /// Available voices for text-to-speech.
    var availableVoices: [AVSpeechSynthesisVoice] { get }
    
    /// The currently selected voice.
    var selectedVoice: AVSpeechSynthesisVoice? { get set }
    
    // MARK: Methods
    /// Begin speaking the given text.
    func speak(_ text: String)
    
    /// Pause current playback.
    func pause()
    
    /// Resume paused playback.
    func resume()
    
    /// Toggle between pause and resume.
    func togglePauseResume()
    
    /// Stop playback completely.
    func stop()
    
    /// Skip forward in the text.
    func skipForward(by characters: Int)
    
    /// Skip backward in the text.
    func skipBackward(by characters: Int)
}

// MARK: - Storage Protocol
/// Protocol for persistent storage operations.
///
/// ## Purpose
/// Abstracts where and how data is stored. Implementations might use:
/// - UserDefaults (simple key-value storage)
/// - CoreData (SQLite database)
/// - CloudKit (iCloud sync)
/// - File system
///
/// ## Python Equivalent
/// ```python
/// from abc import ABC, abstractmethod
/// from typing import TypeVar, Generic, List, Optional
///
/// T = TypeVar('T')
///
/// class StorageProtocol(ABC, Generic[T]):
///     @abstractmethod
///     def save(self, items: List[T]) -> None:
///         pass
///
///     @abstractmethod
///     def load(self) -> List[T]:
///         pass
///
///     @abstractmethod
///     def delete(self, item_id: str) -> bool:
///         pass
/// ```
///
/// ## Primary Associated Types (Swift 5.7+)
/// The `<Item>` syntax makes this a "primary associated type"
/// which allows using `any StorageProtocol<Document>` syntax.
protocol StorageProtocol<Item> {
    /// Associated type for the items being stored.
    /// This is like Python's TypeVar for generics.
    associatedtype Item: Codable & Identifiable
    
    /// Save items to storage.
    func save(_ items: [Item]) throws
    
    /// Load all items from storage.
    func load() throws -> [Item]
    
    /// Delete an item by ID.
    func delete(id: Item.ID) throws
    
    /// Check if an item exists.
    func exists(id: Item.ID) -> Bool
}

// MARK: - Repository Protocol
/// Protocol for document repository operations.
///
/// ## Repository Pattern
/// The repository acts as a collection of domain objects.
/// It hides the complexity of data access from the rest of the app.
///
/// ## @MainActor
/// The protocol is marked @MainActor because:
/// 1. All implementations use @Published (requires main thread)
/// 2. All consumers are SwiftUI views (require main thread)
/// 3. Swift 6 strict concurrency requires explicit isolation
///
/// ## Python Equivalent
/// ```python
/// class DocumentRepositoryProtocol(ABC):
///     @property
///     @abstractmethod
///     def documents(self) -> List[Document]:
///         pass
///
///     @abstractmethod
///     def add(self, document: Document) -> None:
///         pass
///
///     @abstractmethod
///     def update(self, document: Document) -> None:
///         pass
///
///     @abstractmethod
///     def delete(self, document_id: UUID) -> bool:
///         pass
///
///     @abstractmethod
///     def find(self, document_id: UUID) -> Optional[Document]:
///         pass
/// ```
@MainActor
protocol DocumentRepositoryProtocol: ObservableObject {
    /// All documents in the repository.
    var documents: [Document] { get }
    
    /// Add a new document.
    func add(_ document: Document)
    
    /// Update an existing document.
    func update(_ document: Document)
    
    /// Delete a document by ID.
    func delete(id: UUID)
    
    /// Find a document by ID.
    func find(id: UUID) -> Document?
    
    /// Refresh documents from storage.
    func refresh()
}

// MARK: - Import Service Protocol
/// Protocol for importing documents from various sources.
///
/// ## @MainActor
/// Marked @MainActor because implementations use @Published properties
/// for tracking import progress.
///
/// ## Python Equivalent
/// ```python
/// class ImportServiceProtocol(ABC):
///     @abstractmethod
///     async def import_from_text(self, title: str, text: str) -> Document:
///         pass
///
///     @abstractmethod
///     async def import_from_url(self, url: str) -> Document:
///         pass
///
///     @abstractmethod
///     async def import_from_pdf(self, data: bytes) -> Document:
///         pass
/// ```
@MainActor
protocol ImportServiceProtocol {
    /// Import a document from plain text.
    func importFromText(title: String, content: String) -> Document
    
    /// Import a document from a URL (extract article text).
    func importFromURL(_ url: URL) async throws -> Document
    
    /// Import a document from PDF data.
    func importFromPDF(_ data: Data) async throws -> Document
    
    /// Import a document from an image using OCR.
    func importFromImage(_ image: UIImage) async throws -> Document
}

// MARK: - Settings Manager Protocol
/// Protocol for managing user preferences.
///
/// ## @MainActor
/// Marked @MainActor because implementations use @AppStorage
/// which requires main thread access for UI synchronization.
///
/// ## Python Equivalent
/// ```python
/// class SettingsManagerProtocol(ABC):
///     @property
///     @abstractmethod
///     def preferred_voice_id(self) -> Optional[str]:
///         pass
///
///     @property
///     @abstractmethod
///     def playback_rate(self) -> float:
///         pass
///
///     @property
///     @abstractmethod
///     def auto_scroll(self) -> bool:
///         pass
/// ```
@MainActor
protocol SettingsManagerProtocol: ObservableObject {
    /// Identifier of the user's preferred voice.
    var preferredVoiceId: String? { get set }
    
    /// Default playback rate (use Double, not Float - @AppStorage requirement).
    var defaultPlaybackRate: Double { get set }
    
    /// Whether to auto-scroll text during playback.
    var autoScrollEnabled: Bool { get set }
    
    /// Whether to highlight current word.
    var highlightCurrentWord: Bool { get set }
    
    /// Selected color scheme (light/dark/system).
    var colorScheme: AppColorScheme { get set }
    
    /// Whether haptic feedback is enabled.
    var hapticFeedbackEnabled: Bool { get set }
}

// MARK: - App Color Scheme
/// Enumeration for app color scheme preferences.
///
/// ## Python Equivalent
/// ```python
/// from enum import Enum
///
/// class AppColorScheme(Enum):
///     SYSTEM = "system"
///     LIGHT = "light"
///     DARK = "dark"
/// ```
enum AppColorScheme: String, Codable, CaseIterable {
    case system = "system"
    case light = "light"
    case dark = "dark"
    
    /// Display name for UI.
    var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
    
    /// Convert to SwiftUI ColorScheme.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// Note: We need to import SwiftUI for ColorScheme
import SwiftUI
