// MARK: - Import View
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ImportView: View {
    @EnvironmentObject var importService: ImportService
    @EnvironmentObject var repository: DocumentRepository
    @Environment(\.dismiss) var dismiss
    
    @State private var selectedTab: ImportTab = .text
    @State private var textTitle = ""
    @State private var textContent = ""
    @State private var urlString = ""
    @State private var isImporting = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showCamera = false
    @State private var selectedPhoto: PhotosPickerItem?
    
    enum ImportTab: String, CaseIterable {
        case text = "Text"
        case url = "URL"
        case pdf = "PDF"
        case novel = "Novel"
        case photo = "Scan"
    }
    
    @State private var showFilePicker = false
    
    @State private var showWebNovelImport = false
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Tab picker
                Picker("Import Type", selection: $selectedTab) {
                    ForEach(ImportTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding()
                
                // Content based on selected tab
                Group {
                    switch selectedTab {
                    case .text:
                        textImportView
                    case .url:
                        urlImportView
                    case .pdf:
                        pdfImportView
                    case .novel:
                        webNovelImportView
                    case .photo:
                        photoImportView
                    }
                }
                
                Spacer()
            }
            .navigationTitle("Import Document")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    if isImporting {
                        ProgressView()
                    }
                }
            }
            .alert("Import Error", isPresented: $showError) {
                Button("OK") {}
            } message: {
                Text(errorMessage)
            }
        }
    }
    
    // MARK: - Text Import
    
    private var textImportView: some View {
        ScrollView {
            VStack(spacing: 16) {
                TextField("Title", text: $textTitle)
                    .textFieldStyle(.roundedBorder)
                
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $textContent)
                        .frame(minHeight: 200)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.gray.opacity(0.2))
                        )
                    
                    if textContent.isEmpty {
                        Text("Paste or type your text here...")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 4)
                            .allowsHitTesting(false)
                    }
                }
                
                HStack {
                    Button {
                        if let clipboard = UIPasteboard.general.string {
                            textContent = clipboard
                        }
                    } label: {
                        Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                    }
                    
                    Spacer()
                    
                    Text("\(textContent.split(separator: " ").count) words")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                Button {
                    importText()
                } label: {
                    Text("Import Text")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(textContent.isEmpty ? Color.gray : Color.accentColor)
                        .foregroundStyle(.white)
                        .cornerRadius(12)
                }
                .disabled(textContent.isEmpty)
            }
            .padding()
        }
    }
    
    // MARK: - URL Import
    
    private var urlImportView: some View {
        VStack(spacing: 16) {
            TextField("Enter URL", text: $urlString)
                .textFieldStyle(.roundedBorder)
                .autocapitalization(.none)
                .keyboardType(.URL)
            
            Text("Enter a web page URL to extract its article content.")
                .font(.caption)
                .foregroundStyle(.secondary)
            
            Button {
                importFromURL()
            } label: {
                Text("Import from URL")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(urlString.isEmpty ? Color.gray : Color.accentColor)
                    .foregroundStyle(.white)
                    .cornerRadius(12)
            }
            .disabled(urlString.isEmpty || isImporting)
            
            if isImporting {
                ProgressView(value: importService.importProgress)
                    .padding(.top)
            }
            
            Spacer()
        }
        .padding()
    }
    
    // MARK: - PDF Import
    
    private var pdfImportView: some View {
        VStack(spacing: 24) {
            Image(systemName: "doc.richtext")
                .font(.system(size: 60))
                .foregroundStyle(Color.accentColor)
            
            Text("Import PDF Books")
                .font(.title2)
                .fontWeight(.bold)
            
            Text("Upload a PDF file to convert it to an audiobook. The text will be extracted and made available for listening.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            
            Button {
                showFilePicker = true
            } label: {
                Label("Choose PDF File", systemImage: "folder")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .cornerRadius(12)
            }
            .padding(.horizontal)
            
            if isImporting {
                VStack(spacing: 8) {
                    ProgressView(value: importService.importProgress)
                    Text("Extracting text from PDF...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal)
            }
            
            Spacer()
        }
        .padding()
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            handlePDFSelection(result)
        }
    }
    
    private func handlePDFSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            
            // Start accessing security-scoped resource
            let hasAccess = url.startAccessingSecurityScopedResource()
            
            // Read data synchronously while we have access
            let pdfData: Data
            do {
                pdfData = try Data(contentsOf: url)
            } catch let readError as NSError {
                // Stop access if we started it
                if hasAccess {
                    url.stopAccessingSecurityScopedResource()
                }
                
                // Provide user-friendly error messages
                errorMessage = friendlyErrorMessage(for: readError)
                showError = true
                return
            }
            
            // Stop accessing security-scoped resource now that we have the data
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }
            
            // Now process the PDF data asynchronously
            Task {
                do {
                    isImporting = true
                    _ = try await importService.importFromPDF(pdfData)
                    await MainActor.run {
                        isImporting = false
                        dismiss()
                    }
                } catch {
                    await MainActor.run {
                        isImporting = false
                        errorMessage = friendlyErrorMessage(for: error)
                        showError = true
                    }
                }
            }
            
        case .failure(let error):
            errorMessage = friendlyErrorMessage(for: error)
            showError = true
        }
    }
    
    /// Convert system errors to user-friendly messages
    private func friendlyErrorMessage(for error: Error) -> String {
        let nsError = error as NSError
        
        switch nsError.domain {
        case NSCocoaErrorDomain:
            switch nsError.code {
            case NSFileReadNoPermissionError, 257: // Permission denied
                return "Unable to access this file. Please try selecting it again, or check that the app has permission to access your files."
            case NSFileReadNoSuchFileError:
                return "The file could not be found. It may have been moved or deleted."
            case NSFileReadCorruptFileError:
                return "The file appears to be corrupted and cannot be read."
            case NSFileWriteOutOfSpaceError, 640: // Disk full
                return "Your device is running low on storage. Please free up some space and try again."
            case NSFileReadUnknownError:
                return "Unable to read the file. Please try again."
            default:
                break
            }
        case NSPOSIXErrorDomain:
            switch nsError.code {
            case 28: // ENOSPC - No space left on device
                return "Your device is running low on storage. Please free up some space and try again."
            case 13: // EACCES - Permission denied
                return "Unable to access this file. Please check app permissions in Settings."
            default:
                break
            }
        default:
            break
        }
        
        // Check for specific error messages
        let description = error.localizedDescription.lowercased()
        if description.contains("permission") || description.contains("access") {
            return "Unable to access this file. Please try selecting it again or check app permissions."
        }
        if description.contains("space") || description.contains("storage") || description.contains("disk full") {
            return "Your device is running low on storage. Please free up some space and try again."
        }
        if description.contains("corrupt") {
            return "The file appears to be corrupted and cannot be read."
        }
        
        // Default to the system message with a prefix
        return "Import failed: \(error.localizedDescription)"
    }
    
    // MARK: - Web Novel Import
    
    private var webNovelImportView: some View {
        VStack(spacing: 24) {
            Image(systemName: "book.pages")
                .font(.system(size: 60))
                .foregroundStyle(Color.accentColor)
            
            Text("Import Web Novels")
                .font(.title2)
                .fontWeight(.bold)
            
            Text("Download chapters from web novel sites like Novelfire, LightNovelWorld, and more. Supports batch downloading of multiple chapters.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            
            VStack(spacing: 12) {
                Button {
                    showWebNovelImport = true
                } label: {
                    Label("Open Web Novel Importer", systemImage: "globe")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.accentColor)
                        .foregroundStyle(.white)
                        .cornerRadius(12)
                }
            }
            .padding(.horizontal)
            
            Spacer()
        }
        .padding()
        .sheet(isPresented: $showWebNovelImport) {
            WebNovelImportView()
                .environmentObject(repository)
        }
    }
    
    // MARK: - Photo Import
    
    private var photoImportView: some View {
        VStack(spacing: 24) {
            Image(systemName: "doc.text.viewfinder")
                .font(.system(size: 60))
                .foregroundStyle(.secondary)
            
            Text("Scan text from an image using your camera or photo library.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            
            VStack(spacing: 12) {
                Button {
                    showCamera = true
                } label: {
                    Label("Open Camera", systemImage: "camera")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.accentColor)
                        .foregroundStyle(.white)
                        .cornerRadius(12)
                }
                
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Label("Choose from Library", systemImage: "photo.on.rectangle")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.secondary.opacity(0.1))
                        .foregroundStyle(.primary)
                        .cornerRadius(12)
                }
            }
            .padding(.horizontal)
            
            Spacer()
        }
        .padding(.top, 40)
        .onChange(of: selectedPhoto) { _, newValue in
            if let item = newValue {
                Task {
                    await importFromPhoto(item)
                }
            }
        }
        .sheet(isPresented: $showCamera) {
            CameraView { image in
                showCamera = false
                Task {
                    await importFromCameraImage(image)
                }
            }
        }
    }
    
    private func importFromCameraImage(_ image: UIImage) async {
        isImporting = true
        
        do {
            _ = try await importService.importFromImage(image)
            await MainActor.run {
                dismiss()
            }
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
                showError = true
            }
        }
        
        await MainActor.run {
            isImporting = false
        }
    }
    
    // MARK: - Import Actions
    
    private func importText() {
        // The importFromText method adds the document to the repository
        // We don't need to use the returned document here
        _ = importService.importFromText(
            title: textTitle.isEmpty ? "Imported Text" : textTitle,
            content: textContent
        )
        dismiss()
    }
    
    private func importFromURL() {
        guard let url = URL(string: urlString) else {
            errorMessage = "Invalid URL"
            showError = true
            return
        }
        
        isImporting = true
        
        Task {
            do {
                _ = try await importService.importFromURL(url)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
            isImporting = false
        }
    }
    
    private func importFromPhoto(_ item: PhotosPickerItem) async {
        isImporting = true
        
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                throw ImportError.parsingError("Failed to load image")
            }
            
            _ = try await importService.importFromImage(image)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
        
        isImporting = false
    }
}

#Preview {
    ImportView()
        .environmentObject(ImportService(repository: DocumentRepository(storage: UserDefaultsStorage())))
        .environmentObject(DocumentRepository(storage: UserDefaultsStorage()))
}

// MARK: - ═══════════════════════════════════════════════════════════════════════════════
// Camera View (UIImagePickerController wrapper)
// ═══════════════════════════════════════════════════════════════════════════════════════

struct CameraView: UIViewControllerRepresentable {
    let onImageCaptured: (UIImage) -> Void
    @Environment(\.dismiss) var dismiss
    
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraView
        
        init(_ parent: CameraView) {
            self.parent = parent
        }
        
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImageCaptured(image)
            }
            parent.dismiss()
        }
        
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - ═══════════════════════════════════════════════════════════════════════════════
// Web Novel Import View
// ═══════════════════════════════════════════════════════════════════════════════════════

struct WebNovelImportView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var repository: DocumentRepository
    
    @StateObject private var scraper = WebNovelScraper()
    @StateObject private var compilationService = BookCompilationService()
    
    @State private var urlText = ""
    @State private var chapterCountText = "10"
    @State private var showingBatchOptions = false
    @State private var importedCount = 0
    @State private var showSuccess = false
    @State private var showError = false
    @State private var errorMessage = ""
    
    // Book compilation options
    @State private var bookTitle = ""
    @State private var bookAuthor = "Unknown"
    @State private var compilationMode: CompilationOption = .singleBook
    @State private var chaptersPerVolume = "100"
    @State private var fewerChaptersFound = false
    @State private var actualChaptersFound = 0
    
    /// Whether to auto-save chapters as they are scraped (saves immediately to library)
    @State private var autoSaveEnabled = false
    
    /// Compilation mode options
    enum CompilationOption: String, CaseIterable {
        case singleBook = "Single Book"
        case multipleVolumes = "Multiple Volumes"
        case saveAsChapters = "Save as Separate Chapters"
        
        var description: String {
            switch self {
            case .singleBook:
                return "Combine all chapters into one book"
            case .multipleVolumes:
                return "Split into volumes by chapter count"
            case .saveAsChapters:
                return "Save each chapter as a separate document (not recommended for large imports)"
            }
        }
    }
    
    private var maxChapters: Int {
        Int(chapterCountText) ?? 10
    }
    
    var body: some View {
        NavigationStack {
            Form {
                // URL Input Section
                Section {
                    TextField("Paste chapter URL", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    
                    if let url = URL(string: urlText), url.host != nil {
                        let config = NovelSiteConfig.config(for: url)
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text("Detected: \(config.name)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Chapter URL")
                } footer: {
                    Text("Paste the URL of a web novel chapter. Supported sites: Novelfire, LightNovelWorld, and most novel sites.")
                }
                
                // Import Options
                Section {
                    Toggle("Batch Import (Multiple Chapters)", isOn: $showingBatchOptions)
                    
                    if showingBatchOptions {
                        HStack {
                            Text("Number of chapters:")
                            Spacer()
                            TextField("10", text: $chapterCountText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 80)
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                } header: {
                    Text("Options")
                }
                
                // Book Compilation Options (for batch imports)
                if showingBatchOptions {
                    Section {
                        TextField("Book Title", text: $bookTitle)
                            .textInputAutocapitalization(.words)
                        
                        TextField("Author", text: $bookAuthor)
                            .textInputAutocapitalization(.words)
                        
                        Picker("Organization", selection: $compilationMode) {
                            ForEach(CompilationOption.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        
                        Text(compilationMode.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        
                        if compilationMode == .multipleVolumes {
                            HStack {
                                Text("Chapters per volume:")
                                Spacer()
                                TextField("100", text: $chaptersPerVolume)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 60)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    } header: {
                        Text("Book Organization")
                    } footer: {
                        if compilationMode == .singleBook && maxChapters > 100 {
                            Text("⚠️ \(maxChapters) chapters will be combined into one large book. Consider using 'Multiple Volumes' for easier navigation.")
                                .foregroundStyle(.orange)
                        } else if compilationMode == .saveAsChapters && maxChapters > 50 {
                            Text("⚠️ Saving \(maxChapters) separate chapters will clutter your library. Consider 'Single Book' or 'Multiple Volumes' instead.")
                                .foregroundStyle(.orange)
                        }
                    }
                }
                
                // Progress Section (shown during scraping)
                if scraper.progress.isRunning || !scraper.progress.scrapedChapters.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            if scraper.progress.isRunning {
                                HStack {
                                    ProgressView()
                                        .padding(.trailing, 8)
                                    
                                    VStack(alignment: .leading) {
                                        Text("Downloading...")
                                            .font(.headline)
                                        Text(scraper.progress.currentChapterTitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                
                                ProgressView(value: scraper.progress.progress)
                                    .tint(Color.accentColor)
                            }
                            
                            Text("\(scraper.progress.completedChapters) of \(scraper.progress.totalChapters) chapters downloaded")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            
                            if scraper.progress.savedCount > 0 {
                                Text("\(scraper.progress.savedCount) chapters saved to library")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            }
                            
                            if !scraper.progress.errors.isEmpty {
                                Text("\(scraper.progress.errors.count) errors")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                            
                            // Debug info
                            if let lastDebug = scraper.progress.debugInfo {
                                Text(lastDebug)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(.vertical, 8)
                        
                        if scraper.progress.isRunning {
                            Button("Cancel", role: .destructive) {
                                scraper.cancel()
                            }
                        }
                    } header: {
                        Text("Progress")
                    }
                }
                
                // Import Button
                Section {
                    Button {
                        Task {
                            await startImport()
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if scraper.isLoading {
                                ProgressView()
                                    .padding(.trailing, 8)
                            }
                            Text(showingBatchOptions ? "Import \(maxChapters) Chapters" : "Import Chapter")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .disabled(!isValidURL || scraper.isLoading || scraper.progress.isRunning)
                }
                
                // Results Section
                if !scraper.progress.scrapedChapters.isEmpty && !scraper.progress.isRunning {
                    Section {
                        ForEach(scraper.progress.scrapedChapters.prefix(10)) { chapter in
                            VStack(alignment: .leading) {
                                Text(chapter.title)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                Text("\(chapter.wordCount) words")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        
                        if scraper.progress.scrapedChapters.count > 10 {
                            Text("... and \(scraper.progress.scrapedChapters.count - 10) more chapters")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        
                        Button {
                            saveToLibrary()
                        } label: {
                            HStack {
                                Spacer()
                                Text("Save All to Library")
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                        }
                        .tint(.green)
                    } header: {
                        Text("Scraped Chapters (\(scraper.progress.scrapedChapters.count))")
                    }
                }
                
                // Errors Section
                if !scraper.progress.errors.isEmpty && !scraper.progress.isRunning {
                    Section {
                        ForEach(scraper.progress.errors.prefix(5), id: \.self) { error in
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    } header: {
                        Text("Errors")
                    }
                }
                
                // Tips Section
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Rate Limiting", systemImage: "clock")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text("The scraper waits 1.5 seconds between requests to avoid being blocked. For 100 chapters, expect ~3 minutes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Supported Sites", systemImage: "globe")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text("Novelfire, LightNovelWorld, and most sites with standard article/chapter layouts.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Tips")
                }
            }
            .navigationTitle("Import Web Novel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert(fewerChaptersFound ? "Import Complete (Partial)" : "Import Complete", isPresented: $showSuccess) {
                Button("View Library") { dismiss() }
            } message: {
                if fewerChaptersFound {
                    Text("Found only \(actualChaptersFound) chapters (requested \(maxChapters)). The novel may have fewer chapters available. Saved to your library.")
                } else if importedCount == 1 && compilationMode == .singleBook {
                    Text("Saved as '\(bookTitle.isEmpty ? "Untitled Novel" : bookTitle)' with \(scraper.progress.scrapedChapters.count) chapters.")
                } else if compilationMode == .multipleVolumes {
                    Text("Created \(importedCount) volumes in your library.")
                } else {
                    Text("Successfully imported \(importedCount) items to your library.")
                }
            }
            .alert("Import Error", isPresented: $showError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorMessage)
            }
        }
    }
    
    // MARK: - Computed Properties
    
    private var isValidURL: Bool {
        guard let url = URL(string: urlText) else { return false }
        return url.scheme == "http" || url.scheme == "https"
    }
    
    // MARK: - Actions
    
    private func startImport() async {
        guard let url = URL(string: urlText) else { return }
        
        do {
            if showingBatchOptions {
                // Batch import - scrape multiple chapters
                let chapters = try await scraper.scrapeNovel(startingFrom: url, maxChapters: maxChapters)
                
                // Track if we got fewer chapters than requested
                actualChaptersFound = chapters.count
                fewerChaptersFound = chapters.count < maxChapters && chapters.count > 0
                
                #if DEBUG
                if fewerChaptersFound {
                    print("⚠️ Only found \(chapters.count) chapters (requested \(maxChapters))")
                }
                #endif
                
                // AUTO-SAVE: Compile and save to library immediately
                if !chapters.isEmpty {
                    saveToLibrary()
                    
                    #if DEBUG
                    print("✅ Auto-saved \(chapters.count) chapters as compiled book")
                    #endif
                } else {
                    errorMessage = "No chapters could be scraped from this URL. The site structure may not be supported."
                    showError = true
                }
            } else {
                // Single chapter import
                let chapter = try await scraper.scrapeChapter(from: url)
                scraper.progress.scrapedChapters = [chapter]
                saveChapter(chapter)
                importedCount = 1
                showSuccess = true
            }
        } catch {
            errorMessage = error.localizedDescription
            showError = true
            #if DEBUG
            print("❌ Scrape error: \(error)")
            #endif
        }
    }
    
    private func saveChapter(_ chapter: ScrapedChapter) {
        let document = Document(
            title: chapter.title,
            author: chapter.url.host ?? "Web Novel",
            content: chapter.content,
            source: .web
        )
        repository.add(document)
        scraper.progress.savedCount += 1
    }
    
    private func saveToLibrary() {
        let chapters = scraper.progress.scrapedChapters
        let title = bookTitle.isEmpty ? "Untitled Novel" : bookTitle
        let author = bookAuthor.isEmpty ? (URL(string: urlText)?.host ?? "Unknown") : bookAuthor
        
        switch compilationMode {
        case .singleBook:
            // Compile all chapters into one book
            let book = compilationService.compileSingleBook(
                chapters: chapters,
                title: title,
                author: author
            )
            repository.add(book)
            importedCount = 1
            
            #if DEBUG
            print("📚 Saved single book: \(book.title) with \(book.chapters.count) chapters")
            #endif
            
        case .multipleVolumes:
            // Split into volumes
            let perVolume = Int(chaptersPerVolume) ?? 100
            let books = compilationService.compileIntoVolumes(
                chapters: chapters,
                title: title,
                author: author,
                chaptersPerVolume: perVolume
            )
            for book in books {
                repository.add(book)
            }
            importedCount = books.count
            
            #if DEBUG
            print("📚 Saved \(books.count) volumes")
            #endif
            
        case .saveAsChapters:
            // Save each chapter as separate document (old behavior)
            for chapter in chapters {
                let document = Document(
                    title: chapter.title,
                    author: author,
                    content: chapter.content,
                    source: .web
                )
                repository.add(document)
            }
            importedCount = chapters.count
        }
        
        showSuccess = true
    }
}

// MARK: - ═══════════════════════════════════════════════════════════════════════════════
// Site Configuration
// ═══════════════════════════════════════════════════════════════════════════════════════

/// Configuration for scraping a specific novel site.
struct NovelSiteConfig: Identifiable {
    let id: String
    let name: String
    let hostPattern: String
    
    /// Multiple content patterns to try (in order)
    let contentPatterns: [String]
    /// Multiple title patterns to try (in order)
    let titlePatterns: [String]
    let nextChapterPattern: String
    let prevChapterPattern: String
    
    static let novelfire = NovelSiteConfig(
        id: "novelfire",
        name: "Novelfire",
        hostPattern: "novelfire.net",
        contentPatterns: [
            // Novelfire uses id="chapter-container" with nested content
            #"<div[^>]*id="chapter-container"[^>]*>([\s\S]*?)<div[^>]*class="[^"]*chapter-nav"#,
            #"<div[^>]*class="[^"]*chapter-c[^"]*"[^>]*>([\s\S]*?)</div>\s*<div"#,
            #"<div[^>]*id="chr-content"[^>]*>([\s\S]*?)</div>"#,
            #"<div[^>]*class="[^"]*content[^"]*"[^>]*>([\s\S]*?)</div>\s*<div"#,
        ],
        titlePatterns: [
            #"<h2[^>]*class="[^"]*chapter-title[^"]*"[^>]*>(.*?)</h2>"#,
            #"<span[^>]*class="[^"]*chapter-title[^"]*"[^>]*>(.*?)</span>"#,
            #"<h1[^>]*>(.*?)</h1>"#,
            #"<title>([^<]+)</title>"#,
        ],
        nextChapterPattern: #"<a[^>]*href="([^"]*)"[^>]*>(?:Next|next|NEXT)[^<]*</a>"#,
        prevChapterPattern: #"<a[^>]*href="([^"]*)"[^>]*>(?:Prev|prev|Previous|previous)[^<]*</a>"#
    )
    
    static let lightNovelWorld = NovelSiteConfig(
        id: "lightnovelworld",
        name: "Light Novel World",
        hostPattern: "lightnovelworld",
        contentPatterns: [
            #"<div[^>]*id="chapter-container"[^>]*>([\s\S]*?)</div>\s*<div"#,
            #"<div[^>]*class="[^"]*chapter-content[^"]*"[^>]*>([\s\S]*?)</div>"#,
        ],
        titlePatterns: [
            #"<span[^>]*class="[^"]*chapter-title[^"]*"[^>]*>(.*?)</span>"#,
            #"<h1[^>]*>(.*?)</h1>"#,
        ],
        nextChapterPattern: #"<a[^>]*class="[^"]*next[^"]*"[^>]*href="([^"]*)"[^>]*>"#,
        prevChapterPattern: #"<a[^>]*class="[^"]*prev[^"]*"[^>]*href="([^"]*)"[^>]*>"#
    )
    
    static let generic = NovelSiteConfig(
        id: "generic",
        name: "Generic",
        hostPattern: "",
        contentPatterns: [
            #"<article[^>]*>([\s\S]*?)</article>"#,
            #"<div[^>]*class="[^"]*chapter-content[^"]*"[^>]*>([\s\S]*?)</div>"#,
            #"<div[^>]*id="chapter-container"[^>]*>([\s\S]*?)</div>"#,
            #"<div[^>]*class="[^"]*content[^"]*"[^>]*>([\s\S]*?)</div>"#,
            #"<div[^>]*id="content"[^>]*>([\s\S]*?)</div>"#,
        ],
        titlePatterns: [
            #"<h1[^>]*>(.*?)</h1>"#,
            #"<h2[^>]*>(.*?)</h2>"#,
            #"<title>([^<]+)</title>"#,
        ],
        nextChapterPattern: #"<a[^>]*href="([^"]*)"[^>]*>[^<]*(?:next|Next|NEXT)[^<]*</a>"#,
        prevChapterPattern: #"<a[^>]*href="([^"]*)"[^>]*>[^<]*(?:prev|Prev|Previous)[^<]*</a>"#
    )
    
    static let allConfigs: [NovelSiteConfig] = [novelfire, lightNovelWorld, generic]
    
    static func config(for url: URL) -> NovelSiteConfig {
        let host = url.host ?? ""
        return allConfigs.first { host.contains($0.hostPattern) && !$0.hostPattern.isEmpty } ?? generic
    }
}

// MARK: - ═══════════════════════════════════════════════════════════════════════════════
// Scraped Chapter Model
// ═══════════════════════════════════════════════════════════════════════════════════════

struct ScrapedChapter: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
    let content: String
    let nextChapterURL: URL?
    let prevChapterURL: URL?
    let scrapedAt: Date
    
    var wordCount: Int {
        content.split(separator: " ").count
    }
}

// MARK: - ═══════════════════════════════════════════════════════════════════════════════
// Scraper Error
// ═══════════════════════════════════════════════════════════════════════════════════════

enum ScraperError: LocalizedError {
    case invalidURL
    case networkError(Error)
    case parsingFailed(String)
    case rateLimited
    case noContent
    case cancelled
    
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid URL"
        case .networkError(let error): return "Network error: \(error.localizedDescription)"
        case .parsingFailed(let reason): return "Failed to parse: \(reason)"
        case .rateLimited: return "Rate limited - try again later"
        case .noContent: return "No content found on page"
        case .cancelled: return "Operation cancelled"
        }
    }
}

// MARK: - ═══════════════════════════════════════════════════════════════════════════════
// Scrape Progress
// ═══════════════════════════════════════════════════════════════════════════════════════

@MainActor
class ScrapeProgress: ObservableObject {
    @Published var totalChapters: Int = 0
    @Published var completedChapters: Int = 0
    @Published var currentChapterTitle: String = ""
    @Published var isRunning: Bool = false
    @Published var errors: [String] = []
    @Published var scrapedChapters: [ScrapedChapter] = []
    @Published var savedCount: Int = 0
    @Published var debugInfo: String?
    
    var progress: Double {
        guard totalChapters > 0 else { return 0 }
        return Double(completedChapters) / Double(totalChapters)
    }
    
    func reset() {
        totalChapters = 0
        completedChapters = 0
        currentChapterTitle = ""
        isRunning = false
        errors = []
        scrapedChapters = []
        savedCount = 0
        debugInfo = nil
    }
}

// MARK: - ═══════════════════════════════════════════════════════════════════════════════
// Web Novel Scraper
// ═══════════════════════════════════════════════════════════════════════════════════════

@MainActor
class WebNovelScraper: ObservableObject {
    
    @Published var isLoading = false
    @Published var lastError: ScraperError?
    @Published var progress = ScrapeProgress()
    
    /// Callback when a chapter is scraped (for auto-save)
    var onChapterScraped: ((ScrapedChapter) -> Void)?
    
    private var currentTask: Task<Void, Never>?
    private let session: URLSession
    
    // Rate limiting configuration
    private let baseDelay: TimeInterval = 2.0           // Base delay between requests
    private let maxDelay: TimeInterval = 60.0           // Maximum delay after errors
    private var consecutiveErrors: Int = 0              // Track consecutive errors for backoff
    private var lastRequestTime: Date?                  // For rate limiting
    
    private let userAgents = [
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
    ]
    
    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: config)
    }
    
    /// Scrape a single chapter from a URL
    func scrapeChapter(from url: URL) async throws -> ScrapedChapter {
        isLoading = true
        lastError = nil
        defer { isLoading = false }
        
        let config = NovelSiteConfig.config(for: url)
        return try await fetchAndParse(url: url, config: config)
    }
    
    /// Scrape multiple chapters starting from a URL
    func scrapeNovel(startingFrom url: URL, maxChapters: Int = 100) async throws -> [ScrapedChapter] {
        progress.reset()
        progress.isRunning = true
        progress.totalChapters = maxChapters
        
        var chapters: [ScrapedChapter] = []
        var currentURL: URL? = url
        let config = NovelSiteConfig.config(for: url)
        
        currentTask = Task {
            while let nextURL = currentURL {
                // Check if we've reached the target BEFORE processing
                if chapters.count >= maxChapters {
                    #if DEBUG
                    print("✅ Reached target: \(maxChapters) chapters")
                    #endif
                    progress.debugInfo = "Complete! \(chapters.count) chapters scraped"
                    break
                }
                
                if Task.isCancelled {
                    progress.errors.append("Cancelled by user")
                    progress.debugInfo = "Cancelled"
                    break
                }
                
                do {
                    let chapter = try await fetchAndParse(url: nextURL, config: config)
                    chapters.append(chapter)
                    progress.scrapedChapters.append(chapter)
                    progress.completedChapters = chapters.count
                    progress.currentChapterTitle = chapter.title
                    
                    // Auto-save callback
                    if let callback = onChapterScraped {
                        callback(chapter)
                        progress.savedCount += 1
                    }
                    
                    #if DEBUG
                    print("📖 Scraped: \(chapter.title) (\(chapters.count)/\(maxChapters))")
                    if let next = chapter.nextChapterURL {
                        print("   ➡️ Next: \(next.absoluteString)")
                    } else {
                        print("   ⚠️ No next chapter URL found!")
                    }
                    #endif
                    
                    // Check if we just finished the last chapter
                    if chapters.count >= maxChapters {
                        #if DEBUG
                        print("✅ All \(maxChapters) chapters scraped successfully!")
                        #endif
                        progress.debugInfo = "Complete! \(chapters.count) chapters scraped"
                        break
                    }
                    
                    // Update debug info for next chapter
                    if let next = chapter.nextChapterURL {
                        progress.debugInfo = "Downloading: \(next.lastPathComponent)"
                    } else {
                        progress.debugInfo = "Stopped: No next chapter link found"
                    }
                    
                    currentURL = chapter.nextChapterURL
                    
                    // Reset backoff after successful request
                    resetBackoff()
                    
                    // If no next URL found, stop
                    if currentURL == nil {
                        progress.debugInfo = "Stopped: No more chapters available"
                        break
                    }
                    
                    // Rate limiting delay with exponential backoff (only if we have more to download)
                    try await waitForNextRequest()
                    
                } catch {
                    // Increment backoff for exponential delay
                    incrementBackoff()
                    
                    let errorMsg = "Chapter \(chapters.count + 1): \(error.localizedDescription)"
                    progress.errors.append(errorMsg)
                    progress.debugInfo = "Error: \(error.localizedDescription)"
                    
                    #if DEBUG
                    print("❌ Error at chapter \(chapters.count + 1): \(error)")
                    print("   Consecutive errors: \(consecutiveErrors), next delay: \(String(format: "%.1f", calculateDelay()))s")
                    #endif
                    
                    // Check if we should retry (max 3 consecutive errors before giving up)
                    if consecutiveErrors >= 3 {
                        progress.debugInfo = "Too many errors. Stopping."
                        break
                    }
                    
                    // Try to continue if we have a next URL from last successful chapter
                    if let lastChapter = chapters.last, let nextURL = lastChapter.nextChapterURL {
                        currentURL = nextURL
                        try? await waitForNextRequest() // Use backoff delay
                    } else {
                        break
                    }
                }
            }
            
            // Mark as complete
            progress.isRunning = false
            
            // Set final status message
            if chapters.count >= maxChapters {
                progress.debugInfo = "✅ Complete! All \(chapters.count) chapters scraped successfully"
            } else if chapters.isEmpty {
                progress.debugInfo = "❌ No chapters could be scraped"
            } else {
                progress.debugInfo = "✅ Done: \(chapters.count) chapters scraped"
            }
            
            #if DEBUG
            print("⏹️ Scraping finished: \(chapters.count) chapters")
            #endif
        }
        
        await currentTask?.value
        return chapters
    }
    
    func cancel() {
        currentTask?.cancel()
        progress.isRunning = false
    }
    
    // MARK: - Rate Limiting
    
    /// Calculate delay with exponential backoff based on consecutive errors.
    private func calculateDelay() -> TimeInterval {
        if consecutiveErrors == 0 {
            // No errors - use base delay with random jitter to avoid patterns
            return baseDelay + Double.random(in: 0...1.0)
        } else {
            // Exponential backoff: 2^errors * base, capped at maxDelay
            let backoffMultiplier = pow(2.0, Double(consecutiveErrors))
            let delay = min(baseDelay * backoffMultiplier, maxDelay)
            let jitter = Double.random(in: 0...delay * 0.1) // 10% jitter
            return delay + jitter
        }
    }
    
    /// Wait with rate limiting and exponential backoff.
    private func waitForNextRequest() async throws {
        let delay = calculateDelay()
        
        #if DEBUG
        if consecutiveErrors > 0 {
            print("⏳ Backoff delay: \(String(format: "%.1f", delay))s (errors: \(consecutiveErrors))")
        } else {
            print("⏳ Rate limit delay: \(String(format: "%.1f", delay))s")
        }
        #endif
        
        progress.debugInfo = "Waiting \(String(format: "%.0f", delay))s..."
        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        lastRequestTime = Date()
    }
    
    /// Reset error count after successful request.
    private func resetBackoff() {
        consecutiveErrors = 0
    }
    
    /// Increment error count for backoff calculation.
    private func incrementBackoff() {
        consecutiveErrors = min(consecutiveErrors + 1, 6) // Cap at 2^6 = 64x base delay
    }
    
    // MARK: - Private Methods
    
    private func fetchAndParse(url: URL, config: NovelSiteConfig) async throws -> ScrapedChapter {
        var request = URLRequest(url: url)
        let userAgent = userAgents.randomElement() ?? userAgents.first ?? "Mozilla/5.0"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        
        let (data, response) = try await session.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ScraperError.networkError(NSError(domain: "Invalid response", code: -1))
        }
        
        if httpResponse.statusCode == 429 {
            throw ScraperError.rateLimited
        }
        
        if httpResponse.statusCode != 200 {
            throw ScraperError.networkError(NSError(domain: "HTTP \(httpResponse.statusCode)", code: httpResponse.statusCode))
        }
        
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else {
            throw ScraperError.parsingFailed("Could not decode HTML")
        }
        
        let content = try extractContent(from: html, using: config)
        let title = extractTitle(from: html, using: config) ?? "Chapter"
        
        // Use improved next chapter detection (tries multiple patterns)
        let nextURL = findNextChapterURL(in: html, baseURL: url)
        let prevURL = extractLink(from: html, using: config.prevChapterPattern, baseURL: url)
        
        #if DEBUG
        print("🔍 Parsed: \(title)")
        print("   Content length: \(content.count) chars")
        print("   Next URL: \(nextURL?.absoluteString ?? "nil")")
        #endif
        
        return ScrapedChapter(
            url: url,
            title: title,
            content: content,
            nextChapterURL: nextURL,
            prevChapterURL: prevURL,
            scrapedAt: Date()
        )
    }
    
    /// Improved next chapter URL detection - tries multiple patterns
    private func findNextChapterURL(in html: String, baseURL: URL) -> URL? {
        // Multiple patterns to try, in order of specificity
        let nextPatterns = [
            // Pattern 1: Explicit "next" class or id
            #"<a[^>]*(?:class|id)="[^"]*next[^"]*"[^>]*href="([^"]+)"[^>]*>"#,
            #"<a[^>]*href="([^"]+)"[^>]*(?:class|id)="[^"]*next[^"]*"[^>]*>"#,
            
            // Pattern 2: Button/link with "Next Chapter" text
            #"<a[^>]*href="([^"]+)"[^>]*>[^<]*[Nn]ext\s*[Cc]hapter[^<]*</a>"#,
            #"<a[^>]*href="([^"]+)"[^>]*>\s*[Nn]ext\s*</a>"#,
            
            // Pattern 3: Navigation buttons with arrows
            #"<a[^>]*href="([^"]+)"[^>]*>[^<]*(?:>>|→|Next|NEXT)[^<]*</a>"#,
            
            // Pattern 4: rel="next" attribute
            #"<a[^>]*rel="next"[^>]*href="([^"]+)"[^>]*>"#,
            #"<a[^>]*href="([^"]+)"[^>]*rel="next"[^>]*>"#,
            
            // Pattern 5: Chapter navigation with incrementing numbers
            #"<a[^>]*href="([^"]*chapter[^"]*)"[^>]*>[^<]*[Nn]ext[^<]*</a>"#,
            
            // Pattern 6: Generic "next" in link text (last resort)
            #"<a[^>]*href="([^"]+)"[^>]*>\s*(?:Next|next|NEXT|下一章|次へ)\s*</a>"#,
        ]
        
        for pattern in nextPatterns {
            if let url = extractLink(from: html, using: pattern, baseURL: baseURL) {
                #if DEBUG
                print("   ✅ Found next URL with pattern: \(pattern.prefix(50))...")
                #endif
                return url
            }
        }
        
        #if DEBUG
        print("   ❌ No next chapter URL found with any pattern")
        // Log some of the HTML for debugging
        if let range = html.range(of: "next", options: .caseInsensitive) {
            let start = html.index(range.lowerBound, offsetBy: -50, limitedBy: html.startIndex) ?? html.startIndex
            let end = html.index(range.upperBound, offsetBy: 100, limitedBy: html.endIndex) ?? html.endIndex
            print("   📄 HTML around 'next': \(html[start..<end])")
        }
        #endif
        
        return nil
    }
    
    private func extractContent(from html: String, using config: NovelSiteConfig) throws -> String {
        // Try each content pattern in order
        for (index, pattern) in config.contentPatterns.enumerated() {
            if let content = tryExtractWithPattern(pattern, from: html) {
                let cleaned = cleanHTML(content)
                if cleaned.count > 100 {  // Must have substantial content
                    #if DEBUG
                    print("   ✅ Content found with pattern #\(index + 1)")
                    #endif
                    return cleaned
                }
            }
        }
        
        #if DEBUG
        print("   ⚠️ No site-specific pattern matched, trying generic extraction...")
        #endif
        
        // Fall back to generic extraction
        return try extractContentGeneric(from: html)
    }
    
    private func tryExtractWithPattern(_ pattern: String, from html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        
        let range = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, options: [], range: range) else {
            return nil
        }
        
        for i in 1..<match.numberOfRanges {
            if let groupRange = Range(match.range(at: i), in: html) {
                return String(html[groupRange])
            }
        }
        return nil
    }
    
    private func extractContentGeneric(from html: String) throws -> String {
        var cleaned = html
        
        // Remove unwanted elements
        let removePatterns = [
            #"<script[\s\S]*?</script>"#,
            #"<style[\s\S]*?</style>"#,
            #"<nav[\s\S]*?</nav>"#,
            #"<header[\s\S]*?</header>"#,
            #"<footer[\s\S]*?</footer>"#,
            #"<aside[\s\S]*?</aside>"#,
            #"<iframe[\s\S]*?</iframe>"#,
            #"<!--[\s\S]*?-->"#,
            #"<div[^>]*class="[^"]*(?:ads?|banner|comment|social|share|related|recommend)[^"]*"[^>]*>[\s\S]*?</div>"#,
        ]
        
        for pattern in removePatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                cleaned = regex.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: "")
            }
        }
        
        // Extract paragraphs - lower threshold to 20 chars
        let paragraphPattern = #"<p[^>]*>([\s\S]*?)</p>"#
        if let regex = try? NSRegularExpression(pattern: paragraphPattern, options: [.caseInsensitive]) {
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            let matches = regex.matches(in: cleaned, range: range)
            
            var paragraphs: [String] = []
            for match in matches {
                if let groupRange = Range(match.range(at: 1), in: cleaned) {
                    let text = cleanHTML(String(cleaned[groupRange]))
                    if text.count > 20 {  // Lower threshold
                        paragraphs.append(text)
                    }
                }
            }
            
            if paragraphs.count >= 3 {  // Need at least 3 paragraphs
                #if DEBUG
                print("   ✅ Generic extraction found \(paragraphs.count) paragraphs")
                #endif
                return paragraphs.joined(separator: "\n\n")
            }
        }
        
        // Last resort: extract all text from body
        #if DEBUG
        print("   ⚠️ Paragraph extraction failed, trying body text...")
        #endif
        
        if let bodyMatch = cleaned.range(of: #"<body[^>]*>([\s\S]*)</body>"#, options: .regularExpression) {
            let bodyContent = String(cleaned[bodyMatch])
            let text = cleanHTML(bodyContent)
            if text.count > 500 {
                return text
            }
        }
        
        #if DEBUG
        print("   ❌ All content extraction methods failed")
        // Log a sample of the HTML for debugging
        let sample = String(html.prefix(2000))
        print("   📄 HTML sample: \(sample)")
        #endif
        
        throw ScraperError.noContent
    }
    
    private func extractTitle(from html: String, using config: NovelSiteConfig) -> String? {
        // Try each title pattern in order
        for pattern in config.titlePatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                continue
            }
            
            let range = NSRange(html.startIndex..., in: html)
            guard let match = regex.firstMatch(in: html, range: range) else {
                continue
            }
            
            for i in 1..<match.numberOfRanges {
                if let groupRange = Range(match.range(at: i), in: html) {
                    let title = cleanHTML(String(html[groupRange]))
                    if !title.isEmpty && title.count < 200 {  // Valid title length
                        return title
                    }
                }
            }
        }
        
        // Fallback: try to get from <title> tag
        if let titleMatch = html.range(of: #"<title>([^<]+)</title>"#, options: .regularExpression) {
            let titleContent = String(html[titleMatch])
            let cleaned = cleanHTML(titleContent)
            // Often title contains "Chapter X - Novel Name", extract just chapter part
            if let dashRange = cleaned.range(of: " - ") {
                return String(cleaned[..<dashRange.lowerBound])
            }
            return cleaned
        }
        
        return nil
    }
    
    private func extractLink(from html: String, using pattern: String, baseURL: URL) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        
        let range = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, range: range),
              match.numberOfRanges > 1,
              let groupRange = Range(match.range(at: 1), in: html) else {
            return nil
        }
        
        let href = String(html[groupRange])
        
        if href.hasPrefix("http") {
            return URL(string: href)
        } else if href.hasPrefix("/") {
            var components = URLComponents()
            components.scheme = baseURL.scheme
            components.host = baseURL.host
            components.path = href
            return components.url
        } else {
            return URL(string: href, relativeTo: baseURL)
        }
    }
    
    private func cleanHTML(_ html: String) -> String {
        var text = html
        
        // Step 1: Normalize line endings
        text = text.replacingOccurrences(of: "\r\n", with: "\n")
        text = text.replacingOccurrences(of: "\r", with: "\n")
        
        // Step 2: Handle block-level elements (add paragraph breaks)
        // Multiple <br> tags often indicate scene breaks - preserve them
        text = text.replacingOccurrences(of: #"<br\s*/?\s*>\s*<br\s*/?\s*>\s*<br\s*/?\s*>"#, with: "\n\n---\n\n", options: .regularExpression)  // Scene break
        text = text.replacingOccurrences(of: #"<br\s*/?\s*>\s*<br\s*/?\s*>"#, with: "\n\n", options: .regularExpression)  // Double break = paragraph
        text = text.replacingOccurrences(of: #"<br\s*/?\s*>"#, with: "\n", options: .regularExpression)  // Single break
        
        // Paragraph tags
        text = text.replacingOccurrences(of: #"</p>\s*<p[^>]*>"#, with: "\n\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "</p>", with: "\n\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: #"<p[^>]*>"#, with: "", options: .regularExpression)
        
        // Div tags (often used as paragraphs in novels)
        text = text.replacingOccurrences(of: #"</div>\s*<div[^>]*>"#, with: "\n\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "</div>", with: "\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: #"<div[^>]*>"#, with: "", options: .regularExpression)
        
        // Headings (chapter titles, etc.)
        text = text.replacingOccurrences(of: #"</h[1-6]>"#, with: "\n\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<h[1-6][^>]*>"#, with: "\n", options: .regularExpression)
        
        // Step 3: Remove remaining HTML tags
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        
        // Step 4: Decode HTML entities
        text = decodeHTMLEntities(text)
        
        // Step 5: Clean up whitespace while preserving structure
        // Only collapse spaces within a line, not newlines
        text = text.replacingOccurrences(of: "[ \t]+", with: " ", options: .regularExpression)
        
        // Remove spaces at start/end of lines
        text = text.replacingOccurrences(of: " *\n *", with: "\n", options: .regularExpression)
        
        // Limit consecutive blank lines to 2 (preserves intentional spacing but removes excessive gaps)
        text = text.replacingOccurrences(of: "\n{4,}", with: "\n\n\n", options: .regularExpression)
        
        // Trim overall
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        
        return text
    }
    
    private func decodeHTMLEntities(_ text: String) -> String {
        var result = text
        
        let entities: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&mdash;", "\u{2014}"),
            ("&ndash;", "\u{2013}"), ("&hellip;", "\u{2026}"), ("&ldquo;", "\u{201C}"),
            ("&rdquo;", "\u{201D}"), ("&lsquo;", "\u{2018}"), ("&rsquo;", "\u{2019}")
        ]
        
        for (entity, char) in entities {
            result = result.replacingOccurrences(of: entity, with: char)
        }
        
        if let regex = try? NSRegularExpression(pattern: "&#(\\d+);") {
            let range = NSRange(result.startIndex..., in: result)
            let matches = regex.matches(in: result, range: range).reversed()
            
            for match in matches {
                if let numRange = Range(match.range(at: 1), in: result),
                   let codePoint = Int(result[numRange]),
                   let scalar = Unicode.Scalar(codePoint) {
                    let char = String(Character(scalar))
                    if let fullRange = Range(match.range, in: result) {
                        result = result.replacingCharacters(in: fullRange, with: char)
                    }
                }
            }
        }
        
        return result
    }
}
