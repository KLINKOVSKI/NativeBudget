import SwiftUI
import SwiftData
import UniformTypeIdentifiers

private struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]
    let bytes: Data

    init(bytes: Data) { self.bytes = bytes }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.bytes = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

struct BackupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Binding var startDay: Int
    @Binding var themeName: String
    @Binding var preferencesData: Data
    @State private var importing = false
    @State private var exporting = false
    @State private var reviewing = false
    @State private var candidate: FinanceBackup?
    @State private var document: ExportDocument?
    @State private var exportType = UTType.json
    @State private var report: String?

    var body: some View {
        NavigationStack {
            BudgetForm {
                Button { prepareExport(.json) } label: {
                    BudgetLinkLabel(title: "Export Finance JSON backup", icon: "square.and.arrow.up")
                }
                Button { prepareExport(.commaSeparatedText) } label: {
                    BudgetLinkLabel(title: "Export transaction CSV", icon: "tablecells")
                }
                Button { importing = true } label: {
                    BudgetLinkLabel(title: "Import Finance JSON backup", icon: "square.and.arrow.down")
                }
            }
            .navigationTitle("Backups & export")
            .toolbar { ToolbarItem(placement: .confirmationAction) { BudgetTool("Done", "checkmark") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    candidate = try FinanceBackup(data: Data(contentsOf: url))
                    reviewing = true
                } catch { report = error.localizedDescription }
            }
            .fileExporter(isPresented: $exporting, document: document, contentType: exportType,
                          defaultFilename: exportType == .json ? "FinanceBackup" : "FinanceTransactions") { result in
                document = nil
                if case .failure(let error) = result { report = error.localizedDescription }
            }
            .confirmationDialog("Import Finance backup?", isPresented: $reviewing, titleVisibility: .visible) {
                Button("Merge ledger and load settings", action: restore)
                Button("Cancel", role: .cancel) { candidate = nil }
            } message: {
                Text("Existing native transactions and edits are kept. The imported backup becomes the basis for the next Finance JSON export.")
            }
            .alert("Backups & export", isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) {
                Button("OK", role: .cancel) { report = nil }
            } message: { Text(report ?? "") }
        }
    }

    private func restore() {
        guard let candidate else { return }
        defer { self.candidate = nil }
        do {
            let restored = try BudgetStore.restoreBackup(candidate, into: context)
            preferencesData = try JSONEncoder().encode(restored.workspacePreferences())
            startDay = restored.periodStart
            let theme = restored.theme.capitalized
            themeName = ["Cream", "Forest", "Ocean", "Lavender", "Rose", "Dark"].contains(theme) ? theme : "Cream"
            report = "Finance backup imported."
        } catch { report = error.localizedDescription }
    }

    private func prepareExport(_ type: UTType) {
        do {
            let records = try context.fetch(FetchDescriptor<StoredEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)]))
            let entries = records.map(\.value)
            let bytes: Data
            if type == .json {
                let ids = Set(try context.fetch(FetchDescriptor<IgnoredCSVEntry>()).map(\.id))
                let original = try BudgetStore.currentBackup(context)
                var backup = try original.exporting(entries: entries, exclusions: ids, startDay: startDay, theme: themeName.lowercased())
                let workspace = try? JSONDecoder().decode(WorkspacePreferences.self, from: preferencesData)
                if let workspace { backup.exportWorkspace(workspace) }
                let schedules = try context.fetch(FetchDescriptor<RecurringRule>())
                backup.exportSchedules(schedules.map { rule in
                    BackupSchedule(id: rule.financeID ?? rule.id.uuidString, name: rule.name, cents: rule.cents,
                                   category: rule.category, kind: EntryKind(rawValue: rule.kindRaw) ?? .expense,
                                   day: rule.day, pattern: rule.pattern)
                }, salaryDay: workspace?.salaryDay)
                bytes = try backup.encoded()
            } else {
                bytes = try BudgetStore.currentBackup(context).ledgerCSV(entries)
            }
            exportType = type
            document = ExportDocument(bytes: bytes)
            exporting = true
        } catch { report = error.localizedDescription }
    }
}
