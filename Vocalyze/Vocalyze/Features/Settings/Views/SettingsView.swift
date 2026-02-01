// MARK: - Settings View
import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var settings: SettingsManager
    @EnvironmentObject var speechService: SpeechService
    @EnvironmentObject var repository: DocumentRepository
    
    @State private var showExportSheet = false
    @State private var showImportPicker = false
    @State private var exportURL: URL?
    @State private var showExportError = false
    @State private var exportErrorMessage = ""
    @State private var showImportSuccess = false
    @State private var importedCount = 0
    
    var body: some View {
        List {
            // Voice section
            Section("Voice") {
                NavigationLink {
                    VoiceSelectionView()
                } label: {
                    HStack {
                        Label("Voice", systemImage: "person.wave.2")
                        Spacer()
                        if let voice = speechService.selectedVoice {
                            HStack(spacing: 4) {
                                Text(voice.name)
                                    .foregroundStyle(.secondary)
                                if speechService.qualityLabel(for: voice) == "Premium" {
                                    Image(systemName: "star.fill")
                                        .foregroundStyle(.yellow)
                                        .font(.caption2)
                                } else if speechService.qualityLabel(for: voice) == "Enhanced" {
                                    Image(systemName: "sparkles")
                                        .foregroundStyle(.blue)
                                        .font(.caption2)
                                }
                            }
                        } else {
                            Text("Default")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                
                VStack(alignment: .leading) {
                    Label("Default Speed", systemImage: "speedometer")
                    Slider(value: $settings.defaultPlaybackRate, in: 0.3...0.7, step: 0.05)
                    Text(speedLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            // Playback section
            Section("Playback") {
                Toggle(isOn: $settings.highlightCurrentWord) {
                    Label("Highlight Words", systemImage: "text.word.spacing")
                }
                
                Toggle(isOn: $settings.autoScrollEnabled) {
                    Label("Auto-scroll", systemImage: "scroll")
                }
                
                Picker(selection: $settings.skipIntervalSeconds) {
                    Text("10 seconds").tag(10)
                    Text("15 seconds").tag(15)
                    Text("30 seconds").tag(30)
                } label: {
                    Label("Skip Interval", systemImage: "forward")
                }
                
                Toggle(isOn: $settings.backgroundPlaybackEnabled) {
                    Label("Background Playback", systemImage: "play.circle")
                }
            }
            
            // Appearance section
            Section("Appearance") {
                Picker(selection: $settings.colorScheme) {
                    ForEach(AppColorScheme.allCases, id: \.self) { scheme in
                        Text(scheme.displayName).tag(scheme)
                    }
                } label: {
                    Label("Theme", systemImage: "circle.lefthalf.filled")
                }
            }
            
            // Interaction section
            Section("Interaction") {
                Toggle(isOn: $settings.hapticFeedbackEnabled) {
                    Label("Haptic Feedback", systemImage: "hand.tap")
                }
            }
            
            // About section
            Section("About") {
                HStack {
                    Label("Version", systemImage: "info.circle")
                    Spacer()
                    Text("1.0.0")
                        .foregroundStyle(.secondary)
                }
                
                if let privacyURL = URL(string: "https://example.com/privacy") {
                    Link(destination: privacyURL) {
                        Label("Privacy Policy", systemImage: "lock.shield")
                    }
                }
                
                if let termsURL = URL(string: "https://example.com/terms") {
                    Link(destination: termsURL) {
                        Label("Terms of Service", systemImage: "doc.text")
                    }
                }
            }
            
            // Data & Backup section
            Section {
                Button {
                    exportLibrary()
                } label: {
                    Label("Export Library", systemImage: "square.and.arrow.up")
                }
                .accessibilityHint("Export all documents as a backup file")
                
                Button {
                    showImportPicker = true
                } label: {
                    Label("Import Library", systemImage: "square.and.arrow.down")
                }
                .accessibilityHint("Restore documents from a backup file")
                
                HStack {
                    Label("Documents", systemImage: "doc.text")
                    Spacer()
                    Text("\(repository.documents.count)")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Data & Backup")
            } footer: {
                Text("Export your library to create a backup. You can import it later to restore your documents.")
            }
            
            // Reset section
            Section {
                Button(role: .destructive) {
                    settings.resetToDefaults()
                } label: {
                    Label("Reset All Settings", systemImage: "arrow.counterclockwise")
                }
            }
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $showExportSheet) {
            if let url = exportURL {
                SettingsShareSheet(items: [url])
            }
        }
        .fileImporter(
            isPresented: $showImportPicker,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .alert("Export Failed", isPresented: $showExportError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(exportErrorMessage)
        }
        .alert("Import Successful", isPresented: $showImportSuccess) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Imported \(importedCount) documents to your library.")
        }
    }
    
    private var speedLabel: String {
        let multiplier = settings.defaultPlaybackRate / 0.5
        return String(format: "%.1fx speed", multiplier)
    }
    
    // MARK: - Export/Import Methods
    
    /// Export all documents to a JSON file.
    private func exportLibrary() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            
            let data = try encoder.encode(repository.documents)
            
            // Create temp file
            let tempDir = FileManager.default.temporaryDirectory
            let fileName = "Vocalyze_Backup_\(formattedDate).json"
            let fileURL = tempDir.appendingPathComponent(fileName)
            
            try data.write(to: fileURL)
            
            exportURL = fileURL
            showExportSheet = true
            
            #if DEBUG
            print("📤 Exported \(repository.documents.count) documents")
            #endif
            
        } catch {
            exportErrorMessage = error.localizedDescription
            showExportError = true
        }
    }
    
    /// Handle import from file picker.
    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            
            // Start accessing security-scoped resource
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer {
                if hasAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            
            do {
                let data = try Data(contentsOf: url)
                
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                
                let importedDocuments = try decoder.decode([Document].self, from: data)
                
                // Add imported documents (skip duplicates by ID)
                var addedCount = 0
                for doc in importedDocuments {
                    if repository.find(id: doc.id) == nil {
                        repository.add(doc)
                        addedCount += 1
                    }
                }
                
                importedCount = addedCount
                showImportSuccess = true
                
                #if DEBUG
                print("📥 Imported \(addedCount) documents (skipped \(importedDocuments.count - addedCount) duplicates)")
                #endif
                
            } catch {
                exportErrorMessage = "Failed to import: \(error.localizedDescription)"
                showExportError = true
            }
            
        case .failure(let error):
            exportErrorMessage = error.localizedDescription
            showExportError = true
        }
    }
    
    /// Formatted date for export filename.
    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}

// MARK: - Share Sheet (for export)
struct SettingsShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct VoiceSelectionView: View {
    @EnvironmentObject var speechService: SpeechService
    @EnvironmentObject var settings: SettingsManager
    
    var body: some View {
        List {
            // Tip for downloading better voices
            if !speechService.hasHighQualityVoices {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Get Better Voices", systemImage: "star.fill")
                            .font(.headline)
                            .foregroundStyle(.orange)
                        
                        Text("Download enhanced voices for more natural speech:")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        
                        Text("Settings → Accessibility → Spoken Content → Voices")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Text("Open Settings")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 4)
                }
            }
            
            // Voices grouped by quality
            ForEach(speechService.voicesByQuality, id: \.quality) { group in
                Section {
                    ForEach(group.voices, id: \.identifier) { voice in
                        VoiceRow(
                            voice: voice,
                            isSelected: speechService.selectedVoice?.identifier == voice.identifier,
                            qualityLabel: speechService.qualityLabel(for: voice)
                        ) {
                            speechService.setVoice(voice)
                            settings.preferredVoiceId = voice.identifier
                        }
                    }
                } header: {
                    HStack {
                        Text(group.quality)
                        if group.quality.contains("Premium") {
                            Image(systemName: "star.fill")
                                .foregroundStyle(.yellow)
                                .font(.caption)
                        } else if group.quality.contains("Enhanced") {
                            Image(systemName: "sparkles")
                                .foregroundStyle(.blue)
                                .font(.caption)
                        }
                    }
                }
            }
        }
        .navigationTitle("Select Voice")
    }
}

struct VoiceRow: View {
    let voice: AVSpeechSynthesisVoice
    let isSelected: Bool
    let qualityLabel: String
    let onSelect: () -> Void
    
    var body: some View {
        Button(action: onSelect) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(voice.name)
                        .fontWeight(isSelected ? .semibold : .regular)
                    
                    HStack(spacing: 4) {
                        Text(languageName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        
                        qualityBadge
                    }
                }
                
                Spacer()
                
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .foregroundStyle(.primary)
    }
    
    private var languageName: String {
        let locale = Locale(identifier: voice.language)
        return locale.localizedString(forLanguageCode: voice.language) ?? voice.language
    }
    
    @ViewBuilder
    private var qualityBadge: some View {
        switch qualityLabel {
        case "Premium":
            HStack(spacing: 2) {
                Image(systemName: "star.fill")
                Text("Premium")
            }
            .font(.caption2)
            .foregroundStyle(.yellow)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.yellow.opacity(0.2))
            .cornerRadius(4)
        case "Enhanced":
            HStack(spacing: 2) {
                Image(systemName: "sparkles")
                Text("Enhanced")
            }
            .font(.caption2)
            .foregroundStyle(.blue)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.blue.opacity(0.2))
            .cornerRadius(4)
        default:
            EmptyView()
        }
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
    .environmentObject(SettingsManager())
    .environmentObject(SpeechService())
}
