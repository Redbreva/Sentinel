# What BBCGameKit/Web/web.sh needs to know about this game.
NAME=Sentinel
KIND=painted                              # it paints its picture with Core Graphics; shaders.js has the part that Metal draws
APP_FILES=(CGPainter Devices SceneRenderer)
FILES=(Sources/SentinelApp/Resources/Figures.mesh=Figures.mesh)
FONTS=('Menlo-Italic:—·' 'Menlo-Bold:·←→↑↓' 'MonospacedSystem-Bold:—')
PORT=8146                                 # where ./web.sh serve puts it on this Mac
# The parts of main.swift that are not tied to a Mac window: the keys and the frame loop. And the script of scenes that the Mac's
# --snapshot saves, for the tests.
take() {
  # The figures are among the files the page loads, and the Mac's shaders are not needed.
  perl -0pi -e 's/(private static func figures\(\) -> Data\? \{).*?\n    \}\n/$1 try? Data(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("Figures.mesh")) }\n/s; s/source: sceneShaders/source: ""/' "$APP/SceneRenderer.swift"
  { echo 'import AppleShims'; echo 'import BBCController'; echo 'import SentinelCore'
    web "$FROM/main.swift" | sed -n '/^enum KeyMap/,/^}/p'
    echo 'final class AppDelegate: Player {'
    web "$FROM/main.swift" | sed -n -e '/^    func menuPause/p' -e '/^    \/\/ MARK: Keys/,/^}/p' | sed -e 's/func tick(_ link: CADisplayLink)/func tick(_ now: Double) -> Bool/' \
      -e '/let now = link\.timestamp/d' -e 's/period \* 0\.9 { return }/period * 0.9 { return false }/' -e 's/view\.needsDisplay = true/return true/'; } > "$APP/Frame.swift"
  { echo 'import AppleShims'; web "$FROM/Snapshot.swift" | sed -n -e '/^enum Snapshot/,/^    """$/p'; echo '}'; } > "$APP/Snapshot.swift"
}
# Export.swift draws the title on this Mac, with this.
take_art() {
  { echo 'import BBCFrame'; echo 'import CoreGraphics'; sed -n '/private static let logo: CGImage/,/^    }()/p' "$FROM/CGPainter.swift" | sed 's/private static //'; } > "$1/Logo.swift"
}
