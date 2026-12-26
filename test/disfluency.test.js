import test from "node:test";
import assert from "node:assert/strict";
import { analyse, smooth } from "../src/speech/disfluency.js";

const becomes = (said, meant) => test(`${said}  →  ${meant}`, () => assert.equal(smooth(said), meant));
const stays = (said) => test(`keeps: ${said}`, () => assert.equal(smooth(said), said));

test.describe("repeated words", () => {
  becomes("I I I want to go home.", "I want to go home.");
  becomes("I, I, I want to go home.", "I want to go home.");
  becomes("I. I want to go home.", "I want to go home.");
  becomes("Can you send the the the file to to Paige?", "Can you send the file to Paige?");
  becomes("We went to the. The shop on the corner.", "We went to the shop on the corner.");
  becomes("I want it it to be ready.", "I want it to be ready.");
});

test.describe("repeated phrases", () => {
  becomes("I want to I want to go home.", "I want to go home.");
  becomes("I had the tape, the tape, the tape, the repeat.", "I had the tape, the repeat.");
  becomes("Could you could you could you call me later?", "Could you call me later?");
  becomes("You are, you are the best.", "You are the best.");
});

test.describe("repeated sounds", () => {
  becomes("I was a co co covert stutterer.", "I was a covert stutterer.");
  becomes("I would never introduce m m myself to people.", "I would never introduce myself to people.");
  becomes("Just kind of bur bureaucratic stuff.", "Just kind of bureaucratic stuff.");
  becomes("I like b-b-b-ball games.", "I like ball games.");
  becomes("W-W-What time is it?", "What time is it?");
  becomes("W what time is it?", "What time is it?");
  becomes("Please st- stop here.", "Please stop here.");
  becomes("I-I-I think so.", "I think so.");
  becomes("My name is D David.", "My name is David.");
  becomes("The th- the b- ball is red.", "The ball is red.");
  becomes("It was n n n known as the fence.", "It was known as the fence.");
  becomes("Only w one way.", "Only one way.");
  becomes("Br b r bravo, Charlie.", "Bravo, Charlie.");
  becomes("Buh buh buh ball games.", "Ball games.");
  becomes("Wha why not?", "Why not?");
  becomes("The v-v-v-this one.", "The this one.");
  becomes("I have a k k k cat.", "I have a cat.");
  becomes("Then e irritated.", "Then irritated.");
  becomes("Call me on the f f phone.", "Call me on the phone.");
  becomes("Go up the st st stairs and dr dr drink.", "Go up the stairs and drink.");
  becomes("It was the d the driver.", "It was the driver.");
  becomes("I want to go to the sh- the sh- the shop.", "I want to go to the shop.");
});

test.describe("fillers", () => {
  becomes("Um, I think we should go.", "I think we should go.");
  becomes("I want, um, to go home.", "I want to go home.");
  becomes("I think so, uh.", "I think so.");
  becomes("I uh I uh I need help.", "I need help.");
  test("can be kept", () => assert.equal(smooth("Um, I I think so.", { fillers: false }), "Um, I think so."));
});

test.describe("deliberate repeats", () => {
  stays("That was a very very good idea.");
  stays("No, no, that is not what I meant.");
  stays("Thank you, thank you for everything.");
  stays("My number is five five five two two one.");
  stays("Call 555 555 0199.");
  stays("Say bye bye to grandma.");
  stays("It went on and on and on.");
});

test.describe("ordinary sentences", () => {
  stays("I gave it to you. You should read it.");
  stays("If you want it, it is on the desk.");
  stays("Wherever you are, you are loved.");
  stays("That is what I said. I said it twice.");
  stays("Please re-read the co-ordinates.");
  stays("Vitamin C can help.");
  stays("We chose plan B because it was cheaper.");
  stays("We went to the shop because he helped.");
  stays("It costs ten pounds per person.");
  stays("Uh-huh, that works.");
  stays("Meet me in the ER at noon.");
  stays("Solve for x squared.");
  stays("We need a plan B, a plan based on facts.");
  stays("Dr. Drew walks to St. Stephen's Green.");
  stays("Pi plus one is about four.");
  stays("Send the git guide to Jo Jones.");
  stays("I wore a t shirt and made a u turn.");
  stays("Wear an x-ray badge and e-mail me.");
  stays("The theory is that we were there.");
  stays("Go to Tokyo so someone can see it.");
});

test.describe("Sinhala, and Sinhala mixed with English", () => {
  becomes("මම මම ගෙදර යනවා.", "මම ගෙදර යනවා.");
  becomes("මට මට ඒ meeting meeting එකට යන්න ඕන.", "මට ඒ meeting එකට යන්න ඕන.");
  becomes("හෙට හෙට හෙට එනවා.", "හෙට එනවා.");
  becomes("හෙට එනවා Well, well, well, I don't know.", "හෙට එනවා Well, I don't know.");
  becomes("මම um p p project එක ඉවර කළා.", "මම project එක ඉවර කළා.");
  stays("ටික ටික ඉගෙන ගන්නවා.");
  stays("මේ මේක මගේ පොත.");
  stays("මා මේ ගැන කතා කරනවා.");
});

test("says what it noticed", () => {
  const { noticed } = analyse("Um, I I I like b-b-ball and I want to I want to play");
  assert.deepEqual(noticed.map((n) => [n.type, n.word]), [
    ["sound", "ball"], ["filler", "um"], ["phrase", "i want to"], ["word", "i"],
  ]);
  assert.equal(noticed.at(-1).times, 3);
});

test("nothing said, nothing typed", () => {
  assert.equal(smooth(""), "");
  assert.equal(smooth("Um, uh."), "");
});
