// Downloads the speech models into ./models. Safe to run again: it skips what is already there.
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { Readable, Transform } from "node:stream";
import { pipeline } from "node:stream/promises";
import { downloadFrom, FILES, MODELS } from "../src/engine/models.js";

const models = path.join(import.meta.dirname, "../models");
fs.mkdirSync(models, { recursive: true });

for (const { folder, megabytes } of Object.values(MODELS)) {
  const isThere = () => Object.values(FILES).every((file) => fs.existsSync(path.join(models, folder, file)));
  if (isThere()) {
    console.log(`${folder}: already here`);
    continue;
  }
  const archive = path.join(models, `${folder}.tar.bz2`);
  console.log(`${folder}: downloading ${megabytes} MB`);
  const response = await fetch(downloadFrom(folder));
  if (!response.ok) throw new Error(`The download failed: ${response.status} ${response.statusText}`);

  let done = 0;
  let said = 0;
  const progress = new Transform({
    transform(chunk, _, next) {
      done += chunk.length;
      const percent = Math.floor(done / megabytes / 1e4);
      if (percent >= said + 10) console.log(`  ${(said = percent - (percent % 10))}%`);
      next(null, chunk);
    },
  });
  await pipeline(Readable.fromWeb(response.body), progress, fs.createWriteStream(archive));

  console.log("  unpacking");
  const tar = spawnSync(path.join(process.env.SystemRoot, "System32", "tar.exe"), ["-xjf", archive, "-C", models], { stdio: "inherit" });
  if (tar.status !== 0 || !isThere()) throw new Error(`${folder} did not unpack. Run this again to retry.`);
  fs.rmSync(archive);
}
console.log("Ready. Start the app with: npm start");
