// Makes the recordings that the walk-through dictates, out of public ones: Sinhala from OpenSLR 52 (CC BY-SA 4.0), by way of
// SinhalaASR-Bench, and the English test file that comes with the Parakeet model. usage, on a Mac: node recordings.mjs <folder>
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";

const folder = process.argv[2];
const SECOND = 32000;

/** 16-bit sound at 16 kHz from any sound file. */
async function sound(name, url) {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`${url} answered ${response.status}`);
  writeFileSync(`${folder}/${name}`, Buffer.from(await response.arrayBuffer()));
  execFileSync("afconvert", ["-f", "WAVE", "-d", "LEI16@16000", "-c", "1", `${folder}/${name}`, `${folder}/${name}.wav`]);
  const wav = readFileSync(`${folder}/${name}.wav`);
  return wav.subarray(wav.indexOf("data") + 8);
}

async function sinhala(row) {
  const address = `https://datasets-server.huggingface.co/rows?dataset=heymeowcat%2FSinhalaASR-Bench&config=default&split=read&offset=${row}&length=1`;
  for (let tries = 0; tries < 5; tries++) {
    const response = await fetch(address);
    if (response.ok) {
      const [{ row: found }] = (await response.json()).rows;
      console.log("Sinhala:", found.text);
      return sound(`sinhala-${row}.flac`, (found.audio[0] ?? found.audio).src);
    }
    await new Promise((resolve) => setTimeout(resolve, 3000));
  }
  throw new Error("The Sinhala recordings aren't there.");
}

function quiet(seconds) {
  const samples = Buffer.alloc(Math.round(seconds * 16000) * 2);
  for (let i = 0; i < samples.length; i += 2) samples.writeInt16LE(Math.round((Math.random() - 0.5) * 30), i);
  return samples;
}

/** The same speech with its first sound said three times. */
function stuttered(speech) {
  let start = 0;
  while (Math.abs(speech.readInt16LE(start)) < 1500) start += 2;
  start = Math.max(0, start - 0.02 * SECOND);
  const first = speech.subarray(start, start + 0.16 * SECOND);
  return Buffer.concat([first, quiet(0.12), first, quiet(0.12), speech.subarray(start)]);
}

const english = await sound("english.wav", "https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/main/test_wavs/0.wav");
const [film, last] = [await sinhala(5112), await sinhala(1864)];
writeFileSync(`${folder}/english.pcm`, Buffer.concat([quiet(0.3), stuttered(english), quiet(0.5)]));
writeFileSync(`${folder}/mixed.pcm`, Buffer.concat([quiet(0.4), film, quiet(1.8), stuttered(english), quiet(1.8), last, quiet(0.5)]));
