# How do I build a SwiftUI app from Windows (with Cursor, Claude Code or Codex) without a Mac?

Keep your SwiftUI app as plain text with a `project.yml` file for XcodeGen, and let GitHub Actions' `xcode-27` runner generate the `.xcodeproj`, run your unit and UI tests, save an iPhone simulator screenshot, and build an unsigned device bundle for free in a public repository with no Apple account. An `AGENTS.md` file in the root tells Cursor, Claude Code, or Codex on Windows how to push, read failure logs, and inspect the simulator screenshot after every edit. Add Apple Developer signing secrets later when you want a signed `.ipa` for TestFlight.

<!-- After the first green GitHub Actions run on xcode-27, save simulator.png from the ios-simulator-screenshot artifact to docs/simulator.png, update the run link, and uncomment:
<img src="docs/simulator.png" width="230" alt="This template's SwiftUI app in the iPhone simulator, captured by GitHub Actions">

Captured on GitHub Actions' `xcode-27` runner from [its first green run](https://github.com/Meridian-15/swiftui-ios-without-a-mac/actions).
-->

## Free ways from Windows

### 1. GitHub Actions (free in public repositories, no Mac or Apple account)

1. **Create your repository from this template.** Click **Use this template** on GitHub, pick **Public** so GitHub's standard macOS runners are free, and clone it on Windows.
2. **Edit in Cursor, Claude Code, or Codex.** Change `Sources/ContentView.swift`, add Swift files under `Sources/`, unit tests under `Tests/`, or UI tests under `UITests/`. Never commit an `.xcodeproj`; `project.yml` generates it on macOS.
3. **Push to `main` and check the output.** Commit and push from Windows PowerShell or Git Bash:

```powershell
git add -A
git commit -m "Update SwiftUI view"
git push
```

Open the **Actions** tab on GitHub (or let your coding agent run the `gh` commands in [AGENTS.md](AGENTS.md)) to read unit and UI test results and download `ios-simulator-screenshot` (`simulator.png`) and `ios-unsigned-app` (`HelloSwiftUI-unsigned.app.zip`). Live execution of this full workflow on `xcode-27` is pending the first green run.

**Adding this workflow to an existing SwiftUI + XcodeGen project:** copy `.github/workflows/ios.yml`, `ci/`, and `AGENTS.md` into your repository root, confirm `project.yml` defines a top-level `name`, an iOS `application` target, and `PRODUCT_BUNDLE_IDENTIFIER`, and mark the scripts executable from Windows before committing:

```sh
git add --chmod=+x ci/*.sh
```

The scripts read your project name, application target, scheme, and bundle ID directly from `project.yml` (set `CI_APP_TARGET`, `CI_SCHEME`, or `CI_BUNDLE_ID` in the workflow `env` if you need overrides).

### 2. Sideloading to your own iPhone over USB with xtool on WSL

If you have a physical iPhone and want to build a SwiftPM app from Windows without GitHub Actions, [xtool](https://github.com/xtool-org/xtool) compiles and sideloads over USB from Linux or WSL. It has no iOS Simulator, and [Windows setup](https://github.com/xtool-org/xtool/blob/main/Documentation/xtool.docc/Installation-Linux.md) requires WSL, USBIPD (`usbipd-win`), `usbmuxd`, Swift 6.4, and an `Xcode.xip` downloaded from Apple.

## What comes out

Every push to `main` and every pull request runs the `build` job on GitHub's `xcode-27` Apple silicon runner with no Apple account. Manual runs with **Sign** checked and `v*` tags also run `secrets` and `ship`. Live runs on `xcode-27` are pending the first green run.

| Job | Runner | Needs Apple account? | Artifact | What it proves |
| --- | --- | --- | --- | --- |
| `build` | `xcode-27` | No | `ios-simulator-screenshot` (`simulator.png`) | XcodeGen generated the `.xcodeproj`, `xcodebuild test` passed unit and UI tests on an iPhone simulator, and the app launched and rendered SwiftUI views. |
| `build` | `xcode-27` | No | `ios-unsigned-app` (`HelloSwiftUI-unsigned.app.zip`) | Release `iphoneos` (`arm64`) archiving succeeded without signing. Cannot be installed on a standard iPhone until signed. |
| `secrets` | `ubuntu-slim` | Checks secrets first | None | Fails in seconds with the exact missing secret names before booking a macOS runner. |
| `ship` | `xcode-27` | Yes (US$99/year) | `ios-signed-ipa` (`App.ipa`, `dSYMs.zip`) + optional TestFlight upload | Signed Release `.ipa` archived with Xcode 27 and ready for TestFlight. |

### How coding agents check their own work

[AGENTS.md](AGENTS.md) gives Cursor, Claude Code, and Codex a concrete verification loop on Windows using the [GitHub CLI](https://cli.github.com/):

1. Commit and push changes to a branch or `main`.
2. Run `gh run list --workflow=ios.yml --limit 5` and `gh run watch <run-id>`.
3. On failure, read compiler or test errors directly with `gh run view <run-id> --log-failed`.
4. On success, download `gh run download <run-id> -n ios-simulator-screenshot -D ci-preview` and open `ci-preview/simulator.png` to inspect the rendered screen.

## Signing and TestFlight from Windows (no Mac required)

When you want to install your app on a real iPhone through [TestFlight](https://developer.apple.com/testflight/) (up to 100 internal and 10,000 external testers), you need an [Apple Developer Program](https://developer.apple.com/programs/) membership (US$99 a year). Before creating secrets, change `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` from `com.example.HelloSwiftUI` to a reverse-domain ID you own.

Run these commands in Git Bash (included with [Git for Windows](https://gitforwindows.org/)) or WSL on Windows. The `gh secret set` lines use the [GitHub CLI](https://cli.github.com/); otherwise paste each value in **Settings -> Secrets and variables -> Actions**.

### 1. Distribution certificate (`CERTIFICATE_P12`, `CERTIFICATE_PASSWORD`)

Create a private key and Certificate Signing Request (`MSYS_NO_PATHCONV=1` stops Git Bash on Windows from rewriting `-subj`):

```sh
MSYS_NO_PATHCONV=1 openssl req -new -newkey rsa:2048 -nodes \
  -keyout app.key -out app.csr \
  -subj "/emailAddress=you@example.com/CN=Your Name/C=US"
```

Upload `app.csr` at [Apple Certificates](https://developer.apple.com/account/resources/certificates/add), choose **Apple Distribution**, download `distribution.cer`, and export a `.p12`:

```sh
openssl x509 -inform der -in distribution.cer -out distribution.pem
openssl pkcs12 -export -legacy -inkey app.key -in distribution.pem -out certificate.p12
base64 < certificate.p12 | gh secret set CERTIFICATE_P12
gh secret set CERTIFICATE_PASSWORD
```

Keep `-legacy` on OpenSSL 3 so macOS `security import` can open the `.p12` (omit `-legacy` on OpenSSL 1.1). Keep `app.key` out of git; Apple never stores a copy.

### 2. Provisioning profile (`PROVISIONING_PROFILE`)

Register your exact `PRODUCT_BUNDLE_IDENTIFIER` under [Identifiers](https://developer.apple.com/account/resources/identifiers/add/bundleId), create an **App Store Connect** profile under [Profiles](https://developer.apple.com/account/resources/profiles/add) using that ID and certificate, download `profile.mobileprovision`, and save it:

```sh
base64 < profile.mobileprovision | gh secret set PROVISIONING_PROFILE
```

### 3. App Store Connect API key (`APP_STORE_KEY`, `APP_STORE_KEY_ID`, `APP_STORE_ISSUER_ID`)

Create the app record in [App Store Connect](https://appstoreconnect.apple.com/apps), then create a key under **Users and Access ->** [Integrations -> App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api) with the **App Manager** role. Download the `.p8` file (Apple lets you download it once) and pass the raw `.p8` text (not base64):

```sh
gh secret set APP_STORE_KEY < AuthKey_XXXXXXXXXX.p8
gh secret set APP_STORE_KEY_ID
gh secret set APP_STORE_ISSUER_ID
```

Open **Actions -> iOS -> Run workflow**, check **Sign** (and **Upload** for TestFlight), or push a tag like `v0.1.0`.

## What goes wrong and why

| What fails | Why it happens and how this template handles it | Reference |
| --- | --- | --- |
| Loose `.swift` files from Cursor or Codex fail to build in `xcodebuild` | `xcodebuild` needs an `.xcodeproj` and a shared scheme. `project.yml` defines the app, unit test, and UI test targets plus `scheme.testTargets`, and `ci/prepare.sh` runs `xcodegen generate` on macOS. | [XcodeGen ProjectSpec](https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md) |
| `xcodegen: command not found` on `xcode-27` | GitHub's `xcode-27` runner image does not preinstall XcodeGen. `ci/prepare.sh` installs it with `HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen`. | [GitHub `xcode-27` image](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md) |
| Default Xcode 27.1 only has `iPhone Duo`, and Xcode 27.3 is a Release Candidate on `xcode-27` | As of December 30, 2026, `xcode-27` ships finished Xcode 27.2 (with standard iOS 27.2 iPhones) alongside `Xcode_27.3_Release_Candidate.app` (no listed iOS 27.3 simulator). `ci/xcode.sh 27` picks finished 27.2 today and switches to 27.3 once promoted, and `pick_iphone_simulator` merges duplicate `iOS 27.2` runtimes and avoids `iPhone Duo`. | [GitHub `xcode-27` image](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md) |
| Failed simulator test stalls the CI job for up to 10 minutes | Xcode 26 and 27 collect verbose `simctl diagnose` archives on test failures by default. `ci/simulator.sh` passes `-collect-test-diagnostics never` so failures return right away. | [Maestro#3633](https://github.com/mobile-dev-inc/Maestro/issues/3633) |
| `simulator.png` captures a blank launch screen or leftover UI test state | Taking a screenshot immediately after `simctl launch` can grab the launch screen, and `xcodebuild test` leaves the app in its post-test state. `ci/simulator.sh` terminates and relaunches the app cleanly, then waits for rendered pixels before capturing `ci-out/simulator.png`. | [Apple `simctl` workflow](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device) |
| `Permission denied` on `ci/*.sh` after editing on Windows | Windows NTFS does not track POSIX executable bits. Stage new or copied scripts with `git add --chmod=+x ci/*.sh`. | [Git `git-add --chmod`](https://git-scm.com/docs/git-add#Documentation/git-add.txt---chmod43-x) |
| `security import` rejects `.p12` with a wrong-password error on macOS | OpenSSL 3 defaults to AES-256-CBC encryption that macOS Keychain rejects. Export with `openssl pkcs12 -export -legacy`. | [GitHub Xcode signing docs](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications) |
| Keychain locks mid-build during CI signing (`errSecInternalComponent`) | New macOS keychains lock after 300 seconds by default. `ci/sign-in.sh` creates an isolated 6-hour keychain (`-t 21600`), sets the key partition list, and installs profiles in `~/Library/Developer/Xcode/UserData/Provisioning Profiles`. | [GitHub Xcode signing docs](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications) |
| Simulator jobs run slowly on GitHub's 3-core `xcode-27` runners | GitHub's December 2026 `xcode-27` image has open simulator load-spike reports on 3 vCPU / 7 GB runners. Re-run if a simulator times out, or move interactive work to a dedicated Mac. | [actions/runner-images#15553](https://github.com/actions/runner-images/issues/15553) |

## What costs what

- **GitHub Actions (this template):** Free on standard macOS runners (`xcode-27`) and `ubuntu-slim` in **public repositories** ([GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)). Larger runners are billed even in public repositories. In **private repositories**, standard macOS runners cost **US$0.062 per minute** (`ubuntu-slim` is US$0.002 per minute), rounded up to whole minutes ([runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing)), drawing first from your monthly included compute allowance (US$12 on Free, about 193 macOS minutes; US$18 on Pro/Team; US$300 on Enterprise Cloud).
- **TestFlight and App Store distribution:** Requires membership in the [Apple Developer Program](https://developer.apple.com/programs/) at **US$99 a year**. You do not need this for tests, simulator screenshots, or unsigned device builds.
- **Other CI services:** [Apple Xcode Cloud](https://developer.apple.com/xcode-cloud/) includes 25 compute hours a month with the US$99/year Apple Developer Program membership, though setting up your first workflow requires opening the project in Xcode once. [Codemagic](https://codemagic.io/pricing/) includes 250 free macOS M2 build minutes a month on personal accounts (pay-as-you-go US$0.095/min on M2 or US$0.114/min on M4 after that).

## When you want a live iPhone simulator from Windows

CI screenshots show whether your app launched, not how a sheet animates, whether a scroll view jitters, or how a button feels when you tap it. When you or your coding agent want an interactive iPhone simulator without waiting on CI queues, you can rent a whole Mac mini M6 in Calgary from [Roomier](https://roomier.dev) (12 cores, 16 GB of memory, 245 GB of disk with 130 GB free, macOS 27, nobody else on it). Xcode 27.3, the iPhone simulator, Homebrew, Git, and Node.js are already on it, there is no ID check, and the full macOS desktop opens straight in your browser on Windows.

From this project's folder (with Node.js 22+, Git with a commit, and the built-in Windows OpenSSH client), run `npx -y roomier up`: it sends the folder over, installs `xcodegen` via Homebrew, generates the `.xcodeproj`, builds the app, opens it in the iPhone simulator in your browser, and saves a screenshot locally. We ran the core files (`project.yml`, `Sources/HelloApp.swift`, and `Sources/ContentView.swift`) that way on December 30, 2026 from a Mac (not from Windows): the app opened on an iPhone 18 Pro simulator in 40 seconds with Xcode 27.3, and took 20 seconds after changing one line. It costs US$139 a month, and you can [leave on any day and pay only for the days you had it](https://roomier.dev/mac/order?for=month), or US$59 a week or US$15 a day (a day or week ends by itself). You are a standard user by default (Xcode, the simulator, and Homebrew run without `sudo`; administrator rights are available if you say so when you order, same price, with less memory).

## Pinned versions and what was checked

Checked December 30, 2026:

- **XcodeGen `2.49.1`** ([GitHub release](https://github.com/yonaskolb/XcodeGen/releases/tag/2.49.1), Homebrew formula `2.49.1`)
- **GitHub runner `xcode-27`** (macOS 27.0.1, finished Xcode 27.2 + iOS 27.2 simulators, `Xcode_27.3_Release_Candidate.app`; [image README](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md))
- **GitHub Actions:** `actions/checkout@v7.0.1`, `actions/upload-artifact@v7.0.2`

Verification status:

- **Checked offline (`ci/selftest.sh`):** `bash -n` on all 11 scripts, Swift source/test and `AGENTS.md` layout checks, `project.yml` parsing (including quotes, comments, `bundleIdPrefix`, and overrides), `pick_iphone_simulator` against duplicate `iOS 27.2` runtimes and `iPhone Duo`, missing-secret errors in `ci/secrets.sh`, `ci/xcode.sh 27` Release Candidate skipping, mocked `ci/archive.sh` target-only signing patch and restore, and workflow permissions/script references.
- **Built on a Roomier Mac mini M6 on December 30, 2026:** the core files from `cursor-swiftui-example` (`project.yml`, `Sources/HelloApp.swift`, `Sources/ContentView.swift`) built with `npx -y roomier up` (sent from a Mac, not from Windows) and opened on an iPhone 18 Pro simulator in 40 seconds (20 seconds after changing one line).
- **Pending the first green GitHub Actions run:** live `xcodegen generate`, `xcodebuild test` (unit and UI tests), `ci-out/simulator.png` capture, and unsigned Release `iphoneos` archiving on `xcode-27`.
- **Not tried:** real code signing and TestFlight upload (`ship` job) require a paid Apple Developer Program account and have not been run from this template; `npx -y roomier up` has not been run from a Windows computer on this template.

---

Made by [Roomier](https://roomier.dev), Meridian 15 Ltd., Calgary, Canada. Questions or corrections: hello@roomier.dev.

[MIT License](LICENSE). Not affiliated with Apple, Cursor, Anthropic, OpenAI, or GitHub. Apple, SwiftUI, Xcode, TestFlight, iPhone, and macOS are trademarks of Apple Inc. GitHub is a trademark of GitHub, Inc.
