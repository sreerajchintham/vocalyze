// MARK: - File Header
// ═══════════════════════════════════════════════════════════════════════════════
// ReaderView.swift
// Vocalyze
//
// DESCRIPTION:
// The main reading/listening screen with text display and playback controls.
// Redesigned with beautiful themes and modern UI.
// ═══════════════════════════════════════════════════════════════════════════════

import SwiftUI
import AVFoundation

struct ReaderView: View {
    
    // MARK: - Properties
    let document: Document
    
    @EnvironmentObject var speechService: SpeechService
    @EnvironmentObject var repository: DocumentRepository
    @EnvironmentObject var settings: SettingsManager
    @Environment(\.dismiss) var dismiss
    
    @State private var showSettings = false
    @State private var showVoicePicker = false
    @State private var showSearch = false
    @State private var showChapterDrawer = false
    @State private var showThemePicker = false
    @State private var controlsMinimized = false
    
    /// Search within document
    @State private var searchText = ""
    @State private var searchResults: [Range<String.Index>] = []
    @State private var currentSearchIndex: Int = 0
    
    /// Timer for auto-saving progress (crash recovery)
    @State private var autoSaveTimer: Timer?
    
    /// Last saved position (to avoid redundant saves)
    @State private var lastSavedPosition: Int = 0
    
    /// Auto-save interval in seconds
    private let autoSaveInterval: TimeInterval = 30
    
    /// Current reading theme
    private var theme: ReadingTheme { settings.readingTheme }
    
    // MARK: - Body
    
    var body: some View {
        ZStack {
            // Background
            theme.backgroundColor
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                // Custom header bar
                readerHeaderBar
                
                // Text content with auto-scroll
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            // Beautiful document header
                            beautifulDocumentHeader
                            
                            // Elegant divider
                            themedDivider
                                .padding(.vertical, 24)
                            
                            // Content with highlighting, scroll anchors, and tap-to-seek
                            ThemedTextView(
                                text: document.content,
                                currentPosition: speechService.currentPosition,
                                currentWordLength: speechService.currentWord.count,
                                highlightEnabled: settings.highlightCurrentWord,
                                theme: theme,
                                fontFamily: settings.readerFontFamily,
                                fontSize: settings.fontSizeMultiplier,
                                lineSpacing: settings.lineSpacingMultiplier,
                                scrollProxy: proxy,
                                autoScrollEnabled: settings.autoScrollEnabled && speechService.isSpeaking && !speechService.isPaused,
                                onWordTapped: { position in
                                    handleWordTap(at: position)
                                }
                            )
                            
                            // Bottom spacing for controls
                            Color.clear
                                .frame(height: controlsMinimized ? 80 : 180)
                        }
                        .padding(.horizontal, 24)
                    }
                    .scrollIndicators(.hidden)
                }
                
                Spacer(minLength: 0)
            }
            
            // Floating playback controls
            VStack {
                Spacer()
                
                if controlsMinimized {
                    MinimizedPlaybackBar(
                        document: document,
                        theme: theme,
                        onExpand: { 
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                controlsMinimized = false
                            }
                        }
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                } else {
                    BeautifulPlaybackControlBar(
                        document: document,
                        theme: theme,
                        onMinimize: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                controlsMinimized = true
                            }
                        }
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
            }
            
            // Floating chapter drawer (for multi-chapter books)
            if !document.chapters.isEmpty {
                floatingChapterButton
            }
        }
        .navigationBarHidden(true)
        // Search overlay
        .overlay(alignment: .top) {
            if showSearch {
                ThemedSearchBar(
                    searchText: $searchText,
                    results: $searchResults,
                    currentIndex: $currentSearchIndex,
                    documentContent: document.content,
                    theme: theme,
                    onResultSelected: { position in
                        handleWordTap(at: position)
                    },
                    onDismiss: {
                        showSearch = false
                        searchText = ""
                        searchResults = []
                    }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showSearch)
        // Chapter drawer sheet
        .sheet(isPresented: $showChapterDrawer) {
            ChapterDrawerView(
                document: document,
                theme: theme,
                currentPosition: speechService.currentPosition,
                onChapterSelected: { position in
                    handleWordTap(at: position)
                    showChapterDrawer = false
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        // Theme picker
        .sheet(isPresented: $showThemePicker) {
            ThemePickerView(theme: theme)
                .presentationDetents([.height(320)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSettings) {
            ReaderSettingsView()
        }
        .sheet(isPresented: $showVoicePicker) {
            VoicePickerView()
        }
        .onAppear {
            speechService.isInReaderView = true
            lastSavedPosition = document.currentPosition
            startAutoSaveTimer()
        }
        .onDisappear {
            speechService.isInReaderView = false
            stopAutoSaveTimer()
            saveProgressIfNeeded(force: true)
            ChunkedWordCache.shared.clearCache()
            WordCache.shared.clearAll()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            saveProgressIfNeeded(force: true)
        }
    }
    
    // MARK: - Custom Header Bar
    
    private var readerHeaderBar: some View {
        HStack(spacing: 16) {
            // Back button
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(theme.textColor)
                    .frame(width: 40, height: 40)
                    .background(theme.surfaceColor.opacity(0.8))
                    .clipShape(Circle())
            }
            
            Spacer()
            
            // Title (truncated)
            Text(document.title)
                .font(.system(size: 16, weight: .semibold, design: .serif))
                .foregroundStyle(theme.textColor)
                .lineLimit(1)
            
            Spacer()
            
            // Action buttons
            HStack(spacing: 12) {
                // Theme button
                Button {
                    showThemePicker = true
                } label: {
                    Image(systemName: theme.icon)
                        .font(.system(size: 16))
                        .foregroundStyle(theme.accentColor)
                        .frame(width: 36, height: 36)
                        .background(theme.surfaceColor.opacity(0.8))
                        .clipShape(Circle())
                }
                
                // Search button
                Button {
                    showSearch.toggle()
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16))
                        .foregroundStyle(theme.textColor)
                        .frame(width: 36, height: 36)
                        .background(theme.surfaceColor.opacity(0.8))
                        .clipShape(Circle())
                }
                
                // More menu
                Menu {
                    Button {
                        showVoicePicker = true
                    } label: {
                        Label("Voice", systemImage: "person.wave.2")
                    }
                    
                    Button {
                        showSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    
                    Divider()
                    
                    Button {
                        repository.addBookmark(
                            to: document.id,
                            at: speechService.currentPosition
                        )
                        settings.haptic(.success)
                    } label: {
                        Label("Add Bookmark", systemImage: "bookmark")
                    }
                    
                    if !document.bookmarks.isEmpty {
                        Menu {
                            ForEach(document.bookmarks) { bookmark in
                                Button {
                                    handleWordTap(at: bookmark.position)
                                } label: {
                                    Label(bookmark.displayName, systemImage: "bookmark.fill")
                                }
                            }
                        } label: {
                            Label("Bookmarks", systemImage: "bookmark.fill")
                        }
                    }
                    
                    Divider()
                    
                    Button {
                        repository.toggleFavorite(id: document.id)
                    } label: {
                        Label(
                            document.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                            systemImage: document.isFavorite ? "star.slash" : "star"
                        )
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(theme.textColor)
                        .frame(width: 36, height: 36)
                        .background(theme.surfaceColor.opacity(0.8))
                        .clipShape(Circle())
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            theme.backgroundColor
                .shadow(color: theme.textColor.opacity(0.05), radius: 8, y: 2)
        )
    }
    
    // MARK: - Beautiful Document Header
    
    private var beautifulDocumentHeader: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Reading progress
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(Int(readingProgress * 100))% complete")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.accentColor)
                    
                    Spacer()
                    
                    Text("\(remainingTime) left")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondaryTextColor)
                }
                
                // Progress bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(theme.surfaceColor)
                            .frame(height: 4)
                        
                        RoundedRectangle(cornerRadius: 2)
                            .fill(
                                LinearGradient(
                                    colors: [theme.accentColor, theme.accentColor.opacity(0.7)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geo.size.width * readingProgress, height: 4)
                    }
                }
                .frame(height: 4)
            }
            .padding(.top, 20)
            
            // Title
            Text(document.title)
                .font(.system(size: 28, weight: .bold, design: .serif))
                .foregroundStyle(theme.textColor)
                .lineSpacing(4)
            
            // Author
            Text("by \(document.author)")
                .font(.system(size: 18, weight: .regular, design: .serif))
                .foregroundStyle(theme.secondaryTextColor)
                .italic()
            
            // Metadata row
            HStack(spacing: 20) {
                metadataItem(icon: "clock", text: document.estimatedReadingTime)
                metadataItem(icon: "text.word.spacing", text: "\(document.wordCount.formatted()) words")
                if !document.chapters.isEmpty {
                    metadataItem(icon: "book.pages", text: "\(document.chapters.count) chapters")
                }
            }
            .padding(.top, 4)
            
            // Tags
            if !document.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(document.tags, id: \.self) { tag in
                            Text(tag)
                                .font(.system(size: 12, weight: .medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(theme.accentColor.opacity(0.15))
                                .foregroundStyle(theme.accentColor)
                                .clipShape(Capsule())
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
    }
    
    private func metadataItem(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12))
            Text(text)
                .font(.system(size: 13, weight: .medium))
        }
        .foregroundStyle(theme.secondaryTextColor)
    }
    
    private var themedDivider: some View {
        HStack(spacing: 12) {
            Rectangle()
                .fill(theme.dividerColor)
                .frame(height: 1)
            
            Image(systemName: "book.fill")
                .font(.system(size: 10))
                .foregroundStyle(theme.secondaryTextColor.opacity(0.5))
            
            Rectangle()
                .fill(theme.dividerColor)
                .frame(height: 1)
        }
    }
    
    // MARK: - Floating Chapter Button
    
    private var floatingChapterButton: some View {
        VStack {
            HStack {
                Spacer()
                
                Button {
                    showChapterDrawer = true
                    settings.selectionHaptic()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 14, weight: .semibold))
                        
                        Text("Ch. \(currentChapterNumber)")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        Capsule()
                            .fill(theme.accentColor)
                            .shadow(color: theme.accentColor.opacity(0.4), radius: 8, y: 4)
                    )
                }
                .padding(.trailing, 16)
                .padding(.top, 80)
            }
            
            Spacer()
        }
    }
    
    // MARK: - Computed Properties
    
    private var readingProgress: Double {
        guard document.content.count > 0 else { return 0 }
        return Double(speechService.currentPosition) / Double(document.content.count)
    }
    
    private var remainingTime: String {
        let remainingChars = document.content.count - speechService.currentPosition
        let remainingSeconds = remainingChars / 13 // ~13 chars/sec at normal speed
        let hours = remainingSeconds / 3600
        let minutes = (remainingSeconds % 3600) / 60
        
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else if minutes > 0 {
            return "\(minutes) min"
        } else {
            return "< 1 min"
        }
    }
    
    private var currentChapterNumber: Int {
        guard !document.chapters.isEmpty else { return 1 }
        
        for (index, chapter) in document.chapters.enumerated().reversed() {
            if speechService.currentPosition >= chapter.startPosition {
                return index + 1
            }
        }
        return 1
    }
    
    // MARK: - Word Tap Handler
    
    private func handleWordTap(at position: Int) {
        settings.selectionHaptic()
        
        #if DEBUG
        print("👆 Word tapped at position \(position)")
        #endif
        
        speechService.currentDocumentTitle = document.title
        speechService.currentDocumentId = document.id
        speechService.speak(document.content, from: position)
    }
    
    // MARK: - Auto-Save Methods
    
    private func startAutoSaveTimer() {
        stopAutoSaveTimer()
        
        let repository = self.repository
        let speechService = self.speechService
        let document = self.document
        
        autoSaveTimer = Timer.scheduledTimer(withTimeInterval: autoSaveInterval, repeats: true) { _ in
            Task { @MainActor in
                let currentPosition = speechService.currentPosition
                repository.updateProgress(id: document.id, position: currentPosition)
            }
        }
        
        #if DEBUG
        print("⏱️ Auto-save timer started (every \(Int(autoSaveInterval))s)")
        #endif
    }
    
    private func stopAutoSaveTimer() {
        autoSaveTimer?.invalidate()
        autoSaveTimer = nil
    }
    
    private func saveProgressIfNeeded(force: Bool) {
        let currentPosition = speechService.currentPosition
        let minimumChangeThreshold = 100
        let positionChanged = abs(currentPosition - lastSavedPosition) >= minimumChangeThreshold
        
        guard force || positionChanged else { return }
        
        lastSavedPosition = currentPosition
        repository.updateProgress(id: document.id, position: currentPosition)
        
        #if DEBUG
        print("💾 Auto-saved progress at position \(currentPosition)")
        #endif
    }
}

// MARK: - Themed Search Bar
/// A beautiful themed search bar overlay.
struct ThemedSearchBar: View {
    @Binding var searchText: String
    @Binding var results: [Range<String.Index>]
    @Binding var currentIndex: Int
    let documentContent: String
    let theme: ReadingTheme
    let onResultSelected: (Int) -> Void
    let onDismiss: () -> Void
    
    @FocusState private var isFocused: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(theme.secondaryTextColor)
                    
                    TextField("Search in document", text: $searchText)
                        .focused($isFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .foregroundStyle(theme.textColor)
                        .onSubmit { performSearch() }
                    
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                            results = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(theme.secondaryTextColor)
                        }
                    }
                }
                .padding(12)
                .background(theme.surfaceColor)
                .cornerRadius(12)
                
                Button("Done") {
                    onDismiss()
                }
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(theme.accentColor)
            }
            .padding()
            .background(theme.backgroundColor)
            
            if !results.isEmpty {
                HStack {
                    Text("\(currentIndex + 1) of \(results.count)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.secondaryTextColor)
                    
                    Spacer()
                    
                    HStack(spacing: 20) {
                        Button { navigateToPrevious() } label: {
                            Image(systemName: "chevron.up.circle.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(theme.accentColor)
                        }
                        
                        Button { navigateToNext() } label: {
                            Image(systemName: "chevron.down.circle.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(theme.accentColor)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
                .background(theme.surfaceColor)
            }
        }
        .shadow(color: theme.textColor.opacity(0.1), radius: 10, y: 4)
        .onAppear { isFocused = true }
        .onChange(of: searchText) { _, _ in performSearch() }
    }
    
    private func performSearch() {
        guard !searchText.isEmpty else {
            results = []
            return
        }
        
        var foundRanges: [Range<String.Index>] = []
        var searchStart = documentContent.startIndex
        
        while let range = documentContent.range(
            of: searchText,
            options: .caseInsensitive,
            range: searchStart..<documentContent.endIndex
        ) {
            foundRanges.append(range)
            searchStart = range.upperBound
        }
        
        results = foundRanges
        currentIndex = 0
        
        if let firstResult = foundRanges.first {
            let position = documentContent.distance(from: documentContent.startIndex, to: firstResult.lowerBound)
            onResultSelected(position)
        }
    }
    
    private func navigateToNext() {
        guard !results.isEmpty else { return }
        currentIndex = (currentIndex + 1) % results.count
        navigateToCurrentResult()
    }
    
    private func navigateToPrevious() {
        guard !results.isEmpty else { return }
        currentIndex = (currentIndex - 1 + results.count) % results.count
        navigateToCurrentResult()
    }
    
    private func navigateToCurrentResult() {
        let range = results[currentIndex]
        let position = documentContent.distance(from: documentContent.startIndex, to: range.lowerBound)
        onResultSelected(position)
    }
}

// MARK: - Document Search Bar (Legacy)
/// A search bar overlay for finding text within a document.
struct DocumentSearchBar: View {
    @Binding var searchText: String
    @Binding var results: [Range<String.Index>]
    @Binding var currentIndex: Int
    let documentContent: String
    let onResultSelected: (Int) -> Void
    let onDismiss: () -> Void
    
    @FocusState private var isFocused: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                // Search field
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    
                    TextField("Search in document", text: $searchText)
                        .focused($isFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit {
                            performSearch()
                        }
                    
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                            results = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(10)
                .background(Color(.systemGray6))
                .cornerRadius(10)
                
                // Done button
                Button("Done") {
                    onDismiss()
                }
            }
            .padding()
            .background(.ultraThinMaterial)
            
            // Results navigation
            if !results.isEmpty {
                HStack {
                    Text("\(currentIndex + 1) of \(results.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    Spacer()
                    
                    HStack(spacing: 16) {
                        Button {
                            navigateToPrevious()
                        } label: {
                            Image(systemName: "chevron.up")
                        }
                        .disabled(results.isEmpty)
                        
                        Button {
                            navigateToNext()
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .disabled(results.isEmpty)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(.systemGray6))
            }
        }
        .onAppear {
            isFocused = true
        }
        .onChange(of: searchText) { _, _ in
            performSearch()
        }
    }
    
    private func performSearch() {
        guard !searchText.isEmpty else {
            results = []
            return
        }
        
        var foundRanges: [Range<String.Index>] = []
        var searchStart = documentContent.startIndex
        
        while let range = documentContent.range(
            of: searchText,
            options: .caseInsensitive,
            range: searchStart..<documentContent.endIndex
        ) {
            foundRanges.append(range)
            searchStart = range.upperBound
        }
        
        results = foundRanges
        currentIndex = 0
        
        // Navigate to first result
        if let firstResult = foundRanges.first {
            let position = documentContent.distance(from: documentContent.startIndex, to: firstResult.lowerBound)
            onResultSelected(position)
        }
    }
    
    private func navigateToNext() {
        guard !results.isEmpty else { return }
        currentIndex = (currentIndex + 1) % results.count
        navigateToCurrentResult()
    }
    
    private func navigateToPrevious() {
        guard !results.isEmpty else { return }
        currentIndex = (currentIndex - 1 + results.count) % results.count
        navigateToCurrentResult()
    }
    
    private func navigateToCurrentResult() {
        let range = results[currentIndex]
        let position = documentContent.distance(from: documentContent.startIndex, to: range.lowerBound)
        onResultSelected(position)
    }
}

// MARK: - Themed Text View
/// Beautiful themed text view with elegant typography and highlighting.
struct ThemedTextView: View {
    let text: String
    let currentPosition: Int
    let currentWordLength: Int
    let highlightEnabled: Bool
    let theme: ReadingTheme
    let fontFamily: String
    let fontSize: Double
    let lineSpacing: Double
    let scrollProxy: ScrollViewProxy
    let autoScrollEnabled: Bool
    let onWordTapped: (Int) -> Void
    
    private let chunkSize = 15000
    private let bufferSize = 2000
    
    private var currentChunkIndex: Int {
        guard text.count > chunkSize else { return 0 }
        return currentPosition / chunkSize
    }
    
    private var totalChunks: Int {
        max(1, (text.count + chunkSize - 1) / chunkSize)
    }
    
    private var visibleChunk: (text: String, offset: Int) {
        guard text.count > chunkSize else {
            return (text, 0)
        }
        
        let chunkStart = max(0, currentChunkIndex * chunkSize - bufferSize)
        let chunkEnd = min(text.count, (currentChunkIndex + 1) * chunkSize + bufferSize)
        
        let startIndex = text.index(text.startIndex, offsetBy: chunkStart)
        let endIndex = text.index(text.startIndex, offsetBy: chunkEnd)
        
        return (String(text[startIndex..<endIndex]), chunkStart)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if totalChunks > 1 {
                HStack {
                    Text("Section \(currentChunkIndex + 1) of \(totalChunks)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondaryTextColor)
                    
                    Spacer()
                    
                    // Elegant progress dots
                    HStack(spacing: 4) {
                        ForEach(0..<min(totalChunks, 10), id: \.self) { index in
                            Circle()
                                .fill(index == currentChunkIndex ? theme.accentColor : theme.dividerColor)
                                .frame(width: 6, height: 6)
                        }
                        if totalChunks > 10 {
                            Text("...")
                                .font(.system(size: 10))
                                .foregroundStyle(theme.secondaryTextColor)
                        }
                    }
                }
                .padding(.bottom, 8)
            }
            
            ThemedChunkedTextView(
                text: visibleChunk.text,
                textOffset: visibleChunk.offset,
                currentPosition: currentPosition,
                currentWordLength: currentWordLength,
                highlightEnabled: highlightEnabled,
                theme: theme,
                fontFamily: fontFamily,
                fontSize: fontSize,
                lineSpacing: lineSpacing,
                onWordTapped: onWordTapped
            )
            .id("chunk_\(currentChunkIndex)")
        }
        .onChange(of: currentPosition) { _, newPosition in
            guard autoScrollEnabled, newPosition > 0 else { return }
            
            let relativePosition = newPosition - visibleChunk.offset
            if relativePosition > 0 && relativePosition < visibleChunk.text.count {
                withAnimation(.easeInOut(duration: 0.3)) {
                    scrollProxy.scrollTo("word_\(newPosition)", anchor: .center)
                }
            }
        }
    }
}

/// Themed chunked text view with beautiful typography
struct ThemedChunkedTextView: View {
    let text: String
    let textOffset: Int
    let currentPosition: Int
    let currentWordLength: Int
    let highlightEnabled: Bool
    let theme: ReadingTheme
    let fontFamily: String
    let fontSize: Double
    let lineSpacing: Double
    let onWordTapped: (Int) -> Void
    
    var body: some View {
        FlowLayout(spacing: 5, lineSpacing: CGFloat(lineSpacing * 12)) {
            ForEach(words, id: \.position) { word in
                ThemedWordView(
                    word: word,
                    isHighlighted: isWordHighlighted(word),
                    highlightEnabled: highlightEnabled,
                    theme: theme,
                    fontFamily: fontFamily,
                    fontSize: fontSize,
                    onTap: { onWordTapped(word.position) }
                )
                .id("word_\(word.position)")
            }
        }
    }
    
    private var words: [WordInfo] {
        ChunkedWordCache.shared.getWords(for: text, offset: textOffset)
    }
    
    private func isWordHighlighted(_ word: WordInfo) -> Bool {
        guard highlightEnabled, currentWordLength > 0 else { return false }
        
        let wordStart = word.position
        let wordEnd = word.position + word.text.count
        let highlightStart = currentPosition
        let highlightEnd = currentPosition + currentWordLength
        
        return wordStart < highlightEnd && wordEnd > highlightStart
    }
}

/// Beautiful themed word view with smooth highlight animation
struct ThemedWordView: View {
    let word: WordInfo
    let isHighlighted: Bool
    let highlightEnabled: Bool
    let theme: ReadingTheme
    let fontFamily: String
    let fontSize: Double
    let onTap: () -> Void
    
    @State private var animatedHighlight = false
    
    var body: some View {
        Button(action: onTap) {
            Text(word.text)
                .font(.custom(fontFamily, size: 18 * fontSize))
                .foregroundStyle(isHighlighted ? Color.black : theme.textColor)
                .padding(.horizontal, 3)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(animatedHighlight ? theme.highlightColor : Color.clear)
                        .animation(.easeInOut(duration: 0.15), value: animatedHighlight)
                )
                .scaleEffect(animatedHighlight ? 1.02 : 1.0)
                .animation(.spring(response: 0.2, dampingFraction: 0.6), value: animatedHighlight)
        }
        .buttonStyle(.plain)
        .onChange(of: isHighlighted) { _, newValue in
            animatedHighlight = newValue
        }
        .onAppear {
            animatedHighlight = isHighlighted
        }
    }
}

// MARK: - Auto-Scrolling Text View (Chunked for Memory Efficiency)
/// Text view that highlights the current word, auto-scrolls, and allows tapping to seek.
/// Uses chunked rendering to avoid memory issues with large documents.
struct AutoScrollingTextView: View {
    let text: String
    let currentPosition: Int
    let currentWordLength: Int
    let highlightEnabled: Bool
    let scrollProxy: ScrollViewProxy
    let autoScrollEnabled: Bool
    let onWordTapped: (Int) -> Void
    
    /// Characters per chunk - balance between memory and context
    private let chunkSize = 15000  // ~3000 words per chunk
    
    /// Buffer characters before/after visible chunk
    private let bufferSize = 2000
    
    /// Current chunk index based on playback position
    private var currentChunkIndex: Int {
        guard text.count > chunkSize else { return 0 }
        return currentPosition / chunkSize
    }
    
    /// Total number of chunks
    private var totalChunks: Int {
        max(1, (text.count + chunkSize - 1) / chunkSize)
    }
    
    /// Get the text chunk to display (with buffer)
    private var visibleChunk: (text: String, offset: Int) {
        guard text.count > chunkSize else {
            return (text, 0)
        }
        
        let chunkStart = max(0, currentChunkIndex * chunkSize - bufferSize)
        let chunkEnd = min(text.count, (currentChunkIndex + 1) * chunkSize + bufferSize)
        
        let startIndex = text.index(text.startIndex, offsetBy: chunkStart)
        let endIndex = text.index(text.startIndex, offsetBy: chunkEnd)
        
        return (String(text[startIndex..<endIndex]), chunkStart)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Show chunk indicator for large documents
            if totalChunks > 1 {
                HStack {
                    Text("Section \(currentChunkIndex + 1) of \(totalChunks)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    Spacer()
                    
                    // Progress through document
                    ProgressView(value: Double(currentPosition), total: Double(max(1, text.count)))
                        .frame(width: 100)
                }
                .padding(.bottom, 4)
            }
            
            // Render only the visible chunk
            ChunkedTappableTextView(
                text: visibleChunk.text,
                textOffset: visibleChunk.offset,
                currentPosition: currentPosition,
                currentWordLength: currentWordLength,
                highlightEnabled: highlightEnabled,
                onWordTapped: onWordTapped
            )
            .id("chunk_\(currentChunkIndex)")
        }
        .onChange(of: currentPosition) { _, newPosition in
            guard autoScrollEnabled, newPosition > 0 else { return }
            
            // Scroll to keep current word visible within the chunk
            let relativePosition = newPosition - visibleChunk.offset
            if relativePosition > 0 && relativePosition < visibleChunk.text.count {
                withAnimation(.easeInOut(duration: 0.3)) {
                    scrollProxy.scrollTo("word_\(newPosition)", anchor: .center)
                }
            }
        }
    }
}

/// Chunked version of TappableTextView that handles offset positions
struct ChunkedTappableTextView: View {
    let text: String
    let textOffset: Int  // Offset into the full document
    let currentPosition: Int
    let currentWordLength: Int
    let highlightEnabled: Bool
    let onWordTapped: (Int) -> Void
    
    var body: some View {
        FlowLayout(spacing: 4, lineSpacing: 8) {
            ForEach(words, id: \.position) { word in
                WordView(
                    word: word,
                    isHighlighted: isWordHighlighted(word),
                    highlightEnabled: highlightEnabled,
                    onTap: {
                        // Convert local position to global position
                        onWordTapped(word.position)
                    }
                )
                .id("word_\(word.position)")
            }
        }
    }
    
    /// Parse words with offset-adjusted positions
    private var words: [WordInfo] {
        ChunkedWordCache.shared.getWords(for: text, offset: textOffset)
    }
    
    private func isWordHighlighted(_ word: WordInfo) -> Bool {
        guard highlightEnabled, currentWordLength > 0 else { return false }
        
        let wordStart = word.position
        let wordEnd = word.position + word.text.count
        let highlightStart = currentPosition
        let highlightEnd = currentPosition + currentWordLength
        
        return wordStart < highlightEnd && wordEnd > highlightStart
    }
}

/// Cache for chunked word parsing with offset support
final class ChunkedWordCache: @unchecked Sendable {
    static let shared = ChunkedWordCache()
    
    private var cache: [String: [WordInfo]] = [:]
    private let lock = NSLock()
    private let maxCacheSize = 5  // Smaller cache for chunks
    private var accessOrder: [String] = []
    
    private init() {}
    
    func getWords(for text: String, offset: Int) -> [WordInfo] {
        let cacheKey = "\(text.hashValue)_\(offset)"
        
        lock.lock()
        defer { lock.unlock() }
        
        if let cached = cache[cacheKey] {
            if let index = accessOrder.firstIndex(of: cacheKey) {
                accessOrder.remove(at: index)
                accessOrder.append(cacheKey)
            }
            return cached
        }
        
        // Parse words with offset
        var words: [WordInfo] = []
        var currentIndex = 0
        
        let pattern = "\\S+"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return []
        }
        
        let range = NSRange(text.startIndex..., in: text)
        regex.enumerateMatches(in: text, range: range) { match, _, _ in
            guard let match = match,
                  let swiftRange = Range(match.range, in: text) else { return }
            
            let word = String(text[swiftRange])
            let localPosition = text.distance(from: text.startIndex, to: swiftRange.lowerBound)
            let globalPosition = offset + localPosition  // Add offset for global position
            
            words.append(WordInfo(text: word, position: globalPosition))
            currentIndex += 1
        }
        
        cache[cacheKey] = words
        accessOrder.append(cacheKey)
        
        if cache.count > maxCacheSize {
            if let oldest = accessOrder.first {
                cache.removeValue(forKey: oldest)
                accessOrder.removeFirst()
            }
        }
        
        return words
    }
    
    func clearCache() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll()
        accessOrder.removeAll()
    }
}

/// A view that renders text with tappable words
struct TappableTextView: View {
    let text: String
    let currentPosition: Int
    let currentWordLength: Int
    let highlightEnabled: Bool
    let onWordTapped: (Int) -> Void
    
    var body: some View {
        // Create a flowing layout of words
        FlowLayout(spacing: 4, lineSpacing: 8) {
            ForEach(words, id: \.position) { word in
                WordView(
                    word: word,
                    isHighlighted: isWordHighlighted(word),
                    highlightEnabled: highlightEnabled,
                    onTap: {
                        onWordTapped(word.position)
                    }
                )
                .id("word_\(word.position)")
            }
        }
    }
    
    /// Get parsed words from cache (avoids expensive regex on every render)
    private var words: [WordInfo] {
        WordCache.shared.getWords(for: text)
    }
    
    /// Check if a word should be highlighted
    private func isWordHighlighted(_ word: WordInfo) -> Bool {
        guard highlightEnabled, currentWordLength > 0 else { return false }
        
        let wordStart = word.position
        let wordEnd = word.position + word.text.count
        let highlightStart = currentPosition
        let highlightEnd = currentPosition + currentWordLength
        
        // Check if ranges overlap
        return wordStart < highlightEnd && wordEnd > highlightStart
    }
}

/// Information about a word and its position
struct WordInfo: Identifiable {
    let text: String
    let position: Int
    
    var id: Int { position }
}

// MARK: - Word Cache
/// Thread-safe cache for parsed words to avoid expensive regex on every render.
///
/// ## Why Caching?
/// Parsing a 100k character document with regex on every render causes:
/// - UI lag and stuttering
/// - High CPU usage
/// - Battery drain
///
/// With caching, the regex runs once per document.
///
/// ## Swift 6 Concurrency Safety
/// Conforms to `@unchecked Sendable` because all mutable state is protected
/// by `NSLock`. Swift can't verify lock-based synchronization at compile time.
final class WordCache: @unchecked Sendable {
    /// Shared singleton instance
    static let shared = WordCache()
    
    /// Cache storage: text hash -> parsed words
    private var cache: [Int: [WordInfo]] = [:]
    
    /// Lock for thread safety
    private let lock = NSLock()
    
    /// Maximum number of cached documents (LRU eviction)
    private let maxCacheSize = 10
    
    /// Order of access for LRU eviction
    private var accessOrder: [Int] = []
    
    private init() {}
    
    /// Get or create parsed words for the given text.
    ///
    /// - Parameter text: The text to parse
    /// - Returns: Array of WordInfo with positions
    func getWords(for text: String) -> [WordInfo] {
        let hash = text.hashValue
        
        lock.lock()
        defer { lock.unlock() }
        
        // Check cache
        if let cached = cache[hash] {
            // Update access order (move to end)
            if let index = accessOrder.firstIndex(of: hash) {
                accessOrder.remove(at: index)
                accessOrder.append(hash)
            }
            return cached
        }
        
        // Parse words
        let words = parseWords(from: text)
        
        // Store in cache
        cache[hash] = words
        accessOrder.append(hash)
        
        // Evict oldest if over limit
        if cache.count > maxCacheSize {
            if let oldest = accessOrder.first {
                cache.removeValue(forKey: oldest)
                accessOrder.removeFirst()
            }
        }
        
        #if DEBUG
        print("📝 Parsed \(words.count) words for document (hash: \(hash))")
        #endif
        
        return words
    }
    
    /// Parse text into words with positions.
    private func parseWords(from text: String) -> [WordInfo] {
        var result: [WordInfo] = []
        
        let pattern = "\\S+"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return result
        }
        
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        
        result.reserveCapacity(matches.count)
        
        for match in matches {
            let word = nsText.substring(with: match.range)
            result.append(WordInfo(
                text: word,
                position: match.range.location
            ))
        }
        
        return result
    }
    
    /// Clear cache for a specific document.
    func invalidate(for text: String) {
        let hash = text.hashValue
        lock.lock()
        defer { lock.unlock() }
        
        cache.removeValue(forKey: hash)
        accessOrder.removeAll { $0 == hash }
    }
    
    /// Clear entire cache.
    func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        
        cache.removeAll()
        accessOrder.removeAll()
    }
}

/// A single tappable word
struct WordView: View {
    let word: WordInfo
    let isHighlighted: Bool
    let highlightEnabled: Bool
    let onTap: () -> Void
    
    var body: some View {
        Button {
            onTap()
        } label: {
            Text(word.text)
                .font(.body)
                .padding(.horizontal, 2)
                .padding(.vertical, 1)
                .background(isHighlighted ? Color.yellow : Color.clear)
                .foregroundStyle(isHighlighted ? .black : .primary)
                .cornerRadius(2)
        }
        .buttonStyle(.plain)  // Removes button styling but keeps tap behavior
    }
}

/// A flow layout that wraps content to new lines
struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 8
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = arrangeSubviews(proposal: proposal, subviews: subviews)
        return result.size
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrangeSubviews(proposal: proposal, subviews: subviews)
        
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y),
                proposal: ProposedViewSize(result.sizes[index])
            )
        }
    }
    
    private func arrangeSubviews(proposal: ProposedViewSize, subviews: Subviews) -> ArrangementResult {
        let maxWidth = proposal.width ?? .infinity
        
        var positions: [CGPoint] = []
        var sizes: [CGSize] = []
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            sizes.append(size)
            
            // Check if we need to wrap to next line
            if currentX + size.width > maxWidth && currentX > 0 {
                currentX = 0
                currentY += lineHeight + lineSpacing
                lineHeight = 0
            }
            
            positions.append(CGPoint(x: currentX, y: currentY))
            
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        
        let totalHeight = currentY + lineHeight
        let totalWidth = min(maxWidth, positions.map { $0.x }.max() ?? 0 + (sizes.last?.width ?? 0))
        
        return ArrangementResult(
            size: CGSize(width: totalWidth, height: totalHeight),
            positions: positions,
            sizes: sizes
        )
    }
    
    struct ArrangementResult {
        let size: CGSize
        let positions: [CGPoint]
        let sizes: [CGSize]
    }
}

// MARK: - Beautiful Playback Control Bar
/// Elegant floating playback controls with glass effect
struct BeautifulPlaybackControlBar: View {
    let document: Document
    let theme: ReadingTheme
    let onMinimize: () -> Void
    
    @EnvironmentObject var speechService: SpeechService
    @EnvironmentObject var settings: SettingsManager
    
    @State private var showSpeedSlider = false
    @State private var isDraggingProgress = false
    @State private var dragProgress: Double = 0
    
    var body: some View {
        VStack(spacing: 16) {
            // Minimize handle
            Button(action: onMinimize) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(theme.secondaryTextColor.opacity(0.3))
                    .frame(width: 36, height: 4)
            }
            .padding(.top, 8)
            
            // Progress slider
            VStack(spacing: 8) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        // Track
                        RoundedRectangle(cornerRadius: 3)
                            .fill(theme.dividerColor)
                            .frame(height: 6)
                        
                        // Progress
                        RoundedRectangle(cornerRadius: 3)
                            .fill(
                                LinearGradient(
                                    colors: [theme.accentColor, theme.accentColor.opacity(0.7)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geo.size.width * (isDraggingProgress ? dragProgress : progress), height: 6)
                        
                        // Thumb
                        Circle()
                            .fill(theme.accentColor)
                            .frame(width: 16, height: 16)
                            .shadow(color: theme.accentColor.opacity(0.4), radius: 4, y: 2)
                            .offset(x: geo.size.width * (isDraggingProgress ? dragProgress : progress) - 8)
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                isDraggingProgress = true
                                dragProgress = max(0, min(1, value.location.x / geo.size.width))
                            }
                            .onEnded { value in
                                let newPosition = Int(dragProgress * Double(document.content.count))
                                speechService.currentDocumentTitle = document.title
                                speechService.currentDocumentId = document.id
                                speechService.speak(document.content, from: newPosition)
                                isDraggingProgress = false
                            }
                    )
                }
                .frame(height: 16)
                
                // Time labels
                HStack {
                    Text(formatTime(current: speechService.currentPosition))
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.secondaryTextColor)
                    
                    Spacer()
                    
                    Text("-\(formatTime(current: document.content.count - speechService.currentPosition))")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.secondaryTextColor)
                }
            }
            
            // Main controls
            HStack(spacing: 0) {
                // Speed button
                Button {
                    settings.selectionHaptic()
                    showSpeedSlider.toggle()
                } label: {
                    Text(speechService.rateDisplayString)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.accentColor)
                        .frame(width: 56, height: 36)
                        .background(theme.accentColor.opacity(0.15))
                        .clipShape(Capsule())
                }
                .popover(isPresented: $showSpeedSlider) {
                    ThemedSpeedSliderPopover(theme: theme)
                        .environmentObject(speechService)
                        .environmentObject(settings)
                }
                
                Spacer()
                
                // Skip backward
                Button {
                    speechService.skipBackward(by: settings.skipIntervalCharacters)
                    settings.selectionHaptic()
                } label: {
                    Image(systemName: "gobackward.\(settings.skipIntervalSeconds)")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(speechService.isSpeaking ? theme.textColor : theme.secondaryTextColor)
                        .frame(width: 50, height: 50)
                }
                .disabled(!speechService.isSpeaking)
                
                // Play/Pause - Main button
                Button {
                    handlePlayPause()
                    settings.selectionHaptic()
                } label: {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [theme.accentColor, theme.accentColor.opacity(0.8)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 68, height: 68)
                            .shadow(color: theme.accentColor.opacity(0.4), radius: 12, y: 6)
                        
                        Image(systemName: playButtonIcon)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white)
                            .offset(x: speechService.isSpeaking && !speechService.isPaused ? 0 : 2)
                    }
                }
                
                // Skip forward
                Button {
                    speechService.skipForward(by: settings.skipIntervalCharacters)
                    settings.selectionHaptic()
                } label: {
                    Image(systemName: "goforward.\(settings.skipIntervalSeconds)")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(speechService.isSpeaking ? theme.textColor : theme.secondaryTextColor)
                        .frame(width: 50, height: 50)
                }
                .disabled(!speechService.isSpeaking)
                
                Spacer()
                
                // Stop button
                Button {
                    speechService.stop()
                    settings.selectionHaptic()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(speechService.isSpeaking ? theme.textColor : theme.secondaryTextColor)
                        .frame(width: 44, height: 36)
                        .background(theme.surfaceColor)
                        .clipShape(Capsule())
                }
                .disabled(!speechService.isSpeaking)
            }
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(theme.backgroundColor)
                .shadow(color: theme.textColor.opacity(0.1), radius: 20, y: -5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(theme.dividerColor, lineWidth: 1)
        )
    }
    
    private var progress: Double {
        guard document.content.count > 0 else { return 0 }
        return Double(speechService.currentPosition) / Double(document.content.count)
    }
    
    private var playButtonIcon: String {
        speechService.isSpeaking && !speechService.isPaused ? "pause.fill" : "play.fill"
    }
    
    private func handlePlayPause() {
        if speechService.isSpeaking {
            speechService.togglePauseResume()
        } else {
            speechService.currentDocumentTitle = document.title
            speechService.currentDocumentId = document.id
            speechService.speak(document.content, from: document.currentPosition)
        }
    }
    
    private func formatTime(current: Int) -> String {
        let totalSeconds = current / 13
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%d:%02d", minutes, seconds)
        }
    }
}

// MARK: - Minimized Playback Bar
/// Compact floating playback bar
struct MinimizedPlaybackBar: View {
    let document: Document
    let theme: ReadingTheme
    let onExpand: () -> Void
    
    @EnvironmentObject var speechService: SpeechService
    @EnvironmentObject var settings: SettingsManager
    
    var body: some View {
        HStack(spacing: 16) {
            // Progress ring
            ZStack {
                Circle()
                    .stroke(theme.dividerColor, lineWidth: 3)
                    .frame(width: 44, height: 44)
                
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(theme.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 44, height: 44)
                    .rotationEffect(.degrees(-90))
                
                Button {
                    handlePlayPause()
                    settings.selectionHaptic()
                } label: {
                    Image(systemName: playButtonIcon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                }
            }
            
            // Title
            VStack(alignment: .leading, spacing: 2) {
                Text(document.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.textColor)
                    .lineLimit(1)
                
                Text("\(Int(progress * 100))% complete")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryTextColor)
            }
            
            Spacer()
            
            // Expand button
            Button(action: onExpand) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.secondaryTextColor)
                    .frame(width: 36, height: 36)
                    .background(theme.surfaceColor)
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(theme.backgroundColor)
                .shadow(color: theme.textColor.opacity(0.1), radius: 16, y: -4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(theme.dividerColor, lineWidth: 1)
        )
    }
    
    private var progress: Double {
        guard document.content.count > 0 else { return 0 }
        return Double(speechService.currentPosition) / Double(document.content.count)
    }
    
    private var playButtonIcon: String {
        speechService.isSpeaking && !speechService.isPaused ? "pause.fill" : "play.fill"
    }
    
    private func handlePlayPause() {
        if speechService.isSpeaking {
            speechService.togglePauseResume()
        } else {
            speechService.currentDocumentTitle = document.title
            speechService.currentDocumentId = document.id
            speechService.speak(document.content, from: document.currentPosition)
        }
    }
}

// MARK: - Themed Speed Slider Popover
struct ThemedSpeedSliderPopover: View {
    let theme: ReadingTheme
    
    @EnvironmentObject var speechService: SpeechService
    @EnvironmentObject var settings: SettingsManager
    @Environment(\.dismiss) var dismiss
    
    @State private var sliderValue: Float = 0.5
    @State private var isDragging = false
    
    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Speed")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(theme.textColor)
                
                Spacer()
                
                Text(displayString)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.accentColor)
            }
            
            HStack(spacing: 12) {
                Image(systemName: "tortoise.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(theme.secondaryTextColor)
                
                Slider(
                    value: $sliderValue,
                    in: AVSpeechUtteranceMinimumSpeechRate...AVSpeechUtteranceMaximumSpeechRate,
                    step: 0.025,
                    onEditingChanged: { editing in
                        isDragging = editing
                        if !editing {
                            applyRate(sliderValue)
                        }
                    }
                )
                .tint(theme.accentColor)
                
                Image(systemName: "hare.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(theme.secondaryTextColor)
            }
            
            // Speed presets
            HStack(spacing: 8) {
                ForEach(presets, id: \.value) { preset in
                    Button {
                        settings.selectionHaptic()
                        sliderValue = preset.value
                        applyRate(preset.value)
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isSelected(preset.value) ? .white : theme.textColor)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(isSelected(preset.value) ? theme.accentColor : theme.surfaceColor)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            
            Button("Done") {
                dismiss()
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(theme.accentColor)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding(20)
        .frame(width: 300)
        .background(theme.backgroundColor)
        .onAppear {
            sliderValue = speechService.rate
        }
    }
    
    private func applyRate(_ rate: Float) {
        speechService.setRate(rate)
    }
    
    private var displayString: String {
        let multiplier = sliderValue / AVSpeechUtteranceDefaultSpeechRate
        return String(format: "%.1fx", multiplier)
    }
    
    private struct Preset {
        let label: String
        let value: Float
    }
    
    private var presets: [Preset] {
        [
            Preset(label: "0.5x", value: 0.25),
            Preset(label: "1x", value: 0.5),
            Preset(label: "1.5x", value: 0.75),
            Preset(label: "2x", value: 1.0)
        ]
    }
    
    private func isSelected(_ value: Float) -> Bool {
        abs(sliderValue - value) < 0.03
    }
}

// MARK: - Chapter Drawer View
/// Beautiful chapter navigation drawer
struct ChapterDrawerView: View {
    let document: Document
    let theme: ReadingTheme
    let currentPosition: Int
    let onChapterSelected: (Int) -> Void
    
    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(document.chapters.enumerated()), id: \.element.id) { index, chapter in
                    Button {
                        onChapterSelected(chapter.startPosition)
                    } label: {
                        HStack(spacing: 16) {
                            // Chapter number
                            Text("\(index + 1)")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(isCurrentChapter(chapter) ? .white : theme.accentColor)
                                .frame(width: 32, height: 32)
                                .background(
                                    Circle()
                                        .fill(isCurrentChapter(chapter) ? theme.accentColor : theme.accentColor.opacity(0.15))
                                )
                            
                            VStack(alignment: .leading, spacing: 4) {
                                Text(chapter.title)
                                    .font(.system(size: 16, weight: isCurrentChapter(chapter) ? .semibold : .regular))
                                    .foregroundStyle(theme.textColor)
                                    .lineLimit(2)
                                
                                Text("\(chapter.wordCount) words")
                                    .font(.system(size: 13))
                                    .foregroundStyle(theme.secondaryTextColor)
                            }
                            
                            Spacer()
                            
                            if isCurrentChapter(chapter) {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(theme.accentColor)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    .listRowBackground(isCurrentChapter(chapter) ? theme.surfaceColor : Color.clear)
                }
            }
            .listStyle(.plain)
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
    
    private func isCurrentChapter(_ chapter: Chapter) -> Bool {
        guard let index = document.chapters.firstIndex(where: { $0.id == chapter.id }) else { return false }
        let nextIndex = index + 1
        let nextChapterStart = nextIndex < document.chapters.count ? document.chapters[nextIndex].startPosition : document.content.count
        return currentPosition >= chapter.startPosition && currentPosition < nextChapterStart
    }
}

// MARK: - Theme Picker View
/// Beautiful theme selection view
struct ThemePickerView: View {
    let theme: ReadingTheme
    
    @EnvironmentObject var settings: SettingsManager
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        VStack(spacing: 24) {
            Text("Reading Theme")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(theme.textColor)
            
            HStack(spacing: 16) {
                ForEach(ReadingTheme.allCases) { themeOption in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            settings.readingTheme = themeOption
                        }
                        settings.selectionHaptic()
                    } label: {
                        VStack(spacing: 12) {
                            // Theme preview
                            RoundedRectangle(cornerRadius: 12)
                                .fill(themeOption.backgroundColor)
                                .frame(width: 60, height: 80)
                                .overlay(
                                    VStack(spacing: 4) {
                                        ForEach(0..<4, id: \.self) { _ in
                                            RoundedRectangle(cornerRadius: 2)
                                                .fill(themeOption.textColor.opacity(0.3))
                                                .frame(height: 6)
                                        }
                                    }
                                    .padding(10)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(
                                            settings.readingTheme == themeOption ? themeOption.accentColor : Color.clear,
                                            lineWidth: 3
                                        )
                                )
                                .shadow(color: Color.black.opacity(0.1), radius: 4, y: 2)
                            
                            // Theme name
                            Text(themeOption.displayName)
                                .font(.system(size: 13, weight: settings.readingTheme == themeOption ? .bold : .medium))
                                .foregroundStyle(settings.readingTheme == themeOption ? theme.accentColor : theme.textColor)
                            
                            // Selection indicator
                            Circle()
                                .fill(settings.readingTheme == themeOption ? theme.accentColor : theme.dividerColor)
                                .frame(width: 8, height: 8)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            
            Spacer()
        }
        .padding(24)
        .background(theme.backgroundColor)
    }
}

// MARK: - Playback Control Bar (Legacy)
struct PlaybackControlBar: View {
    let document: Document
    
    @EnvironmentObject var speechService: SpeechService
    @EnvironmentObject var settings: SettingsManager
    
    @State private var showSpeedSlider = false
    
    var body: some View {
        VStack(spacing: 16) {
            // Progress bar
            ProgressBar(progress: progress)
                .frame(height: 4)
            
            // Time labels
            HStack {
                Text(formatTime(current: speechService.currentPosition, total: document.content.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                
                Spacer()
                
                Text(formatTime(current: document.content.count, total: document.content.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            // Main controls
            HStack(spacing: 32) {
                // Speed button - shows floating slider when tapped
                Button {
                    settings.selectionHaptic()
                    showSpeedSlider.toggle()
                } label: {
                    Text(speechService.rateDisplayString)
                        .font(.system(.caption, design: .rounded))
                        .fontWeight(.semibold)
                        .frame(width: 50)
                        .padding(.vertical, 8)
                        .background(showSpeedSlider ? Color.accentColor : Color.accentColor.opacity(0.15))
                        .foregroundStyle(showSpeedSlider ? .white : Color.accentColor)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Playback speed")
                .accessibilityValue(speechService.rateDisplayString)
                .accessibilityHint("Double tap to adjust playback speed")
                .popover(isPresented: $showSpeedSlider) {
                    SpeedSliderPopover()
                        .environmentObject(speechService)
                        .environmentObject(settings)
                }
                
                // Skip backward
                Button {
                    speechService.skipBackward(by: settings.skipIntervalCharacters)
                    settings.selectionHaptic()
                } label: {
                    Image(systemName: "gobackward.\(settings.skipIntervalSeconds)")
                        .font(.title2)
                }
                .disabled(!speechService.isSpeaking)
                .accessibilityLabel("Skip backward \(settings.skipIntervalSeconds) seconds")
                
                // Play/Pause
                Button {
                    handlePlayPause()
                    settings.selectionHaptic()
                } label: {
                    Image(systemName: playButtonIcon)
                        .font(.system(size: 48))
                        .foregroundStyle(.white)
                        .frame(width: 72, height: 72)
                        .background(Color.accentColor)
                        .clipShape(Circle())
                        .shadow(color: .accentColor.opacity(0.3), radius: 8, y: 4)
                }
                .accessibilityLabel(speechService.isSpeaking && !speechService.isPaused ? "Pause" : "Play")
                .accessibilityHint(speechService.isSpeaking ? "Double tap to pause" : "Double tap to start reading")
                
                // Skip forward
                Button {
                    speechService.skipForward(by: settings.skipIntervalCharacters)
                    settings.selectionHaptic()
                } label: {
                    Image(systemName: "goforward.\(settings.skipIntervalSeconds)")
                        .font(.title2)
                }
                .disabled(!speechService.isSpeaking)
                .accessibilityLabel("Skip forward \(settings.skipIntervalSeconds) seconds")
                
                // Stop button
                Button {
                    speechService.stop()
                    settings.selectionHaptic()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.body)
                        .frame(width: 44, height: 44)
                        .background(Color.secondary.opacity(0.1))
                        .cornerRadius(8)
                }
                .disabled(!speechService.isSpeaking)
                .accessibilityLabel("Stop playback")
            }
        }
    }
    
    private var progress: Double {
        guard document.content.count > 0 else { return 0 }
        return Double(speechService.currentPosition) / Double(document.content.count)
    }
    
    private var playButtonIcon: String {
        if speechService.isSpeaking && !speechService.isPaused {
            return "pause.fill"
        } else {
            return "play.fill"
        }
    }
    
    private func handlePlayPause() {
        if speechService.isSpeaking {
            speechService.togglePauseResume()
        } else {
            // Set document info for mini player
            speechService.currentDocumentTitle = document.title
            speechService.currentDocumentId = document.id
            speechService.speak(document.content, from: document.currentPosition)
        }
    }
    
    private func formatTime(current: Int, total: Int) -> String {
        // Rough estimate: 13 characters per second at normal speed (150 WPM)
        let totalSeconds = current / 13
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%d:%02d", minutes, seconds)
        }
    }
}

// MARK: - Speed Slider Popover
/// A floating popover with a speed slider and preset buttons.
struct SpeedSliderPopover: View {
    @EnvironmentObject var speechService: SpeechService
    @EnvironmentObject var settings: SettingsManager
    @Environment(\.dismiss) var dismiss
    
    // Local state for smooth slider dragging
    @State private var sliderValue: Float = 0.5
    @State private var isDragging = false
    
    var body: some View {
        VStack(spacing: 16) {
            // Header with current speed
            HStack {
                Text("Speed")
                    .font(.headline)
                
                Spacer()
                
                Text(displayString)
                    .font(.system(.title2, design: .rounded))
                    .fontWeight(.bold)
                    .foregroundStyle(Color.accentColor)
            }
            
            // Slider - only applies rate when user FINISHES dragging
            HStack(spacing: 12) {
                Image(systemName: "tortoise.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                
                Slider(
                    value: $sliderValue,
                    in: AVSpeechUtteranceMinimumSpeechRate...AVSpeechUtteranceMaximumSpeechRate,
                    step: 0.025,
                    onEditingChanged: { editing in
                        isDragging = editing
                        // Only apply rate when user RELEASES the slider
                        if !editing {
                            applyRate(sliderValue)
                        }
                    }
                )
                .tint(Color.accentColor)
                
                Image(systemName: "hare.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            // Preset buttons
            HStack(spacing: 8) {
                ForEach(presets, id: \.value) { preset in
                    Button {
                        settings.selectionHaptic()
                        sliderValue = preset.value
                        applyRate(preset.value)
                    } label: {
                        Text(preset.label)
                            .font(.caption)
                            .fontWeight(.medium)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(isSelected(preset.value) ? Color.accentColor : Color.secondary.opacity(0.15))
                            .foregroundStyle(isSelected(preset.value) ? .white : .primary)
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            }
            
            // Done button
            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .cornerRadius(8)
            }
            .buttonStyle(.plain)
        }
        .padding()
        .frame(width: 280)
        .onAppear {
            sliderValue = speechService.rate
        }
    }
    
    /// Apply the rate to the speech service
    private func applyRate(_ rate: Float) {
        #if DEBUG
        let displayRate = rate / AVSpeechUtteranceDefaultSpeechRate
        print("🎚️ Applying speed: \(String(format: "%.1fx", displayRate))")
        #endif
        speechService.setRate(rate)
    }
    
    private var displayString: String {
        let multiplier = sliderValue / AVSpeechUtteranceDefaultSpeechRate
        return String(format: "%.1fx", multiplier)
    }
    
    private struct Preset {
        let label: String
        let value: Float
    }
    
    private var presets: [Preset] {
        [
            Preset(label: "0.5x", value: 0.25),
            Preset(label: "1x", value: 0.5),
            Preset(label: "1.5x", value: 0.75),
            Preset(label: "2x", value: 1.0)
        ]
    }
    
    private func isSelected(_ value: Float) -> Bool {
        abs(sliderValue - value) < 0.03
    }
}

// MARK: - Progress Bar
struct ProgressBar: View {
    let progress: Double
    
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.gray.opacity(0.2))
                    .cornerRadius(2)
                
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(width: geometry.size.width * progress)
                    .cornerRadius(2)
            }
        }
    }
}

// MARK: - Reader Settings View
struct ReaderSettingsView: View {
    @EnvironmentObject var speechService: SpeechService
    @EnvironmentObject var settings: SettingsManager
    @Environment(\.dismiss) var dismiss
    
    // Local state for slider to provide smooth dragging
    @State private var sliderRate: Float = AVSpeechUtteranceDefaultSpeechRate
    
    var body: some View {
        NavigationStack {
            List {
                // Speed Control Section
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Playback Speed")
                            Spacer()
                            Text(rateDisplayString)
                                .font(.system(.body, design: .rounded))
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.accentColor)
                        }
                        
                        // Speed Slider
                        HStack(spacing: 12) {
                            Image(systemName: "tortoise.fill")
                                .foregroundStyle(.secondary)
                            
                            Slider(
                                value: $sliderRate,
                                in: AVSpeechUtteranceMinimumSpeechRate...AVSpeechUtteranceMaximumSpeechRate,
                                step: 0.025
                            )
                            .tint(Color.accentColor)
                            .onChange(of: sliderRate) { _, newValue in
                                // Update speech service with debouncing
                                speechService.setRate(newValue)
                            }
                            
                            Image(systemName: "hare.fill")
                                .foregroundStyle(.secondary)
                        }
                        
                        // Preset speed buttons
                        HStack(spacing: 8) {
                            ForEach(speedPresets, id: \.value) { preset in
                                Button {
                                    settings.selectionHaptic()
                                    sliderRate = preset.value
                                    speechService.setRate(preset.value)
                                } label: {
                                    Text(preset.label)
                                        .font(.caption)
                                        .fontWeight(.medium)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            isCurrentSpeed(preset.value)
                                                ? Color.accentColor
                                                : Color.secondary.opacity(0.15)
                                        )
                                        .foregroundStyle(
                                            isCurrentSpeed(preset.value)
                                                ? .white
                                                : .primary
                                        )
                                        .cornerRadius(6)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Speed")
                } footer: {
                    Text("Adjust how fast the text is read aloud. Changes apply immediately while playing.")
                }
                
                Section("Playback") {
                    Toggle("Highlight Current Word", isOn: $settings.highlightCurrentWord)
                    Toggle("Auto-scroll", isOn: $settings.autoScrollEnabled)
                    
                    Picker("Skip Interval", selection: $settings.skipIntervalSeconds) {
                        Text("10 seconds").tag(10)
                        Text("15 seconds").tag(15)
                        Text("30 seconds").tag(30)
                    }
                }
                
                // Sleep Timer Section
                Section {
                    Picker("Sleep Timer", selection: Binding(
                        get: { settings.sleepTimerMinutes },
                        set: { newValue in
                            settings.sleepTimerMinutes = newValue
                            speechService.setSleepTimer(minutes: newValue)
                        }
                    )) {
                        Text("Off").tag(0)
                        Text("5 minutes").tag(5)
                        Text("10 minutes").tag(10)
                        Text("15 minutes").tag(15)
                        Text("30 minutes").tag(30)
                        Text("45 minutes").tag(45)
                        Text("60 minutes").tag(60)
                    }
                    
                    // Show remaining time if timer is active
                    if let remaining = speechService.sleepTimerDisplay {
                        HStack {
                            Label("Time remaining", systemImage: "moon.zzz.fill")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(remaining)
                                .font(.system(.body, design: .monospaced))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                } header: {
                    Text("Sleep Timer")
                } footer: {
                    Text("Automatically stop playback after the selected duration.")
                }
                
                Section("Appearance") {
                    Picker("Font Size", selection: $settings.fontSizeMultiplier) {
                        Text("Small").tag(0.85)
                        Text("Medium").tag(1.0)
                        Text("Large").tag(1.15)
                        Text("Extra Large").tag(1.3)
                    }
                }
            }
            .navigationTitle("Reader Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                // Initialize slider with current rate
                sliderRate = speechService.rate
            }
        }
    }
    
    // MARK: - Speed Presets
    
    private struct SpeedPreset {
        let label: String
        let value: Float
    }
    
    private var speedPresets: [SpeedPreset] {
        [
            SpeedPreset(label: "0.5x", value: 0.25),   // Half speed
            SpeedPreset(label: "0.75x", value: 0.375), // Three-quarter speed
            SpeedPreset(label: "1x", value: 0.5),      // Normal speed
            SpeedPreset(label: "1.25x", value: 0.625), // 1.25x speed
            SpeedPreset(label: "1.5x", value: 0.75),   // 1.5x speed
            SpeedPreset(label: "2x", value: 1.0)       // Double speed (max)
        ]
    }
    
    /// Display string for current rate (e.g., "1.0x")
    private var rateDisplayString: String {
        let multiplier = sliderRate / AVSpeechUtteranceDefaultSpeechRate
        return String(format: "%.2fx", multiplier)
    }
    
    /// Check if a preset matches the current speed
    private func isCurrentSpeed(_ value: Float) -> Bool {
        abs(sliderRate - value) < 0.02
    }
}

// MARK: - Voice Picker View
struct VoicePickerView: View {
    @EnvironmentObject var speechService: SpeechService
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationStack {
            List(speechService.availableVoices, id: \.identifier) { voice in
                Button {
                    speechService.setVoice(voice)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(voice.name)
                            Text(voice.language)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        
                        Spacer()
                        
                        if speechService.selectedVoice?.identifier == voice.identifier {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
            .navigationTitle("Select Voice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Preview
#Preview {
    NavigationStack {
        ReaderView(document: Document.sample)
    }
    .environmentObject(SpeechService())
    .environmentObject(DocumentRepository(storage: UserDefaultsStorage()))
    .environmentObject(SettingsManager())
}
