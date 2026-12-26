# Unhurried

Free dictation for Windows that waits for you. Press a shortcut in any program, talk, press it again, and the sentence you meant is typed at the cursor. It understands English, Sinhala and the two mixed together, and it is made for people who stutter:

- **A pause never ends it.** It stops only when you press the shortcut again. Long silences are cut out before recognition, so a block doesn't make you wait longer either.
- **Repeats aren't typed.** "I was a co co covert stutterer" becomes "I was a covert stutterer". Deliberate ones such as "a very very good idea" and "ටික ටික" stay.
- **It works out the language by itself**, sentence by sentence, once *Understand Sinhala too* is on in Settings.
- **It shows you how you said it**, if you want to look: repeats, held sounds and silences are marked under each dictation, and added up under *Your speech*.
- **Nothing leaves the PC.** There is no account, the sound is never saved, and the app blocks its own windows from the network.

## Run it

Needs Windows 10 or 11 and [Node.js](https://nodejs.org) 22 or newer.

```
npm install
npm run setup    # once: downloads the speech models, 1.2 GB
npm start
```

If PowerShell says that running scripts is disabled, write `npm.cmd` instead of `npm`.

`Ctrl+Shift+Space` starts and finishes a dictation. `Esc` stops one without typing it; the words are still kept in the window. Closing the window leaves the app running by the clock.

## Make the installer

```
npm run installer
```

This writes `dist/Unhurried-Setup-<version>.exe`, with the models inside. It installs for one person, without an administrator password. It isn't signed, so Windows warns people who download it until it is signed with a code-signing certificate.

## How it works

| Part | Where |
| --- | --- |
| Shortcut, windows, history | `src/main/main.js`, `src/main/store.js` |
| Typing into other programs: clipboard, Ctrl+V, then the clipboard is put back | `src/main/typing.js` |
| Microphone and the small bar shown while you talk | `src/ui/microphone.js`, `src/ui/pill.js` |
| Following a dictation, and choosing the language of each part | `src/engine/dictation.js` |
| English recognition | `src/engine/recogniser.js` |
| Sinhala recognition, and which Sinhala words are likely together | `src/engine/sinhala.js`, `src/engine/words-likely.js` |
| Leaving out repeats | `src/speech/disfluency.js` |
| Finding silences, held sounds and repeated first sounds in the sound itself | `src/speech/listening.js`, `src/speech/held.js`, `src/speech/repeated.js` |

English is always tried first. Its model writes something for any language, but is much less sure of itself when it isn't English, so the parts it was unsure of are given to the Sinhala model.

## On an iPhone

The `ios` folder has the same app for iPhones with iOS 26 or newer: English, Sinhala and both mixed, with repeats left out, and nothing sent anywhere. It has a keyboard that writes down what you say in any app.

| Part | Where |
| --- | --- |
| Following a dictation from the first sound to the text, and staying awake for the keyboard | `ios/App/Center.swift` |
| Recognition: Parakeet through sherpa-onnx, and sinhala-stt through ONNX Runtime | `ios/App/Speech/Recognisers.swift`, `ios/App/Speech/OrtBridge.c` |
| Choosing the language, silences, and the Sinhala words (the Windows rules in Swift) | `ios/App/Speech` |
| Clean-up and marks: the Windows code itself, run by JavaScriptCore | `src/phone.js`, `ios/App/Speech/Core.swift` |
| Downloading the models, 1.26 GB, once | `ios/App/SpeechModels.swift` |
| The keyboard | `ios/Keyboard` |
| What the app and the keyboard tell each other | `ios/Shared/Channel.swift` |

iOS doesn't give keyboards the microphone, or enough memory for the models. So the keyboard records through a web view, which may use the microphone, and the app turns the sound into words. If the keyboard can't record, it opens the app, and that listens instead. For that the app stays awake behind the others, playing silence. If iOS has closed it, the recording waits, and the keyboard opens the app to have it written down.

GitHub builds it on a Mac. Each of these branches starts something when it is pushed to:

| Branch | What happens | Where the result is |
| --- | --- | --- |
| `iphone` | Builds `Unhurried.ipa` for a real iPhone | `report-app` |
| `iphone-look` | Uses the app and its keyboard in the simulator with plain commands (`ios/UITests/look.sh`) | notes and pictures in `report-look-…` |
| `iphone-try` | A longer walk through every screen with Apple's test tool, which sometimes hangs | notes and pictures in `report-try-…` |

The speech rules are also tested on Linux, with `swift test --package-path ios`.

The file isn't signed. [Sideloadly](https://sideloadly.io) signs it with your own Apple ID and installs it from Windows. With a free Apple ID that lasts seven days at a time.

## How well it does

**Sinhala.** On 40 sentences read aloud (OpenSLR 52, CC BY-SA 4.0) it got 3.9% of the letters wrong and 25.6% of the words, many of them spelling differences. The model may have been taught with some of them. On its own author's harder tests it gets 4.3% of letters wrong in bank calls, 8.6% in mixed Sinhala and English, and 11.4% in noisy YouTube clips. A second of speech takes about half a second to write on a quiet Core i5-10310U laptop, and about a second on a busy one. With both languages on, the app uses about 2 GB of memory.

**Telling the languages apart.** 40 Sinhala and 36 English recordings were told apart without a mistake.

**Noticing stutters.** There are no licensed recordings of real stutters behind these figures yet. Repeated first sounds were added to LibriSpeech (audiobooks, CC BY 4.0), and the limits were chosen on half of the speakers. On the 17 other speakers:

- The app noticed 55 of 69 added repeats. From the written words alone it was 33.
- It wrongly marked a repeat 3 times in 7.5 minutes of ordinary speech.
- Sounds held for an extra 0.6 seconds or more were noticed 99% of the time, with no wrong marks. At an extra 0.4 seconds it was 68%.

Real stutters vary far more than added ones, so expect it to notice fewer of them.

**Typing the right English words.** These figures are from 180 recordings of people who stutter reading a sentence aloud, whose licence isn't known. The clean-up was adjusted on one half, and these are the results on the other 90. A wrong word is one missing, added or changed.

| Model | Wrong words before clean-up | After | Sentences exactly right | An 8-second dictation takes | Memory |
| --- | --- | --- | --- | --- | --- |
| Careful | 53.0% | 12.6% | 35 of 90 | about 3 s | 1.2 GB |
| Quick | 15.8% | 14.7% | 28 of 90 | about 2 s | 0.5 GB |

## Licences

**This app has to stay free.** The Sinhala model is licensed for non-commercial use only, so it would have to come out, or be licensed by its author, before the app could be sold. The credits every part requires are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) and must ship with the app.
