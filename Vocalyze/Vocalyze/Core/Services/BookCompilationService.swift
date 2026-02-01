// MARK: - Book Compilation Service
import Foundation
import Combine

/// Service for compiling multiple chapters into organized books.
///
/// ## Problem Solved
/// When scraping 1000 chapters, having 1000 separate library items is unusable.
/// This service compiles chapters into proper "books" for clean organization.
///
/// ## Compilation Options
/// 1. **Single Book**: All chapters → 1 book
/// 2. **Multiple Volumes**: Split by chapter ranges (e.g., 1-100, 101-200)
/// 3. **By Size**: Split when combined content exceeds a size limit
///
/// ## How It Works
/// ```
/// [Chapter 1] + [Chapter 2] + ... + [Chapter 100]
///                    ↓
/// [Book: "Novel Name - Volume 1"]
///   - chapters: [Chapter 1, Chapter 2, ..., Chapter 100]
///   - content: "Chapter 1\n...\nChapter 2\n..." (combined)
/// ```
///
/// ## Python Equivalent
/// ```python
/// class BookCompilationService:
///     def compile_to_book(
///         self,
///         chapters: List[ScrapedChapter],
///         title: str,
///         author: str
///     ) -> Document:
///         combined_content = "\n\n".join(ch.content for ch in chapters)
///         return Document(
///             title=title,
///             content=combined_content,
///             chapters=chapters
///         )
/// ```
@MainActor
final class BookCompilationService: ObservableObject {
    
    // MARK: - Published Properties
    
    @Published private(set) var isCompiling = false
    @Published private(set) var progress: CompilationProgress = CompilationProgress()
    
    // MARK: - Compilation Options
    
    /// How to split chapters into books.
    enum CompilationMode {
        /// All chapters into a single book
        case singleBook
        
        /// Split into volumes by chapter count (e.g., 100 chapters per volume)
        case byChapterCount(Int)
        
        /// Split into volumes by word count (e.g., 100,000 words per volume)
        case byWordCount(Int)
        
        /// Custom ranges (e.g., [(1, 50), (51, 100), ...])
        case customRanges([(start: Int, end: Int)])
    }
    
    // MARK: - Public Methods
    
    /// Compile scraped chapters into one or more books.
    ///
    /// - Parameters:
    ///   - chapters: The scraped chapters to compile
    ///   - title: Base title for the book(s)
    ///   - author: Author name
    ///   - mode: How to split into books
    /// - Returns: Array of compiled Document books
    func compile(
        chapters: [ScrapedChapter],
        title: String,
        author: String,
        mode: CompilationMode = .singleBook
    ) -> [Document] {
        
        guard !chapters.isEmpty else { return [] }
        
        isCompiling = true
        progress.reset()
        progress.totalChapters = chapters.count
        
        defer { isCompiling = false }
        
        // Sort chapters by number (if available) or order received
        let sortedChapters = chapters.sorted { ch1, ch2 in
            // Try to extract chapter number from title
            let num1 = extractChapterNumber(from: ch1.title) ?? 0
            let num2 = extractChapterNumber(from: ch2.title) ?? 0
            return num1 < num2
        }
        
        // Split into groups based on mode
        let chapterGroups = splitChapters(sortedChapters, mode: mode)
        
        // Compile each group into a book
        var books: [Document] = []
        
        for (index, group) in chapterGroups.enumerated() {
            let bookTitle: String
            if chapterGroups.count == 1 {
                bookTitle = title
            } else {
                bookTitle = "\(title) - Volume \(index + 1)"
            }
            
            let book = compileGroup(
                chapters: group,
                title: bookTitle,
                author: author,
                volumeNumber: chapterGroups.count > 1 ? index + 1 : nil
            )
            
            books.append(book)
            progress.completedBooks = books.count
            
            #if DEBUG
            print("📚 Compiled: \(bookTitle) (\(group.count) chapters)")
            #endif
        }
        
        return books
    }
    
    /// Compile a single book from scraped chapters (convenience method).
    func compileSingleBook(
        chapters: [ScrapedChapter],
        title: String,
        author: String
    ) -> Document {
        compile(chapters: chapters, title: title, author: author, mode: .singleBook).first!
    }
    
    /// Compile into volumes with specified chapters per volume.
    func compileIntoVolumes(
        chapters: [ScrapedChapter],
        title: String,
        author: String,
        chaptersPerVolume: Int
    ) -> [Document] {
        compile(
            chapters: chapters,
            title: title,
            author: author,
            mode: .byChapterCount(chaptersPerVolume)
        )
    }
    
    // MARK: - Private Methods
    
    /// Split chapters into groups based on compilation mode.
    private func splitChapters(
        _ chapters: [ScrapedChapter],
        mode: CompilationMode
    ) -> [[ScrapedChapter]] {
        
        switch mode {
        case .singleBook:
            return [chapters]
            
        case .byChapterCount(let count):
            return chapters.chunked(into: count)
            
        case .byWordCount(let maxWords):
            return splitByWordCount(chapters, maxWords: maxWords)
            
        case .customRanges(let ranges):
            return splitByRanges(chapters, ranges: ranges)
        }
    }
    
    /// Split chapters when combined word count exceeds limit.
    private func splitByWordCount(
        _ chapters: [ScrapedChapter],
        maxWords: Int
    ) -> [[ScrapedChapter]] {
        
        var groups: [[ScrapedChapter]] = []
        var currentGroup: [ScrapedChapter] = []
        var currentWordCount = 0
        
        for chapter in chapters {
            let chapterWords = chapter.wordCount
            
            if currentWordCount + chapterWords > maxWords && !currentGroup.isEmpty {
                groups.append(currentGroup)
                currentGroup = []
                currentWordCount = 0
            }
            
            currentGroup.append(chapter)
            currentWordCount += chapterWords
        }
        
        if !currentGroup.isEmpty {
            groups.append(currentGroup)
        }
        
        return groups
    }
    
    /// Split chapters by custom ranges.
    private func splitByRanges(
        _ chapters: [ScrapedChapter],
        ranges: [(start: Int, end: Int)]
    ) -> [[ScrapedChapter]] {
        
        var groups: [[ScrapedChapter]] = []
        
        for range in ranges {
            let startIndex = max(0, range.start - 1) // Convert to 0-based
            let endIndex = min(chapters.count, range.end)
            
            if startIndex < endIndex {
                let group = Array(chapters[startIndex..<endIndex])
                groups.append(group)
            }
        }
        
        return groups
    }
    
    /// Compile a group of chapters into a single Document.
    private func compileGroup(
        chapters: [ScrapedChapter],
        title: String,
        author: String,
        volumeNumber: Int?
    ) -> Document {
        
        // Build combined content with chapter markers
        var combinedContent = ""
        var documentChapters: [Chapter] = []
        var currentPosition = 0
        
        for (index, scraped) in chapters.enumerated() {
            progress.processedChapters = index + 1
            
            // Add chapter separator
            let separator = index > 0 ? "\n\n---\n\n" : ""
            
            // Add chapter header
            let header = "# \(scraped.title)\n\n"
            
            // Build chapter section
            let chapterText = separator + header + scraped.content
            
            // Create Chapter model
            let chapter = Chapter(
                title: scraped.title,
                content: scraped.content,
                sourceURL: scraped.url,
                chapterNumber: index + 1,
                scrapedAt: scraped.scrapedAt,
                startPosition: currentPosition + separator.count
            )
            documentChapters.append(chapter)
            
            // Append to combined content
            combinedContent += chapterText
            currentPosition = combinedContent.count
        }
        
        // Calculate total stats
        let totalWords = chapters.reduce(0) { $0 + $1.wordCount }
        
        #if DEBUG
        print("📖 Book compiled: \(title)")
        print("   - Chapters: \(chapters.count)")
        print("   - Words: \(totalWords)")
        print("   - Characters: \(combinedContent.count)")
        #endif
        
        // Create the Document
        return Document(
            title: title,
            author: author,
            content: combinedContent,
            source: .web,
            tags: volumeNumber.map { ["Volume \($0)"] } ?? [],
            chapters: documentChapters
        )
    }
    
    /// Extract chapter number from title (e.g., "Chapter 42: Title" → 42)
    private func extractChapterNumber(from title: String) -> Int? {
        // Try various patterns
        let patterns = [
            #"Chapter\s*(\d+)"#,
            #"Ch\.?\s*(\d+)"#,
            #"#(\d+)"#,
            #"(\d+)\."#,
            #"^(\d+)\s"#
        ]
        
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
               let range = Range(match.range(at: 1), in: title) {
                return Int(title[range])
            }
        }
        
        return nil
    }
}

// MARK: - Compilation Progress
/// Tracks progress during book compilation.
struct CompilationProgress {
    var totalChapters: Int = 0
    var processedChapters: Int = 0
    var completedBooks: Int = 0
    
    var percentComplete: Double {
        guard totalChapters > 0 else { return 0 }
        return Double(processedChapters) / Double(totalChapters)
    }
    
    mutating func reset() {
        totalChapters = 0
        processedChapters = 0
        completedBooks = 0
    }
}

// MARK: - Array Extension
extension Array {
    /// Split array into chunks of specified size.
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}
