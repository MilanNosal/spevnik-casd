import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {

    @AppStorage("org.valesoft.casd.breakingLines") private var showLineBreaks = true

    @Environment(SheetStore.self) private var sheetStore
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \UserTag.name) private var userTags: [UserTag]

    @State private var isConfirmingDelete = false

    @State private var exportDocument: ProfileBackupDocument?
    @State private var pendingImport: ProfileBackup?
    @State private var isPickingImportFile = false
    @State private var resultMessage: String?
    @State private var importReadTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {

                Toggle("Zalomenie riadkov", isOn: $showLineBreaks)

                Divider()

                sheetMusicSection

                Divider()

                userTagsSection

                VStack(alignment: .center, spacing: 2) {
                    Text("milan.nosal@gmail.com").font(.footnote).bold()
                    Text(Bundle.main.appName).font(.footnote).bold()
                    Text("\(Bundle.main.appVersionLong) (\(Bundle.main.appBuild))").font(.footnote)
                }
                .opacity(0.8)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 24)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fileExporter(isPresented: Binding(get: { exportDocument != nil },
                                           set: { if !$0 { exportDocument = nil } }),
                      document: exportDocument,
                      contentType: .json,
                      defaultFilename: ProfileBackup.suggestedFileName()) { result in
            if case .failure(let error) = result {
                resultMessage = "Export zlyhal: \(error.localizedDescription)"
            }
        }
        .fileImporter(isPresented: $isPickingImportFile, allowedContentTypes: [.json]) { result in
            handlePickedImportFile(result)
        }
        .confirmationDialog(importDialogTitle,
                            isPresented: Binding(get: { pendingImport != nil },
                                                 set: { if !$0 { pendingImport = nil } }),
                            titleVisibility: .visible,
                            presenting: pendingImport) { backup in
            Button("Pridať k existujúcim") { runImport(backup, mode: .merge) }
            Button("Nahradiť existujúce", role: .destructive) { runImport(backup, mode: .replace) }
            Button("Zrušiť", role: .cancel) { }
        } message: { _ in
            Text("Pridanie zlúči údaje s existujúcimi a nič nezmaže. Nahradenie najprv odstráni terajšie osobné údaje.")
        }
        .alert("Záloha",
               isPresented: Binding(get: { resultMessage != nil },
                                    set: { if !$0 { resultMessage = nil } })) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(resultMessage ?? "")
        }
    }

    // MARK: - User tags backup

    @ViewBuilder
    private var userTagsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Osobné údaje").font(.headline)

            Text(userTags.isEmpty
                 ? "Zatiaľ nemáte žiadne osobné údaje na zálohovanie."
                 : "Záloha obsahuje vaše osobné údaje — momentálne \(formattedTagCount(userTags.count)) a priradené piesne.")
                .font(.footnote).opacity(0.8)

            HStack(spacing: 12) {
                Button("Exportovať") { prepareExport() }
                    .buttonStyle(.borderedProminent)
                    .disabled(userTags.isEmpty)

                Button("Importovať") { isPickingImportFile = true }
                    .buttonStyle(.bordered)
            }
        }
    }

    private var importDialogTitle: String {
        guard let backup = pendingImport else { return "" }
        return "Importovať zálohu (\(formattedTagCount(backup.sanitizedTags.count)))?"
    }

    private func formattedTagCount(_ count: Int) -> String {
        switch count {
        case 1: return "1 tému"
        case 2...4: return "\(count) témy"
        default: return "\(count) tém"
        }
    }

    private func prepareExport() {
        do {
            exportDocument = ProfileBackupDocument(data: try ProfileBackup.exportData(from: modelContext))
        } catch {
            resultMessage = "Export zlyhal: \(error.localizedDescription)"
        }
    }

    private func handlePickedImportFile(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            // Stay silent only for an actual cancellation; surface file-provider
            // and access errors, which would otherwise look like a no-op.
            if (error as? CocoaError)?.code != .userCancelled {
                resultMessage = "Import zlyhal: \(error.localizedDescription)"
            }
        case .success(let url):
            // A slow provider read (e.g. iCloud download) can outlive a newer
            // selection — cancel the previous read and ignore superseded
            // completions, so an older file can't overwrite `pendingImport`.
            importReadTask?.cancel()
            importReadTask = Task {
                do {
                    let data = try await ProfileBackup.read(from: url)
                    guard !Task.isCancelled else { return }
                    pendingImport = try ProfileBackup.decode(data)
                } catch is CancellationError {
                    // superseded by a newer selection
                } catch let error as ProfileBackupError {
                    guard !Task.isCancelled else { return }
                    resultMessage = error.errorDescription
                } catch {
                    guard !Task.isCancelled else { return }
                    // Reading failed (access, download, provider) — distinct
                    // from "this isn't a backup file".
                    resultMessage = "Súbor sa nepodarilo prečítať: \(error.localizedDescription)"
                }
            }
        }
    }

    private func runImport(_ backup: ProfileBackup, mode: ProfileBackup.ImportMode) {
        do {
            let summary = try backup.apply(mode: mode, in: modelContext)
            resultMessage = "Importovaných: \(formattedTagCount(summary.importedTags))."
        } catch {
            resultMessage = "Import zlyhal: \(error.localizedDescription)"
        }
    }

    @ViewBuilder
    private var sheetMusicSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Noty").font(.headline)

            switch sheetStore.state {
            case .notDownloaded:
                Text("Noty k piesňam nie sú stiahnuté (približne 45 MB)")
                    .font(.footnote).opacity(0.8)
                    
                Button("Stiahnuť noty") { sheetStore.download() }
                    .buttonStyle(.borderedProminent)

            case .downloading(let progress):
                AnimatedEllipsisText("Sťahujem noty").font(.footnote)

                DownloadProgressBar(progress: progress)

                Button("Zrušiť", role: .cancel) { sheetStore.cancel() }

            case .downloaded:
                Label("Noty sú stiahnuté", systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.green)
                    
                Button("Odstrániť noty", role: .destructive) { isConfirmingDelete = true }

            case .failed(let message):
                Label("Sťahovanie zlyhalo", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    
                Text(message).font(.caption2).opacity(0.7)
                    
                Button("Skúsiť znova") { sheetStore.download() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .confirmationDialog("Odstrániť stiahnuté noty?",
                            isPresented: $isConfirmingDelete,
                            titleVisibility: .visible) {
            Button("Odstrániť", role: .destructive) { sheetStore.delete() }
            Button("Zrušiť", role: .cancel) { }
        }
    }
}

/// A label whose text is followed by 1–3 dots that cycle every half second,
/// e.g. "Sťahujem noty." → ".." → "..." → ".". Driven by `TimelineView`, so it
/// needs no timer or state and stops when the view leaves the screen.
private struct AnimatedEllipsisText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            // Tick count → 1, 2, or 3 dots. `.now` starts the schedule, so the
            // elapsed seconds since then give a monotonically increasing tick.
            let tick = Int(context.date.timeIntervalSinceReferenceDate / 0.5)
            let dots = String(repeating: ".", count: tick % 3 + 1)
            // A transparent three-dot copy fixes the layout width; the visible text
            // is drawn on top, anchored leading, so the label doesn't shift as the
            // dot count (and thus the string length) cycles each tick.
            Text(text + "...")
                .opacity(0)
                .overlay(alignment: .leading) {
                    Text(text + dots)
                        .contentTransition(.identity)
                }
        }
    }
}

/// Wraps the exported JSON for `fileExporter`.
struct ProfileBackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// A determinate progress bar whose fill width animates between values. The
/// built-in linear `ProgressView` doesn't reliably animate its fill via
/// `.animation(_:value:)`, so we draw two capsules and animate the width here.
private struct DownloadProgressBar: View {
    /// Download completion in 0...1.
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                Capsule()
                    .fill(.tint)
                    .frame(width: geo.size.width * min(max(progress, 0), 1))
                    .animation(.smooth, value: progress)
            }
        }
        .frame(height: 5)
    }
}
