// MARK: - Book Compilation Service Tests
import XCTest
@testable import Vocalyze

/// Tests for BookCompilationService.
///
/// ## Critical Scenarios
/// - Compiling 0 chapters (edge case)
/// - Compiling 1 chapter
/// - Compiling many chapters into single book
/// - Splitting into volumes
/// - Chapter ordering
@MainActor
final class BookCompilationServiceTests: XCTestCase {
    
    var sut: BookCompilationService!
    
    override func setUp() {
        super.setUp()
        sut = BookCompilationService()
    }
    
    override func tearDown() {
        sut = nil
        super.tearDown()
    }
    
    // MARK: - Single Book Compilation
    
    func test_compile_single_book_combines_content() async {
        // Given
        let chapters = createMockChapters(count: 3)
        
        // When
        let books = sut.compile(
            chapters: chapters,
            title: "Test Novel",
            author: "Test Author",
            mode: .singleBook
        )
        
        // Then
        XCTAssertEqual(books.count, 1)
        XCTAssertEqual(books.first?.chapters.count, 3)
        XCTAssertTrue(books.first?.content.contains("Chapter 1") ?? false)
        XCTAssertTrue(books.first?.content.contains("Chapter 3") ?? false)
    }
    
    func test_compile_empty_chapters_returns_empty() {
        // Given
        let chapters: [ScrapedChapter] = []
        
        // When
        let books = sut.compile(
            chapters: chapters,
            title: "Empty",
            author: "Author",
            mode: .singleBook
        )
        
        // Then
        XCTAssertTrue(books.isEmpty)
    }
    
    func test_compile_single_chapter() {
        // Given
        let chapters = createMockChapters(count: 1)
        
        // When
        let book = sut.compileSingleBook(
            chapters: chapters,
            title: "Single",
            author: "Author"
        )
        
        // Then
        XCTAssertEqual(book.chapters.count, 1)
        XCTAssertEqual(book.title, "Single")
    }
    
    // MARK: - Volume Splitting
    
    func test_compile_into_volumes() {
        // Given
        let chapters = createMockChapters(count: 25)
        
        // When
        let books = sut.compileIntoVolumes(
            chapters: chapters,
            title: "Long Novel",
            author: "Author",
            chaptersPerVolume: 10
        )
        
        // Then
        XCTAssertEqual(books.count, 3) // 10 + 10 + 5
        XCTAssertEqual(books[0].chapters.count, 10)
        XCTAssertEqual(books[1].chapters.count, 10)
        XCTAssertEqual(books[2].chapters.count, 5)
    }
    
    func test_volume_titles_are_numbered() {
        // Given
        let chapters = createMockChapters(count: 20)
        
        // When
        let books = sut.compileIntoVolumes(
            chapters: chapters,
            title: "My Novel",
            author: "Author",
            chaptersPerVolume: 10
        )
        
        // Then
        XCTAssertEqual(books[0].title, "My Novel - Volume 1")
        XCTAssertEqual(books[1].title, "My Novel - Volume 2")
    }
    
    // MARK: - Chapter Positions
    
    func test_chapters_have_correct_start_positions() {
        // Given
        let chapters = createMockChapters(count: 3)
        
        // When
        let book = sut.compileSingleBook(
            chapters: chapters,
            title: "Test",
            author: "Author"
        )
        
        // Then
        XCTAssertEqual(book.chapters[0].startPosition, 0)
        XCTAssertGreaterThan(book.chapters[1].startPosition, 0)
        XCTAssertGreaterThan(book.chapters[2].startPosition, book.chapters[1].startPosition)
    }
    
    // MARK: - Helpers
    
    private func createMockChapters(count: Int) -> [ScrapedChapter] {
        (1...count).map { num in
            ScrapedChapter(
                url: URL(string: "https://example.com/chapter/\(num)")!,
                title: "Chapter \(num): The Adventure",
                content: "This is the content of chapter \(num). It has some text.",
                nextChapterURL: num < count ? URL(string: "https://example.com/chapter/\(num + 1)") : nil,
                prevChapterURL: num > 1 ? URL(string: "https://example.com/chapter/\(num - 1)") : nil,
                scrapedAt: Date()
            )
        }
    }
}
