# Blender files

| File | What |
|---|---|
| `Sentinel_Models.blend` | The seven figures and a sample landscape (Blender 5.3) |
| `sentinel_models.py` | Makes the figures: Sentinel, sentry, robot, meanie, tree, boulder, tower |
| `sentinel_scene.py` | Makes a landscape, its sky and its light, in the eight colour schemes |
| `export_models.py` | Writes the figures for the game, to `Sources/SentinelApp/Resources/Figures.mesh` |

After changing a figure in the Blender file, export it and build the app again:

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b Blender/Sentinel_Models.blend --python Blender/export_models.py
```

The game draws the land, sky and light itself (`SceneRenderer.swift`); its colours are in `Scene3D.swift`.
