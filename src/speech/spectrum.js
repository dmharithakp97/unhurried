import { loudness, SAMPLE_RATE } from "./listening.js";

const SIZE = 512;
const WINDOW = 400;
const HOP = 160;
const BANDS = 40;
const LOWEST = 80;
const HIGHEST = 7600;

const hann = Float32Array.from({ length: WINDOW }, (_, i) => 0.5 - 0.5 * Math.cos((2 * Math.PI * i) / (WINDOW - 1)));
const toMel = (hz) => 2595 * Math.log10(1 + hz / 700);
const toHz = (mel) => 700 * (10 ** (mel / 2595) - 1);

const filters = (() => {
  const edges = Array.from({ length: BANDS + 2 }, (_, i) => {
    const mel = toMel(LOWEST) + (i * (toMel(HIGHEST) - toMel(LOWEST))) / (BANDS + 1);
    return (toHz(mel) * SIZE) / SAMPLE_RATE;
  });
  return Array.from({ length: BANDS }, (_, b) => {
    const [low, middle, high] = edges.slice(b, b + 3);
    const weights = [];
    for (let bin = Math.ceil(low); bin <= Math.floor(high); bin++) {
      weights.push([bin, bin <= middle ? (bin - low) / (middle - low) : (high - bin) / (high - middle)]);
    }
    return weights;
  });
})();

function transform(real, imaginary) {
  for (let i = 1, j = 0; i < SIZE; i++) {
    let bit = SIZE >> 1;
    for (; j & bit; bit >>= 1) j ^= bit;
    j ^= bit;
    if (i < j) [real[i], real[j]] = [real[j], real[i]];
  }
  for (let length = 2; length <= SIZE; length <<= 1) {
    const angle = (-2 * Math.PI) / length;
    for (let k = 0; k < length / 2; k++) {
      const cos = Math.cos(angle * k);
      const sin = Math.sin(angle * k);
      for (let i = k; i < SIZE; i += length) {
        const j = i + length / 2;
        const re = real[j] * cos - imaginary[j] * sin;
        const im = real[j] * sin + imaginary[j] * cos;
        real[j] = real[i] - re;
        imaginary[j] = imaginary[i] - im;
        real[i] += re;
        imaginary[i] += im;
      }
    }
  }
}

/** How loud the sound is, and its colour, every 10 ms. */
export const picture = (samples) => ({ levels: loudness(samples), frames: spectrum(samples) });

/** The colour of the sound every 10 ms: 40 bands in decibels. */
export function spectrum(samples) {
  const count = Math.max(0, Math.floor((samples.length - WINDOW) / HOP) + 1);
  const real = new Float64Array(SIZE);
  const imaginary = new Float64Array(SIZE);
  return Array.from({ length: count }, (_, f) => {
    real.fill(0);
    imaginary.fill(0);
    for (let i = 0; i < WINDOW; i++) real[i] = samples[f * HOP + i] * hann[i];
    transform(real, imaginary);
    return Float32Array.from(filters, (weights) => {
      let power = 1e-9;
      for (const [bin, weight] of weights) power += weight * (real[bin] ** 2 + imaginary[bin] ** 2);
      return 10 * Math.log10(power);
    });
  });
}
