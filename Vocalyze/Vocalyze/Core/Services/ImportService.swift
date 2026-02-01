// MARK: - File Header
// ═══════════════════════════════════════════════════════════════════════════════
// ImportService.swift
// Vocalyze
//
// DESCRIPTION:
// Service for importing documents from various sources:
// - Plain text (clipboard, manual entry)
// - Web URLs (article extraction)
// - PDF files
// - Images (OCR)
//
// PYTHON EQUIVALENT:
// ```python
// import requests
// from bs4 import BeautifulSoup
// import pytesseract
// from PyPDF2 import PdfReader
//
// class ImportService:
//     def __init__(self, repository: DocumentRepository):
//         self._repository = repository
//
//     def import_from_text(self, title: str, content: str) -> Document:
//         doc = Document(title=title, content=content, source="manual")
//         self._repository.add(doc)
//         return doc
//
//     async def import_from_url(self, url: str) -> Document:
//         response = requests.get(url)
//         soup = BeautifulSoup(response.text, 'html.parser')
//         title = soup.find('title').text
//         content = soup.get_text()
//         return self.import_from_text(title, content)
// ```
// ═══════════════════════════════════════════════════════════════════════════════

import Foundation
import SwiftUI
import PDFKit
@preconcurrency import Vision

// MARK: - Import Service
/// Service for importing documents from various sources.
///
/// ## Supported Sources
/// - **Text**: Plain text from clipboard or manual entry
/// - **URL**: Extract article content from web pages
/// - **PDF**: Extract text from PDF documents
/// - **Image**: OCR text recognition from images
///
/// ## Async/Await
/// Import operations that may take time (URL fetching, OCR) are async.
/// This is exactly like Python's async/await:
///
/// ```python
/// async def import_from_url(self, url: str) -> Document:
///     async with aiohttp.ClientSession() as session:
///         async with session.get(url) as response:
///             html = await response.text()
///             # Process HTML...
/// ```
@MainActor
final class ImportService: ObservableObject, ImportServiceProtocol {
    
    // MARK: - Published Properties
    
    /// Whether an import is currently in progress.
    @Published private(set) var isImporting: Bool = false
    
    /// Progress of current import (0.0 to 1.0).
    @Published private(set) var importProgress: Double = 0
    
    /// Last error that occurred.
    @Published private(set) var lastError: ImportError?
    
    // MARK: - Private Properties
    
    /// Repository for storing imported documents.
    private let repository: DocumentRepository
    
    /// URL session for web requests.
    private let urlSession: URLSession
    
    // MARK: - Initialization
    
    /// Creates an import service with the specified repository.
    init(repository: DocumentRepository) {
        self.repository = repository
        
        // Configure URL session with reasonable timeouts
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        self.urlSession = URLSession(configuration: config)
    }
    
    // MARK: - Text Import
    
    /// Import a document from plain text.
    ///
    /// ## Parameters
    /// - title: The document title
    /// - content: The text content
    ///
    /// ## Returns
    /// The created document
    func importFromText(title: String, content: String) -> Document {
        let document = Document(
            title: title.isEmpty ? "Untitled" : title,
            author: "You",
            content: content,
            source: .manual
        )
        
        repository.add(document)
        
        #if DEBUG
        print("📄 Imported text document: \(document.title)")
        #endif
        
        return document
    }
    
    /// Import from clipboard.
    ///
    /// ## Returns
    /// The created document, or nil if clipboard is empty
    func importFromClipboard() -> Document? {
        guard let text = UIPasteboard.general.string,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            lastError = .emptyContent
            return nil
        }
        
        let document = Document(
            title: "Pasted Text",
            author: "Clipboard",
            content: text,
            source: .clipboard
        )
        
        repository.add(document)
        return document
    }
    
    // MARK: - URL Import
    
    /// Import a document from a web URL.
    ///
    /// ## Implementation
    /// 1. Fetch the HTML content
    /// 2. Extract title and article text
    /// 3. Clean and format the content
    /// 4. Create and save document
    ///
    /// ## Throws
    /// - `ImportError.invalidURL`: URL is malformed
    /// - `ImportError.networkError`: Network request failed
    /// - `ImportError.parsingError`: Failed to extract content
    ///
    /// ## Python Equivalent
    /// ```python
    /// async def import_from_url(self, url: str) -> Document:
    ///     try:
    ///         async with self.session.get(url) as response:
    ///             html = await response.text()
    ///             soup = BeautifulSoup(html, 'lxml')
    ///
    ///             # Extract title
    ///             title = soup.find('title').text if soup.find('title') else url
    ///
    ///             # Extract article content
    ///             article = soup.find('article') or soup.find('main') or soup.body
    ///             content = article.get_text(separator='\n', strip=True)
    ///
    ///             return Document(title=title, content=content, source='web')
    ///     except Exception as e:
    ///         raise ImportError(f"Failed to import from URL: {e}")
    /// ```
    func importFromURL(_ url: URL) async throws -> Document {
        isImporting = true
        importProgress = 0
        lastError = nil
        
        defer {
            isImporting = false
            importProgress = 0
        }
        
        do {
            // Fetch content
            importProgress = 0.2
            let (data, response) = try await urlSession.data(from: url)
            
            // Validate response
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                throw ImportError.networkError(NSError(domain: "HTTP", code: -1))
            }
            
            importProgress = 0.5
            
            // Convert to string
            guard let html = String(data: data, encoding: .utf8) else {
                throw ImportError.parsingError("Failed to decode HTML")
            }
            
            // Extract content
            importProgress = 0.7
            let (title, content) = extractContent(from: html, url: url)
            
            guard !content.isEmpty else {
                throw ImportError.emptyContent
            }
            
            // Create document
            importProgress = 0.9
            let document = Document(
                title: title,
                author: url.host ?? "Web",
                content: content,
                source: .web
            )
            
            repository.add(document)
            importProgress = 1.0
            
            #if DEBUG
            print("🌐 Imported web document: \(document.title)")
            #endif
            
            return document
            
        } catch let error as ImportError {
            lastError = error
            throw error
        } catch {
            let importError = ImportError.networkError(error)
            lastError = importError
            throw importError
        }
    }
    
    /// Extract title and content from HTML.
    ///
    /// ## Implementation
    /// Simple regex-based extraction. For production, consider using
    /// a proper HTML parser like SwiftSoup.
    private func extractContent(from html: String, url: URL) -> (title: String, content: String) {
        // Extract title
        var title = url.lastPathComponent
        if let titleMatch = html.range(of: "<title[^>]*>(.*?)</title>",
                                        options: .regularExpression) {
            let titleHTML = String(html[titleMatch])
            title = titleHTML
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        
        // Remove scripts and styles
        var content = html
        content = content.replacingOccurrences(
            of: "<script[^>]*>.*?</script>",
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        content = content.replacingOccurrences(
            of: "<style[^>]*>.*?</style>",
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        
        // Remove HTML tags
        content = content.replacingOccurrences(
            of: "<[^>]+>",
            with: "\n",
            options: .regularExpression
        )
        
        // Decode HTML entities
        content = content
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
        
        // Clean up whitespace
        content = content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        
        return (title, content)
    }
    
    // MARK: - PDF Import
    
    /// Import a document from PDF data.
    ///
    /// ## Implementation
    /// Uses PDFKit to extract text from each page.
    func importFromPDF(_ data: Data) async throws -> Document {
        isImporting = true
        importProgress = 0
        lastError = nil
        
        defer {
            isImporting = false
            importProgress = 0
        }
        
        // Create PDF document
        guard let pdfDocument = PDFDocument(data: data) else {
            let error = ImportError.parsingError("Invalid PDF data")
            lastError = error
            throw error
        }
        
        // Extract text from all pages
        var textContent = ""
        let pageCount = pdfDocument.pageCount
        
        for i in 0..<pageCount {
            guard let page = pdfDocument.page(at: i),
                  let pageContent = page.string else {
                continue
            }
            
            textContent += pageContent + "\n\n"
            importProgress = Double(i + 1) / Double(pageCount) * 0.8
        }
        
        guard !textContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            let error = ImportError.emptyContent
            lastError = error
            throw error
        }
        
        // Get title from PDF metadata or first line
        var title = "PDF Document"
        if let metadata = pdfDocument.documentAttributes,
           let pdfTitle = metadata[PDFDocumentAttribute.titleAttribute] as? String,
           !pdfTitle.isEmpty {
            title = pdfTitle
        } else if let firstLine = textContent.components(separatedBy: .newlines).first {
            title = String(firstLine.prefix(50))
        }
        
        importProgress = 0.9
        
        let document = Document(
            title: title,
            author: "PDF",
            content: textContent.trimmingCharacters(in: .whitespacesAndNewlines),
            source: .pdf
        )
        
        repository.add(document)
        importProgress = 1.0
        
        #if DEBUG
        print("📕 Imported PDF: \(document.title) (\(pageCount) pages)")
        #endif
        
        return document
    }
    
    // MARK: - Image Import (OCR)
    
    /// Import a document from an image using OCR.
    ///
    /// ## Implementation
    /// Uses Vision framework for text recognition.
    ///
    /// ## Python Equivalent
    /// ```python
    /// def import_from_image(self, image: Image) -> Document:
    ///     text = pytesseract.image_to_string(image)
    ///     return Document(title="Scanned Text", content=text, source="ocr")
    /// ```
    func importFromImage(_ image: UIImage) async throws -> Document {
        isImporting = true
        importProgress = 0
        lastError = nil
        
        defer {
            isImporting = false
            importProgress = 0
        }
        
        guard let cgImage = image.cgImage else {
            let error = ImportError.parsingError("Invalid image")
            lastError = error
            throw error
        }
        
        importProgress = 0.2
        
        // Create text recognition request
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        
        // Create request handler
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        
        importProgress = 0.4
        
        // Perform OCR on background thread to avoid freezing UI
        // Vision's perform() is synchronous and CPU-intensive
        let recognizedText: String = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try handler.perform([request])
                    
                    guard let observations = request.results else {
                        continuation.resume(throwing: ImportError.emptyContent)
                        return
                    }
                    
                    let text = observations
                        .compactMap { $0.topCandidates(1).first?.string }
                        .joined(separator: "\n")
                    
                    continuation.resume(returning: text)
                } catch {
                    continuation.resume(throwing: ImportError.ocrFailed(error))
                }
            }
        }
        
        importProgress = 0.7
        
        guard !recognizedText.isEmpty else {
            let error = ImportError.emptyContent
            lastError = error
            throw error
        }
        
        importProgress = 0.9
        
        let document = Document(
            title: "Scanned Text",
            author: "Camera",
            content: recognizedText,
            source: .ocr
        )
        
        repository.add(document)
        importProgress = 1.0
        
        #if DEBUG
        print("📷 Imported scanned text: \(document.wordCount) words")
        #endif
        
        return document
    }
}

// MARK: - Import Error
/// Errors that can occur during document import.
enum ImportError: Error, LocalizedError {
    case invalidURL
    case networkError(Error)
    case parsingError(String)
    case emptyContent
    case ocrFailed(Error)
    case unsupportedFormat
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .parsingError(let message):
            return "Parsing error: \(message)"
        case .emptyContent:
            return "No text content found"
        case .ocrFailed(let error):
            return "Text recognition failed: \(error.localizedDescription)"
        case .unsupportedFormat:
            return "Unsupported file format"
        }
    }
}
