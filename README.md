# Unhurried

Dictation for Windows that waits for you. Press a shortcut in any program, talk, press it again, and the sentence you meant is typed at the cursor. It is made for people who stutter:

- **A pause never ends it.** It stops only when you press the shortcut again. Long silences are cut out before recognition, so a block doesn't make you wait longer either.
- **Repeats aren't typed.** "I was a co co covert stutterer" becomes "I was a covert stutterer". Deliberate ones such as "a very very good idea" and "five five five" stay.
- **It shows you how you said it**, if you want to look: repeats, held sounds and silences are marked under each dictation, and added up under *Your speech*.
- **Nothing leaves the PC.** There is no account, the sound is never saved, and the app blocks its own windows from the network.

## Run it

Needs Windows 10 or 11 and [Node.js](https://nodejs.org) 22 or newer.

```
npm install
npm run setup    # once: downloads the two speech models, 590 MB
npm start
```

If PowerShell says that running scripts is disabled, write `npm.cmd` instead of `npm`.

`Ctrl+Shift+Space` starts and finishes a dictation. `Esc` stops one without typing it; the words are still kept in the window. Closing the window leaves the app running by the clock.

## How it works

| Part | Where |
| --- | --- |
| Shortcut, windows, history | `src/main/main.js`, `src/main/store.js` |
| Typing into other programs: clipboard, Ctrl+V, then the clipboard is put back | `src/main/typing.js` |
| Microphone and the small bar shown while you talk | `src/ui/microphone.js`, `src/ui/pill.js` |
| Speech recognition, in its own process | `src/engine/` |
| Leaving out repeats | `src/speech/disfluency.js` |
| Finding silences, held sounds and repeated first sounds in the sound itself | `src/speech/listening.js`, `src/speech/held.js`, `src/speech/repeated.js` |

Recognition uses NVIDIA's Parakeet models (CC BY 4.0) through [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx), on the processor alone.

## How well it does

**Noticing stutters.** There are no licensed recordings of real stutters behind these figures yet. Repeated first sounds were added to LibriSpeech (audiobooks, CC BY 4.0), and the limits were chosen on half of the speakers. On the 17 other speakers:

- The app noticed 55 of 69 added repeats. From the written words alone it was 33.
- It wrongly marked a repeat 3 times in 7.5 minutes of ordinary speech.
- Sounds held for an extra 0.6 seconds or more were noticed 99% of the time, with no wrong marks. At an extra 0.4 seconds it was 68%.

Real stutters vary far more than added ones, so expect it to notice fewer of them.

**Typing the right words.** These are early figures from recordings that aren't licensed for commercial use, so don't quote them in marketing. The recordings have been deleted. They were 180 recordings of people who stutter reading a sentence aloud. The clean-up was adjusted on one half, and these are the results on the other 90. A wrong word is one missing, added or changed.

| Model | Wrong words before clean-up | After | Sentences exactly right | An 8-second dictation takes | Memory |
| --- | --- | --- | --- | --- | --- |
| Careful | 53.0% | 12.6% | 35 of 90 | about 3 s | 1.2 GB |
| Quick | 15.8% | 14.7% | 28 of 90 | about 2 s | 0.5 GB |

Times are from a laptop with a Core i5-10310U.

## Licences

The models and libraries allow commercial use. The credits they require are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) and must ship with the app.
