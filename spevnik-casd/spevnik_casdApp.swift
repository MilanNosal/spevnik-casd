import SwiftUI
import SwiftData
import os

private let logger = Logger(subsystem: Bundle.main.identifier, category: "SongBook")

@main
struct spevnik_casdApp: App {
    
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Song.self,
            UserTag.self,
            BuiltInTag.self,
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()
    
    /// Data version of the songbook archive last seeded into the store. The
    /// default 0 never matches a real archive version (they start at 1), so a
    /// fresh install — and every install predating data versioning — seeds.
    @AppStorage("org.valesoft.casd.seededDataVersion") private var seededDataVersion: Int = 0

    @State private var loadFailed = false
    @State private var sheetStore = SheetStore()
    @State private var referencesStore = ReferencesStore()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                MainView()
            }
            .environment(sheetStore)
            .environment(referencesStore)
            .task {
                await updateSongBookIfNewUpdate()
            }
            .alert("Nepodarilo sa načítať spevník", isPresented: $loadFailed) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Prosím, skúste aplikáciu reštartovať. Ak problém pretrváva, kontaktujte nás na milan.nosal@gmail.com.")
            }
        }
        .modelContainer(sharedModelContainer)
    }

    @MainActor
    private func updateSongBookIfNewUpdate() async {
        guard seededDataVersion != songBookDataVersion else {
            return
        }
        do {
            try await SongBookSeeder.seed(into: sharedModelContainer.mainContext)
            seededDataVersion = songBookDataVersion
            referencesStore.noteStoreChanged()
            // Drop the pre-data-versioning marker ("build number last seeded");
            // nothing consults it anymore.
            UserDefaults.standard.removeObject(forKey: "org.valesoft.songbook.version")
        } catch {
            logger.error("Seeding songbooks failed: \(error, privacy: .public)")
            // Keep the failure atomic: drop the partially seeded books instead
            // of letting a later autosave persist them alongside the alert.
            sharedModelContainer.mainContext.rollback()
            loadFailed = true
        }
    }
}
