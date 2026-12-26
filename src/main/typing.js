// Types into whichever program has the cursor: puts the words on the clipboard, presses Ctrl+V,
// then puts back whatever the person had copied.
import { setTimeout as wait } from "node:timers/promises";
import koffi from "koffi";

const user32 = koffi.load("user32.dll");
const kernel32 = koffi.load("kernel32.dll");

koffi.struct("KEYBDINPUT", { wVk: "uint16", wScan: "uint16", dwFlags: "uint32", time: "uint32", dwExtraInfo: "uintptr" });
koffi.struct("MOUSEINPUT", { dx: "int32", dy: "int32", mouseData: "uint32", dwFlags: "uint32", time: "uint32", dwExtraInfo: "uintptr" });
const INPUT = koffi.struct("INPUT", { type: "uint32", u: koffi.union({ ki: "KEYBDINPUT", mi: "MOUSEINPUT" }) });

const SendInput = user32.func("uint32 __stdcall SendInput(uint32 count, INPUT *inputs, int size)");
const GetAsyncKeyState = user32.func("int16 __stdcall GetAsyncKeyState(int key)");
const OpenClipboard = user32.func("bool __stdcall OpenClipboard(void *owner)");
const CloseClipboard = user32.func("bool __stdcall CloseClipboard()");
const EmptyClipboard = user32.func("bool __stdcall EmptyClipboard()");
const EnumClipboardFormats = user32.func("uint32 __stdcall EnumClipboardFormats(uint32 format)");
const GetClipboardData = user32.func("void *__stdcall GetClipboardData(uint32 format)");
const SetClipboardData = user32.func("void *__stdcall SetClipboardData(uint32 format, void *memory)");
const GetClipboardSequenceNumber = user32.func("uint32 __stdcall GetClipboardSequenceNumber()");
const RegisterClipboardFormat = user32.func("uint32 __stdcall RegisterClipboardFormatW(str16 name)");
const GlobalAlloc = kernel32.func("void *__stdcall GlobalAlloc(uint32 flags, size_t bytes)");
const GlobalLock = kernel32.func("void *__stdcall GlobalLock(void *memory)");
const GlobalUnlock = kernel32.func("bool __stdcall GlobalUnlock(void *memory)");
const GlobalSize = kernel32.func("size_t __stdcall GlobalSize(void *memory)");
const CopyMemory = kernel32.func("void __stdcall RtlMoveMemory(void *to, void *from, size_t bytes)");

const KEYBOARD = 1;
const KEY_UP = 2;
const CTRL = 0x11;
const V = 0x56;
const MODIFIERS = [0x10, CTRL, 0x12, 0x5b, 0x5c];
const MOVEABLE = 2;

const TEXT = 13;
const DIB = 8;
const DIB_V5 = 17;
const FILES = 15;
const SAVED_FORMATS = new Set([
  TEXT, DIB, DIB_V5, FILES,
  ...["HTML Format", "Rich Text Format", "PNG", "Csv", "Preferred DropEffect", "Chromium Web Custom MIME Data Format"].map((name) => RegisterClipboardFormat(name)),
]);
// Windows leaves anything marked with this out of its clipboard history and off other devices.
const KEEP_OUT_OF_HISTORY = RegisterClipboardFormat("ExcludeClipboardContentFromMonitorProcessing");

const TIME_TO_PASTE = 800;
const TIME_TO_LET_GO = 1500;

function press(...keys) {
  const inputs = keys.map(([wVk, dwFlags = 0]) => ({ type: KEYBOARD, u: { ki: { wVk, wScan: 0, dwFlags, time: 0, dwExtraInfo: 0 } } }));
  return SendInput(inputs.length, inputs, koffi.sizeof(INPUT)) === inputs.length;
}

const heldDown = () => MODIFIERS.filter((key) => GetAsyncKeyState(key) & 0x8000);

/** The shortcut that ended the dictation may still be held; Ctrl+V must not turn into Ctrl+Shift+V. */
async function untilKeysAreReleased() {
  for (let waited = 0; heldDown().length && waited < TIME_TO_LET_GO; waited += 15) await wait(15);
  const stuck = heldDown();
  if (stuck.length) press(...stuck.map((key) => [key, KEY_UP]));
}

async function withClipboard(owner, work) {
  for (let attempt = 0; !OpenClipboard(owner); attempt++) {
    if (attempt === 20) throw new Error("Another program is holding the clipboard.");
    await wait(25);
  }
  try {
    return work();
  } finally {
    CloseClipboard();
  }
}

function readClipboard() {
  const saved = new Map();
  for (let format = EnumClipboardFormats(0); format; format = EnumClipboardFormats(format)) {
    if (!SAVED_FORMATS.has(format)) continue;
    if ((format === DIB || format === DIB_V5) && (saved.has(DIB) || saved.has(DIB_V5))) continue;
    const memory = GetClipboardData(format);
    const from = memory && GlobalLock(memory);
    if (!from) continue;
    const bytes = Buffer.alloc(Number(GlobalSize(memory)));
    CopyMemory(bytes, from, bytes.length);
    GlobalUnlock(memory);
    saved.set(format, bytes);
  }
  return saved;
}

function writeClipboard(contents) {
  EmptyClipboard();
  for (const [format, bytes] of contents) {
    const memory = GlobalAlloc(MOVEABLE, bytes.length);
    CopyMemory(GlobalLock(memory), bytes, bytes.length);
    GlobalUnlock(memory);
    SetClipboardData(format, memory);
  }
}

const quietly = (contents) => new Map([...contents, [KEEP_OUT_OF_HISTORY, Buffer.alloc(4)]]);

let puttingBack = Promise.resolve();

/** `owner` is the handle of one of our own windows, as Electron gives it. Says whether Windows accepted the keys. */
export async function typeText(text, owner) {
  const window = koffi.decode(owner, "void *");
  await puttingBack;
  await untilKeysAreReleased();
  const before = await withClipboard(window, () => {
    const saved = readClipboard();
    writeClipboard(quietly([[TEXT, Buffer.from(`${text}\0`, "utf16le")]]));
    return saved;
  });
  const ours = GetClipboardSequenceNumber();
  const pressed = press([CTRL], [V], [V, KEY_UP], [CTRL, KEY_UP]);
  puttingBack = putBack(before, ours, window);
  return pressed;
}

/** Gives the other program time to read the clipboard first, and leaves it alone if something new was copied. */
async function putBack(before, ours, window) {
  await wait(TIME_TO_PASTE);
  if (GetClipboardSequenceNumber() !== ours) return;
  await withClipboard(window, () => writeClipboard(before.size ? quietly(before) : [])).catch(() => {});
}
