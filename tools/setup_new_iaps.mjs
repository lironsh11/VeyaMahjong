/**
 * Create & activate piggy_bank ($2.99) and bloom_pass ($4.99) in both
 * Google Play Console and App Store Connect for LiShi Mahjong.
 * Uses local credentials via C:\Users\liron\PEND\mobile\scripts\load-store-secrets.mjs.
 *   node tools/setup_new_iaps.mjs
 */
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';

const req = createRequire('C:/Users/liron/PEND/mobile/package.json');
const { google } = req('googleapis');
const { loadStoreSecrets, requireStoreSecret } = await import(
  pathToFileURL('C:/Users/liron/PEND/mobile/scripts/load-store-secrets.mjs').href
);
const { ascFetch } = await import(
  pathToFileURL('C:/Users/liron/PEND/mobile/scripts/app-store-connect-client.mjs').href
);

const PLAY_PKG = 'com.lishimahjong.app';
const ASC_APP_ID = '6824438042';

const NEW_PRODUCTS = [
  {
    id: 'piggy_bank',
    playTemplate: 'theme_bundle', // $2.99 across all 174 regions
    targetUsd: '2.99',
    ascName: 'Jade Piggy Bank',
    ascType: 'CONSUMABLE',
    reviewNote: 'Unlocks and pays out all bonus coins accumulated in the player Jade Piggy Bank (minimum 1,200 coins).',
    listings: {
      'en-US': { title: 'Jade Piggy Bank', description: 'Break your Jade Piggy Bank to collect all saved bonus coins!' },
      'iw-IL': { title: 'קופת ג׳ייד', description: 'שברו את קופת הג׳ייד כדי לאסוף את כל מטבעות הבונוס שצברתם!' },
    },
    ascLocs: {
      'en-US': { name: 'Jade Piggy Bank', description: 'Collect all bonus coins saved in your Piggy Bank.' },
      'he': { name: 'קופת ג׳ייד', description: 'שברו את הקופה ואספו את כל המטבעות שצברתם.' },
    },
  },
  {
    id: 'bloom_pass',
    playTemplate: 'coins_m', // $4.99 across all 174 regions
    targetUsd: '4.99',
    ascName: 'Bloom Pass VIP',
    ascType: 'CONSUMABLE',
    reviewNote: 'Unlocks the current monthly 20-tier Bloom Pass VIP reward track and disables forced ads for the active season.',
    listings: {
      'en-US': { title: 'Bloom Pass VIP', description: 'Unlock all 20 VIP season rewards and play ad-free all month!' },
      'iw-IL': { title: 'בלום פאס VIP', description: 'פתחו את כל 20 פרסי ה-VIP העונתיים ושחקו ללא פרסומות כפויות כל החודש!' },
    },
    ascLocs: {
      'en-US': { name: 'Bloom Pass VIP', description: 'Unlock 20 VIP season rewards & ad-free play!' },
      'he': { name: 'בלום פאס VIP', description: 'פתחו 20 פרסי VIP ושחקו ללא פרסומות כפויות!' },
    },
  },
];

// --- 1. Google Play oneTimeProducts ---
async function setupPlay() {
  const secrets = loadStoreSecrets();
  const auth = new google.auth.GoogleAuth({
    keyFile: requireStoreSecret(secrets, 'GOOGLE_PLAY_SERVICE_ACCOUNT_JSON'),
    scopes: ['https://www.googleapis.com/auth/androidpublisher'],
  });
  const token = (await (await auth.getClient()).getAccessToken()).token;
  const headers = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };
  const base = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PLAY_PKG}/oneTimeProducts`;

  const listRes = await fetch(base, { headers });
  const listJson = await listRes.json();
  const existing = new Map((listJson.oneTimeProducts || []).map((p) => [p.productId, p]));

  for (const prod of NEW_PRODUCTS) {
    if (existing.has(prod.id)) {
      console.log(`[Play] ${prod.id} already exists (state=${existing.get(prod.id).purchaseOptions?.[0]?.state})`);
      continue;
    }
    const tpl = existing.get(prod.playTemplate);
    if (!tpl) throw new Error(`Play template ${prod.playTemplate} not found`);

    const regVer = tpl.regionsVersion?.version || '2026/01';
    const configs = tpl.purchaseOptions?.[0]?.regionalPricingAndAvailabilityConfigs;
    if (!configs?.length) throw new Error(`No regional configs on ${prod.playTemplate}`);

    const body = {
      packageName: PLAY_PKG,
      productId: prod.id,
      listings: Object.entries(prod.listings).map(([languageCode, v]) => ({
        languageCode,
        title: v.title,
        description: v.description,
      })),
      purchaseOptions: [
        {
          purchaseOptionId: 'buy',
          buyOption: { legacyCompatible: true },
          regionalPricingAndAvailabilityConfigs: configs,
        },
      ],
      regionsVersion: { version: regVer },
    };

    const url = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PLAY_PKG}/onetimeproducts/${prod.id}?allowMissing=true&regionsVersion.version=${encodeURIComponent(regVer)}&updateMask=listings,purchaseOptions`;
    const patchRes = await fetch(url, { method: 'PATCH', headers, body: JSON.stringify(body) });
    const patchText = await patchRes.text();
    if (!patchRes.ok) {
      throw new Error(`Play PATCH ${prod.id} ${patchRes.status}: ${patchText}`);
    }
    console.log(`[Play] created ${prod.id}`);

    // Activate purchase option 'buy'
    const actUrl = `${base}/${prod.id}/purchaseOptions:batchUpdateStates`;
    const actRes = await fetch(actUrl, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        requests: [
          {
            activatePurchaseOptionRequest: {
              packageName: PLAY_PKG,
              productId: prod.id,
              purchaseOptionId: 'buy',
            },
          },
        ],
      }),
    });
    const actText = await actRes.text();
    if (!actRes.ok) {
      console.warn(`[Play] activate ${prod.id} warning (${actRes.status}): ${actText}`);
    } else {
      console.log(`[Play] activated ${prod.id} purchaseOption 'buy'`);
    }
  }
}

// --- 2. App Store Connect inAppPurchasesV2 ---
async function setupAsc() {
  const list = await ascFetch(`/v1/apps/${ASC_APP_ID}/inAppPurchasesV2?limit=50`);
  const existing = new Map((list.data || []).map((p) => [p.attributes.productId, p]));

  for (const prod of NEW_PRODUCTS) {
    let iap = existing.get(prod.id);
    if (!iap) {
      const created = await ascFetch('/v2/inAppPurchases', {
        method: 'POST',
        body: JSON.stringify({
          data: {
            type: 'inAppPurchases',
            attributes: {
              name: prod.ascName,
              productId: prod.id,
              inAppPurchaseType: prod.ascType,
              reviewNote: prod.reviewNote,
              familySharable: false,
            },
            relationships: {
              app: { data: { type: 'apps', id: ASC_APP_ID } },
            },
          },
        }),
      });
      iap = created.data;
      console.log(`[ASC] created ${prod.id} (id=${iap.id})`);
    } else {
      console.log(`[ASC] ${prod.id} already exists (id=${iap.id}, state=${iap.attributes.state})`);
    }

    // Localizations
    const locsRes = await ascFetch(`/v2/inAppPurchases/${iap.id}/inAppPurchaseLocalizations`);
    const existingLocs = new Set((locsRes.data || []).map((l) => l.attributes.locale));
    for (const [locale, v] of Object.entries(prod.ascLocs)) {
      if (existingLocs.has(locale)) continue;
      await ascFetch('/v1/inAppPurchaseLocalizations', {
        method: 'POST',
        body: JSON.stringify({
          data: {
            type: 'inAppPurchaseLocalizations',
            attributes: { locale, name: v.name, description: v.description },
            relationships: {
              inAppPurchaseV2: { data: { type: 'inAppPurchases', id: iap.id } },
            },
          },
        }),
      });
      console.log(`[ASC] added localization ${locale} for ${prod.id}`);
    }

    // Price schedule (only if not yet set)
    let hasSchedule = false;
    try {
      await ascFetch(`/v1/inAppPurchasePriceSchedules/${iap.id}`);
      hasSchedule = true;
    } catch {
      hasSchedule = false;
    }
    if (!hasSchedule) {
      const ppRes = await ascFetch(`/v2/inAppPurchases/${iap.id}/pricePoints?filter[territory]=USA&limit=200`);
      const pp = (ppRes.data || []).find((x) => x.attributes.customerPrice === prod.targetUsd);
      if (!pp) throw new Error(`ASC pricePoint $${prod.targetUsd} not found for ${prod.id}`);
      await ascFetch('/v1/inAppPurchasePriceSchedules', {
        method: 'POST',
        body: JSON.stringify({
          data: {
            type: 'inAppPurchasePriceSchedules',
            relationships: {
              inAppPurchase: { data: { type: 'inAppPurchases', id: iap.id } },
              baseTerritory: { data: { type: 'territories', id: 'USA' } },
              manualPrices: { data: [{ type: 'inAppPurchasePrices', id: '${price-usa}' }] },
            },
          },
          included: [
            {
              type: 'inAppPurchasePrices',
              id: '${price-usa}',
              attributes: { startDate: null },
              relationships: {
                inAppPurchaseV2: { data: { type: 'inAppPurchases', id: iap.id } },
                inAppPurchasePricePoint: { data: { type: 'inAppPurchasePricePoints', id: pp.id } },
              },
            },
          ],
        }),
      });
      console.log(`[ASC] set price $${prod.targetUsd} (USA base, all territories auto) for ${prod.id}`);
    } else {
      console.log(`[ASC] price schedule already set for ${prod.id}`);
    }
  }
}

await setupPlay();
await setupAsc();
console.log('Done!');
