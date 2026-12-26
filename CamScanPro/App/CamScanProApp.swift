import SwiftData
import SwiftUI

@main
struct CamScanProApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [
            ScannedDocument.self,
            ScannedPage.self,
            SavedSignature.self
        ])
    }
}
