const NAMES = { Control: "Ctrl", CommandOrControl: "Ctrl", Super: "Win", Return: "Enter" };

/** "Control+Shift+Space" as the names printed on the keys. */
export const keyNames = (shortcut) => shortcut.split("+").map((key) => NAMES[key] ?? key);
