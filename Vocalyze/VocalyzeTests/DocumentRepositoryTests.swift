// MARK: - Document Repository Tests
import XCTest
@testable import Vocalyze

/// Unit tests for DocumentRepository.
///
/// ## Why Test This?
/// DocumentRepository is the core data layer. Bugs here mean:
/// - Lost documents
/// - Corrupted data
/// - Crashes on launch
///
/// ## Python Equivalent
/// ```python
/// import unittest
///
/// class TestDocumentRepository(unittest.TestCase):
///     def setUp(self):
///         self.storage = MockStorage()
///         self.repo = DocumentRepository(storage=self.storage)
///
///     def test_add_document(self):
///         doc = Document(title="Test")
///         self.repo.add(doc)
///         self.assertEqual(len(self.repo.documents), 1)
/// ```
final class DocumentRepositoryTests: XCTestCase {
    
    // MARK: - Properties
    
    var sut: DocumentRepository!  // System Under Test
    var mockStorage: MockStorage!
    
    // MARK: - Setup & Teardown
    
    override func setUp() {
        super.setUp()
        mockStorage = MockStorage()
        sut = DocumentRepository(storage: mockStorage)
    }
    
    override func tearDown() {
        sut = nil
        mockStorage = nil
        super.tearDown()
    }
    
    // MARK: - Add Tests
    
    func test_add_document_increases_count() {
        // Given
        let document = Document(
            title: "Test Document",
            author: "Test Author",
            content: "Test content"
        )
        let initialCount = sut.documents.count
        
        // When
        sut.add(document)
        
        // Then
        XCTAssertEqual(sut.documents.count, initialCount + 1)
    }
    
    func test_add_document_persists_to_storage() {
        // Given
        let document = Document(
            title: "Test",
            author: "Author",
            content: "Content"
        )
        
        // When
        sut.add(document)
        
        // Then
        XCTAssertTrue(mockStorage.saveCalled)
    }
    
    func test_add_document_can_be_found() {
        // Given
        let document = Document(
            title: "Findable",
            author: "Author",
            content: "Content"
        )
        
        // When
        sut.add(document)
        let found = sut.find(id: document.id)
        
        // Then
        XCTAssertNotNil(found)
        XCTAssertEqual(found?.title, "Findable")
    }
    
    // MARK: - Delete Tests
    
    func test_delete_removes_document() {
        // Given
        let document = Document(
            title: "To Delete",
            author: "Author",
            content: "Content"
        )
        sut.add(document)
        
        // When
        sut.delete(id: document.id)
        
        // Then
        XCTAssertNil(sut.find(id: document.id))
    }
    
    func test_delete_moves_to_recently_deleted() {
        // Given
        let document = Document(
            title: "To Trash",
            author: "Author",
            content: "Content"
        )
        sut.add(document)
        
        // When
        sut.delete(id: document.id)
        
        // Then
        XCTAssertEqual(sut.recentlyDeleted.count, 1)
        XCTAssertEqual(sut.recentlyDeleted.first?.document.title, "To Trash")
    }
    
    // MARK: - Restore Tests
    
    func test_restore_returns_document_to_library() {
        // Given
        let document = Document(
            title: "Restorable",
            author: "Author",
            content: "Content"
        )
        sut.add(document)
        sut.delete(id: document.id)
        
        // When
        sut.restore(id: document.id)
        
        // Then
        XCTAssertNotNil(sut.find(id: document.id))
        XCTAssertTrue(sut.recentlyDeleted.isEmpty)
    }
    
    // MARK: - Update Tests
    
    func test_update_modifies_document() {
        // Given
        var document = Document(
            title: "Original",
            author: "Author",
            content: "Content"
        )
        sut.add(document)
        
        // When
        document.title = "Updated"
        sut.update(document)
        
        // Then
        let found = sut.find(id: document.id)
        XCTAssertEqual(found?.title, "Updated")
    }
    
    func test_toggle_favorite() {
        // Given
        let document = Document(
            title: "Test",
            author: "Author",
            content: "Content",
            isFavorite: false
        )
        sut.add(document)
        
        // When
        sut.toggleFavorite(id: document.id)
        
        // Then
        let found = sut.find(id: document.id)
        XCTAssertTrue(found?.isFavorite ?? false)
    }
    
    // MARK: - Progress Tests
    
    func test_update_progress() {
        // Given
        let document = Document(
            title: "Test",
            author: "Author",
            content: "Some long content here",
            currentPosition: 0
        )
        sut.add(document)
        
        // When
        sut.updateProgress(id: document.id, position: 100)
        
        // Then
        let found = sut.find(id: document.id)
        XCTAssertEqual(found?.currentPosition, 100)
    }
    
    // MARK: - Bookmark Tests
    
    func test_add_bookmark() {
        // Given
        let document = Document(
            title: "Test",
            author: "Author",
            content: "Content"
        )
        sut.add(document)
        
        // When
        sut.addBookmark(to: document.id, at: 50, name: "Important")
        
        // Then
        let found = sut.find(id: document.id)
        XCTAssertEqual(found?.bookmarks.count, 1)
        XCTAssertEqual(found?.bookmarks.first?.name, "Important")
        XCTAssertEqual(found?.bookmarks.first?.position, 50)
    }
}

// MARK: - Mock Storage

/// Mock storage for testing without touching real files.
class MockStorage: StorageProtocol {
    typealias Item = Document
    
    var documents: [Document] = []
    var saveCalled = false
    var loadCalled = false
    
    func save(_ items: [Document]) throws {
        saveCalled = true
        documents = items
    }
    
    func load() throws -> [Document] {
        loadCalled = true
        return documents
    }
    
    func delete(id: UUID) throws {
        documents.removeAll { $0.id == id }
    }
    
    func exists(id: UUID) -> Bool {
        documents.contains { $0.id == id }
    }
}
