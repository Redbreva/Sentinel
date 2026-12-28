# Sentinel on the web

The Mac game, running in a browser: the BBC picture and the live 3D one, all 10,000 landscapes with their secret codes, and the Experiment Lab, with keys or a controller.
The rules, screens, drawing and sound are the Mac game's own source, compiled to WebAssembly and drawn on a 2D canvas. The 3D scene is drawn with WebGL 2. The download is about 3.4 MB.

```zsh
./web.sh build                      # puts the site in ~/Developer/Builds/Sentinel-Web/site
./web.sh serve                      # plays it on this Mac
./web.sh test <pictures folder>     # plays it in a hidden, silent copy of Chrome
```

The tools and the page are shared by all the games and are in [BBCGameKit](https://github.com/Redbreva/BBCGameKit/tree/main/Web),
which must be cloned to `~/Developer/BBCGameKit` first. Its README says what else is needed, how to put the site on a web server, and
how the web version differs from the Mac's.

| File | What |
|---|---|
| `game.sh` | The game's name, files, lettering and port, for the shared tools, and which parts of `main.swift` to use |
| `shaders.js` | The shaders of `SceneShaders.swift`, written again for WebGL. A change to one needs the same change in the other |
| `look.js` | How the sound is played, and two kinds of key that the shared page doesn't have |
| `Join.swift` | Joins the game to the page: what `main.swift`'s window does on the Mac, and what the tests ask |
| `Export.swift` | Draws the Hi-Res title's lettering on the Mac, to be packed as a picture |
| `test.mjs` | What the shared test needs to know about the game |

The keys are the Mac game's. These things are different:

- **The number keys** `1` to `9` and `0` do the same as `F1` to `F10`, except where you type a secret code and in the lab. `-` and `=` set the aiming speed, as on the Mac.
- **Pause** is `P`, as on the Mac, or `Cmd+P` on a Mac and `Ctrl+P` on Windows and Linux. The game also pauses in a landscape when the page loses the keyboard.
- **Full screen** is `F10`, `Cmd+Ctrl+F` or `Cmd+F` on a Mac, and `F10` or `Ctrl+F` elsewhere. The browser uses `Esc` to leave full screen, so there it may need a second press to go back to the title page.
- **Records and codes** are kept by the browser, for this site only. Clearing the site's data deletes them.
- **Without WebGL 2** the Hi-Res view has no landscape in it. The BBC picture doesn't need it: press `F12`.

`Join.swift` can also draw the pictures that the Mac's `--snapshot` saves, and run the scripts of `sentinel-trace`, in the browser (`test_picture` and
`test_trace`). All 10,000 landscapes and their codes are the same as the Mac's. So is every word and whole number in the scripted games, and every BBC screen;
their decimals agree to about 14 digits, as the browser's sines and cosines can differ in the last one. The pictures are the same but for
the smoothing of edges and lettering.
