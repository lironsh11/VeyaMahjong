/**
 * Link LiShi Mahjong LevelPlay apps to their live store listings.
 *   node tools/link_levelplay_stores.mjs
 *   node tools/link_levelplay_stores.mjs --dry-run
 */
import os from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const DRY = process.argv.includes('--dry-run');
const API = 'https://platform.ironsrc.com';

const TARGETS = [
  {
    appKey: '28d19e725',
    platform: 'iOS',
    storeUrl: 'https://apps.apple.com/app/id6824438042',
    bundleId: 'com.lishimahjong.app',
    trackId: '6824438042',
  },
  {
    appKey: '28d197415',
    platform: 'Android',
    storeUrl: 'https://play.google.com/store/apps/details?id=com.lishimahjong.app',
    bundleId: 'com.lishimahjong.app',
  },
];

const { loadMonetizationEnv } = await import(
  pathToFileURL(path.join(os.homedir(), '.cursor', 'mcp-servers', 'monetization', 'src', 'loadEnv.js')).href
);
const { getLevelPlayToken } = await import(
  pathToFileURL(path.join(os.homedir(), '.cursor', 'mcp-servers', 'monetization', 'src', 'levelplay.js')).href
);
loadMonetizationEnv();

async function lp(method, urlPath, body) {
  const token = await getLevelPlayToken();
  const url = urlPath.startsWith('http') ? urlPath : `${API}${urlPath}`;
  if (DRY && method !== 'GET') {
    console.log(`[dry-run] ${method} ${url}`, body ? JSON.stringify(body) : '');
    return { ok: true, status: 0, body: null };
  }
  const res = await fetch(url, {
    method,
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: body == null ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let json = text;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = { raw: text.slice(0, 500) };
  }
  return { ok: res.ok, status: res.status, body: json, text: text.slice(0, 500) };
}

function summarize(app) {
  if (!app) return null;
  return {
    appKey: app.appKey,
    appName: app.appName,
    platform: app.platform,
    bundleId: app.bundleId,
    trackId: app.trackId,
    bundleRefId: app.bundleRefId,
  };
}

async function findApp(appKey) {
  const r = await lp('GET', '/partners/publisher/applications/v6');
  const apps = Array.isArray(r.body) ? r.body : [];
  return apps.find((a) => a.appKey === appKey) ?? null;
}

async function tryLink(target) {
  console.log(`\n=== ${target.platform} ${target.appKey} ===`);
  const before = await findApp(target.appKey);
  console.log('before', summarize(before));
  if (!before) {
    console.log('ERROR: app not found');
    return false;
  }
  if (target.platform === 'iOS' && before.trackId && before.bundleId) {
    console.log('already linked');
    return true;
  }
  if (target.platform === 'Android' && before.bundleId && before.bundleId !== 'unknown') {
    console.log('already linked');
    return true;
  }

  const attempts = [
    // Documented "create live app" shape against existing key (some accounts accept update-as-PUT).
    {
      method: 'PUT',
      path: `/partners/publisher/applications/v6/${target.appKey}`,
      body: { storeUrl: target.storeUrl, taxonomy: 'Puzzle', coppa: 0 },
    },
    {
      method: 'PATCH',
      path: `/partners/publisher/applications/v6/${target.appKey}`,
      body: { storeUrl: target.storeUrl, taxonomy: 'Puzzle', coppa: 0 },
    },
    {
      method: 'PUT',
      path: '/partners/publisher/applications/v6',
      body: { appKey: target.appKey, storeUrl: target.storeUrl, taxonomy: 'Puzzle', coppa: 0 },
    },
    {
      method: 'POST',
      path: `/partners/publisher/applications/v6/${target.appKey}`,
      body: { storeUrl: target.storeUrl, taxonomy: 'Puzzle', coppa: 0 },
    },
    {
      method: 'PUT',
      path: `/partners/publisher/applications/v6/${target.appKey}`,
      body: {
        storeUrl: target.storeUrl,
        bundleId: target.bundleId,
        ...(target.trackId ? { trackId: target.trackId } : {}),
        taxonomy: 'Puzzle',
        coppa: 0,
      },
    },
    // Alternate versioned paths seen in older ironSource docs / community.
    {
      method: 'PUT',
      path: `/partners/publisher/applications/v5/${target.appKey}`,
      body: { storeUrl: target.storeUrl, taxonomy: 'Puzzle', coppa: 0 },
    },
    {
      method: 'POST',
      path: '/partners/publisher/applications/v6',
      body: {
        appKey: target.appKey,
        storeUrl: target.storeUrl,
        taxonomy: 'Puzzle',
        coppa: 0,
        live: true,
      },
    },
  ];

  for (const a of attempts) {
    const r = await lp(a.method, a.path, a.body);
    console.log(`${a.method} ${a.path} -> ${r.status}`, r.text || JSON.stringify(r.body)?.slice(0, 200));
    if (r.ok) {
      const after = await findApp(target.appKey);
      console.log('after', summarize(after));
      if (
        (target.platform === 'iOS' && after?.trackId) ||
        (target.platform === 'Android' && after?.bundleId && after.bundleId !== 'unknown')
      ) {
        return true;
      }
    }
  }
  return false;
}

let ok = true;
for (const t of TARGETS) {
  const linked = await tryLink(t);
  ok = ok && linked;
}
process.exit(ok ? 0 : 2);
