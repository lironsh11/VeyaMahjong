/**
 * Prepare (and with --submit, attach latest valid build + submit for App Review)
 * LiShi Mahjong version 1.1.5 on App Store Connect with 100% immediate release
 * (AFTER_APPROVAL, no Phased Release), full 10-locale ASO metadata from docs/STORE_LISTINGS,
 * and the new piggy_bank / bloom_pass IAPs.
 *
 *   node tools/publish_asc_115.mjs            # prepare 1.1.5 metadata + release settings
 *   node tools/publish_asc_115.mjs --submit   # attach latest valid build (>5) and submit for review
 */
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const { ascFetch } = await import(
  pathToFileURL('C:/Users/liron/PEND/mobile/scripts/app-store-connect-client.mjs').href
);

const APP_ID = '6824438042';
const VERSION = '1.1.5';
const LISTING_DIR = path.resolve('docs/STORE_LISTINGS');
const SUBMIT = process.argv.includes('--submit');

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
];

const REVIEW_NOTES = `What is new in 1.1.5:
- Core loop polish: Auto-Finish cascade when all remaining tiles are unobstructed, Golden Pairs (+15 bonus coins from level 8), Mystery Tiles (from level 101), and Harmony Flow combo bonuses.
- Retention & Meta: 7-day Login Calendar, Lucky Blossom Spin (1 free daily + optional rewarded ad spins), Star Chests (every 20 stars), 36-card Blossom Album across 6 worlds, interactive Garden Harvest, and offline Weekend Rush (x1.5 coins).
- New optional IAPs: Jade Piggy Bank (piggy_bank, consumable) and monthly 20-tier Bloom Pass VIP (bloom_pass, consumable, also disables forced ads during the active month). Both are READY_TO_SUBMIT with StoreKit 2.
- Optional local reminders via UNUserNotificationCenter (asked only after level 3/4, toggleable in Settings).

How to test quickly:
1. Launch, tap Skip on tutorial (or play level 1-3).
2. Home > Daily Gift & Spin, Star Chest, Bloom Pass, and Shop (all products load via StoreKit 2).
3. Play Together (2 players, 1 phone) and Board Studio (e.g. code LS-5VSW-11BK).

Ads: Unity LevelPlay (ironSource + Meta Audience Network). Rewarded ads are opt-in; interstitials appear only after level wins from level 11+, paced.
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

// 1. Find or create editable 1.1.5 version
const EDITABLE = ['PREPARE_FOR_SUBMISSION', 'REJECTED', 'DEVELOPER_REJECTED', 'METADATA_REJECTED'];
const IN_REVIEW = ['WAITING_FOR_REVIEW', 'IN_REVIEW', 'PENDING_DEVELOPER_RELEASE', 'PROCESSING_FOR_APP_STORE'];
const versions = await ascFetch(`/v1/apps/${APP_ID}/appStoreVersions?limit=10`);
const busy = versions.data.find((v) => IN_REVIEW.includes(v.attributes?.appStoreState));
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

// 2. Update all 10 locales (App Info + Version Localization)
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

// 3. Review details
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
  console.log('ASC 1.1.5 metadata prepared (run with --submit once the new iOS build finishes processing).');
  process.exit(0);
}

// 4. Find latest VALID build (>5, uploaded by CI for 1.1.5)
const buildsRes = await ascFetch(`/v1/builds?filter[app]=${APP_ID}&sort=-uploadedDate&limit=10`);
const builds = buildsRes.data || [];
const validBuild = builds.find(
  (b) => b.attributes?.processingState === 'VALID' && Number(b.attributes?.version) > 5,
);
if (!validBuild) {
  const summary = builds.map((b) => `${b.attributes?.version}:${b.attributes?.processingState}`).join(', ');
  throw new Error(`No new VALID build (>5) ready yet. Current builds: ${summary}`);
}
console.log(`Attaching build ${validBuild.attributes.version} (${validBuild.id}) to version ${VERSION}...`);
await ascFetch(`/v1/appStoreVersions/${version.id}`, {
  method: 'PATCH',
  body: JSON.stringify({
    data: {
      type: 'appStoreVersions',
      id: version.id,
      relationships: { build: { data: { type: 'builds', id: validBuild.id } } },
    },
  }),
});

// 5. Create or reuse reviewSubmission and include version + READY_TO_SUBMIT IAPs
let submission = (
  await ascFetch(`/v1/reviewSubmissions?filter[app]=${APP_ID}&filter[state]=READY_FOR_REVIEW&limit=1`)
).data?.[0];
if (!submission) {
  submission = (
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

try {
  await ascFetch('/v1/reviewSubmissionItems', {
    method: 'POST',
    body: JSON.stringify({
      data: {
        type: 'reviewSubmissionItems',
        relationships: {
          reviewSubmission: { data: { type: 'reviewSubmissions', id: submission.id } },
          appStoreVersion: { data: { type: 'appStoreVersions', id: version.id } },
        },
      },
    }),
  });
  console.log('Added appStoreVersion to reviewSubmission');
} catch (e) {
  console.log('Version item note:', e.message.split('\n')[0]);
}

// Submit READY_TO_SUBMIT in-app purchases along with the app version (or via IAP submission endpoint)
const iaps = await ascFetch(`/v1/apps/${APP_ID}/inAppPurchasesV2?limit=50`);
for (const iap of iaps.data || []) {
  if (iap.attributes?.state === 'READY_TO_SUBMIT') {
    try {
      await ascFetch('/v1/inAppPurchaseSubmissions', {
        method: 'POST',
        body: JSON.stringify({
          data: {
            type: 'inAppPurchaseSubmissions',
            relationships: {
              inAppPurchaseV2: { data: { type: 'inAppPurchases', id: iap.id } },
            },
          },
        }),
      });
      console.log(`Submitted IAP ${iap.attributes.productId} for review`);
    } catch (e) {
      console.warn(`IAP submit ${iap.attributes.productId} note:`, e.message.split('\n')[0]);
    }
  }
}

await ascFetch(`/v1/reviewSubmissions/${submission.id}`, {
  method: 'PATCH',
  body: JSON.stringify({
    data: {
      type: 'reviewSubmissions',
      id: submission.id,
      attributes: { submitted: true },
    },
  }),
});

const finalVer = await ascFetch(`/v1/appStoreVersions/${version.id}`);
console.log(
  'SUBMITTED:',
  finalVer.data.attributes.versionString,
  finalVer.data.attributes.appStoreState,
  finalVer.data.attributes.releaseType,
);
