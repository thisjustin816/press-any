// Keeps the game's battery save in this browser's local storage, as base64 under "press-any:<key>".
// The bytes are a plain .sav file.

const encode = (bytes) => {
  let text = "";
  for (let i = 0; i < bytes.length; i += 4096) text += String.fromCharCode(...bytes.subarray(i, i + 4096));
  return btoa(text);
};
const decode = (text) => Uint8Array.from(atob(text), (letter) => letter.charCodeAt(0));

export class Saves {
  /** `importFrom` names local storage entries another player wrote, the GB Studio player's format
   *  being a JSON list of bytes. */
  constructor(key, importFrom = []) {
    this.key = `press-any:${key}`;
    this.importFrom = importFrom;
  }

  /** This game's save, or the first one another player left that fits `size`, or null. The other
   *  player's entry stays where it is. */
  read(size) {
    try {
      const own = localStorage.getItem(this.key);
      if (own !== null) return decode(own);
    } catch (error) {
      console.warn("Press Any: couldn't read the save.", error);
    }
    for (const key of this.importFrom) {
      const save = readList(key);
      if (save && save.length === size && save.some((byte) => byte !== save[0])) return save;
    }
    return null;
  }

  /** Returns whether the browser kept the save. */
  write(bytes) {
    try {
      localStorage.setItem(this.key, encode(bytes));
      return true;
    } catch (error) {
      console.warn("Press Any: couldn't keep the save.", error);
      return false;
    }
  }
}

function readList(key) {
  try {
    const list = JSON.parse(localStorage.getItem(key));
    return Array.isArray(list) ? Uint8Array.from(list) : null;
  } catch {
    return null;
  }
}
