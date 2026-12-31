/**
 * Update Google Play listings (21 locales) and publish signed AAB (1.1.12, versionCode 25)
 * to production (100% rollout, inAppUpdatePriority=5) with localized release notes.
 *   node tools/publish_play_1112.mjs build/android/LiShiMahjong.aab
 */
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';

const req = createRequire('C:/Users/liron/PEND/mobile/package.json');
const { google } = req('googleapis');
const { loadStoreSecrets, requireStoreSecret } = await import(
  pathToFileURL('C:/Users/liron/PEND/mobile/scripts/load-store-secrets.mjs').href
);

const PACKAGE = 'com.lishimahjong.app';
const LISTING_DIR = path.resolve('docs/STORE_LISTINGS');
const LOCALE_MAP = {
  'en-US': 'en',
  'iw-IL': 'he',
  'ja-JP': 'ja',
  'ko-KR': 'ko',
  'de-DE': 'de',
  'fr-FR': 'fr',
  'es-ES': 'es',
  'es-419': 'es',
  'pt-BR': 'pt-BR',
  'zh-TW': 'zh-Hant-TW',
  'ru-RU': 'ru',
  'it-IT': 'it',
  'nl-NL': 'nl',
  'pl-PL': 'pl',
  'tr-TR': 'tr',
  'ar': 'ar',
  'id': 'id',
  'th': 'th',
  'vi': 'vi',
  'hi-IN': 'hi',
  'sv-SE': 'sv',
};

const aab = process.argv[2] || 'build/android/LiShiMahjong.aab';
if (!fs.existsSync(aab)) throw new Error(`AAB not found: ${aab}`);

function field(section, title) {
  const m = section.match(new RegExp(`### ${title}[^\\n]*\\n+\`\`\`text\\r?\\n([\\s\\S]*?)\\r?\\n\`\`\``));
  if (!m) throw new Error(`Missing ${title}`);
  return m[1].replace(/\r\n/g, '\n').trim();
}

function readLocale(file) {
  const md = fs.readFileSync(path.join(LISTING_DIR, `${file}.md`), 'utf8');
  const play = md.split('## Google Play')[1]?.split('## Apple App Store')[0];
  if (!play) throw new Error(`${file}.md missing Google Play section`);
  const title = field(play, 'App name');
  const shortDescription = field(play, 'Short description');
  const fullDescription = field(play, 'Full description');
  const rm = play.match(/### Release notes ([0-9.]+)[^\n]*\n+```text\r?\n([\s\S]*?)\r?\n```/);
  if (!rm) throw new Error(`${file}.md missing Release notes`);
  return {
    listing: { title, shortDescription, fullDescription },
    version: rm[1],
    releaseNotes: rm[2].replace(/\r\n/g, '\n').trim(),
  };
}

const secrets = loadStoreSecrets();
const auth = new google.auth.GoogleAuth({
  keyFile: requireStoreSecret(secrets, 'GOOGLE_PLAY_SERVICE_ACCOUNT_JSON'),
  scopes: ['https://www.googleapis.com/auth/androidpublisher'],
});
const ap = google.androidpublisher({ version: 'v3', auth });

const { data: edit } = await ap.edits.insert({ packageName: PACKAGE });
let committed = false;
try {
  // 1. Update store listings in all 21 Play locales
  const { data: current } = await ap.edits.listings.list({ packageName: PACKAGE, editId: edit.id });
  const have = new Map((current.listings ?? []).map((l) => [l.language, l]));
  const notes = [];
  let version = '';

  for (const [language, file] of Object.entries(LOCALE_MAP)) {
    const info = readLocale(file);
    version = info.version;
    notes.push({ language, text: info.releaseNotes });
    const old = have.get(language);
    const changed =
      !old ||
      old.title !== info.listing.title ||
      old.shortDescription !== info.listing.shortDescription ||
      old.fullDescription !== info.listing.fullDescription;
    if (changed) {
      const fn = old ? 'patch' : 'update';
      await ap.edits.listings[fn]({
        packageName: PACKAGE,
        editId: edit.id,
        language,
        requestBody: { language, ...info.listing },
      });
      console.log(`[Listing] ${old ? 'updated' : 'created'} ${language}`);
    } else {
      console.log(`[Listing] ${language} up to date`);
    }
  }

  // 2. Upload signed AAB
  console.log(`[Bundle] uploading ${aab} (${(fs.statSync(aab).size / 1048576).toFixed(1)} MB)...`);
  const up = await ap.edits.bundles.upload({
    packageName: PACKAGE,
    editId: edit.id,
    media: { mimeType: 'application/octet-stream', body: fs.createReadStream(aab) },
  });
  const code = String(up.data.versionCode);
  console.log(`[Bundle] uploaded versionCode ${code}`);

  // 3. Release to production at 100% rollout + max inAppUpdatePriority (5)
  await ap.edits.tracks.update({
    packageName: PACKAGE,
    editId: edit.id,
    track: 'production',
    requestBody: {
      track: 'production',
      releases: [
        {
          name: `${version} (${code})`,
          status: 'completed',
          versionCodes: [code],
          releaseNotes: notes,
          inAppUpdatePriority: 5,
        },
      ],
    },
  });

  await ap.edits.commit({ packageName: PACKAGE, editId: edit.id });
  committed = true;
  console.log(`SUCCESS: committed ${version} (${code}) to Google Play production (100% rollout, priority 5)`);
} finally {
  if (!committed) {
    await ap.edits.delete({ packageName: PACKAGE, editId: edit.id }).catch(() => {});
  }
}
