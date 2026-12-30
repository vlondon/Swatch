# Swatch

Test watcher for Swift/Xcode projects.

Swatch watches your project's `.swift` files and re-runs **only the unit tests for the files that changed** — mapping each source file to its test class by naming convention (`Foo.swift` → `FooTests`).

You save files in Xcode as usual; Swatch keeps track of what changed. When you want feedback, press your Swatch shortcut **inside Xcode** (see [Trigger from Xcode](#trigger-from-xcode-recommended)) or press `return` in the Swatch terminal — it runs `xcodebuild test` limited to the affected test classes. (Or pass `--auto` to have it run automatically a few seconds after each save, `jest --watch`-style — beware Swift compile times.)

## Requirements

- macOS 13+
- Xcode (any recent version — Swatch itself is a plain Swift package)

## Install / Run

```sh
git clone https://github.com/vlondon/Swatch.git
cd Swatch
swift build -c release
```

Run it against any project directory (the one containing the `.xcworkspace` or `.xcodeproj`):

```sh
.build/release/swatch ~/dev/ios/MyApp
```

Or install it on your `PATH`:

```sh
cp .build/release/swatch /usr/local/bin/
swatch ~/dev/ios/MyApp
```

## How it works

1. On launch, Swatch finds the workspace/project in the given directory, infers the scheme, and picks the newest available iPhone simulator as the destination (all overridable with flags).
2. It watches the directory tree with FSEvents — new files are picked up automatically. Every saved `.swift` file is added to the "changed" set (shown live in the terminal).
3. When you press `return` (or after the debounce interval, with `--auto`), it runs:

   ```
   xcodebuild test -project MyApp.xcodeproj -scheme MyApp \
     -destination 'platform=iOS Simulator,id=…' \
     -only-testing:MyAppTests/ChangedFileTests
   ```

   Changed files with no matching `*Tests.swift` file are skipped; if nothing matches, no run happens.
4. A macOS notification tells you when the run starts and whether tests passed or failed.

### Trigger from Xcode (recommended)

You never have to leave Xcode — bind a keyboard shortcut to a Behavior that signals Swatch:

1. Xcode → **Settings → Behaviors** → click **+** to add a custom behavior (name it e.g. "Run Swatch tests").
2. Check **Run** (script) and point it at a script containing:

   ```sh
   #!/bin/zsh
   pkill -USR1 -x swatch
   ```

   (Save it anywhere, e.g. `~/bin/swatch-run.sh`, and `chmod +x` it.)
3. Click the ⌘ symbol next to the behavior's name and assign a shortcut that Xcode doesn't already use, e.g. `⌃⌘T`.

Now save your file and hit the shortcut — Swatch runs the tests for whatever changed. A second behavior with `pkill -USR2 -x swatch` gives you a full-suite shortcut.

| Signal | Action |
|---|---|
| `SIGUSR1` | Run tests for changed files |
| `SIGUSR2` | Run the full test suite |

### Keys (in the Swatch terminal)

| Key | Action |
|---|---|
| `return` | Run tests for changed files now (or the full suite if nothing changed) |
| `a` + `return` | Run the full test suite |
| `q` + `return` | Quit |

## Options

```
USAGE: swatch [<project-dir>] [--scheme <scheme>] [--destination <destination>]
              [--tests-bundle <tests-bundle>] [--test-suffix <test-suffix>]
              [--watch-path <watch-path>] [--debounce <debounce>] [--auto]
```

| Flag | Default | Description |
|---|---|---|
| `<project-dir>` | `.` | Directory containing the `.xcworkspace`/`.xcodeproj` |
| `--scheme` | workspace/project name | Scheme to test |
| `--destination` | newest available iPhone simulator | `xcodebuild` destination string |
| `--tests-bundle` | `<scheme>Tests` | Unit-test bundle name |
| `--test-suffix` | `Tests` | Suffix mapping a source file to its test class |
| `--watch-path` | project directory | Subdirectory to watch, relative to the project directory |
| `--debounce` | `2.0` | Seconds to wait after the last save before running (with `--auto`) |
| `--auto` | off | Run tests automatically after each save instead of waiting for `return` |

Example with everything spelled out:

```sh
swatch ~/dev/ios/MyApp \
  --scheme MyApp \
  --destination 'platform=iOS Simulator,name=iPhone 17' \
  --tests-bundle MyAppTests \
  --watch-path MyApp \
  --debounce 1
```

## History

Swatch started in 2017 as an Xcode-project-based tool that used a global `IOHIDManager` key listener (`Cmd+Shift+E` from Xcode) to trigger runs. Modern macOS blocks that without the Input Monitoring permission, so the 2026 rewrite keeps the same idea — trigger tests from inside Xcode — via an Xcode Behavior that signals Swatch. No special permissions required.

## Contributing

Contributions to Swatch are welcomed and encouraged! Feel free to fork the project and submit a pull request with your changes!

## Author

Vladimirs Matusevics, vladimir.matusevic@gmail.com
