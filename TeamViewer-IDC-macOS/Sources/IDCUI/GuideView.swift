import SwiftUI

struct GuideView: View {
    let recovery: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(recovery ? "Recovery Guide" : "TeamViewer ID Help",
                  systemImage: recovery ? "clock.arrow.circlepath" : "questionmark.circle")
                .font(.title2.bold())
            if recovery {
                Text("For backups created by the legacy Python tool. Keep another way to access this Mac before interrupting a remote session.")
                Text("After a successful exchange").font(.headline)
                Text("The recovery directory printed by the tool contains the original app. Quit TeamViewer and its services. Ask an administrator to set aside the edited app and any new settings before restoring the originals.")
                Text("Restore TeamViewer.app to /Applications, User files to the original user’s ~/Library/Preferences, and System files to /Library/Preferences. Preserve permissions and ownership. Restart and run the check again.")
                Text("After a failed exchange").font(.headline)
                Text("The original app stays installed. The recovery folder may contain the prepared copy. Leave that copy in place and follow the tool’s recovery messages for any settings it could not restore.")
            } else {
                Text("Find your ID").font(.headline)
                Text("Open TeamViewer Remote and find your ID on the main screen. This utility does not read, collect or change your ID or password.")
                Link("Open TeamViewer Remote FAQ ↗",
                     destination: URL(string: "https://www.teamviewer.com/en/global/support/knowledge-base/teamviewer-remote/get-started/teamviewer-remote-faq/")!)
                Text("Unexpected commercial-use warning").font(.headline)
                Text("If personal use was flagged by mistake, you can request a review of your existing ID. Opening the link sends no report data.")
                Link("View TeamViewer’s review process ↗",
                     destination: URL(string: "https://www.teamviewer.com/en/global/support/knowledge-base/teamviewer-classic/licensing/personal-use/commercial-use-suspected/")!)
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 500)
        .onExitCommand { dismiss() }
    }
}
