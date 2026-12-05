# Repeat & Crop: Mac App Store edition

A paid, sandboxed build of the same app, sold as one Universal Purchase for macOS and
(later) iPadOS under the bundle ID `com.tombigel.RepeatAndCrop`. The Homebrew edition stays
free and is built exactly as before by `build.sh`; nothing in this folder is used by it.

## What's here

| File | What it is |
| --- | --- |
| `RepeatAndCrop.xcodeproj` | macOS app target. Compiles `../Sources` by reference (a synchronized folder, so new files are picked up), minus `App/CommandLinePane.swift` and `App/CommandLineTool.swift`. Sets `APPSTORE` as a Swift active compilation condition. Min macOS 14. Hand-written to match `project.yml`. |
| `project.yml` | XcodeGen spec for the same project (`brew install xcodegen && xcodegen generate` to regenerate). |
| `Sources/CommandLinePane+AppStore.swift` | Stand-in for Settings ▸ Command Line & Agents: points to `brew install --cask repeat-and-crop` for the `repeatcrop` command and the agent skill. |
| `Info-AppStore.plist` | The root `Info.plist` plus `ITSAppUsesNonExemptEncryption = NO`; version, build, bundle ID and executable come from build settings (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`). |
| `RepeatAndCrop.entitlements` | App sandbox, user-selected files read-write, print. No network. |
| `ArtworkCheckHelper.entitlements` + `embed-check-helper.sh` | The artwork-check helper (see below): app sandbox + `inherit`. |
| `PrivacyInfo.xcprivacy` | No tracking, no data collected. Required-reason APIs: UserDefaults (`CA92.1`), file timestamps (`C617.1`, `3B52.1`). |

## Changes in `Sources/` (only under `#if APPSTORE`)

Only `Sources/Render/ArtworkCheck.swift` changed:

- **The artwork check runs in a helper that inherits the app's sandbox.** A sandboxed app can start
  child processes, but a child signed with its own `app-sandbox` entitlement and without
  `com.apple.security.inherit` is stopped at launch (SIGTRAP). This was tested: under a sandboxed
  parent the app's own binary died with signal 5, and the `inherit` copy answered normally. So the
  build phase copies the binary to `Contents/Helpers/RepeatAndCropCheck` and signs it with
  `ArtworkCheckHelper.entitlements` before Xcode signs the app. `ArtworkCheck.executable` uses it
  under `APPSTORE`. That doubles the binary in the bundle (about 2 × the executable's size). A
  smaller helper target with only `IO/`, `Render/` and `Core/` could replace it later.
- **`sandbox-exec` is skipped.** It can't nest inside the app sandbox, so it isn't even tried. The
  inherited sandbox replaces it: no network (there's no network entitlement), no file writes outside
  the app's container. It is looser than the `sandbox-exec` profile in one way: the helper may start
  other programs. The time, memory and CPU limits are unchanged.
- **The "app was updated, restart" check watches the helper's file**, since that's what runs.

The command-line install (symlinks, `do shell script … with administrator privileges`, a login
shell for `PATH`) is not compiled in at all: the two files that do it are left out of the target.
The built binary contains no `do shell script` or `sandbox-exec` strings. `repeatcrop skill install`
still exists in the CLI code, but a sandboxed binary can't write to `~/.claude`, and nothing in the
app calls it. Help ▸ Use with AI Agents only opens the docs, so it stays.

## Checked

- `xcodebuild -project appstore/RepeatAndCrop.xcodeproj -scheme RepeatAndCrop -configuration Release CODE_SIGNING_ALLOWED=NO build`
  succeeds (add `-destination 'generic/platform=macOS'` for arm64 + x86_64, as an archive does).
- Signed ad hoc with `RepeatAndCrop.entitlements`, the app launches sandboxed (its container appears in
  `~/Library/Containers`) and opens a `.repeatcrop` package. Inside the sandbox it rendered that package
  to a PDF, refused to read `/etc/hosts` (`load_failed`), and couldn't write to `~/Desktop`
  (permission error). Export through the save panel and Print were **not** clicked through in the UI
  (the screen-control approval timed out). Check them once by hand.
- `BUILD_ONLY=1 ./build.sh` and `./Tests/run.sh` pass unchanged.

## Known gaps before submitting

1. **Linked artwork ("Link to the File Instead…", JSON projects with `source.path`).** In the sandbox,
   opening a project grants access to that one file only, not its folder. Artwork embedded in a
   package works. Linked artwork works during the session where the user picked it in the open panel,
   but after reopening it shows as unreadable. Fix options:
   (a) when a linked file can't be read, ask for the project's folder with an `NSOpenPanel`
   (directory, preselected), then store an app-scoped security-scoped bookmark
   (`com.apple.security.files.bookmarks.app-scope` entitlement) keyed by the folder path, and resolve
   it with `startAccessingSecurityScopedResource()` in `Workspace` before `ArtworkLoader` reads;
   (b) in the App Store edition, hide Link to the File Instead and always embed. (b) is simpler and
   needs no new entitlement. Projects made by the Homebrew edition or CLI still need (a) to open their
   linked files.
2. **Sync through iCloud Drive.** `Sync.iCloudDrive` is `~/Library/Mobile Documents/com~apple~CloudDocs`,
   which the sandbox maps into the container, where it doesn't exist. So the switch is disabled and
   says "Turn on iCloud Drive in System Settings", which is wrong here. Fix: under `APPSTORE`, add the
   iCloud Documents capability (container `iCloud.com.tombigel.RepeatAndCrop`, which needs the
   provisioning profile), use `FileManager.url(forUbiquityContainerIdentifier:)/Documents`, and
   declare `NSUbiquitousContainers` in `Info-AppStore.plist` so it shows in iCloud Drive. That folder
   is different from the Homebrew edition's (`iCloud Drive/Repeat & Crop`), so the two editions won't
   sync with each other unless the Homebrew edition moves too. Or hide the Sync section in this
   edition and keep Export/Import, which already works through save/open panels.
3. **Presets aren't shared with the Homebrew CLI.** The App Store app keeps `presets.json` in its
   container (`~/Library/Containers/com.tombigel.RepeatAndCrop/Data/Library/Application Support/RepeatAndCrop/`).
   The CLI uses `~/Library/Application Support/RepeatAndCrop/`. Settings ▸ Export/Import bridges them.
   An app group container shared by both editions would fix it, but it needs the Homebrew edition's
   signature to carry the same app group.
4. **Not yet on this branch:** `main` has uncommitted work that adds `Sources/App/Restart.swift`
   (relaunch through `/bin/sh` and `open`). Check it in the sandbox after merging. The child shell
   inherits the sandbox, and `open` should still work. The App Store updates apps itself, so the
   "restart after an update" message can stay.
5. Version: `MARKETING_VERSION` is 0.1.0, like the root `Info.plist`. Bump both together, or the
   App Store version separately.

## Manual steps (App Store Connect and certificates)

1. **Agreements, tax and banking:** accept the Paid Apps Agreement, fill in banking and the tax
   forms (App Store Connect ▸ Business).
2. **App Store Small Business Program:** enroll (15% commission). Takes effect on the next fiscal
   period after approval.
3. **EU Digital Services Act trader status:** declare it (a paid app makes you a trader). Address,
   phone and email are shown on the EU storefront.
4. **App ID:** in Certificates, Identifiers & Profiles, register `com.tombigel.RepeatAndCrop` (explicit),
   with iCloud only if gap 2 goes that way.
5. **App Store Connect record:** new app, platform macOS, bundle ID `com.tombigel.RepeatAndCrop`, SKU,
   primary category Graphics & Design, price tier. For **Universal Purchase**, the later iPadOS app is
   added as a second platform *to this same record* with the same bundle ID, so don't create a separate
   iOS record.
6. **Certificates:** Apple Distribution (signs the app) and Mac Installer Distribution (signs the
   `.pkg` uploaded to the App Store). Xcode ▸ Settings ▸ Accounts ▸ Manage Certificates can create both.
7. **Provisioning profile:** Mac App Store Connect distribution profile for the App ID. Automatic
   signing creates it once `DEVELOPMENT_TEAM` is set. Set it in the project, or pass
   `DEVELOPMENT_TEAM=SS3U9B8N94` on the command line.
8. **Metadata:** screenshots (Mac: 16:10, e.g. 2880×1800 or 1440×900; the `REPEATCROP_OPEN_POPOVER`
   hooks help), description, keywords, support URL, **privacy policy URL** (required: a page on the
   docs site saying the app collects nothing and makes no network connections), App Privacy answers
   ("Data Not Collected"), age rating.
9. **Review notes:** explain that the app runs a copy of itself (`Contents/Helpers/RepeatAndCropCheck`)
   to read and test-draw untrusted artwork with time and memory limits, and that the command line
   comes with the free Homebrew edition.
10. **Archive and upload:**

    ```bash
    cd appstore
    xcodebuild -project RepeatAndCrop.xcodeproj -scheme RepeatAndCrop -configuration Release \
      -destination 'generic/platform=macOS' -archivePath build/RepeatAndCrop.xcarchive \
      DEVELOPMENT_TEAM=SS3U9B8N94 archive
    cat > build/ExportOptions.plist <<'EOF'
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
      <key>method</key><string>app-store-connect</string>
      <key>destination</key><string>upload</string>
      <key>teamID</key><string>SS3U9B8N94</string>
    </dict></plist>
    EOF
    xcodebuild -exportArchive -archivePath build/RepeatAndCrop.xcarchive \
      -exportOptionsPlist build/ExportOptions.plist -exportPath build/export -allowProvisioningUpdates
    ```

    Or open the archive in Xcode's Organizer and use Distribute App ▸ App Store Connect. Test it
    first through TestFlight for Mac.

## For the iPad target later (not started)

AppKit is used in: `App/BottomBar`, `Credits`, `DocumentTitle`, `EdgeColor`, `Export`, `Fields`,
`KeyboardFocus`, `ProjectWindow`, `RepeatAndCropApp`, `SettingsSync`, `SettingsPanes`, `SheetView`,
`SheetMenu`, `SizePopover`, `Workspace`, `CommandLinePane`/`CommandLineTool` (Mac only anyway),
`main.swift`, and in the shared rendering code:

- `Render/PDFRenderer.swift` and `Render/ArtworkCheck.swift` draw SVG through `NSImage` (CoreSVG).
  iPadOS needs another SVG path (`UIImage` can't load arbitrary SVG data).
- `IO/SVG.swift` and `IO/SVGEntities.swift` use `XMLDocument`, which is macOS-only Foundation. iPadOS needs a different parser,
  e.g. `XMLParser` with the same entity checks.
- `ArtworkCheck` runs a helper **process**. iPadOS can't start processes, so the per-artwork time and
  memory budget needs another design: in-process with cancellation, or an app extension.
- `main.swift` (CLI dispatch) and `CLI.swift` / `SkillCommand.swift` are Mac only.

`Core/`, `Model/`, `Presets/`, `IO/Package.swift`, `IO/Inspect.swift` (ImageIO + Core Graphics; its
SVG case goes through `SVG.parse`) and `Render/OutputFormats.swift` should build for iPadOS once the
SVG parser does.
