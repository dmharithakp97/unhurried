import SwiftUI

/// Shown until the speech models are on the phone. While they come in, the mark's curve is the progress.
struct WelcomeView: View {
    @Environment(Center.self) private var center

    private var size: String { SpeechModels.totalBytes.formatted(.byteCount(style: .file)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            FermataMark(width: 150, drawn: center.models.isDownloading ? center.models.progress : 1)
                .animation(.easeOut(duration: 0.4), value: center.models.progress)
                .animation(.easeInOut(duration: 0.6), value: center.models.isDownloading)
            Text("Take as long as you need.").font(.system(.largeTitle, design: .serif))
            if center.models.isDownloading {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Getting the speech models, \(center.models.received.formatted(.byteCount(style: .file))) of \(size)").monospacedDigit()
                    Text("This happens once. You can leave the app meanwhile, or lock the phone.").foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } else {
                Text("Tap once, talk in English, Sinhala or both, and tap again when you've finished. Pauses and blocks never end it, and repeated sounds aren't written.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !center.models.isDownloading {
                if let problem = center.models.problem { Text(problem).foregroundStyle(Color.amber) }
                Button(center.models.problem == nil ? "Download the speech models" : "Carry on") { Task { await center.models.download() } }
                    .buttonStyle(PillStyle())
                Text("\(size), so Wi-Fi is best. After that, everything runs on this iPhone.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
