// Downloads the speech models into ./models. Safe to run again: it skips what is already there.
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { Readable, Transform } from "node:stream";
import { pipeline } from "node:stream/promises";
import { downloadFrom, FILES, MODELS, SINHALA, SINHALA_FILES } from "../src/engine/models.js";

const models = path.join(import.meta.dirname, "../models");
fs.mkdirSync(path.join(models, SINHALA), { recursive: true });

async function download(name, url, to) {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`${name} didn't download: ${response.status} ${response.statusText}`);
  const size = Number(response.headers.get("content-length"));
  console.log(`${name}: downloading ${Math.max(1, Math.round(size / 1e6))} MB`);
  let done = 0;
  let said = 0;
  const progress = new Transform({
    transform(chunk, _, next) {
      done += chunk.length;
      const percent = Math.floor((100 * done) / size);
      if (percent >= said + 10) console.log(`  ${(said = percent - (percent % 10))}%`);
      next(null, chunk);
    },
  });
  await pipeline(Readable.fromWeb(response.body), progress, fs.createWriteStream(`${to}.part`));
  fs.renameSync(`${to}.part`, to);
}

for (const { folder } of Object.values(MODELS)) {
  const isThere = () => Object.values(FILES).every((file) => fs.existsSync(path.join(models, folder, file)));
  if (isThere()) {
    console.log(`${folder}: already here`);
    continue;
  }
  const archive = path.join(models, `${folder}.tar.bz2`);
  await download(folder, downloadFrom(folder), archive);
  console.log("  unpacking");
  const tar = spawnSync(path.join(process.env.SystemRoot, "System32", "tar.exe"), ["-xjf", archive, "-C", models], { stdio: "inherit" });
  if (tar.status !== 0 || !isThere()) throw new Error(`${folder} did not unpack. Run this again to retry.`);
  fs.rmSync(archive);
}
for (const [file, url] of Object.entries(SINHALA_FILES)) {
  const to = path.join(models, SINHALA, file);
  if (fs.existsSync(to)) console.log(`${SINHALA}/${file}: already here`);
  else await download(`${SINHALA}/${file}`, url, to);
}
console.log("Ready. Start the app with: npm start");
