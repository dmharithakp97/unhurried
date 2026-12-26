#!/bin/bash
# Uses the app and its keyboard in the simulator with plain commands, and leaves notes and pictures of what happens. Unlike the
# walk-through it doesn't need Apple's test tool, which sometimes hangs.
# usage: look.sh <simulator> <Unhurried.app> <folder with the recordings, for the report too>
phone=$1 app=$2 here=$(cd "$(dirname "$0")/.." && pwd)
id=com.unhurried.phone
cd "$3" || exit 1

say() { echo "$(date +%H:%M:%S) $*" | tee -a notes.log; }
picture() { xcrun simctl io "$phone" screenshot "$1.png" > /dev/null 2>&1 || say "no picture $1"; }
signal() { xcrun simctl spawn "$phone" notifyutil -p "com.unhurried.$1"; }
seconds() { echo $(($(stat -f %z "$1") / 32000)); }
launch() { xcrun simctl terminate "$phone" $id 2> /dev/null; xcrun simctl launch "$phone" $id > /dev/null || say "the app doesn't open"; }
state() { ps -o state=,%cpu=,rss= -p "$(pgrep -x Unhurried | head -1)" 2> /dev/null | awk '{printf "%s, %s%% of a core, %d MB", $1, $2, $3 / 1024}' || true; }
started() { perl -e 'alarm shift; exec @ARGV' 600 xcrun simctl bootstatus "$phone" -b > /dev/null; }

# Writes a recording into the folder that the app shares with its keyboard, as slowly as somebody talks.
speak() {
  python3 - "$1" "$group/sound.pcm" << 'END'
import sys, time
sound, out, start = open(sys.argv[1], "rb").read(), open(sys.argv[2], "ab", buffering=0), time.time()
for i in range(0, len(sound), 3200):
    out.write(sound[i:i + 3200])
    time.sleep(max(0, start + (i / 3200 + 1) * 0.1 - time.time()))
END
}

# The text that the app has ready for the keyboard, once there is one, and how long it took.
answer() {
  python3 - "$group/status.json" "$1" << 'END'
import json, sys, time
start = time.time()
while time.time() - start < float(sys.argv[2]):
    try:
        note = json.load(open(sys.argv[1]))
        if note.get("finished"): print(f"after {time.time() - start:.1f} s: {note['finished']['text']}"); break
        if note["phase"] == "ready" and note.get("message"): print(f"after {time.time() - start:.1f} s, no text: {note['message']}"); break
    except (OSError, ValueError): pass
    time.sleep(0.05)
else: print("nothing came; the last note was", open(sys.argv[1]).read()[:300])
END
}

# What the keyboard does, without the keyboard.
dictate() {
  : > "$group/sound.pcm"
  signal start
  speak "$2" & speaker=$!
  if [ -n "${3:-}" ]; then for moment in 1 2 3 4 5 6 7 8; do sleep 0.9; picture "$3-listening-$moment"; done; fi
  wait $speaker
  [ -n "${3:-}" ] && picture "$3-waiting"
  signal finish
  [ -n "${3:-}" ] && for moment in 1 2 3; do picture "$3-writing-$moment"; done
  say "$1: $(answer 60)"
}

xcrun simctl boot "$phone" 2> /dev/null
started
xcrun simctl install "$phone" "$app"
xcrun simctl privacy "$phone" grant microphone $id
launch
sleep 6
picture 01-welcome

# The models go straight into the app's folder, which is quicker than downloading them in the app.
xcrun simctl terminate "$phone" $id
models="$(xcrun simctl get_app_container "$phone" $id data)/Library/Application Support/Models"
mkdir -p "$models/english" "$models/sinhala"
sed -nE 's/.*File\(path: "([^"]+)", url: URL\(string: (parakeet|shanaka) \+ "([^"]+)".*/\1 \2 \3/p' "$here/App/SpeechModels.swift" | while read -r path from name; do
  base=$(sed -nE "s/.*let $from = \"([^\"]+)\".*/\1/p" "$here/App/SpeechModels.swift")
  curl -sSfL -o "$models/$path" "$base$name" || say "couldn't get $path"
done
say "the models are there: $(du -sh "$models" | cut -f1)"
group=$(xcrun simctl get_app_container "$phone" $id group.com.unhurried.shared)
say "the shared folder: ${group:-none}"
echo yes > "$group/keyboard"
launch
sleep 12
picture 02-talk
say "ready: $(state)"

dictate "in front" mixed.pcm 03
sleep 4
picture 04-written
say "in front, afterwards: $(state)"

xcrun simctl launch "$phone" com.apple.mobilesafari > /dev/null
sleep 45
say "behind Safari for 45 seconds: $(state)"
dictate "behind Safari" english.pcm

xcrun simctl terminate "$phone" $id
: > "$group/sound.pcm"
speak english.pcm
rm -f "$group/status.json"
xcrun simctl launch "$phone" $id > /dev/null
say "recorded while the app was closed, then opened: $(answer 60)"
sleep 3
picture 05-found

# The keyboard itself. Full Access is a permission like the microphone's, and is copied from it.
xcrun simctl spawn "$phone" defaults write .GlobalPreferences AppleKeyboardsExpanded -bool true
xcrun simctl spawn "$phone" defaults write .GlobalPreferences AppleKeyboards -array "$id.keyboard" "en_US@sw=QWERTY;hw=Automatic"
xcrun simctl spawn "$phone" defaults write com.apple.keyboard.preferences KeyboardLastUsed -string "$id.keyboard"
xcrun simctl spawn "$phone" defaults write com.apple.keyboard.preferences KeyboardsCurrentAndNext -array "$id.keyboard" "en_US@sw=QWERTY;hw=Automatic"
xcrun simctl spawn "$phone" defaults write com.apple.keyboard.preferences UIKeyboardDidShowInternationalInfoIntroduction -bool true
xcrun simctl shutdown "$phone"
sqlite3 ~/Library/Developer/CoreSimulator/Devices/"$phone"/data/Library/TCC/TCC.db "
  CREATE TEMP TABLE copy AS SELECT * FROM access WHERE service = 'kTCCServiceMicrophone' AND client = '$id';
  UPDATE copy SET service = 'kTCCServiceKeyboardNetwork', client = '$id.keyboard';
  INSERT OR REPLACE INTO access SELECT * FROM copy;
  SELECT service || ' for ' || client || ': ' || auth_value FROM access WHERE client LIKE '$id%';" 2>&1 | while read -r line; do say "$line"; done
xcrun simctl boot "$phone"
started
rm -f "$group/keyboard" "$group/typed"

export SIMCTL_CHILD_SHOW=keyboard SIMCTL_CHILD_KEYBOARD_SOUND="$PWD/english.pcm"
launch
sleep 10
picture 10-keyboard
say "the keyboard came up with Full Access: $([ -f "$group/keyboard" ] && echo yes || echo no)"
echo talk > "$group/press"
sleep 4
picture 11-keyboard-listening
sleep $(($(seconds english.pcm) - 2))
picture 12-keyboard-waiting
echo done > "$group/press"
sleep 0.6
picture 13-keyboard-writing
say "on the keyboard: $(answer 60)"
sleep 2
picture 14-keyboard-typed
say "typed: $([ -f "$group/typed" ] && echo yes || echo no)"
xcrun simctl ui "$phone" appearance dark
sleep 2
picture 15-keyboard-dark
xcrun simctl ui "$phone" appearance light

# Once more with the keyboard's own way to the microphone. The simulator plays it beeps, so no words are expected.
unset SIMCTL_CHILD_KEYBOARD_SOUND
rm -f "$group/typed"
launch
sleep 10
echo talk > "$group/press"
for second in 1 2 3 4 5 6; do
  sleep 1
  say "own microphone, second $second: $(stat -f %z "$group/sound.pcm" 2> /dev/null || echo no) bytes, $(cut -c1-60 < "$group/status.json" 2> /dev/null)"
done
picture 16-own-microphone
python3 - "$group/sound.pcm" << 'END' | while read -r line; do say "$line"; done
import array, sys
try:
    a = array.array("h", open(sys.argv[1], "rb").read()[: 32000 * 6 // 2 * 2])
    print(f"own microphone recorded {len(a) / 16000:.1f} s, loudest {max(map(abs, a), default=0) / 32768:.3f}")
except OSError as error: print("own microphone recorded nothing:", error)
END
echo done > "$group/press"
sleep 5
picture 17-own-microphone-done
say "finished: $(state)"
