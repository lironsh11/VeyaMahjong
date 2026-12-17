# iOS build

## Status (2026-10-19)

| Step | Result |
|---|---|
| iOS preset (`iOS`, Xcode project only) | Configured: bundle id `com.lishimahjong.app`, **min iOS 15.0** (raised from 14.0: StoreKit 2 and the Meta Audience Network adapter need 15), arm64, 1024 px icon, ivory launch background, plugins `LevelPlayBanner` + `LiShiStoreKit` enabled, Info.plist additions (ATT text, SKAdNetwork ids) |
| Ads plugin `LevelPlayBanner` (banner, rewarded, interstitial, test suite, metadata, time zone, ATT) | Source written: `native/levelplay/ios/`. **Not compiled on this Windows machine**; compiled and linked only by the CI workflow `.github/workflows/ios.yml`. The Google UMP removal (2026-10-19) has **not been compiled yet** either: run the CI workflow |
| IAP plugin `LiShiStoreKit` (StoreKit 2) + `scripts/services/iap/AppStoreProvider.gd` | Source written: `native/storekit/ios/`. Same status: compiled by CI only, never run on a device |
| Export with the real Team ID | Git keeps `application/app_store_team_id=""`. TestFlight CI patches team `7BLH4NFZDD` in the checkout only. The unsigned compile check still uses a dummy id |
| Signing and TestFlight | GitHub Actions **iOS — Godot TestFlight** and Codemagic workflow of the same name. Needs the three App Store Connect API secrets and an App Store Connect app for `com.lishimahjong.app`. See `.github/GITHUB_ACTIONS_SETUP.md` |

No signed iOS binary has been produced yet. The pipeline that produces one is in the repo.

## How the native side is put together

Godot's `.gdip` iOS plugins are static libraries compiled against the **engine headers**, and
Godot's iOS export has no CocoaPods support. The ad and store SDKs are only distributed through
CocoaPods, so each plugin is split in two:

| Part | Where | Built by | Contains |
|---|---|---|---|
| Godot glue (`.gdip` + `.debug/.release.xcframework`) | `ios/plugins/LevelPlayBanner/`, `ios/plugins/LiShiStoreKit/` (sources in `native/*/ios/godot/`) | `native/levelplay/ios/build.sh`, `native/storekit/ios/build.sh` | The `LevelPlayBanner` / `LiShiStoreKit` singletons. Only Godot + Foundation, no SDK headers |
| SDK bridge (local CocoaPod) | `native/levelplay/ios/pod` (`LiShiLevelPlay`, Objective-C), `native/storekit/ios/pod` (`LiShiStoreKitBridge`, Swift) | Xcode, after `pod install` | All LevelPlay / ATT / StoreKit 2 calls. The pod is not named `LiShiStoreKit` because that is the Godot xcframework |

The Podfile in the exported project pulls:
- `IronSourceSDK ~> 9.6` (LevelPlay, `LPM*` API) through `LiShiLevelPlay`
- `IronSourceFacebookAdapter ~> 5.5`, which pulls `FBAudienceNetwork` 6.22 (iOS 15+). Meta is a
  LevelPlay bidder only; its placement ids live in the LevelPlay dashboard.
- `IronSourceUnityAdsAdapter 5.9.0.0`, which pulls `UnityAds` (iOS 15+). Unity Ads is a LevelPlay
  bidder only; its placement ids live in the LevelPlay dashboard.

The `.xcframework` binaries are build outputs: `ios/plugins/.gitignore` keeps them out of git.

## Steps on a Mac (owner)

1. Install Godot 4.7.2 + export templates, Xcode 26 or later, CocoaPods (`brew install cocoapods`)
   and scons (`pip3 install scons`; only needed to generate engine headers once).
2. Build the two plugins. The first run clones Godot 4.7.2 into `~/.cache/lishi-godot` and
   generates its headers (a few minutes). Set `GODOT_TAG` if you use other templates; the
   plugins **must** match the template version.
   ```bash
   bash native/levelplay/ios/build.sh
   bash native/storekit/ios/build.sh
   ```
3. Set `application/app_store_team_id` (Editor → Project → Export → iOS). Keep signing identities
   and profiles out of git.
4. Export the Xcode project, then prepare it (Podfile, `$(inherited)` fixes, localized ATT text,
   shared scheme, `pod install`):
   ```bash
   godot --headless --export-debug "iOS" ~/lishi-ios/LiShiMahjong.ipa
   bash native/levelplay/ios/scripts/prepare_xcode_project.sh ~/lishi-ios
   ```
   Repeat step 4 after every export: the export rewrites the project.
5. Open **`LiShiMahjong.xcworkspace`** (not the `.xcodeproj`), choose the team and run on a
   device.
6. Review `PrivacyInfo.xcprivacy` and the App Privacy answers. With ads, ATT and IAP this build
   is **no longer "Data Not Collected"**. Declare at least Identifiers (device ID / IDFA when ATT
   allows), Usage Data (advertising data, product interaction), Purchases, and Tracking = yes.
   LevelPlay and Meta ship their own privacy manifests; the app's own
   `privacy/*` preset options may also need tracking domains.
7. Archive and upload to App Store Connect, then test via TestFlight (internal, then external).

## CI build check (`.github/workflows/ios.yml`)

On a GitHub macOS runner, the workflow:
1. installs Godot 4.7.2 and its templates;
2. builds both plugins;
3. exports the Xcode project (release) with a dummy Team ID (CI checkout only, never committed;
   override with the repository variable `IOS_DUMMY_TEAM_ID`);
4. compiles an arm64 simulator `libgodot` (the stock template slice is x86_64) and links it in;
5. runs `prepare_xcode_project.sh` with `LISHI_SIMULATOR_ARM64=1` so Meta's device slice is
   not on the simulator link path;
6. runs `xcodebuild` for the arm64 iOS Simulator with `CODE_SIGNING_ALLOWED=NO`;
7. checks that the app bundle has the plist keys, the 10 `InfoPlist.strings` files and the
   linked plugin symbols.

It catches compile and link errors only. It does not show ads, run consent, ATT or purchases,
and it does not check the Godot ↔ plugin ABI at runtime. That needs a device.

## Appetize

**iOS — Godot Appetize** on GitHub Actions builds an unsigned **arm64** Simulator `.app` with LevelPlay and Meta linked (Appetize runs that on Apple Silicon, which is where ads can appear). The stock template simulator library is x86_64-only, so the workflow compiles an arm64 simulator `libgodot` and lips it into the xcframework before linking. The optional Appetize zip on the TestFlight workflow is still x86_64 with stub ads. `LiShiMahjong.app` sits at the zip root. No App Store Connect secrets. Details: `.github/GITHUB_ACTIONS_SETUP.md`.

## TestFlight CI (GitHub Actions and Codemagic)

Manual workflow **iOS — Godot TestFlight** (`.github/workflows/ios-testflight.yml` and
`codemagic.yaml`). It builds both plugins, exports the Xcode project, installs CocoaPods,
signs with an App Store profile created from the API key, archives, and uploads the IPA.
Setup, the three secret names, and how to run it: `.github/GITHUB_ACTIONS_SETUP.md`.

**iOS — Godot Appetize** builds an unsigned Simulator `.app` and does not need those secrets.

## Info.plist additions

These live in `export_presets.cfg` → `[preset.1.options]` → `application/additional_plist_content`.

| Key | Value / note |
|---|---|
| `NSUserTrackingUsageDescription` | English base text. Localized for en, he, ja, ko, de, fr, es, pt-BR, zh-Hant, ru through `native/levelplay/ios/InfoPlist/<lang>.lproj/InfoPlist.strings`. Godot only writes `InfoPlist.strings` when a project uses Godot translations, and this game uses its own JSON localization, so `prepare_xcode_project.sh` adds them as a localized resource. Godot locale `zh-Hant-TW` maps to Apple's `zh-Hant` |
| `FacebookAppID` / `FacebookClientToken` | Meta Audience Network app id and client token (same values as Android `LevelPlayBanner` `strings.xml`). Required for the Meta bidder on iOS since FAN SDK 6.14; without them Meta returns no fill |
| `SKAdNetworkItems` | `su67r6k2v3` (ironSource / LevelPlay); `v9wttpbfk9` and `n38lu8286q` (Meta). Add the ids of every other network enabled later in LevelPlay ([SKAdNetwork ID manager](https://docs.unity.com/en-us/grow/levelplay/sdk/ios/skadnetwork-id-manager)) |
| `NSAdvertisingAttributionReportEndpoint` | `https://postbacks-is.com` (ironSource) |

## Consent and ATT order

Follows docs/NATIVE_ADS_API.md, as driven by `PrivacyService`:
1. Consent first: the game's own dialog (`scripts/ui/ConsentDialog.gd`) on Europe/UK devices
   (OS locale region or `device_time_zone()`, see docs/MONETIZATION.md); elsewhere `not_required`
   is recorded without a dialog.
2. After the consent answer, `request_tracking_authorization()`, which shows the system ATT prompt. If the app is not
   active yet, the request waits for `UIApplicationDidBecomeActive`.
3. After the ATT result, the plugin calls Meta's `FBAdSettings setAdvertiserTrackingEnabled:`
   (authorized = YES).
   - It calls it through the Objective-C runtime because the method is deprecated: Meta reads the
     ATT status itself on iOS 17+.
   - It sets the flag again before LevelPlay init.

Personalized ads follow consent: `LPMPrivacySettings setGDPRConsent:` is set from
`set_personalized`. No IAB TCF strings are written (no UMP, no `GADApplicationIdentifier`).

## StoreKit (in-app purchases)

- **Provider:** `AppStoreProvider.gd`, StoreKit 2. It does not use the godot-ios-plugins
  `inappstore`, for three reasons:
  - `inappstore` is StoreKit 1;
  - it finishes transactions by product id;
  - it can only list ownership through `restoreCompletedTransactions`, so startup sync and refund
    revocation would be unsafe.
- **Consumables** (`coins_s/m/l`) are finished only in `consume()`, after IAPService saved the
  grant. Unfinished ones are replayed on the next sync, and the ledger prevents double grants.
- **Non-consumables** (`remove_ads`, `theme_bundle`, `starter_bundle`) are finished in
  `acknowledge()`.
- **Startup sync** reads `Transaction.currentEntitlements` and `Transaction.unfinished` silently.
  Refunded items disappear and are revoked.
- **Restore** runs `AppStore.sync()` first, which may show the Apple Account sign-in sheet.
- **Wiring:** IAPService must select `AppStoreProvider` on iOS:
  `elif OS.has_feature("ios") and AppStoreProvider.is_available(): provider = AppStoreProvider.new()`.
  The main session owns `IAPService.gd`.

## Owner TODOs

1. **Apple Team ID** in the iOS preset (and approve the bundle id `com.lishimahjong.app`).
2. **App Store Connect in-app purchases:** created and Ready to Submit. `app_store_id` in
   `products.json` matches the product id. A new iOS build is required before TestFlight can
   show them; builds 4 and 5 were uploaded while the ids were empty.

   | Product id | Type | Price |
   |---|---|---|
   | `remove_ads` | Non-Consumable | $3.99 |
   | `theme_bundle` | Non-Consumable | $2.99 |
   | `starter_bundle` | Non-Consumable | $4.99 |
   | `coins_s` | Consumable | $1.99 |
   | `coins_m` | Consumable | $4.99 |
   | `coins_l` | Consumable | $9.99 |

   Accept the Paid Apps agreement and fill in banking/tax, or StoreKit returns no products.
3. **Sandbox tester:** App Store Connect → Users and Access → Sandbox. On the device, sign in
   under Settings → Developer → Sandbox Apple Account, then test buy, cancel, Ask to Buy
   (pending), restore on a second device, and a refund (revocation).
4. **LevelPlay iOS app** (app key `29de696ad`, App Store–linked): the rewarded and interstitial
   ad units are in `data/config/levelplay.json` → `ios`, and Meta bidding uses these placements
   where instances exist (banner + rewarded_bonus_coins; bloom/interstitial Meta may still need
   a dashboard add if ERR-1401 blocks the API):

     | Ad unit | Meta placement id |
     |---|---|
     | banner | `2738184516598537_2738184556598533` |
     | rewarded_bonus_coins | `2738184516598537_2739141546502834` |
     | rewarded_bloom_bonus | `2738184516598537_2739141389836183` |
     | interstitial_level_complete | `2738184516598537_2739141229836199` |
5. **App Privacy / privacy manifest answers** (see step 6 above) and the age rating (ads).

## iOS-specific QA to run

- Safe areas (notch, Dynamic Island, home indicator) **with the banner**: it sits above the home
  indicator, and the game's bottom margin grows only after a real fill.
- Full-screen ads: the banner must stay correct after closing; rewarded must grant once.
- ATT prompt text per language, shown after the consent answer.
- In-game consent dialog: set the device region to Germany (Settings → General → Language &
  Region), fresh install: the dialog appears once; Decline still shows (non-personalized) ads;
  Settings → Privacy choices shows the state. Region United States with a non-European time zone:
  no dialog.
- Audio interruption (call, Siri, headphone unplug) and audio after a full-screen ad.
- Background/foreground saving and haptics (`Input.vibrate_handheld` on iPhone).
- CJK and Hebrew rendering with system fonts, VoiceOver behaviour (see QA_MATRIX accessibility
  notes), iPad layout (portrait; banner 320x50 centred on wide screens).

## Custom engine template (optional, `IOS_CUSTOM_TEMPLATE=1`)

Since 1.0.0 the pipeline can build LiShi Mahjong's own iOS export template instead of using the
stock one: 3D, XR, networking and import-only modules are switched off and the engine is
optimised for size (`tools/godot_build/lishi_ios_custom.py`). The stock template is the same
binary every Godot iOS game ships, including another Godot game on this developer account, and
App Review has cited binary similarity under Guideline 4.3(a) for other engines.

- **Enable:** set `IOS_CUSTOM_TEMPLATE=1` in the Codemagic environment group or the GitHub
  Actions workflow env. Off by default: without it nothing changes.
- **What runs:** `.github/scripts/build-godot-ios-template.sh` builds `template_debug` and
  `template_release` (arm64) from the Godot source in `~/.cache/lishi-godot/<tag>` before the
  plugins, then `ci_patch_export_presets_ios_custom_template` sets `custom_template/*` in the iOS
  preset for that build only (the file in git is unchanged).
- **Time:** about 25-40 minutes the first time on a Mac mini M2 (run it once as its own build if
  the 120-minute limit is tight); cached afterwards, keyed by the tag and the profile file.
- **Before shipping it:** full TestFlight pass (levels, Play Together, Board Studio, the daily,
  music, Hebrew, sandbox purchases, ads) and no `Cannot get class` / missing-module errors in the
  device log. If something is missing, re-enable that module in the profile.
- **Not used for** the simulator/Appetize builds (Godot can't build simulator templates from
  source); they keep the stock template.
