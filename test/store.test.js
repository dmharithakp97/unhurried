import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { Store } from "../src/main/store.js";

const folder = () => fs.mkdtempSync(path.join(os.tmpdir(), "unhurried-"));

test("settings and dictations are there the next time", () => {
  const at = folder();
  const store = new Store(at);
  store.change({ model: "quick", nonsense: true });
  store.add({ id: "1", text: "first" });
  store.add({ id: "2", text: "second" });
  store.update("1", { said: [{ text: "first" }] });

  const again = new Store(at);
  assert.equal(again.settings.model, "quick");
  assert.equal("nonsense" in again.settings, false);
  assert.deepEqual(again.history, [{ id: "2", text: "second" }, { id: "1", text: "first", said: [{ text: "first" }] }]);
});

test("one dictation can be deleted, or all of them", () => {
  const store = new Store(folder());
  for (const id of ["1", "2", "3"]) store.add({ id, text: id });
  store.remove("2");
  assert.deepEqual(store.history.map((e) => e.id), ["3", "1"]);
  store.remove();
  assert.deepEqual(store.history, []);
});

test("a damaged file is set aside, not lost", () => {
  const at = folder();
  fs.writeFileSync(path.join(at, "history.json"), "[{ not json");
  assert.deepEqual(new Store(at).history, []);
  assert.equal(fs.readFileSync(path.join(at, "history.json.damaged"), "utf8"), "[{ not json");
});
