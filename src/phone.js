// What the iPhone app shares with the Windows one: everything that happens to the words once they are recognised.
// It is bundled into ios/App/Resources/core.js and run by JavaScriptCore, so both apps clean up and mark speech alike.
import { analyse, write } from "./speech/disfluency.js";
import { findHeld } from "./speech/held.js";
import { findPauses, findSpeech } from "./speech/listening.js";
import { mark } from "./speech/marks.js";
import { findRepeated } from "./speech/repeated.js";
import { picture } from "./speech/spectrum.js";

export { summarise } from "./speech/summary.js";

/** The sentence to type. */
export function clean(words, { takeOutRepeats, takeOutFillers }) {
  const heard = words.map((word) => word.text).join(" ");
  return takeOutRepeats ? write(analyse(heard, { fillers: takeOutFillers }).kept) : heard;
}

/** The same words with every repeat, held sound and silence marked. */
export function notice(words, samples) {
  const sound = picture(samples);
  return mark(words, { pauses: findPauses(findSpeech(samples)), held: findHeld(sound), repeated: findRepeated(sound, words) });
}
