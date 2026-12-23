import SwiftUI

struct UpdateRow: View {
    let model: AppModel

    var body: some View {
        LabeledContent {
            if model.updateState.isBusy {
                ProgressView().controlSize(.small)
            } else if model.update != nil {
                Button("Update…") { model.installUpdate() }
                    .tint(nil)
                    .disabled(!model.canUpdate)
            } else {
                Button("Check Now") { model.checkForUpdate() }
                    .tint(nil)
            }
        } label: {
            Text("Serenity \(Updater.current)")
            Text(subtitle)
        }
    }

    private var subtitle: AttributedString {
        var link = AttributedString("Release Notes")
        link.link = Updater.releaseNotes(for: model.update?.version ?? Updater.current)
        return AttributedString(status + " · ") + link
    }

    private var status: String {
        switch model.updateState {
        case .checking: "Checking for updates…"
        case .installing: "Updating…"
        case .checkFailed: "Could not check for updates"
        case .installFailed: "Could not install the update"
        case .idle:
            if let update = model.update {
                model.canUpdate ? "\(update.version) is ready" : "\(update.version) is ready after your locked session"
            } else {
                model.hasCheckedForUpdate ? "Up to date" : "Not checked yet"
            }
        }
    }
}
