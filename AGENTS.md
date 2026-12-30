# Working on this SwiftUI app from Windows

You are editing a native iOS SwiftUI app from Windows (or Linux) without a local Mac. Xcode and the iOS Simulator only run on macOS, so you cannot compile or run `xcodebuild` locally. Check your work by pushing to GitHub Actions (free on public repositories) and reading the build log and simulator screenshot, or by running `npx -y roomier up` against a rented Mac when you need live interactive checks.

## Repository layout

- `project.yml`: plain-text XcodeGen spec. Never commit an `.xcodeproj` folder.
- `Sources/`: SwiftUI app source files (`HelloApp.swift`, `ContentView.swift`, `TapCounter.swift`).
- `Tests/`: `XCTest` unit tests (`HelloSwiftUITests.swift`).
- `UITests/`: `XCUITest` UI tests (`HelloSwiftUIUITests.swift`).
- `ci/` and `.github/workflows/ios.yml`: scripts and GitHub Actions workflow that generate the `.xcodeproj` with XcodeGen on `xcode-27`, run unit and UI tests, capture `simulator.png`, build an unsigned Release `iphoneos` `.app`, and optionally sign and upload to TestFlight.

## Editing rules

1. **Keep everything text-only.** Put app files under `Sources/`, unit tests under `Tests/`, and UI tests under `UITests/`. XcodeGen discovers new `.swift` files in those folders automatically. If you add a new folder, asset catalog, Info.plist key, capability, or Swift Package dependency, declare it in `project.yml`.
2. **Keep the app testable.** Put logic in plain Swift types so `Tests/` can cover it without booting UI. Add `.accessibilityIdentifier("...")` to views and controls you create or change, and assert their behavior in `UITests/`.
3. **Preserve script permissions on Windows.** Windows NTFS drops POSIX executable bits on new files. If you add or edit anything under `ci/`, stage it with `git add --chmod=+x ci/*.sh`.
4. **Keep `project.yml` compatible with both CI and `roomier up`.** Keep `type: application`, `platform: iOS`, `PRODUCT_BUNDLE_IDENTIFIER`, `GENERATE_INFOPLIST_FILE: YES`, `INFOPLIST_KEY_UIApplicationSceneManifest_Generation: YES`, and `INFOPLIST_KEY_UILaunchScreen_Generation: YES` on the app target, and list test targets under `scheme.testTargets`.
5. **Run the offline check before pushing** if Git Bash or WSL with `python3` is available:
   ```sh
   bash ci/selftest.sh
   ```

## How to verify your changes on GitHub Actions (free on public repos)

Use the [GitHub CLI](https://cli.github.com/) (`gh`) after every meaningful change. `.github/workflows/ios.yml` runs on pushes to `main`, on pull requests, and on manual `workflow_dispatch` runs (a plain push to a feature branch without a PR will not trigger it).

1. **Commit and push** (to `main`, or to a feature branch with an open PR):
   ```sh
   git add -A
   git commit -m "Describe the change"
   git push
   ```
   If you are on a branch without a PR yet, either open one (`gh pr create --fill`) or start a manual run on that branch (`gh workflow run ios.yml --ref <branch>`).
2. **Find the run and wait for it to finish:**
   ```sh
   gh run list --workflow=ios.yml --limit 5
   gh run watch <run-id> --exit-status
   ```
3. **If the run failed, read only the failing step logs:**
   ```sh
   gh run view <run-id> --log-failed
   ```
   Fix the compiler error, failing unit test, or failing UI test, push again, and re-check. Do not guess that a fix compiled without seeing a green `build` job.
4. **When the run is green, download and inspect the simulator screenshot** (this command works in Windows PowerShell, cmd, Git Bash, Linux, and macOS):
   ```sh
   gh run download <run-id> -n ios-simulator-screenshot -D ci-preview/<run-id>
   ```
   Open `ci-preview/<run-id>/simulator.png` and look at it directly. Check for clipped text, overlapping views, blank launch screens, wrong colors, or broken spacing. Do not claim a visual change looks right without inspecting `simulator.png`. To inspect the unsigned device build artifact too, download `-n ios-unsigned-app`.
5. **Keep `ci-preview/` out of git** (it is listed in `.gitignore`).

## When you need a live simulator or faster edit loops

GitHub Actions takes a few minutes per push and only returns a static screenshot. If the user has a rented Mac on Roomier (Node.js 22+, Git with committed changes, and the Windows OpenSSH client), you can build and open the app directly in a live iPhone simulator from the project folder:

```sh
npx -y roomier up
```

`up` copies the folder over, installs `xcodegen` if missing, builds the Xcode project, opens it in the iPhone simulator in the browser, and saves a screenshot locally (tested on this template's core files from a Mac, not yet from Windows). Check `npx -y roomier mac` or https://roomier.dev/docs/macs.md before suggesting a rental; never order or pay without the user's explicit instruction.

## Secrets and signing safety

- Never commit `.p12`, `.p8`, `.cer`, `.pem`, `.csr`, `.key`, or `.mobileprovision` files.
- Never print or echo secret values in logs or chat.
- Only trigger `workflow_dispatch` with `sign=true` or `upload=true` (or push a `v*` tag) when the user explicitly asks to sign or upload a release.
