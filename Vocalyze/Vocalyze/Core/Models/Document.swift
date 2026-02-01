// MARK: - File Header
// ═══════════════════════════════════════════════════════════════════════════════
// Document.swift
// Vocalyze
//
// DESCRIPTION:
// The core data model representing a document in the app.
// This is a value type (struct) that holds document data.
//
// STRUCT vs CLASS (PYTHON DEVELOPER'S GUIDE):
// ┌─────────────────────────────────────────────────────────────────────────────┐
// │ STRUCT (Value Type)                 │ CLASS (Reference Type)               │
// ├─────────────────────────────────────────────────────────────────────────────┤
// │ Copied when assigned                │ Reference shared when assigned       │
// │ Each copy is independent            │ All references point to same object  │
// │ Stack allocated (fast)              │ Heap allocated (slower)              │
// │ No inheritance                      │ Supports inheritance                 │
// │ Thread-safe by default              │ Need synchronization for threads     │
// ├─────────────────────────────────────────────────────────────────────────────┤
// │ Python: @dataclass(frozen=True)     │ Python: class                        │
// │ Python: namedtuple                  │ Python: object                       │
// └─────────────────────────────────────────────────────────────────────────────┘
//
// PYTHON EQUIVALENT:
// ```python
// from dataclasses import dataclass, field
// from datetime import datetime
// from uuid import UUID, uuid4
// from typing import Optional
//
// @dataclass
// class Document:
//     id: UUID = field(default_factory=uuid4)
//     title: str = ""
//     author: str = ""
//     content: str = ""
//     date_added: datetime = field(default_factory=datetime.now)
//     current_position: int = 0
//     is_favorite: bool = False
//     tags: list[str] = field(default_factory=list)
// ```
// ═══════════════════════════════════════════════════════════════════════════════

import Foundation
import SwiftUI

// MARK: - Document Model
/// A document that can be read aloud by the text-to-speech engine.
///
/// ## Overview
/// `Document` is the primary data model in the app. It represents any piece of
/// text content that users want to listen to - articles, books, notes, etc.
///
/// ## Design Decisions
///
/// ### Why Struct?
/// We use `struct` instead of `class` because:
/// 1. **Immutability**: Structs encourage immutable data patterns
/// 2. **Thread Safety**: Value types can't have race conditions
/// 3. **Performance**: Stack allocation is faster than heap
/// 4. **Simplicity**: No need to worry about reference counting
///
/// ### Protocol Conformances
/// - `Identifiable`: Required for SwiftUI Lists (provides unique `id`)
/// - `Codable`: Enables JSON encoding/decoding for persistence
/// - `Equatable`: Enables `==` comparison
/// - `Hashable`: Enables use in Sets and as Dictionary keys
/// - `Sendable`: Marks as safe to pass between threads (Swift concurrency)
///
/// ## Python Equivalent
/// ```python
/// @dataclass(frozen=True)  # frozen=True makes it immutable like Swift struct
/// class Document:
///     id: UUID
///     title: str
///     author: str
///     content: str
///     source: DocumentSource
///     date_added: datetime
///     last_opened: Optional[datetime]
///     current_position: int
///     is_favorite: bool
///     tags: tuple[str, ...]  # tuple is immutable
///
///     @property
///     def word_count(self) -> int:
///         return len(self.content.split())
///
///     @property
///     def estimated_reading_time(self) -> str:
///         minutes = self.word_count // 150
///         return f"{minutes} min" if minutes >= 1 else "< 1 min"
/// ```
struct Document: Identifiable, Codable, Equatable, Hashable, Sendable {
    
    // MARK: - Properties
    
    /// Unique identifier for the document.
    ///
    /// ## Why UUID?
    /// UUID (Universally Unique IDentifier) guarantees uniqueness:
    /// - Generated randomly
    /// - Collision probability is astronomically low
    /// - No central authority needed
    ///
    /// ## Python Equivalent
    /// ```python
    /// from uuid import uuid4
    /// id = uuid4()  # e.g., UUID('550e8400-e29b-41d4-a716-446655440000')
    /// ```
    let id: UUID
    
    /// The document's title.
    var title: String
    
    /// The document's author or source.
    var author: String
    
    /// The full text content of the document.
    var content: String
    
    /// Where the document came from.
    var source: DocumentSource
    
    /// When the document was added to the library.
    let dateAdded: Date
    
    /// When the document was last opened (nil if never opened).
    var lastOpened: Date?
    
    /// Current reading position (character index).
    /// Used to resume reading from where the user left off.
    var currentPosition: Int
    
    /// Whether the user has marked this as a favorite.
    var isFavorite: Bool
    
    /// User-defined tags for organization.
    var tags: [String]
    
    /// User bookmarks (saved positions with optional names).
    var bookmarks: [Bookmark]
    
    /// Chapters within the document (for compiled books).
    /// If empty, the document is a single piece of content.
    /// If populated, the document is a "book" with multiple chapters.
    var chapters: [Chapter]
    
    /// Whether this document is a compiled book with chapters.
    var isBook: Bool { !chapters.isEmpty }
    
    
    // MARK: - Initialization
    
    /// Creates a new document with the specified properties.
    ///
    /// ## Default Values
    /// Swift allows default parameter values, like Python:
    /// ```python
    /// def __init__(self, title: str = "Untitled", ...):
    /// ```
    ///
    /// ## Parameters
    /// - Parameter id: Unique identifier (auto-generated if not provided)
    /// - Parameter title: Document title
    /// - Parameter author: Author name
    /// - Parameter content: Full text content
    /// - Parameter source: Where the document came from
    /// - Parameter dateAdded: When added (defaults to now)
    /// - Parameter lastOpened: When last opened
    /// - Parameter currentPosition: Reading position (defaults to 0)
    /// - Parameter isFavorite: Favorite status (defaults to false)
    /// - Parameter tags: Tags for organization
    init(
        id: UUID = UUID(),
        title: String,
        author: String,
        content: String,
        source: DocumentSource = .manual,
        dateAdded: Date = Date(),
        lastOpened: Date? = nil,
        currentPosition: Int = 0,
        isFavorite: Bool = false,
        tags: [String] = [],
        bookmarks: [Bookmark] = [],
        chapters: [Chapter] = []
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.content = content
        self.source = source
        self.dateAdded = dateAdded
        self.lastOpened = lastOpened
        self.currentPosition = currentPosition
        self.isFavorite = isFavorite
        self.tags = tags
        self.bookmarks = bookmarks
        self.chapters = chapters
    }
    
    // MARK: - Computed Properties
    
    /// The number of words in the document.
    ///
    /// ## Implementation
    /// Splits content by whitespace and counts the pieces.
    ///
    /// ## Performance Note
    /// This is computed on every access. For very large documents,
    /// consider caching the value.
    ///
    /// ## Python Equivalent
    /// ```python
    /// @property
    /// def word_count(self) -> int:
    ///     return len(self.content.split())
    /// ```
    var wordCount: Int {
        WordCountCache.shared.getWordCount(for: self)
    }
    
    /// The number of characters in the document.
    var characterCount: Int {
        content.count
    }
    
    /// Estimated reading time based on average speaking rate.
    ///
    /// ## Calculation
    /// - Average speaking rate: 150 words per minute
    /// - Formula: word_count / 150 = minutes
    ///
    /// ## Python Equivalent
    /// ```python
    /// @property
    /// def estimated_reading_time(self) -> str:
    ///     minutes = self.word_count // 150
    ///     if minutes < 1:
    ///         return "< 1 min"
    ///     elif minutes == 1:
    ///         return "1 min"
    ///     else:
    ///         return f"{minutes} mins"
    /// ```
    var estimatedReadingTime: String {
        let wordsPerMinute = 150
        let minutes = wordCount / wordsPerMinute
        
        switch minutes {
        case 0:
            return "< 1 min"
        case 1:
            return "1 min"
        default:
            return "\(minutes) mins"
        }
    }
    
    /// Reading progress as a percentage (0.0 to 1.0).
    ///
    /// ## Safe Division
    /// Uses `guard` to prevent division by zero.
    ///
    /// ## Python Equivalent
    /// ```python
    /// @property
    /// def progress(self) -> float:
    ///     if self.content_length == 0:
    ///         return 0.0
    ///     return self.current_position / self.content_length
    /// ```
    var progress: Double {
        guard content.count > 0 else { return 0 }
        return Double(currentPosition) / Double(content.count)
    }
    
    /// Progress formatted as a percentage string.
    var progressPercentage: String {
        "\(Int(progress * 100))%"
    }
    
    /// Whether the document has been started (position > 0).
    var hasStarted: Bool {
        currentPosition > 0
    }
    
    /// Whether the document has been completed (progress >= 95%).
    var isCompleted: Bool {
        progress >= 0.95
    }
    
    /// A short preview of the content.
    ///
    /// ## Implementation
    /// Returns first 100 characters with "..." if truncated.
    var preview: String {
        if content.count <= 100 {
            return content
        }
        let endIndex = content.index(content.startIndex, offsetBy: 100)
        return String(content[..<endIndex]) + "..."
    }
    
    /// Date formatted for display.
    var formattedDate: String {
        dateAdded.formatted(date: .abbreviated, time: .omitted)
    }
    
    /// Last opened date formatted for display.
    var formattedLastOpened: String? {
        lastOpened?.formatted(date: .abbreviated, time: .shortened)
    }
}

// MARK: - Document Source
/// Enum representing where a document originated from.
///
/// ## Swift Enums
/// Swift enums are more powerful than Python's Enum:
/// - Can have associated values (data attached to cases)
/// - Can have computed properties
/// - Can have methods
/// - Can conform to protocols
///
/// ## Python Equivalent
/// ```python
/// from enum import Enum
///
/// class DocumentSource(Enum):
///     MANUAL = "manual"
///     CLIPBOARD = "clipboard"
///     WEB = "web"
///     PDF = "pdf"
///     OCR = "ocr"
///     FILE = "file"
///
///     @property
///     def icon(self) -> str:
///         icons = {
///             self.MANUAL: "square.and.pencil",
///             self.CLIPBOARD: "doc.on.clipboard",
///             # ...
///         }
///         return icons[self]
/// ```
enum DocumentSource: String, Codable, CaseIterable, Sendable {
    case manual = "manual"          // User typed/pasted text
    case clipboard = "clipboard"    // Pasted from clipboard
    case web = "web"                // Imported from URL
    case pdf = "pdf"                // Imported from PDF
    case ocr = "ocr"                // Scanned with camera
    case file = "file"              // Imported from file
    case sample = "sample"          // Sample document
    
    /// SF Symbol icon for this source type.
    var icon: String {
        switch self {
        case .manual: return "square.and.pencil"
        case .clipboard: return "doc.on.clipboard"
        case .web: return "globe"
        case .pdf: return "doc.richtext"
        case .ocr: return "camera.viewfinder"
        case .file: return "doc"
        case .sample: return "star"
        }
    }
    
    /// Human-readable name.
    var displayName: String {
        switch self {
        case .manual: return "Manual Entry"
        case .clipboard: return "Clipboard"
        case .web: return "Web Article"
        case .pdf: return "PDF Document"
        case .ocr: return "Camera Scan"
        case .file: return "File Import"
        case .sample: return "Sample"
        }
    }
}

// MARK: - Sample Data
/// Extension containing sample documents for testing and previews.
///
/// ## Why Extension?
/// Extensions let us add functionality to a type without modifying its original
/// definition. This is useful for:
/// - Organizing code (keep models clean)
/// - Adding test/preview data separately
/// - Conforming to protocols after the fact
///
/// ## Python Equivalent
/// ```python
/// # In a separate file or at module level
/// SAMPLE_DOCUMENTS = [
///     Document(title="...", content="..."),
///     Document(title="...", content="..."),
/// ]
/// ```
extension Document {
    
    /// Sample documents for testing and previews.
    static let samples: [Document] = [
        Document(
            title: "The Art of Programming",
            author: "John Smith",
            content: """
            Programming is both an art and a science. It requires creativity to solve complex problems while adhering to logical principles and best practices. The best programmers combine technical skill with creative thinking.
            
            Every programmer starts by learning the basics: variables store information, functions perform actions, and loops repeat operations. These fundamental concepts form the foundation of all software development.
            
            One of the most important skills a programmer can develop is the ability to debug effectively. When code doesn't work as expected, systematic investigation is key. Start by understanding what the code should do, then trace through the execution to find where reality diverges from expectation.
            
            Code is read far more often than it is written. Write your code for the human who will maintain it next, which might be you in six months. Clear naming, consistent formatting, and thoughtful organization make all the difference.
            
            Finally, never stop learning. Technology evolves rapidly, and the best programmers are those who continuously adapt and grow with it.
            """,
            source: .sample,
            dateAdded: Date().addingTimeInterval(-86400 * 7),
            isFavorite: true,
            tags: ["programming", "career"]
        ),
        
        Document(
            title: "Introduction to Swift",
            author: "Sarah Johnson",
            content: """
            Swift is Apple's modern programming language, designed to be safe, fast, and expressive. Released in 2014, it has become the primary language for iOS, macOS, watchOS, and tvOS development.
            
            Swift's syntax is clean and readable, drawing inspiration from languages like Python, Ruby, and C#. If you're coming from Python, you'll find many familiar concepts with some important differences.
            
            One key difference is Swift's strong type system. While Python is dynamically typed, Swift is statically typed, meaning the compiler checks types at compile time rather than runtime. This catches many bugs before your code ever runs.
            
            Swift also introduces optionals - a powerful feature for handling the absence of a value. Instead of None or null, Swift uses Optional types that force you to explicitly handle cases where a value might not exist.
            
            The Swift Package Manager makes it easy to add dependencies to your project, similar to pip for Python. Xcode provides excellent tooling with features like code completion, debugging, and interface builder.
            """,
            source: .sample,
            dateAdded: Date().addingTimeInterval(-86400 * 3),
            tags: ["swift", "programming", "iOS"]
        ),
        
        Document(
            title: "Mindfulness in Daily Life",
            author: "Michael Chen",
            content: """
            Mindfulness is the practice of being fully present in the moment, aware of where we are and what we're doing, without being overly reactive to what's going on around us.
            
            Start with your breath. Feel the air entering through your nose, filling your lungs, then releasing slowly. This simple act anchors you to the present moment.
            
            When thoughts arise, and they will, don't fight them. Notice them like clouds passing across the sky. Acknowledge their presence, then gently return your attention to your breath.
            
            You can practice mindfulness anywhere: while eating, walking, or even washing dishes. The key is to engage fully with whatever you're doing, bringing your complete attention to the task at hand.
            
            Regular practice, even just five minutes a day, can reduce stress, improve focus, and increase emotional resilience. The mind is like a muscle - the more you train it, the stronger it becomes.
            """,
            source: .sample,
            dateAdded: Date().addingTimeInterval(-86400 * 1),
            tags: ["mindfulness", "wellness"]
        ),
        
        Document(
            title: "The Future of Technology",
            author: "Emily Davis",
            content: """
            Technology continues to evolve at an unprecedented pace. What seemed like science fiction a decade ago is now reality, and today's cutting-edge innovations will soon be commonplace.
            
            Artificial intelligence is transforming every industry. From healthcare diagnostics to creative writing, AI systems are augmenting human capabilities in ways we're only beginning to understand.
            
            The rise of spatial computing promises to blur the line between digital and physical worlds. Augmented and virtual reality technologies will change how we work, play, and connect with others.
            
            Sustainability is becoming a central concern in technology development. Green energy solutions, electric vehicles, and eco-friendly manufacturing are no longer optional but essential.
            
            As technology advances, so do the ethical questions we must answer. Privacy, security, algorithmic bias, and the impact of automation on employment require thoughtful consideration and responsible development.
            """,
            source: .sample,
            dateAdded: Date(),
            tags: ["technology", "future", "AI"]
        )
    ]
    
    /// A single sample document for quick testing.
    static var sample: Document {
        samples[0]
    }
}

// MARK: - Bookmark
/// A saved position within a document.
///
/// Bookmarks allow users to save specific positions in a document
/// to return to later, with an optional name/note.
struct Bookmark: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    var name: String
    let position: Int
    let createdAt: Date
    
    init(id: UUID = UUID(), name: String = "", position: Int, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.position = position
        self.createdAt = createdAt
    }
    
    /// Generate a default name based on position.
    var displayName: String {
        name.isEmpty ? "Position \(position)" : name
    }
}

// MARK: - Chapter
/// A chapter within a compiled book.
///
/// When scraping web novels with many chapters (e.g., 1000+),
/// instead of creating 1000 separate documents, we compile them
/// into a single "Book" document with chapters.
///
/// ## Benefits
/// - Clean library (1 book vs 1000 items)
/// - Easy navigation between chapters
/// - Single progress tracking
/// - Better organization
struct Chapter: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    var title: String
    var content: String
    let sourceURL: URL?
    let chapterNumber: Int
    let scrapedAt: Date
    
    /// Character position where this chapter starts in the combined content.
    var startPosition: Int
    
    init(
        id: UUID = UUID(),
        title: String,
        content: String,
        sourceURL: URL? = nil,
        chapterNumber: Int,
        scrapedAt: Date = Date(),
        startPosition: Int = 0
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.sourceURL = sourceURL
        self.chapterNumber = chapterNumber
        self.scrapedAt = scrapedAt
        self.startPosition = startPosition
    }
    
    var wordCount: Int {
        content.split(whereSeparator: { $0.isWhitespace }).count
    }
}

// MARK: - Word Count Cache
/// Thread-safe cache for word counts to avoid repeated computation.
///
/// Word counting is O(n) and gets called frequently in lists.
/// This cache stores computed word counts by document ID + content hash.
///
/// ## Swift 6 Concurrency Safety
/// This class conforms to `@unchecked Sendable` because:
/// 1. All mutable state (`cache`) is protected by `NSLock`
/// 2. We manually ensure thread-safe access via lock/unlock
/// 3. Swift can't verify lock-based synchronization, so we use `@unchecked`
final class WordCountCache: @unchecked Sendable {
    static let shared = WordCountCache()
    
    private var cache: [String: Int] = [:]
    private let lock = NSLock()
    
    private init() {}
    
    /// Get cached word count or compute and cache it.
    func getWordCount(for document: Document) -> Int {
        // Use combination of ID and content hash as key
        // (in case content changes but ID stays same)
        let key = "\(document.id)-\(document.content.hashValue)"
        
        lock.lock()
        defer { lock.unlock() }
        
        if let cached = cache[key] {
            return cached
        }
        
        // Compute word count
        let count = document.content.split(whereSeparator: { $0.isWhitespace }).count
        
        // Cache it (limit cache size to prevent memory issues)
        if cache.count > 100 {
            cache.removeAll()
        }
        cache[key] = count
        
        return count
    }
    
    /// Clear the cache.
    func clear() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll()
    }
}
