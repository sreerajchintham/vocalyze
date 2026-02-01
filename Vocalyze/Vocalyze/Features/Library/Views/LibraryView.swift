// MARK: - File Header
// ═══════════════════════════════════════════════════════════════════════════════
// LibraryView.swift
// Vocalyze
//
// DESCRIPTION:
// The main library screen displaying all user documents.
// Features search, filtering, sorting, and CRUD operations.
// ═══════════════════════════════════════════════════════════════════════════════

import SwiftUI

// MARK: - Library View
struct LibraryView: View {
    
    // MARK: - Environment
    @EnvironmentObject var repository: DocumentRepository
    @EnvironmentObject var speechService: SpeechService
    @EnvironmentObject var settings: SettingsManager
    @EnvironmentObject var importService: ImportService
    
    // MARK: - State
    @State private var searchText = ""
    @State private var sortOrder: SortOrder = .dateAdded
    @State private var showFavoritesOnly = false
    @State private var showImportSheet = false
    @State private var showSortOptions = false
    @State private var documentToShare: Document?
    @State private var showDeleteConfirmation = false
    @State private var documentToDelete: Document?
    
    // MARK: - Sort Order
    enum SortOrder: String, CaseIterable {
        case dateAdded = "Date Added"
        case title = "Title"
        case author = "Author"
        case progress = "Progress"
    }
    
    // MARK: - Computed Properties
    
    var filteredDocuments: [Document] {
        var docs = repository.documents
        
        // Filter by search text
        if !searchText.isEmpty {
            docs = docs.filter {
                $0.title.localizedCaseInsensitiveContains(searchText) ||
                $0.author.localizedCaseInsensitiveContains(searchText) ||
                $0.tags.contains { $0.localizedCaseInsensitiveContains(searchText) }
            }
        }
        
        // Filter favorites
        if showFavoritesOnly {
            docs = docs.filter { $0.isFavorite }
        }
        
        // Sort
        switch sortOrder {
        case .dateAdded:
            docs.sort { $0.dateAdded > $1.dateAdded }
        case .title:
            docs.sort { $0.title.localizedCompare($1.title) == .orderedAscending }
        case .author:
            docs.sort { $0.author.localizedCompare($1.author) == .orderedAscending }
        case .progress:
            docs.sort { $0.progress > $1.progress }
        }
        
        return docs
    }
    
    // MARK: - Body
    
    var body: some View {
        Group {
            if repository.isLoading {
                loadingView
            } else if filteredDocuments.isEmpty {
                emptyStateView
            } else {
                documentList
            }
        }
        .navigationTitle("My Library")
        .searchable(text: $searchText, prompt: "Search documents")
        .toolbar { toolbarContent }
        .sheet(isPresented: $showImportSheet) {
            ImportView()
                .environmentObject(importService)
                .environmentObject(repository)
        }
        .sheet(item: $documentToShare) { document in
            ShareSheet(items: [
                "📖 \(document.title)\n\n\(document.content)"
            ])
        }
        .alert("Delete Document", isPresented: $showDeleteConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                if let doc = documentToDelete {
                    repository.delete(id: doc.id)
                }
            }
        } message: {
            Text("Move \"\(documentToDelete?.title ?? "this document")\" to Recently Deleted? You can restore it within 30 days.")
        }
        .navigationDestination(for: Document.self) { document in
            ReaderView(document: document)
        }
        .confirmationDialog("Sort By", isPresented: $showSortOptions) {
            ForEach(SortOrder.allCases, id: \.self) { order in
                Button(order.rawValue) {
                    withAnimation {
                        sortOrder = order
                    }
                }
            }
        }
        .refreshable {
            repository.refresh()
        }
    }
    
    // MARK: - Subviews
    
    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.5)
            Text("Loading your library...")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 24) {
            Image(systemName: showFavoritesOnly ? "star.slash" : "books.vertical")
                .font(.system(size: 60))
                .foregroundStyle(.secondary)
            
            Text(showFavoritesOnly ? "No Favorites" : "Your Library is Empty")
                .font(.title2)
                .fontWeight(.semibold)
            
            Text(showFavoritesOnly
                 ? "Tap the star on any document to add it to favorites"
                 : "Import documents from web, PDF, or paste text to get started")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            
            if !showFavoritesOnly {
                Button {
                    showImportSheet = true
                } label: {
                    Label("Import Document", systemImage: "plus.circle.fill")
                        .font(.headline)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(Color.accentColor)
                        .foregroundStyle(.white)
                        .cornerRadius(12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private var documentList: some View {
        List {
            // Stats header
            if !searchText.isEmpty {
                Section {
                    HStack {
                        Text("\(filteredDocuments.count) results")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
            }
            
            // Document list
            ForEach(filteredDocuments) { document in
                NavigationLink(value: document) {
                    DocumentRowView(document: document)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .leading) {
                        Button {
                            repository.toggleFavorite(id: document.id)
                            settings.haptic(.success)
                        } label: {
                            Label(
                                document.isFavorite ? "Unfavorite" : "Favorite",
                                systemImage: document.isFavorite ? "star.slash" : "star.fill"
                            )
                        }
                        .tint(.yellow)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            confirmDelete(document)
                            settings.haptic(.warning)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        
                        Button {
                            shareDocument(document)
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .tint(.blue)
                    }
            }
            
            // Recently Deleted section (only show if there are deleted items)
            if !repository.recentlyDeleted.isEmpty {
                Section {
                    NavigationLink {
                        RecentlyDeletedView()
                    } label: {
                        HStack {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                            Text("Recently Deleted")
                            Spacer()
                            Text("\(repository.recentlyDeleted.count)")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
    }
    
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                withAnimation {
                    showFavoritesOnly.toggle()
                }
            } label: {
                Image(systemName: showFavoritesOnly ? "star.fill" : "star")
                    .foregroundStyle(showFavoritesOnly ? .yellow : .primary)
            }
            .accessibilityLabel(showFavoritesOnly ? "Show all documents" : "Show favorites only")
        }
        
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                showSortOptions = true
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .accessibilityLabel("Sort documents")
            .accessibilityHint("Double tap to change sort order")
            
            Button {
                showImportSheet = true
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Import new document")
            .accessibilityHint("Double tap to import from text, web, PDF, or camera")
        }
    }
    
    // MARK: - Actions
    
    private func shareDocument(_ document: Document) {
        documentToShare = document
    }
    
    private func confirmDelete(_ document: Document) {
        documentToDelete = document
        showDeleteConfirmation = true
    }
}

// MARK: - Share Sheet
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Recently Deleted View
struct RecentlyDeletedView: View {
    @EnvironmentObject var repository: DocumentRepository
    @State private var showEmptyConfirmation = false
    
    var body: some View {
        Group {
            if repository.recentlyDeleted.isEmpty {
                emptyState
            } else {
                deletedList
            }
        }
        .navigationTitle("Recently Deleted")
        .toolbar {
            if !repository.recentlyDeleted.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Empty Trash") {
                        showEmptyConfirmation = true
                    }
                    .foregroundStyle(.red)
                }
            }
        }
        .alert("Empty Trash?", isPresented: $showEmptyConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Empty Trash", role: .destructive) {
                repository.emptyTrash()
            }
        } message: {
            Text("This will permanently delete all \(repository.recentlyDeleted.count) items. This cannot be undone.")
        }
    }
    
    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "trash.slash")
                .font(.system(size: 60))
                .foregroundStyle(.secondary)
            
            Text("No Recently Deleted Items")
                .font(.title2)
                .fontWeight(.semibold)
            
            Text("Items you delete will appear here for 30 days before being permanently removed.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private var deletedList: some View {
        List {
            Section {
                Text("Items are permanently deleted after 30 days.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            ForEach(repository.recentlyDeleted) { deletedDoc in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(deletedDoc.document.title)
                            .font(.headline)
                        
                        HStack(spacing: 8) {
                            Text("by \(deletedDoc.document.author)")
                            Text("•")
                            Text("\(repository.daysUntilPermanentDeletion(for: deletedDoc)) days left")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    
                    Spacer()
                    
                    Button {
                        repository.restore(id: deletedDoc.id)
                    } label: {
                        Text("Restore")
                            .font(.subheadline)
                            .fontWeight(.medium)
                    }
                    .buttonStyle(.bordered)
                    .tint(.accentColor)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        repository.permanentlyDelete(id: deletedDoc.id)
                    } label: {
                        Label("Delete Forever", systemImage: "trash.fill")
                    }
                }
                .swipeActions(edge: .leading) {
                    Button {
                        repository.restore(id: deletedDoc.id)
                    } label: {
                        Label("Restore", systemImage: "arrow.uturn.backward")
                    }
                    .tint(.green)
                }
            }
        }
    }
}

// MARK: - Document Row View
struct DocumentRowView: View {
    let document: Document
    
    var body: some View {
        HStack(spacing: 16) {
            // Icon
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.accentColor.opacity(0.1))
                    .frame(width: 56, height: 56)
                
                Image(systemName: document.source.icon)
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            }
            
            // Content
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(document.title)
                        .font(.headline)
                        .lineLimit(1)
                    
                    if document.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    }
                }
                
                Text("by \(document.author)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                
                HStack(spacing: 12) {
                    Label(document.estimatedReadingTime, systemImage: "clock")
                    Label("\(document.wordCount) words", systemImage: "text.word.spacing")
                }
                .font(.caption)
                .foregroundStyle(.tertiary)
            }
            
            Spacer()
            
            // Progress indicator
            if document.hasStarted {
                CircularProgressView(progress: document.progress, size: 36)
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(documentAccessibilityLabel)
        .accessibilityHint("Double tap to open and read")
    }
    
    private var documentAccessibilityLabel: String {
        var label = "\(document.title) by \(document.author). \(document.estimatedReadingTime)."
        if document.isFavorite {
            label += " Favorite."
        }
        if document.hasStarted {
            label += " \(document.progressPercentage) complete."
        }
        return label
    }
}

// MARK: - Circular Progress View
struct CircularProgressView: View {
    let progress: Double
    var size: CGFloat = 40
    var lineWidth: CGFloat = 3
    
    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.gray.opacity(0.2), lineWidth: lineWidth)
            
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            
            Text(document.progressPercentage)
                .font(.system(size: size * 0.25, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(width: size, height: size)
    }
    
    private var document: Document {
        Document(title: "", author: "", content: String(repeating: "a", count: 100), currentPosition: Int(progress * 100))
    }
}

// MARK: - Preview
#Preview {
    let repo = DocumentRepository(storage: UserDefaultsStorage())
    return NavigationStack {
        LibraryView()
    }
    .environmentObject(repo)
    .environmentObject(SpeechService())
    .environmentObject(SettingsManager())
    .environmentObject(ImportService(repository: repo))
}
