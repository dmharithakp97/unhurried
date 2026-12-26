const SAMPLE_RATE = 16000;

// Prepared once, when the app starts, so that opening the microphone later takes as little time as possible.
const context = new AudioContext({ sampleRate: SAMPLE_RATE });
const prepared = context.audioWorklet.addModule("microphone-worklet.js").then(() => context.suspend());
// Listing the microphones wakes up the part of the browser that talks to them, without switching one on.
navigator.mediaDevices.enumerateDevices();

/**
 * Opens the microphone and hands over its sound until `close` is called.
 * Noise suppression stays off: it mistakes a held "sss" or "fff" for noise and removes it.
 */
export async function openMicrophone(deviceId, onSound) {
  const constraints = { channelCount: 1, echoCancellation: false, noiseSuppression: false, autoGainControl: true };
  const chosen = deviceId && deviceId !== "default" ? { deviceId: { exact: deviceId } } : {};
  const asked = navigator.mediaDevices.getUserMedia({ audio: { ...constraints, ...chosen } }).catch((error) => {
    // The chosen microphone may be unplugged; any other is better than none.
    if (error.name === "OverconstrainedError") return navigator.mediaDevices.getUserMedia({ audio: constraints });
    throw error;
  });
  const [stream] = await Promise.all([asked, prepared.then(() => context.resume())]);

  const source = context.createMediaStreamSource(stream);
  const reader = new AudioWorkletNode(context, "microphone", { numberOfOutputs: 0 });
  const last = new Promise((resolve) => {
    reader.port.onmessage = ({ data }) => {
      onSound(data.samples ?? data.last);
      if (data.last) resolve();
    };
  });
  source.connect(reader);

  return async function close() {
    reader.port.postMessage("stop");
    await last;
    source.disconnect();
    for (const track of stream.getTracks()) track.stop();
    await context.suspend();
  };
}
