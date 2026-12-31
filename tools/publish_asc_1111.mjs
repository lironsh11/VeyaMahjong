/**
 * Prepare (and with --submit, attach latest valid 1.1.11 build + submit for App Review)
 * LiShi Mahjong version 1.1.11 on App Store Connect with 100% immediate release
 * (AFTER_APPROVAL, no Phased Release) and full 20-locale ASO metadata from docs/STORE_LISTINGS.
 *
 *   node tools/publish_asc_1111.mjs                          # prepare 1.1.11 metadata + release settings
 *   node tools/publish_asc_1111.mjs --submit                 # attach latest valid 1.1.11 build and submit
 *   node tools/publish_asc_1111.mjs --submit --replace       # if an older version is still IN_REVIEW/WAITING_FOR_REVIEW, cancel it and submit 1.1.11
 */
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const { ascFetch } = await import(
  pathToFileURL('C:/Users/liron/PEND/mobile/scripts/app-store-connect-client.mjs').href
);

const APP_ID = '6824438042';
const VERSION = '1.1.11';
const MIN_UPLOAD_DATE = '2026-12-31T17:00:00Z';
const LISTING_DIR = path.resolve('docs/STORE_LISTINGS');
const SUBMIT = process.argv.includes('--submit');
const REPLACE = process.argv.includes('--replace');

const PRIVACY_EN = 'https://mahjong.bylishi.com/privacy/';
const PRIVACY_HE = 'https://mahjong.bylishi.com/he/privacy/';
const SUPPORT = 'https://mahjong.bylishi.com/contact/';
const MARKETING = 'https://mahjong.bylishi.com/';

const LOCALES = [
  ['en.md', 'en-US'],
  ['he.md', 'he'],
  ['ja.md', 'ja'],
  ['ko.md', 'ko'],
  ['de.md', 'de-DE'],
  ['fr.md', 'fr-FR'],
  ['es.md', 'es-ES'],
  ['pt-BR.md', 'pt-BR'],
  ['zh-Hant-TW.md', 'zh-Hant'],
  ['ru.md', 'ru'],
  ['it.md', 'it'],
  ['nl.md', 'nl-NL'],
  ['pl.md', 'pl'],
  ['tr.md', 'tr'],
  ['ar.md', 'ar-SA'],
  ['id.md', 'id'],
  ['th.md', 'th'],
  ['vi.md', 'vi'],
  ['hi.md', 'hi'],
  ['sv.md', 'sv'],
];

const REVIEW_NOTES = `What is new in 1.1.11:
- Calmer, timer-free Zen gameplay: removed the combo countdown timer (new timer-free Harmony Flow), removed Auto-Finish, calmer amber tray feedback, muted fail feedback, and a static gentle win bonus from level 5+.
- Smoother first minutes: launches straight into Level 1 with an inline guide (no 5-screen tutorial or pre-level popup), rebuilt Level 1-3 3D boards, progressive Home disclosure, and star calibration so a clean board earns at least 2 stars.
- Retention polish: cumulative never-resetting play days, earlier Bloom discoveries, interstitials starting at level 9 with spacing, notifications prompt at level 6, and native In-App Review at levels 12/28.

How to test quickly:
1. Launch: goes straight into Level 1 with a small inline tip; play levels 1-3 (2-layer 3D boards, no combo timer, no Auto-Finish button).
2. Win a level: win modal shows stars, score, Light, coins and next discovery without clipping or scrolling; Hebrew/Arabic RTL text is aligned cleanly.
3. Home: progressive sections appear as you complete levels (Daily from level 4, Standing from 8, Bloom/Star Chest from 5, Duet/Studio from 6).
4. Settings > Language to test any of the 20 supported languages (including Hebrew/Arabic RTL).

Ads: Unity LevelPlay (Meta Audience Network + Unity Ads + ironSource). Rewarded ads are opt-in; interstitials appear only after level wins from level 9+, paced.
Support: support@bylishi.com
Privacy: ${PRIVACY_EN}`;

function field(section, title) {
  const re = new RegExp(`### ${title}[^\\n]*\\n+\`\`\`text\\r?\\n([\\s\\S]*?)\\r?\\n\`\`\``);
  const match = section.match(re);
  if (!match) throw new Error(`Missing ${title}`);
  return match[1].replace(/\r\n/g, '\n').trim();
}

async function listingFrom(file) {
  const md = await readFile(path.join(LISTING_DIR, file), 'utf8');
  const apple = md.split('## Apple App Store')[1]?.split('## Notes')[0];
  if (!apple) throw new Error(`No Apple section in ${file}`);
  return {
    name: field(apple, 'Name'),
    subtitle: field(apple, 'Subtitle'),
    promotionalText: field(apple, 'Promotional text'),
    description: field(apple, 'Description'),
    keywords: field(apple, 'Keywords'),
    whatsNew: apple.includes("### What's New") ? field(apple, "What's New") : '',
  };
}

async function upsertAppInfoLocalization(appInfoId, locale, attributes) {
  const existing = await ascFetch(`/v1/appInfos/${appInfoId}/appInfoLocalizations?limit=50`);
  const loc = existing.data?.find((l) => l.attributes?.locale === locale);
  if (loc) {
    await ascFetch(`/v1/appInfoLocalizations/${loc.id}`, {
      method: 'PATCH',
      body: JSON.stringify({ data: { type: 'appInfoLocalizations', id: loc.id, attributes } }),
    });
    return loc.id;
  }
  const created = await ascFetch('/v1/appInfoLocalizations', {
    method: 'POST',
    body: JSON.stringify({
      data: {
        type: 'appInfoLocalizations',
        attributes: { locale, ...attributes },
        relationships: { appInfo: { data: { type: 'appInfos', id: appInfoId } } },
      },
    }),
  });
  return created.data.id;
}

async function ensureVersionLocalization(versionId, locale, attributes) {
  const existingRes = await ascFetch(`/v1/appStoreVersions/${versionId}/appStoreVersionLocalizations?limit=50`);
  const existing = existingRes.data?.find((l) => l.attributes?.locale === locale);
  if (existing) {
    await ascFetch(`/v1/appStoreVersionLocalizations/${existing.id}`, {
      method: 'PATCH',
      body: JSON.stringify({ data: { type: 'appStoreVersionLocalizations', id: existing.id, attributes } }),
    });
    return existing.id;
  }
  const created = await ascFetch('/v1/appStoreVersionLocalizations', {
    method: 'POST',
    body: JSON.stringify({
      data: {
        type: 'appStoreVersionLocalizations',
        attributes: { locale, ...attributes },
        relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: versionId } } },
      },
    }),
  });
  return created.data.id;
}

// 1. Ensure latest VALID 1.1.11 build exists FIRST (when --submit is passed) before touching any in-review version
let validBuild = null;
if (SUBMIT) {
  const buildsRes = await ascFetch(`/v1/builds?filter[app]=${APP_ID}&sort=-uploadedDate&limit=10&include=preReleaseVersion`);
  const builds = buildsRes.data || [];
  const preMap = new Map(
    (buildsRes.included || []).filter((x) => x.type === 'preReleaseVersions').map((x) => [x.id, x.attributes?.version]),
  );
  validBuild = builds.find((b) => {
    const preVer = preMap.get(b.relationships?.preReleaseVersion?.data?.id);
    const uploaded = b.attributes?.uploadedDate || '';
    return (
      b.attributes?.processingState === 'VALID' &&
      Date.parse(uploaded) >= Date.parse(MIN_UPLOAD_DATE) &&
      preVer === VERSION
    );
  });
  if (!validBuild) {
    const summary = builds.map((b) => `${b.attributes?.version}(${b.attributes?.processingState}, ${b.attributes?.uploadedDate})`).join(', ');
    throw new Error(`No VALID ${VERSION} build uploaded since ${MIN_UPLOAD_DATE}. Recent builds: ${summary}`);
  }
  console.log(`Found VALID ${VERSION} build ${validBuild.attributes.version} (${validBuild.id}, uploaded ${validBuild.attributes.uploadedDate})`);
}

// 2. Find or create editable 1.1.11 version (cancelling an older active review only if --replace is passed)
const EDITABLE = ['PREPARE_FOR_SUBMISSION', 'REJECTED', 'DEVELOPER_REJECTED', 'METADATA_REJECTED'];
const IN_REVIEW = ['WAITING_FOR_REVIEW', 'IN_REVIEW', 'PENDING_DEVELOPER_RELEASE', 'PROCESSING_FOR_APP_STORE'];
let versions = await ascFetch(`/v1/apps/${APP_ID}/appStoreVersions?limit=10`);
let busy = versions.data.find((v) => IN_REVIEW.includes(v.attributes?.appStoreState));

if (busy && REPLACE && ['WAITING_FOR_REVIEW', 'IN_REVIEW'].includes(busy.attributes?.appStoreState)) {
  console.log(`Cancelling active review for ${busy.attributes.versionString} (${busy.attributes.appStoreState}) so ${VERSION} can take its place...`);
  const activeSubs = await ascFetch(`/v1/apps/${APP_ID}/reviewSubmissions?filter[platform]=IOS&limit=10`);
  const cancelable = activeSubs.data?.find((s) => ['WAITING_FOR_REVIEW', 'IN_REVIEW', 'UNRESOLVED_ISSUES'].includes(s.attributes?.state));
  if (cancelable) {
    await ascFetch(`/v1/reviewSubmissions/${cancelable.id}`, {
      method: 'PATCH',
      body: JSON.stringify({ data: { type: 'reviewSubmissions', id: cancelable.id, attributes: { canceled: true } } }),
    });
    console.log(`Canceled reviewSubmission ${cancelable.id}`);
    await new Promise((r) => setTimeout(r, 3000));
    versions = await ascFetch(`/v1/apps/${APP_ID}/appStoreVersions?limit=10`);
    busy = versions.data.find((v) => IN_REVIEW.includes(v.attributes?.appStoreState));
  }
}

if (busy) {
  throw new Error(`Version ${busy.attributes.versionString} is already ${busy.attributes.appStoreState}`);
}

let version = versions.data.find((v) => EDITABLE.includes(v.attributes?.appStoreState));
if (!version) {
  console.log(`Creating App Store version ${VERSION}...`);
  version = (
    await ascFetch('/v1/appStoreVersions', {
      method: 'POST',
      body: JSON.stringify({
        data: {
          type: 'appStoreVersions',
          attributes: { platform: 'IOS', versionString: VERSION, releaseType: 'AFTER_APPROVAL' },
          relationships: { app: { data: { type: 'apps', id: APP_ID } } },
        },
      }),
    })
  ).data;
}

const infos = await ascFetch(`/v1/apps/${APP_ID}/appInfos?limit=5`);
const appInfo =
  infos.data.find((i) => EDITABLE.includes(i.attributes?.appStoreState)) ??
  infos.data[infos.data.length - 1];
console.log(`Using appInfo ${appInfo.id} (${appInfo.attributes?.appStoreState})`);

// Ensure versionString, copyright, and AFTER_APPROVAL (100% immediate release)
await ascFetch(`/v1/appStoreVersions/${version.id}`, {
  method: 'PATCH',
  body: JSON.stringify({
    data: {
      type: 'appStoreVersions',
      id: version.id,
      attributes: {
        versionString: VERSION,
        copyright: '2026 Liron Shiryon',
        releaseType: 'AFTER_APPROVAL',
      },
    },
  }),
});
console.log(`Version ${VERSION} (${version.id}) set to AFTER_APPROVAL`);

// Remove Phased Release so 100% of users get the update immediately
try {
  const ph = await ascFetch(`/v1/appStoreVersions/${version.id}/appStoreVersionPhasedRelease`);
  if (ph.data?.id) {
    await ascFetch(`/v1/appStoreVersionPhasedReleases/${ph.data.id}`, { method: 'DELETE' });
    console.log('Removed Phased Release (100% immediate rollout)');
  }
} catch {
  // no phased release set
}

// 3. Update all 20 locales (App Info + Version Localization)
for (const [file, locale] of LOCALES) {
  const item = await listingFrom(file);
  const privacy = locale === 'he' ? PRIVACY_HE : PRIVACY_EN;
  try {
    await upsertAppInfoLocalization(appInfo.id, locale, {
      name: item.name,
      subtitle: item.subtitle,
      privacyPolicyUrl: privacy,
    });
  } catch (e) {
    console.warn(`  [warn] appInfo ${locale}: ${e.message.split('\n')[0]}`);
  }
  await ensureVersionLocalization(version.id, locale, {
    description: item.description,
    keywords: item.keywords,
    promotionalText: item.promotionalText,
    ...(item.whatsNew ? { whatsNew: item.whatsNew } : {}),
    supportUrl: SUPPORT,
    marketingUrl: MARKETING,
  });
  console.log(`Updated ASC metadata for ${locale}`);
}

// 4. Review details
try {
  const existing = await ascFetch(`/v1/appStoreVersions/${version.id}/appStoreReviewDetail`);
  let phone = existing.data?.attributes?.contactPhone;
  if (!phone) {
    const pendVersions = await ascFetch('/v1/apps/6804446113/appStoreVersions?limit=1');
    const pendReview = await ascFetch(`/v1/appStoreVersions/${pendVersions.data[0].id}/appStoreReviewDetail`);
    phone = pendReview.data?.attributes?.contactPhone;
  }
  const reviewAttrs = {
    contactEmail: 'support@bylishi.com',
    contactFirstName: 'Liron',
    contactLastName: 'Shiryon',
    ...(phone ? { contactPhone: phone } : {}),
    demoAccountRequired: false,
    notes: REVIEW_NOTES,
  };
  if (existing.data?.id) {
    await ascFetch(`/v1/appStoreReviewDetails/${existing.data.id}`, {
      method: 'PATCH',
      body: JSON.stringify({ data: { type: 'appStoreReviewDetails', id: existing.data.id, attributes: reviewAttrs } }),
    });
  } else {
    await ascFetch('/v1/appStoreReviewDetails', {
      method: 'POST',
      body: JSON.stringify({
        data: {
          type: 'appStoreReviewDetails',
          attributes: reviewAttrs,
          relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: version.id } } },
        },
      }),
    });
  }
  console.log('Updated App Store Review details');
} catch (e) {
  console.warn('Review details warning:', e.message.split('\n')[0]);
}

if (!SUBMIT) {
  console.log(`ASC ${VERSION} metadata prepared (run with --submit once the new iOS build finishes processing).`);
  process.exit(0);
}

// 5. Attach build & submit via reviewSubmissions
console.log(`Attaching build ${validBuild.attributes.version} (${validBuild.id})...`);
await ascFetch(`/v1/appStoreVersions/${version.id}/relationships/build`, {
  method: 'PATCH',
  body: JSON.stringify({ data: { type: 'builds', id: validBuild.id } }),
});

const subs = await ascFetch(`/v1/apps/${APP_ID}/reviewSubmissions?filter[platform]=IOS&limit=10`);
let sub = subs.data?.find((s) => ['READY_FOR_REVIEW', 'UNRESOLVED_ISSUES'].includes(s.attributes?.state));
if (!sub) {
  sub = (
    await ascFetch('/v1/reviewSubmissions', {
      method: 'POST',
      body: JSON.stringify({
        data: {
          type: 'reviewSubmissions',
          attributes: { platform: 'IOS' },
          relationships: { app: { data: { type: 'apps', id: APP_ID } } },
        },
      }),
    })
  ).data;
}

const itemsRes = await ascFetch(`/v1/reviewSubmissions/${sub.id}/items`);
const hasVersion = itemsRes.data?.some((i) => i.relationships?.appStoreVersion?.data?.id === version.id);
if (!hasVersion) {
  await ascFetch('/v1/reviewSubmissionItems', {
    method: 'POST',
    body: JSON.stringify({
      data: {
        type: 'reviewSubmissionItems',
        relationships: {
          reviewSubmission: { data: { type: 'reviewSubmissions', id: sub.id } },
          appStoreVersion: { data: { type: 'appStoreVersions', id: version.id } },
        },
      },
    }),
  });
}

await ascFetch(`/v1/reviewSubmissions/${sub.id}`, {
  method: 'PATCH',
  body: JSON.stringify({
    data: {
      type: 'reviewSubmissions',
      id: sub.id,
      attributes: { submitted: true },
    },
  }),
});
console.log(`SUCCESS: ${VERSION} (build ${validBuild.attributes.version}) submitted for App Store Review!`);
