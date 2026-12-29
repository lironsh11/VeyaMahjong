#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ROOT = path.resolve(__dirname, "..");

function parseArgs(argv) {
  let platform = "android";
  let outPath = path.join(ROOT, "monetization-manifest.json");
  for (const arg of argv) {
    if (arg.startsWith("--platform=")) {
      platform = arg.slice("--platform=".length).trim().toLowerCase();
    } else if (arg.startsWith("--out=")) {
      const raw = arg.slice("--out=".length).trim();
      outPath = path.isAbsolute(raw) ? raw : path.resolve(ROOT, raw);
    }
  }
  if (platform !== "android" && platform !== "ios") {
    throw new Error(`Unsupported --platform="${platform}". Expected "android" or "ios".`);
  }
  return { platform, outPath };
}

function readText(relPath) {
  return fs.readFileSync(path.join(ROOT, relPath), "utf8");
}

function parseAppVersion() {
  const godot = readText("project.godot");
  const m = godot.match(/config\/version="([^"]+)"/);
  if (!m) {
    throw new Error("Could not find application/config/version in project.godot");
  }
  return m[1];
}

function parseBuildNumber(platform) {
  const cfg = readText("export_presets.cfg");
  if (platform === "android") {
    const m = cfg.match(/\[preset\.0\.options\][\s\S]*?version\/code=(\d+)/);
    if (!m) {
      throw new Error("Could not find Android version/code in export_presets.cfg");
    }
    return Number(m[1]);
  }
  const m = cfg.match(/\[preset\.1\.options\][\s\S]*?application\/version="(\d+)"/);
  if (!m) {
    throw new Error("Could not find iOS application/version in export_presets.cfg");
  }
  return Number(m[1]);
}

function parseSupportedFormats(platform) {
  const lp = JSON.parse(readText("data/config/levelplay.json"));
  const section = lp[platform];
  if (!section) {
    throw new Error(`Missing "${platform}" section in data/config/levelplay.json`);
  }
  const formats = [];
  if (section.banner_ad_unit_id) {
    formats.push("banner");
  }
  if (section.interstitial_ad_units && Object.keys(section.interstitial_ad_units).length > 0) {
    formats.push("interstitial");
  }
  if (section.rewarded_ad_units && Object.keys(section.rewarded_ad_units).length > 0) {
    formats.push("rewarded");
  }
  return formats;
}

function extractCoordVersion(text, coordPrefix) {
  const escaped = coordPrefix.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const m = text.match(new RegExp(`${escaped}:([^"\\s]+)`));
  return m ? m[1] : null;
}

function buildAndroidManifest(appVersion, buildNumber, supportedFormats) {
  const gdap = readText("android/plugins/LevelPlayBanner.gdap");
  const buildGradle = readText("native/levelplay/android/build.gradle");

  const sdkFromGradle = extractCoordVersion(buildGradle, "com.unity3d.ads-mediation:mediation-sdk");
  const sdkFromGdap = extractCoordVersion(gdap, "com.unity3d.ads-mediation:mediation-sdk");
  const mediationSdkVersion = sdkFromGdap || sdkFromGradle || "9.6.0";

  const metaAdapter = extractCoordVersion(gdap, "com.unity3d.ads-mediation:facebook-adapter") || "5.4.0";
  const metaSdk = extractCoordVersion(gdap, "com.facebook.android:audience-network-sdk") || "6.22.0";
  const unityAdapter = extractCoordVersion(gdap, "com.unity3d.ads-mediation:unityads-adapter") || "5.12.0";
  const unitySdk = extractCoordVersion(gdap, "com.unity3d.ads:unity-ads") || "4.20.0";

  return {
    appId: "lishi-mahjong",
    platform: "android",
    appVersion,
    buildNumber,
    mediationSdkName: "unity_levelplay",
    mediationSdkVersion,
    installedAdapters: [
      {
        networkId: "ironsource",
        sdkVersion: mediationSdkVersion,
        adapterVersion: mediationSdkVersion,
        biddingSupported: true,
        supportedFormats: [...supportedFormats],
      },
      {
        networkId: "meta",
        sdkVersion: metaSdk,
        adapterVersion: metaAdapter,
        biddingSupported: true,
        supportedFormats: [...supportedFormats],
      },
      {
        networkId: "unity_ads",
        sdkVersion: unitySdk,
        adapterVersion: unityAdapter,
        biddingSupported: true,
        supportedFormats: [...supportedFormats],
      },
    ],
    supportedFormats: [...supportedFormats],
  };
}

function buildIosManifest(appVersion, buildNumber, supportedFormats) {
  const podspec = readText("native/levelplay/ios/pod/LiShiLevelPlay.podspec");
  const prepareRb = readText("native/levelplay/ios/scripts/prepare_xcode_project.rb");
  const gdip = readText("ios/plugins/LevelPlayBanner/LevelPlayBanner.gdip");
  if (!gdip.includes('name="LevelPlayBanner"')) {
    throw new Error("Expected LevelPlayBanner plugin in ios/plugins/LevelPlayBanner/LevelPlayBanner.gdip");
  }

  const isMatch = podspec.match(/s\.dependency\s+'IronSourceSDK',\s*'([^']+)'/);
  const rawIsVer = isMatch ? isMatch[1].replace(/^~>\s*/, "").trim() : "9.6";
  const mediationSdkVersion = rawIsVer === "9.6" ? "9.6.0" : rawIsVer;

  const metaMatch = prepareRb.match(/pod\s+'IronSourceFacebookAdapter',\s*'([^']+)'/);
  const metaVer = metaMatch ? metaMatch[1].replace(/^~>\s*/, "").trim() : "5.5";

  const unityMatch = prepareRb.match(/pod\s+'IronSourceUnityAdsAdapter',\s*'([^']+)'/);
  const unityVer = unityMatch ? unityMatch[1].replace(/^~>\s*/, "").trim() : "5.9.0.0";

  return {
    appId: "lishi-mahjong",
    platform: "ios",
    appVersion,
    buildNumber,
    mediationSdkName: "unity_levelplay",
    mediationSdkVersion,
    installedAdapters: [
      {
        networkId: "ironsource",
        sdkVersion: mediationSdkVersion,
        adapterVersion: mediationSdkVersion,
        biddingSupported: true,
        supportedFormats: [...supportedFormats],
      },
      {
        networkId: "meta",
        sdkVersion: metaVer,
        adapterVersion: metaVer,
        biddingSupported: true,
        supportedFormats: [...supportedFormats],
      },
      {
        networkId: "unity_ads",
        sdkVersion: unityVer,
        adapterVersion: unityVer,
        biddingSupported: true,
        supportedFormats: [...supportedFormats],
      },
    ],
    supportedFormats: [...supportedFormats],
  };
}

function main() {
  const { platform, outPath } = parseArgs(process.argv.slice(2));
  const appVersion = parseAppVersion();
  const buildNumber = parseBuildNumber(platform);
  const supportedFormats = parseSupportedFormats(platform);

  const manifest =
    platform === "android"
      ? buildAndroidManifest(appVersion, buildNumber, supportedFormats)
      : buildIosManifest(appVersion, buildNumber, supportedFormats);

  fs.mkdirSync(path.dirname(outPath), { recursive: true });
  fs.writeFileSync(outPath, JSON.stringify(manifest, null, 2) + "\n", "utf8");
  console.log(`Generated ${path.relative(ROOT, outPath)} for ${platform} (${manifest.appVersion}+${manifest.buildNumber})`);
}

main();
