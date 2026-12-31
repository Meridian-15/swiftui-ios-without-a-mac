# How do I build a SwiftUI app from Windows (with Cursor, Claude Code or Codex) without a Mac?

Keep your SwiftUI app as plain text with a `project.yml` file for XcodeGen, and let GitHub Actions' `xcode-27` runner build it for free in a public repository with no Apple account. Every push to `main` and every pull request generates the `.xcodeproj`, runs unit and UI tests, saves an iPhone simulator screenshot, and archives an unsigned device bundle. An [AGENTS.md](AGENTS.md) file in the root tells Cursor, Claude Code, or Codex on Windows how to push, read failure logs, and inspect the screenshot after every edit.

<img src="docs/simulator.png" width="230" alt="This template's SwiftUI app in the iPhone simulator, captured by GitHub Actions">

That's this repository's app on December 30, 2026, from [its first green run](https://github.com/Meridian-15/swiftui-ios-without-a-mac/actions/runs/52649893563): 11 minutes on GitHub's Mac, with the tests, this picture and the unsigned iPhone build.

We're [Roomier](https://roomier.dev), and we rent out Macs. If you need to tap through your app instead of reading CI screenshots, `npx -y roomier up` in your project folder on Windows builds it on a rented Mac mini M6 and opens it in an iPhone simulator in your browser. Xcode 27.3 and the iPhone simulator are on it, and nobody asks for your ID. It's [US$15 a day](https://roomier.dev/mac/order?for=day&from=github), US$59 a week or US$139 a month. [What it's good for](#when-you-want-a-live-iphone-simulator-from-windows)

## Your app comes from Codex Cloud

Since December 28, 2026, Codex Cloud previews an iPhone app in your browser. The preview doesn't install anything: "To build, sign, and install the native app, you'll need a Mac with Xcode," says [OpenAI's help page](https://help.openai.com/en/articles/20001545-using-codex-cloud). This workflow is that Mac. Create a repository from this template, let Codex put the app's Swift files into `Sources/`, and push. The first run says what Xcode doesn't accept, and [the `ship` job](#signing-and-testflight-from-windows-no-mac-required) gets it to your phone through TestFlight.

## Free ways from Windows

### 1. GitHub Actions (free in public repositories, no Mac or Apple account)

1. **Create your repository from this template.** Click **Use this template** on GitHub, pick **Public** so GitHub's standard macOS runners are free, and clone it on Windows.
2. **Edit in Cursor, Claude Code, or Codex.** Change `Sources/ContentView.swift`, add Swift files under `Sources/`, unit tests under `Tests/`, or UI tests under `UITests/`. Never commit an `.xcodeproj`; `project.yml` generates it on macOS.
3. **Push to `main` (or open a pull request) and check the output.** From Windows PowerShell or Git Bash:

```powershell
git add -A
git commit -m "Update SwiftUI view"
git push
```

Open the **Actions** tab on GitHub to read test logs and download `ios-simulator-screenshot` (`simulator.png`) and `ios-unsigned-app` (`HelloSwiftUI-unsigned.app.zip`). With the [GitHub CLI](https://cli.github.com/), Cursor, Claude Code, and Codex follow [AGENTS.md](AGENTS.md) to watch the run (`gh run watch <run-id> --exit-status`), read `gh run view <run-id> --log-failed`, and download `simulator.png` to inspect the rendered screen.

**Adding this workflow to an existing SwiftUI + XcodeGen project:** copy `.github/workflows/ios.yml`, `ci/`, and `AGENTS.md` into your repository root, confirm `project.yml` defines a top-level `name`, an iOS `application` target, and `PRODUCT_BUNDLE_IDENTIFIER`, and mark the scripts executable from Windows before committing:

```sh
git add --chmod=+x ci/*.sh
```

The scripts read your project name, iOS application target, scheme, and bundle ID from `project.yml` (override with `CI_APP_TARGET`, `CI_SCHEME`, or `CI_BUNDLE_ID` in the workflow `env` if needed).

### 2. Sideloading to your own iPhone over USB with xtool on WSL

If you have a physical iPhone and want to build a SwiftPM app from Windows without GitHub Actions, [xtool](https://github.com/xtool-org/xtool) compiles and sideloads over USB from Linux or WSL. It has no iOS Simulator, and [Windows setup](https://github.com/xtool-org/xtool/blob/main/Documentation/xtool.docc/Installation-Linux.md) requires WSL, USBIPD (`usbipd-win`), `usbmuxd`, Swift 6.4, and an `Xcode.xip` downloaded from Apple.

## What comes out

`build` runs on every push to `main` and every pull request with no Apple account. Manual runs with **Sign** checked and `v*` tags also run `secrets` and `ship`.

| Job | Runner | Needs Apple account? | Artifact | What it proves |
| --- | --- | --- | --- | --- |
| `build` | `xcode-27` | No | `ios-simulator-screenshot` (`simulator.png`) | XcodeGen generated the `.xcodeproj`, `xcodebuild` passed unit and UI tests on an iPhone simulator, and the app launched and rendered SwiftUI views. |
| `build` | `xcode-27` | No | `ios-unsigned-app` (`HelloSwiftUI-unsigned.app.zip`) | Release `iphoneos` (`arm64`) archiving succeeded without signing. Cannot be installed on a standard iPhone until signed. |
| `secrets` | `ubuntu-slim` | Checks secrets first | None | Fails in seconds with the exact missing secret names before booking a macOS runner. |
| `ship` | `xcode-27` | Yes (US$99/year) | `ios-signed-ipa` (`App.ipa`, `dSYMs.zip`) + optional TestFlight upload | Signed Release `.ipa` archived with Xcode 27 and ready for TestFlight. |

## Signing and TestFlight from Windows (no Mac required)

To install on a real iPhone through [TestFlight](https://developer.apple.com/testflight/) (up to 100 internal and 10,000 external testers), you need an [Apple Developer Program](https://developer.apple.com/programs/) membership (US$99 a year). Before creating secrets, change `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` from `com.example.HelloSwiftUI` to a reverse-domain ID you own.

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
| Loose `.swift` files from Cursor or Codex fail in `xcodebuild` | `xcodebuild` needs an `.xcodeproj` and a shared scheme. `project.yml` defines the app, unit test, and UI test targets plus `scheme.testTargets`, and `ci/prepare.sh` runs `xcodegen generate` on macOS. | [XcodeGen ProjectSpec](https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md) |
| `xcodegen: command not found` on `xcode-27` | GitHub's `xcode-27` runner image does not preinstall XcodeGen. `ci/prepare.sh` installs it with `HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen`. | [GitHub `xcode-27` image](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md) |
| Default Xcode 27.1 only has `iPhone Duo`, and Xcode 27.3 is a Release Candidate | As of December 30, 2026, `xcode-27` ships finished Xcode 27.2 (with standard iOS 27.2 iPhones) alongside `Xcode_27.3_Release_Candidate.app`. `ci/xcode.sh 27` picks finished 27.2 today and switches to 27.3 once promoted, and `pick_iphone_simulator` merges duplicate `iOS 27.2` runtimes and avoids `iPhone Duo`. | [GitHub `xcode-27` image](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md) |
| Failed simulator test stalls CI for up to 10 minutes | Xcode 26 and 27 collect verbose `simctl diagnose` archives on test failures by default. `ci/simulator.sh` passes `-collect-test-diagnostics never` so failures return right away. | [Maestro#3633](https://github.com/mobile-dev-inc/Maestro/issues/3633) |
| `simulator.png` grabs a blank launch screen or post-test UI state | Taking a screenshot right after launch can grab the launch screen, and UI tests leave the app tapped. `ci/simulator.sh` terminates and relaunches the app cleanly, then waits for rendered pixels before capturing `ci-out/simulator.png`. | [Apple `simctl` workflow](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device) |
| `Permission denied` on `ci/*.sh` after editing on Windows | Windows NTFS does not track POSIX executable bits. Stage new or copied scripts with `git add --chmod=+x ci/*.sh`. | [Git `git-add --chmod`](https://git-scm.com/docs/git-add#Documentation/git-add.txt---chmod43-x) |
| `security import` rejects `.p12` with a wrong-password error on macOS | OpenSSL 3 defaults to AES-256-CBC encryption that macOS Keychain rejects. Export with `openssl pkcs12 -export -legacy`. | [OpenSSL `pkcs12` docs](https://docs.openssl.org/master/man1/openssl-pkcs12/) |
| Keychain locks mid-build during CI signing | New macOS keychains default to a 300-second timeout. `ci/sign-in.sh` creates an isolated 6-hour keychain (`-t 21600`), sets the key partition list, and installs profiles in Xcode 16+'s `~/Library/Developer/Xcode/UserData/Provisioning Profiles`. | [GitHub signing docs](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications), [Xcode 16 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-16-release-notes) |
| Simulator jobs crawl on GitHub's 3-core `xcode-27` runners | GitHub's December 2026 `xcode-27` image has open simulator load-spike reports on 3 vCPU / 7 GB runners. `ci/simulator.sh` compiles with `build-for-testing` before booting the simulator so `swiftc` runs at normal speed. | [actions/runner-images#15553](https://github.com/actions/runner-images/issues/15553) |

## What costs what

- **GitHub Actions (this template):** Free on standard macOS runners (`xcode-27`) and `ubuntu-slim` in **public repositories** ([GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)). Larger runners are billed even in public repositories. In **private repositories**, standard macOS runners cost **US$0.062 per minute** (`ubuntu-slim` is US$0.002 per minute), rounded up to whole minutes ([runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing)), drawing first from your monthly included allowance (US$12 on Free, about 193 macOS minutes; US$18 on Pro/Team; US$300 on Enterprise Cloud).
- **TestFlight and App Store distribution:** Requires the [Apple Developer Program](https://developer.apple.com/programs/) at **US$99 a year**. Not needed for tests, simulator screenshots, or unsigned device builds.
- **Other CI services:** [Apple Xcode Cloud](https://developer.apple.com/xcode-cloud/) includes 25 build hours a month with the US$99/year Apple Developer Program membership (100 hours/month for US$49.99), though setting up your first workflow requires opening the project in Xcode once ([workflow guide](https://developer.apple.com/documentation/xcode/configuring-your-first-xcode-cloud-workflow)). [Codemagic](https://codemagic.io/pricing/) includes 250 free macOS M2 build minutes a month for individuals (pay-as-you-go US$0.095/min on M2 or US$0.114/min on M4 after that).

## When you want a live iPhone simulator from Windows

We're [Roomier](https://roomier.dev), and we rent out Macs. CI screenshots show whether your app launched, not how a sheet animates or how a tap feels. When you or your coding agent want an interactive iPhone simulator without waiting on CI queues, you can rent a whole Mac mini M6 in Calgary (12 cores, 16 GB of memory, 245 GB of disk with 130 GB free, macOS 27, nobody else on it). Xcode 27.3, the iPhone simulator, Homebrew, Git, and Node.js are already on it, there is no ID check, and the macOS desktop opens straight in your browser on Windows.

From this project's folder (with Node.js 22+, Git with a commit, and the built-in Windows OpenSSH client), `npx -y roomier up` builds an Xcode project and opens it in the iPhone simulator in your browser, saving a screenshot locally. On December 30, 2026, we ran the core files (`project.yml`, `Sources/HelloApp.swift`, `Sources/ContentView.swift`) that way on our Mac mini M6, sent from a Mac (not from Windows): 40 seconds the first time with Xcode 27.3 on an iPhone 18 Pro simulator, and 20 seconds after changing one line. It costs US$139 a month and you can [leave any day and pay only for the days you had it](https://roomier.dev/mac/order?for=month&from=github), or US$59 a week or [US$15 a day](https://roomier.dev/mac/order?for=day&from=github) (a day or week ends by itself). You are a standard user by default (Xcode, the simulator, and Homebrew run without `sudo`; administrator rights are available if you say so when you order, same price, with less memory).

**This workflow on a Mac of your own:** it took 11 min 7 s on GitHub's standard Mac and 1 min 18 s on our Mac mini M6. After one changed line, it took 56 seconds there. One run each, without the wait for a Mac. [What was the same, and what wasn't](https://github.com/Meridian-15/ios-build-times/blob/main/whole-workflows/README.md). In a private repository, `npx -y roomier runner` connects a [rented M6](https://roomier.dev/mac/order?for=month&from=github), and `runs-on: roomier` sends the job there. In a public one, stay with GitHub's Macs: they're free.

## Pinned versions and what was tried

Checked December 30, 2026: **XcodeGen `2.49.1`** ([release](https://github.com/yonaskolb/XcodeGen/releases/tag/2.49.1)), **`xcode-27` runner** (macOS 27.0.1, finished Xcode 27.2 + iOS 27.2 simulators, `Xcode_27.3_Release_Candidate.app`; [image README](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)), `actions/checkout@v7.0.1`, and `actions/upload-artifact@v7.0.2`.

- **Checked offline (`ci/selftest.sh`):** syntax and permissions on all 11 scripts, Swift/test/`AGENTS.md` layout, `project.yml` parsing (iOS target preference, quotes, comments, `bundleIdPrefix`, overrides), `find_app_bundle` skipping `*-Runner.app`, `pick_iphone_simulator` merging duplicate `iOS 27.2` runtimes and avoiding `iPhone Duo`, `ci/secrets.sh` and `ci/upload.sh` validation, `ci/xcode.sh 27` RC skipping, mocked `ci/archive.sh` target-only signing patch and restore, and workflow permissions/build-before-boot order.
- **Built on our Mac mini M6:** core files (`project.yml`, `Sources/HelloApp.swift`, `Sources/ContentView.swift`) via `npx -y roomier up` sent from a Mac (timings above).
- **Ran on GitHub's `xcode-27`** ([December 30, 2026](https://github.com/Meridian-15/swiftui-ios-without-a-mac/actions/runs/52649893563)): `xcodegen generate`, the unit and UI tests, the simulator picture, and the unsigned `iphoneos` archive.
- **Not tried:** real Apple signing and TestFlight upload (`ship` job, requires a paid Apple Developer account) and `npx -y roomier up` sent from a Windows machine.

---

Made by [Roomier](https://roomier.dev), Meridian 15 Ltd., Calgary, Canada. Questions or corrections: hello@roomier.dev.

[MIT License](LICENSE). Not affiliated with Apple, Cursor, Anthropic, OpenAI, or GitHub. Apple, SwiftUI, Xcode, TestFlight, iPhone, and macOS are trademarks of Apple Inc. GitHub is a trademark of GitHub, Inc.
