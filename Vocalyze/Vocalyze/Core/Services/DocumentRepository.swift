// MARK: - File Header
// ═══════════════════════════════════════════════════════════════════════════════
// DocumentRepository.swift
// Vocalyze
//
// DESCRIPTION:
// Repository pattern implementation for document storage and retrieval.
// Abstracts data persistence from the rest of the application.
//
// REPOSITORY PATTERN:
// The repository acts as an in-memory collection of domain objects.
// It hides the details of data access (database, file system, API).
//
// ┌─────────────────────────────────────────────────────────────────────────────┐
// │  ViewModel                                                                  │
// │      │                                                                      │
// │      │ "I need documents"                                                   │
// │      ▼                                                                      │
// │  DocumentRepository (this file)                                             │
// │      │                                                                      │
// │      │ "Let me check storage"                                               │
// │      ▼                                                                      │
// │  Storage (UserDefaultsStorage)                                              │
// │      │                                                                      │
// │      │ "Here's the raw data"                                                │
// │      ▼                                                                      │
// │  UserDefaults / File System / Database                                      │
// └─────────────────────────────────────────────────────────────────────────────┘
//
// PYTHON EQUIVALENT:
// ```python
// class DocumentRepository:
//     def __init__(self, storage: StorageProtocol):
//         self._storage = storage
//         self._documents = []
//         self._load_documents()
//
//     @property
//     def documents(self) -> List[Document]:
//         return self._documents.copy()  # Return copy for safety
//
//     def add(self, document: Document):
//         self._documents.append(document)
//         self._save_documents()
//
//     def _load_documents(self):
//         try:
//             self._documents = self._storage.load()
//         except Exception:
//             self._documents = []
// ```
// ═══════════════════════════════════════════════════════════════════════════════

import Foundation
import Combine

// MARK: - Document Repository
/// Repository for managing document persistence and retrieval.
///
/// ## Repository Pattern
/// The repository pattern provides a collection-like interface for accessing
/// domain objects. It decouples the domain layer from the data layer:
///
/// - **Domain layer** (ViewModels) works with domain objects (Documents)
/// - **Repository** translates between domain and storage
/// - **Storage layer** handles persistence details
///
/// ## Benefits
/// 1. **Testability**: Mock the repository in tests
/// 2. **Flexibility**: Change storage without affecting business logic
/// 3. **Caching**: Repository can cache frequently accessed data
/// 4. **Consistency**: Single source of truth for documents
///
/// ## Thread Safety
/// All operations happen on the main actor to prevent race conditions
/// with UI updates.
@MainActor
final class DocumentRepository: ObservableObject, DocumentRepositoryProtocol {
    
    // MARK: - Published Properties
    
    /// All documents in the repository.
    ///
    /// ## @Published
    /// When documents change, observing views update automatically.
    /// This is the reactive/observable pattern.
    @Published private(set) var documents: [Document] = []
    
    /// Recently deleted documents (soft delete with 30-day retention).
    @Published private(set) var recentlyDeleted: [DeletedDocument] = []
    
    /// Whether the repository is currently loading.
    @Published private(set) var isLoading: Bool = false
    
    /// Last error that occurred.
    @Published private(set) var lastError: RepositoryError?
    
    // MARK: - Private Properties
    
    /// The underlying storage implementation.
    private let storage: any StorageProtocol<Document>
    
    /// Key for storing recently deleted documents.
    private let deletedStorageKey = "speechify_deleted_documents"
    
    /// Retention period for deleted documents (30 days).
    private let retentionDays: TimeInterval = 30 * 24 * 60 * 60
    
    /// Cancellables for Combine subscriptions.
    private var cancellables = Set<AnyCancellable>()
    
    // MARK: - Initialization
    
    /// Creates a repository with the specified storage.
    ///
    /// ## Dependency Injection
    /// The storage is injected, not created here. This allows:
    /// - Production: Pass `UserDefaultsStorage()`
    /// - Testing: Pass `MockStorage()`
    ///
    /// ## Python Equivalent
    /// ```python
    /// def __init__(self, storage: StorageProtocol):
    ///     self._storage = storage
    ///     self._documents = []
    ///     self._load_initial_documents()
    /// ```
    init(storage: any StorageProtocol<Document>) {
        self.storage = storage
        loadDocuments()
        loadDeletedDocuments()
        purgeExpiredDeletedDocuments()
    }
    
    // MARK: - Public Methods
    
    /// Add a new document to the repository.
    ///
    /// ## Implementation
    /// 1. Insert at the beginning (newest first)
    /// 2. Persist to storage
    ///
    /// - Parameter document: The document to add.
    func add(_ document: Document) {
        // Insert at beginning (newest first)
        documents.insert(document, at: 0)
        
        // Persist asynchronously
        saveDocuments()
        
        #if DEBUG
        print("📄 Added document: \(document.title)")
        #endif
    }
    
    /// Update an existing document.
    ///
    /// ## Implementation
    /// 1. Find the document by ID
    /// 2. Replace with updated version
    /// 3. Persist changes
    ///
    /// - Parameter document: The updated document.
    func update(_ document: Document) {
        // Find index of existing document
        guard let index = documents.firstIndex(where: { $0.id == document.id }) else {
            lastError = .documentNotFound(document.id)
            return
        }
        
        // Replace with updated document
        documents[index] = document
        
        // Persist
        saveDocuments()
        
        #if DEBUG
        print("📝 Updated document: \(document.title)")
        #endif
    }
    
    /// Delete a document by ID (soft delete - moves to Recently Deleted).
    ///
    /// Documents remain in Recently Deleted for 30 days before permanent deletion.
    ///
    /// - Parameter id: The ID of the document to delete.
    func delete(id: UUID) {
        // Find the document to delete
        guard let document = documents.first(where: { $0.id == id }) else {
            return
        }
        
        // Move to recently deleted
        let deletedDoc = DeletedDocument(document: document, deletedAt: Date())
        recentlyDeleted.insert(deletedDoc, at: 0)
        
        // Remove from main array
        documents.removeAll { $0.id == id }
        
        // Persist both
        saveDocuments()
        saveDeletedDocuments()
        
        #if DEBUG
        print("🗑️ Moved to Recently Deleted: \(document.title)")
        #endif
    }
    
    /// Delete documents at specific indices (soft delete).
    ///
    /// ## Usage
    /// SwiftUI's `onDelete` modifier provides an `IndexSet`.
    /// This method handles that case.
    ///
    /// - Parameter indexSet: The indices to delete.
    func delete(at indexSet: IndexSet) {
        for index in indexSet {
            let document = documents[index]
            let deletedDoc = DeletedDocument(document: document, deletedAt: Date())
            recentlyDeleted.insert(deletedDoc, at: 0)
        }
        
        documents.remove(atOffsets: indexSet)
        saveDocuments()
        saveDeletedDocuments()
    }
    
    // MARK: - Recently Deleted Methods
    
    /// Restore a document from Recently Deleted.
    ///
    /// - Parameter id: The ID of the deleted document to restore.
    func restore(id: UUID) {
        guard let index = recentlyDeleted.firstIndex(where: { $0.document.id == id }) else {
            return
        }
        
        let deletedDoc = recentlyDeleted.remove(at: index)
        documents.insert(deletedDoc.document, at: 0)
        
        saveDocuments()
        saveDeletedDocuments()
        
        #if DEBUG
        print("♻️ Restored document: \(deletedDoc.document.title)")
        #endif
    }
    
    /// Permanently delete a document from Recently Deleted.
    ///
    /// - Parameter id: The ID of the document to permanently delete.
    func permanentlyDelete(id: UUID) {
        recentlyDeleted.removeAll { $0.document.id == id }
        saveDeletedDocuments()
        
        #if DEBUG
        print("🔥 Permanently deleted document with ID: \(id)")
        #endif
    }
    
    /// Empty the Recently Deleted folder (permanent delete all).
    func emptyTrash() {
        recentlyDeleted.removeAll()
        saveDeletedDocuments()
        
        #if DEBUG
        print("🔥 Emptied Recently Deleted")
        #endif
    }
    
    /// Days remaining before a document is permanently deleted.
    func daysUntilPermanentDeletion(for deletedDoc: DeletedDocument) -> Int {
        let elapsed = Date().timeIntervalSince(deletedDoc.deletedAt)
        let remaining = retentionDays - elapsed
        return max(0, Int(remaining / (24 * 60 * 60)))
    }
    
    /// Find a document by ID.
    ///
    /// - Parameter id: The ID to search for.
    /// - Returns: The document if found, nil otherwise.
    func find(id: UUID) -> Document? {
        documents.first { $0.id == id }
    }
    
    /// Refresh documents from storage.
    ///
    /// ## Use Case
    /// Call this when returning from background, or on pull-to-refresh.
    func refresh() {
        loadDocuments()
    }
    
    /// Update reading progress for a document.
    ///
    /// - Parameters:
    ///   - id: The document ID.
    ///   - position: The new reading position.
    func updateProgress(id: UUID, position: Int) {
        guard var document = find(id: id) else { return }
        
        document.currentPosition = position
        document.lastOpened = Date()
        
        update(document)
    }
    
    /// Toggle favorite status for a document.
    ///
    /// - Parameter id: The document ID.
    func toggleFavorite(id: UUID) {
        guard var document = find(id: id) else { return }
        
        document.isFavorite.toggle()
        update(document)
    }
    
    // MARK: - Bookmark Methods
    
    /// Add a bookmark to a document.
    ///
    /// - Parameters:
    ///   - documentId: The document ID.
    ///   - position: The character position to bookmark.
    ///   - name: Optional name for the bookmark.
    func addBookmark(to documentId: UUID, at position: Int, name: String = "") {
        guard var document = find(id: documentId) else { return }
        
        let bookmark = Bookmark(name: name, position: position)
        document.bookmarks.append(bookmark)
        update(document)
        
        #if DEBUG
        print("🔖 Added bookmark at position \(position)")
        #endif
    }
    
    /// Remove a bookmark from a document.
    ///
    /// - Parameters:
    ///   - documentId: The document ID.
    ///   - bookmarkId: The bookmark ID to remove.
    func removeBookmark(from documentId: UUID, bookmarkId: UUID) {
        guard var document = find(id: documentId) else { return }
        
        document.bookmarks.removeAll { $0.id == bookmarkId }
        update(document)
        
        #if DEBUG
        print("🔖 Removed bookmark")
        #endif
    }
    
    /// Rename a bookmark.
    ///
    /// - Parameters:
    ///   - documentId: The document ID.
    ///   - bookmarkId: The bookmark ID.
    ///   - newName: The new name.
    func renameBookmark(in documentId: UUID, bookmarkId: UUID, to newName: String) {
        guard var document = find(id: documentId) else { return }
        guard let index = document.bookmarks.firstIndex(where: { $0.id == bookmarkId }) else { return }
        
        document.bookmarks[index].name = newName
        update(document)
    }
    
    // MARK: - Private Methods
    
    /// Load documents from storage.
    private func loadDocuments() {
        isLoading = true
        lastError = nil
        
        do {
            // Load from storage
            documents = try storage.load()
            
            // If empty, add sample documents
            if documents.isEmpty {
                documents = Document.samples
                saveDocuments()
            }
            
            #if DEBUG
            print("📚 Loaded \(documents.count) documents")
            #endif
            
        } catch {
            lastError = .loadFailed(error)
            documents = Document.samples  // Fallback to samples
            
            #if DEBUG
            print("⚠️ Failed to load documents: \(error)")
            #endif
        }
        
        isLoading = false
    }
    
    /// Save documents to storage.
    private func saveDocuments() {
        do {
            try storage.save(documents)
            
        } catch {
            lastError = .saveFailed(error)
            
            #if DEBUG
            print("⚠️ Failed to save documents: \(error)")
            #endif
        }
    }
    
    // MARK: - Recently Deleted Storage
    
    /// Load deleted documents from UserDefaults.
    private func loadDeletedDocuments() {
        guard let data = UserDefaults.standard.data(forKey: deletedStorageKey) else {
            return
        }
        
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            recentlyDeleted = try decoder.decode([DeletedDocument].self, from: data)
            
            #if DEBUG
            print("🗑️ Loaded \(recentlyDeleted.count) recently deleted documents")
            #endif
        } catch {
            #if DEBUG
            print("⚠️ Failed to load deleted documents: \(error)")
            #endif
        }
    }
    
    /// Save deleted documents to UserDefaults.
    private func saveDeletedDocuments() {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(recentlyDeleted)
            UserDefaults.standard.set(data, forKey: deletedStorageKey)
        } catch {
            #if DEBUG
            print("⚠️ Failed to save deleted documents: \(error)")
            #endif
        }
    }
    
    /// Remove documents older than 30 days from Recently Deleted.
    private func purgeExpiredDeletedDocuments() {
        let now = Date()
        let originalCount = recentlyDeleted.count
        
        recentlyDeleted.removeAll { deletedDoc in
            now.timeIntervalSince(deletedDoc.deletedAt) > retentionDays
        }
        
        let purgedCount = originalCount - recentlyDeleted.count
        if purgedCount > 0 {
            saveDeletedDocuments()
            
            #if DEBUG
            print("🔥 Purged \(purgedCount) expired documents from Recently Deleted")
            #endif
        }
    }
}

// MARK: - Deleted Document Wrapper
/// Wrapper for documents in the Recently Deleted folder.
/// Tracks when the document was deleted for auto-purge.
struct DeletedDocument: Codable, Identifiable {
    let document: Document
    let deletedAt: Date
    
    var id: UUID { document.id }
}

// MARK: - Repository Error
/// Errors that can occur in repository operations.
///
/// ## Swift Enums with Associated Values
/// Swift enums can carry data. This is like:
/// ```python
/// @dataclass
/// class DocumentNotFoundError(Exception):
///     document_id: UUID
///
/// @dataclass
/// class LoadFailedError(Exception):
///     underlying_error: Exception
/// ```
enum RepositoryError: Error, Equatable {
    case documentNotFound(UUID)
    case loadFailed(Error)
    case saveFailed(Error)
    
    /// Human-readable error message.
    var localizedDescription: String {
        switch self {
        case .documentNotFound(let id):
            return "Document not found: \(id)"
        case .loadFailed(let error):
            return "Failed to load documents: \(error.localizedDescription)"
        case .saveFailed(let error):
            return "Failed to save documents: \(error.localizedDescription)"
        }
    }
    
    /// Equatable conformance.
    static func == (lhs: RepositoryError, rhs: RepositoryError) -> Bool {
        switch (lhs, rhs) {
        case (.documentNotFound(let id1), .documentNotFound(let id2)):
            return id1 == id2
        case (.loadFailed, .loadFailed), (.saveFailed, .saveFailed):
            return true
        default:
            return false
        }
    }
}

// MARK: - User Defaults Storage
/// Storage implementation using UserDefaults.
///
/// ## UserDefaults
/// UserDefaults is a simple key-value store that persists data.
/// It's suitable for:
/// - Small amounts of data
/// - User preferences
/// - Simple app state
///
/// For larger datasets, consider CoreData or SwiftData.
///
/// ## Python Equivalent
/// Like using shelve or a simple JSON file:
/// ```python
/// import json
///
/// class UserDefaultsStorage:
///     def __init__(self, key: str = "documents"):
///         self._key = key
///         self._file_path = Path.home() / ".app_storage" / f"{key}.json"
///
///     def save(self, items: List[Document]):
///         with open(self._file_path, 'w') as f:
///             json.dump([item.to_dict() for item in items], f)
///
///     def load(self) -> List[Document]:
///         if not self._file_path.exists():
///             return []
///         with open(self._file_path) as f:
///             data = json.load(f)
///             return [Document.from_dict(d) for d in data]
/// ```
final class UserDefaultsStorage: StorageProtocol {
    
    /// The type of items stored.
    typealias Item = Document
    
    /// The key used for storage.
    private let key: String
    
    /// JSON encoder for serialization.
    private let encoder = JSONEncoder()
    
    /// JSON decoder for deserialization.
    private let decoder = JSONDecoder()
    
    /// Creates a storage with the specified key.
    init(key: String = "speechify_documents") {
        self.key = key
    }
    
    /// Save items to UserDefaults.
    func save(_ items: [Document]) throws {
        let data = try encoder.encode(items)
        UserDefaults.standard.set(data, forKey: key)
    }
    
    /// Load items from UserDefaults.
    func load() throws -> [Document] {
        guard let data = UserDefaults.standard.data(forKey: key) else {
            return []
        }
        return try decoder.decode([Document].self, from: data)
    }
    
    /// Delete an item by ID.
    func delete(id: UUID) throws {
        var items = try load()
        items.removeAll { $0.id == id }
        try save(items)
    }
    
    /// Check if an item exists.
    func exists(id: UUID) -> Bool {
        guard let items = try? load() else { return false }
        return items.contains { $0.id == id }
    }
}

// MARK: - File Storage
/// Storage implementation using the file system.
///
/// ## Why File Storage?
/// UserDefaults has a soft limit of ~1MB and is meant for preferences, not data.
/// File storage allows:
/// - Unlimited document size
/// - Better performance for large datasets
/// - Individual document files (future optimization)
/// - Easier backup/export
///
/// ## Storage Location
/// Documents are stored in the app's Documents directory:
/// `~/Documents/speechify_documents.json`
///
/// ## Python Equivalent
/// ```python
/// import json
/// from pathlib import Path
///
/// class FileStorage:
///     def __init__(self, filename: str = "documents.json"):
///         self._file_path = Path.home() / "Documents" / filename
///
///     def save(self, items: List[Document]):
///         with open(self._file_path, 'w') as f:
///             json.dump([item.to_dict() for item in items], f, indent=2)
///
///     def load(self) -> List[Document]:
///         if not self._file_path.exists():
///             return []
///         with open(self._file_path) as f:
///             return [Document.from_dict(d) for d in json.load(f)]
/// ```
final class FileStorage: StorageProtocol {
    
    /// The type of items stored.
    typealias Item = Document
    
    /// The filename for storage.
    private let filename: String
    
    /// JSON encoder for serialization.
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    
    /// JSON decoder for deserialization.
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
    
    /// File manager for file operations.
    private let fileManager = FileManager.default
    
    /// Creates a file storage with the specified filename.
    ///
    /// - Parameter filename: The name of the JSON file (default: "speechify_documents.json")
    init(filename: String = "speechify_documents.json") {
        self.filename = filename
        
        // Migrate from UserDefaults if needed
        migrateFromUserDefaultsIfNeeded()
    }
    
    /// The URL for the storage file.
    private var fileURL: URL {
        let documentsDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documentsDirectory.appendingPathComponent(filename)
    }
    
    /// Save items to file.
    ///
    /// ## Thread Safety
    /// File writes are atomic - we write to a temp file first, then move it.
    /// This prevents data corruption if the app crashes mid-write.
    func save(_ items: [Document]) throws {
        let data = try encoder.encode(items)
        
        // Write atomically to prevent corruption
        try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        
        #if DEBUG
        let sizeKB = Double(data.count) / 1024.0
        print("💾 Saved \(items.count) documents (\(String(format: "%.1f", sizeKB)) KB)")
        #endif
    }
    
    /// Load items from file.
    func load() throws -> [Document] {
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return []
        }
        
        let data = try Data(contentsOf: fileURL)
        let documents = try decoder.decode([Document].self, from: data)
        
        #if DEBUG
        let sizeKB = Double(data.count) / 1024.0
        print("📂 Loaded \(documents.count) documents (\(String(format: "%.1f", sizeKB)) KB)")
        #endif
        
        return documents
    }
    
    /// Delete an item by ID.
    func delete(id: UUID) throws {
        var items = try load()
        items.removeAll { $0.id == id }
        try save(items)
    }
    
    /// Check if an item exists.
    func exists(id: UUID) -> Bool {
        guard let items = try? load() else { return false }
        return items.contains { $0.id == id }
    }
    
    // MARK: - Migration
    
    /// Migrate data from UserDefaults to file storage.
    ///
    /// This runs once on first launch after the update.
    /// It safely moves existing documents from UserDefaults to the file system.
    private func migrateFromUserDefaultsIfNeeded() {
        let migrationKey = "hasCompletedStorageMigration"
        
        // Check if migration already done
        guard !UserDefaults.standard.bool(forKey: migrationKey) else {
            return
        }
        
        // Check if there's data in UserDefaults to migrate
        guard let oldData = UserDefaults.standard.data(forKey: "speechify_documents") else {
            // No old data, mark migration as complete
            UserDefaults.standard.set(true, forKey: migrationKey)
            #if DEBUG
            print("📦 No UserDefaults data to migrate")
            #endif
            return
        }
        
        do {
            // Decode old documents
            let oldDecoder = JSONDecoder()
            let documents = try oldDecoder.decode([Document].self, from: oldData)
            
            // Save to file storage
            try save(documents)
            
            // Clear UserDefaults data (free up space)
            UserDefaults.standard.removeObject(forKey: "speechify_documents")
            
            // Mark migration complete
            UserDefaults.standard.set(true, forKey: migrationKey)
            
            #if DEBUG
            print("✅ Migrated \(documents.count) documents from UserDefaults to file storage")
            #endif
            
        } catch {
            #if DEBUG
            print("⚠️ Migration failed: \(error.localizedDescription)")
            #endif
            // Don't mark as complete - will retry next launch
        }
    }
    
    /// Get storage statistics for debugging.
    var storageInfo: (fileSize: Int, documentCount: Int)? {
        guard let data = try? Data(contentsOf: fileURL),
              let documents = try? decoder.decode([Document].self, from: data) else {
            return nil
        }
        return (data.count, documents.count)
    }
}
