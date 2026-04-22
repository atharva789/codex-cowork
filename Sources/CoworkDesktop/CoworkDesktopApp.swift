import SwiftUI

@main
struct CoworkDesktopApp: App {
    @StateObject private var model = AppModel()
    private let preferencesTimestampStyle = Date.FormatStyle(date: .abbreviated, time: .shortened)

    var body: some Scene {
        WindowGroup("Codex Cowork") {
            ContentView(model: model)
                .frame(minWidth: 1320, minHeight: 860)
        }
        .defaultSize(width: 1520, height: 960)

        Settings {
            CustomizePageView(model: model, timestampStyle: preferencesTimestampStyle)
                .frame(minWidth: 1240, minHeight: 920)
                .background(Color.black.opacity(0.001))
                .preferredColorScheme(.dark)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Task") {
                    model.beginNewTask()
                }
                .keyboardShortcut("N", modifiers: [.command])
            }

            CommandGroup(after: .newItem) {
                Button("Search") {
                    model.searchPresented = true
                }
                .keyboardShortcut("K", modifiers: [.command])
            }

            CommandMenu("Workspace") {
                Button(model.composerUtilityExpanded ? "Hide Utilities" : "Show Utilities") {
                    model.toggleComposerUtilityPanel()
                }
                .keyboardShortcut("U", modifiers: [.command])
            }

            CommandMenu("Interface") {
                Button("Zoom In") {
                    model.zoomIn()
                }
                .keyboardShortcut("=", modifiers: [.command])

                Button("Zoom Out") {
                    model.zoomOut()
                }
                .keyboardShortcut("-", modifiers: [.command])

                Button("Actual Size") {
                    model.resetZoom()
                }
                .keyboardShortcut("0", modifiers: [.command])
            }
        }
    }
}
