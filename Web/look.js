// The shaders are in shaders.js. The game's sounds are made at this rate.
export const rate = 22050;
export const room = 0;          // no reverb
export const volume = 1;

// - and = set the aiming speed, as on the Mac, though the shared page has them as F11 and F12. And the number pad types secret codes.
const codes = { Minus: 27, Equal: 24 }, down = new Set();
[82, 83, 84, 85, 86, 87, 88, 89, 91, 92].forEach((code, i) => { codes['Numpad' + i] = code; });
for (const type of ['keydown', 'keyup']) addEventListener(type, e => {
  const game = window.webGame?.game, code = codes[e.code];
  if (!game || !code) return;
  if (type === 'keyup') { if (down.delete(code)) game.game_key(code, 0, 0); return; }
  if (e.metaKey || e.ctrlKey || e.altKey || e.key.length > 1) return;
  e.preventDefault();
  e.stopImmediatePropagation();
  down.add(code);
  game.game_modifiers(e.shiftKey, false, e.getModifierState('CapsLock'));
  game.game_key(code, e.repeat ? 2 : 1, e.repeat ? 0 : e.key.codePointAt(0));
}, true);
