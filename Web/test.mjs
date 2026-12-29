// What the shared browser test (BBCGameKit/Web/test.mjs) needs to know about this game.
const COMMAND_P = "document.body.dispatchEvent(new KeyboardEvent('keydown', { code: 'KeyP', key: 'p', metaKey: true, bubbles: true, cancelable: true }))";
export default {
  // x is how far the player has turned. The mouse only presses the strip, and a controller works as soon as it is plugged in.
  stepRight: 1, stickRight: 1, mouse: false, stickAlone: true, padKey: false,
  hiRes: ['hiresMode', 'b:1'],               // the setting that keeps the Hi-Res picture
  titlePages: false, numberKeys: [],
  steady: 'webGame.game.test_set(0, 0)',     // the start of landscape 0000
  keysSteady: true,
  rumble: 'webGame.game.test_set(0, 0); webGame.game.test_set(4, 0)',        // being absorbed
  pause: COMMAND_P, resume: ['Space', ' '],
  loud: 'webGame.game.test_set(0, 0);',      // where Space raises and lowers the sights
  goHome: async ({ js, sleep }) => { await js('webGame.game.test_set(5, 0)'); await sleep(100); },
  async play({ js, key, tap, click, check, sleep, shoot, open }) {
    const is = n => js('webGame.game.test_state(' + n + ')'), set = (n, v) => js('webGame.game.test_set(' + n + ',' + v + ')');
    const page = async name => (await is(8)) === ['title', 'code', 'preview', 'playing', 'outcome', 'lab'].indexOf(name);
    const picture = async name => { await js('window.testHold = true'); await shoot(name); await js('window.testHold = false'); };
    // Looking about
    await js(this.steady);
    for (const [code, k, name, which, more] of [['KeyD', 'd', 'D turns right', 7, 1], ['KeyS', 's', 'S turns left', 7, -1], ['ArrowLeft', 'ArrowLeft', 'the left arrow too', 7, -1],
      ['KeyL', 'l', 'L looks up', 9, 1], ['Comma', ',', 'the comma looks down', 9, -1]]) {
      const a = await is(which); await key(code, k, true); await sleep(400); await key(code, k, false);
      const b = await is(which); check(name, (b - a) * more > 0, a.toFixed(1) + ' to ' + b.toFixed(1));
    }
    // Shift is a key of its own, which the test's keys do not hold for each other
    const turn = shift => js("(() => { const g = webGame.game, a = g.test_state(7); g.game_modifiers(" + shift + ", 0, 0); g.game_key(2, 1, 100 - 32 * " + shift + "); for (let i = 0; i < 42; i++) webGame.step(1/60); g.game_key(2, 0, 0); g.game_modifiers(0, 0, 0); return g.test_state(7) - a; })()");
    const fast = await turn(0), slow = await turn(1);
    await sleep(1000);        // so many frames at once fill the graphics queue and hold up the keys that follow
    check('Shift turns slowly', slow > 0 && slow < fast * .6, slow.toFixed(1) + ' against ' + fast.toFixed(1));
    const u0 = await is(7); await tap('KeyU', 'u'); check('U is not a slow turn', (await is(7)) === u0);
    const aim = await is(11); await tap('Equal', '='); check('= aims faster', (await is(11)) > aim, 'to ' + await is(11)); await tap('Minus', '-'); check('- slower', (await is(11)) === aim);
    check('and neither is a function key', (await is(12)) === 0 && (await is(5)) === 0);
    // Climbing: a boulder, a robot on it, into the robot, and the old one absorbed
    await js(this.steady); const energy = await is(1), things = await is(3);
    await set(1, 0); await tap('KeyB', 'b'); check('B makes a boulder', (await is(1)) === energy - 2 && (await is(3)) === things + 1, 'energy ' + await is(1));
    await sleep(1500); await picture('boulder');
    await tap('KeyR', 'r'); check('R makes a robot', (await is(1)) === energy - 5 && (await is(3)) === things + 2, 'energy ' + await is(1));
    await sleep(1500);
    await tap('KeyA', 'a'); check('A absorbs it', (await is(1)) === energy - 2, 'energy ' + await is(1));
    await sleep(1500); await tap('KeyR', 'r'); await sleep(1500); await tap('KeyQ', 'q'); await sleep(300); check('Q transfers, and the sights stay up', (await is(10)) === 1); await picture('transferred');
    await tap('KeyU', 'u'); await sleep(600); await picture('looking_back');
    await tap('KeyP', 'p'); check('P pauses', (await is(6)) === 1); await tap('KeyP', 'p'); check('and carries on', (await is(6)) === 0);
    await js(this.steady); await tap('KeyT', 't'); await tap('KeyH', 'h'); await sleep(300); check('H costs three', (await is(1)) <= energy - 3, 'energy ' + await is(1));
    // Being scanned: the controller hums, low at first and then harder until the draining starts, in rumbles that each start before the last ends
    await set(0, 4321);
    await js("window.pad = { index: 0, connected: true, mapping: 'standard', id: 'DualSense Wireless Controller (Vendor: 054c)', axes: [0,0,0,0], buttons: Array.from({ length: 17 }, () => ({ value: 0 })), vibrationActuator: { playEffect: async (_, e) => { hums.push([frame, e.strongMagnitude, e.duration]); } } }; window.hums = []; window.frame = 0; navigator.getGamepads = () => [window.pad]");
    await sleep(200); await tap('KeyU', 'u');
    const seen = await js(`(() => {
      const g = webGame.game, draw = webGame.renderer.draw, levels = []; let agree = true;
      window.testHold = true; webGame.renderer.draw = () => {}; pad.axes[1] = 0.5; webGame.step(1/60); webGame.step(1/60); pad.axes[1] = 0; hums.length = 0;
      for (; frame < 30000 && g.test_state(8) === 3; frame++) { webGame.step(1/60); levels.push(g.test_state(18)); if (g.test_state(8) === 3 && (g.test_state(18) > 0) !== (g.test_state(19) > 0)) agree = false; }
      const end = g.test_state(18); webGame.renderer.draw = draw; window.testHold = false;
      const on = levels.findIndex(l => l > 0), full = levels.indexOf(1);
      const run = hums.filter(h => h[0] >= on && h[0] <= full);
      return { agree, end, first: levels[on], wait: (full - on) / 60, calls: run.length, rising: run.every((h, i) => !i || h[1] >= run[i-1][1]), from: run[0]?.[1], to: run.at(-1)?.[1],
        gap: Math.max(...run.slice(1).map((h, i) => h[0] - run[i][0])) / 60 * 1000, length: run[0]?.[2] };
    })()`);
    check('the controller hums while being scanned, harder and harder', seen.rising && seen.from < .3 && seen.to > .8 && seen.calls > 30 && seen.gap < seen.length, JSON.stringify(seen));
    check('when the scanner shows it, and not once it is over', seen.agree && seen.end === 0);
    await js('navigator.getGamepads = () => []'); await sleep(200);
    // The function keys, and the digits that stand in for them
    await js(this.steady);
    await tap('F6', 'F6'); check('F6 raises the sights', (await is(10)) === 1); await tap('Digit6', '6'); check('6 does the same', (await is(10)) === 0);
    await tap('Digit4', '4'); check('4 turns the sound off', (await is(14)) === 0); await tap('F4', 'F4'); check('F4 turns it on', (await is(14)) === 1);
    await tap('F5', 'F5'); check('F5 gives the BBC frame rate', (await is(13)) === 13);
    await tap('F5', 'F5'); check('and 60 again', (await is(13)) === 60);
    await tap('F11', 'F11'); check('F11 is training', (await is(12)) === 1); await tap('F11', 'F11');
    await tap('F3', 'F3'); check('F3 opens the lab', await page('lab'));
    for (let i = 1; i <= 7; i++) { await tap('Digit' + i, String(i)); await picture('lab_' + i); }
    check('and digits stay in it', (await page('lab')) && (await is(14)) === 1); await tap('Escape', 'Escape');
    // A secret code, typed
    await set(5, 0); await tap('F6', 'F6'); check('F6 on the title page shows the controls', (await is(15)) === 1); await tap('F7', 'F7'); check('F7 the briefing', (await is(15)) === 2); await tap('Escape', 'Escape');
    await tap('KeyC', 'c'); check('C asks for a code', await page('code'));
    for (const c of '0042') await tap('Digit' + c, c);
    for (const c of '7455') await tap('Digit' + c, c); for (const c of '7326') await tap('Numpad' + c, c);
    await picture('code'); await tap('Enter', 'Enter');
    check('a typed code opens its landscape', (await page('preview')) && (await is(2)) === 42, 'landscape ' + await is(2)); await picture('preview_42');
    await tap('KeyX', 'x'); await tap('Escape', 'Escape'); check('Escape goes back', await page('title'));
    // Winning: level with the tower, absorb the Sentinel, a robot in its place, and into it
    await js(this.steady); const won = await is(0), codes = await is(16);
    await set(3, 0); await set(2, 0); await tap('KeyA', 'a'); await sleep(1500); await set(2, 0); await tap('KeyR', 'r'); await sleep(1500); await set(2, 0); await tap('KeyQ', 'q');
    if (!(await page('outcome'))) { await sleep(500); await tap('KeyH', 'h'); await sleep(1500); }
    check('absorbing the Sentinel conquers the landscape', (await page('outcome')) && (await is(17)) === 1 && (await is(0)) === won + 1, 'landscape next ' + await is(2)); await picture('conquered');
    const next = await is(2), known = await is(16); check('its code is learnt', known > codes, codes + ' to ' + known);
    await tap('Space', ' '); check('Space goes on to the next', (await page('preview')) && (await is(2)) === next);
    await open(); await js('window.testHold = false'); await sleep(200);
    check('records are there after a reload', (await is(0)) === won + 1 && (await is(16)) >= known, 'conquered ' + await is(0));
    check('the browser does not see Command and P', (await js(COMMAND_P)) === false);
    await js(this.steady);
  },
  // Every frame of the forty minutes: looking about, building, moving, absorbing, being drained, and every landscape number in turn.
  keepGoing: `if (g.test_state(8) === 2 || g.test_state(8) === 4) press(49);
    if (i % 120 === 60) g.game_key([126, 125][i / 120 & 1], 1, 0);
    if (i % 120 === 100) { g.game_key(126, 0, 0); g.game_key(125, 0, 0); }
    if (i % 200 === 110 && g.test_state(8) === 3) { g.test_set(1, 0); const c = 'brqatbuqa'[Math.floor(i / 200) % 9], k = { b: 11, r: 15, q: 12, a: 0, t: 17, u: 32 }[c]; g.game_key(k, 1, c.charCodeAt(0)); webGame.step(1 / 60); g.game_key(k, 0, 0); }
    if (i % 1700 === 900 && g.test_state(8) === 3) press(4);
    if (i % 2600 === 1300) { press(99); press(18 + i / 2600 % 4 | 0); }
    if (i % 2600 === 1360) press(99);
    if (i % 3000 === 2990) { g.test_set(0, i * 7 % 10000); soak.games++; }`,
};
