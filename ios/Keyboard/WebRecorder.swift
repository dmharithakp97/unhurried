import UIKit
import WebKit

/// Records from inside the keyboard. iOS refuses a keyboard the microphone but lets a web page have it, so a web view too
/// small to see records and hands over the sound. The idea is Raycast's, and this follows Stephan Cilliers' example of it
/// (github.com/stephancill/ios-keyboard-dictation, MIT, in licences/ios-keyboard-dictation.txt).
@MainActor
final class WebRecorder: NSObject, WKUIDelegate, WKNavigationDelegate {
    /// 16 kHz sound as 16-bit numbers, and how loud it is from 0 to 1.
    var heard: (Data, Double) -> Void = { _, _ in }
    /// It ended by itself, after hearing something or nothing at all.
    var stopped: (_ heardSomething: Bool) -> Void = { _ in }
    private(set) var isRecording = false

    private static let patience = 4.0
    private var web: WKWebView?
    private var isReady = false
    private var heardSomething = false
    private var beats: Task<Void, Never>?
    private var waiting: Task<Void, Never>?
#if targetEnvironment(simulator)
    private var playing: Task<Void, Never>?
#endif

    /// WebKit only records for a web view that is on the screen.
    func attach(to view: UIView) {
        guard web == nil else { return }
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(Ear(self), name: "recorder")
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
        web.uiDelegate = self
        web.navigationDelegate = self
        web.alpha = 0.01
        web.isUserInteractionEnabled = false
        web.accessibilityElementsHidden = true
        view.insertSubview(web, at: 0)
        self.web = web
        load()
    }

    private func load() {
        isReady = false
        // Only a page that came over https gets the microphone. This address is never visited.
        web?.loadHTMLString(Self.page, baseURL: URL(string: "https://unhurried.invalid/"))
    }

    func start() {
        guard !isRecording else { return }
        isRecording = true
        heardSomething = false
#if targetEnvironment(simulator)
        if let recording = Recording.forKeyboard {
            playing = Recording.play(recording) { data in Task { @MainActor [weak self] in self?.heard(data, 0.1) } }
            return
        }
#endif
        if isReady { begin() }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.patience))
            guard let self, !Task.isCancelled, self.isRecording, !self.heardSomething else { return }
            self.stop()
            self.stopped(false)
        }
    }

    func stop() {
        guard isRecording else { return }
        end()
        run("shut()")
    }

    private func begin() {
        run("begin()")
        beats = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.run("beat = performance.now()")
            }
        }
    }

    private func end() {
        isRecording = false
        beats?.cancel()
        waiting?.cancel()
#if targetEnvironment(simulator)
        playing?.cancel()
#endif
    }

    private func run(_ script: String) { web?.evaluateJavaScript(script + "; 0", completionHandler: nil) }

    fileprivate func received(_ message: [String: Any]) {
        switch message["kind"] as? String {
        case "ready":
            isReady = true
            if isRecording { begin() }
        case "sound":
            guard isRecording, let text = message["data"] as? String, let data = Data(base64Encoded: text) else { return }
            let loudness = message["loudness"] as? Double ?? 0
            if loudness > 0 { heardSomething = true }
            heard(data, loudness)
        case "stopped":
            guard isRecording else { return }
            end()
            stopped(heardSomething)
        default: break
        }
    }

    func webView(_: WKWebView, requestMediaCapturePermissionFor _: WKSecurityOrigin, initiatedByFrame _: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        decisionHandler(type == .microphone ? .grant : .deny)
    }

    func webViewWebContentProcessDidTerminate(_: WKWebView) {
        let wasRecording = isRecording
        end()
        load()
        if wasRecording { stopped(heardSomething) }
    }

    /// The page stops by itself if nobody has spoken to it for three seconds, so it can't go on recording when the keyboard
    /// is gone.
    private static let page = """
    <script>
    const RATE = 16000;
    const say = (message) => webkit.messageHandlers.recorder.postMessage(message);
    const packed = (samples) => btoa(String.fromCharCode(...new Uint8Array(samples.buffer, samples.byteOffset, samples.byteLength)));
    let beat = 0;
    let shut = () => {};

    async function begin(cleaned = false) {
      let open = true, stream, context, source, reader, watch;
      beat = performance.now();
      shut = () => {
        if (!open) return;
        open = false;
        clearInterval(watch);
        if (reader) reader.onaudioprocess = null;
        source?.disconnect();
        stream?.getTracks().forEach((track) => track.stop());
        context?.close().catch(() => {});
        try { navigator.audioSession.type = "auto"; } catch {}
      };
      const end = (why) => { if (open) { shut(); say({ kind: "stopped", why }); } };
      try {
        try { navigator.audioSession.type = "play-and-record"; } catch {}
        // Noise suppression mistakes a held "sss" or "fff" for noise and removes it, so it is only used if there is no other way.
        stream = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1, echoCancellation: cleaned, noiseSuppression: cleaned, autoGainControl: true } });
        if (!open) return stream.getTracks().forEach((track) => track.stop());
        stream.getAudioTracks()[0].onended = () => end("the microphone went away");
        context = new AudioContext({ sampleRate: RATE });
        await context.resume();
        if (!open) return;
        context.onstatechange = () => { if (context.state !== "running") end(context.state); };
        source = context.createMediaStreamSource(stream);
        reader = context.createScriptProcessor(1024, 1, 1);
        const step = context.sampleRate / RATE;
        let nothing = 0, place = 0, sum = 0, count = 0;
        reader.onaudioprocess = ({ inputBuffer }) => {
          const sound = inputBuffer.getChannelData(0);
          const samples = new Int16Array(Math.ceil(sound.length / step) + 1);
          let n = 0, energy = 0;
          for (const level of sound) {
            energy += level * level;
            sum += level;
            count++;
            place++;
            if (place < step) continue;
            place -= step;
            samples[n++] = Math.max(-1, Math.min(1, sum / count)) * 32767;
            sum = count = 0;
          }
          if (energy) nothing = -Infinity;
          else if (!cleaned && ++nothing === 12) { shut(); return begin(true); }
          say({ kind: "sound", data: packed(samples.subarray(0, n)), loudness: Math.sqrt(energy / sound.length) });
        };
        source.connect(reader);
        // Safari only runs the reader if it leads to the speaker. It sends silence there.
        reader.connect(context.destination);
        watch = setInterval(() => { if (performance.now() - beat > 3000) end("nobody is there"); }, 500);
      } catch (error) {
        end(String(error));
      }
    }
    say({ kind: "ready" });
    </script>
    """
}

/// WebKit holds on to whoever it sends messages to, so it gets this instead of the recorder.
private final class Ear: NSObject, WKScriptMessageHandler {
    private weak var recorder: WebRecorder?

    init(_ recorder: WebRecorder) { self.recorder = recorder }

    func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { recorder?.received(body) }
    }
}
