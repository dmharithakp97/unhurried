import SwiftUI

/// Shown until the speech models are on the phone.
struct WelcomeView: View {
    @Environment(Center.self) private var center

    private var size: String { SpeechModels.totalBytes.formatted(.byteCount(style: .file)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            ZStack {
                Fermata().stroke(.primary, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                Circle().fill(Color.amber).frame(width: 22, height: 22).offset(y: 16)
            }
            .frame(width: 130, height: 100)
            Text("Take as long as you need.").font(.system(.largeTitle, design: .serif))
            Text("Tap once, talk in English, Sinhala or both, and tap again when you've finished. Pauses and blocks never end it, and repeated sounds aren't written.")
                .foregroundStyle(.secondary)
            Spacer()
            if center.models.isDownloading {
                ProgressView(value: center.models.progress) { Text("Getting the speech models") } currentValueLabel: {
                    Text("\(center.models.received.formatted(.byteCount(style: .file))) of \(size)").monospacedDigit()
                }
                Text("Keep the app open. This happens once.").font(.footnote).foregroundStyle(.secondary)
            } else {
                if let problem = center.models.problem { Text(problem).foregroundStyle(Color.amber) }
                Button { Task { await center.models.download() } } label: {
                    Text(center.models.problem == nil ? "Download the speech models" : "Carry on").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Text("\(size), so Wi-Fi is best. After that, everything runs on this iPhone.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: center.models.isDownloading) { UIApplication.shared.isIdleTimerDisabled = center.models.isDownloading }
    }
}
