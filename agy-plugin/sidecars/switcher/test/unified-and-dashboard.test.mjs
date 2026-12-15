import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createApp } from '../main.mjs';
import { cleanStaleSessionCaches } from '../platform.mjs';
import {
  KEYRING_USER_UNIFIED,
  inspectMacKeychainRaw,
  isUnifiedTokenPayload,
  mergeUnifiedTokenPayload,
  prepareUnifiedTokenPayload,
  readActiveTokenRaw,
  removeActiveTokenRaw,
  writeActiveTokenRaw,
} from '../token-store.mjs';
import {
  captureCurrentAccount,
  inheritLegacyVaultIfNeeded,
  loadVault,
  parseAndValidateTokenRaw,
  resolvePaths,
  syncActiveAccountCredential,
} from '../vault.mjs';
import { upsertQuotaSnapshot } from '../quota-snapshots.mjs';

function makeTempDir(prefix = 'quota-deck-test-') {
  return mkdtempSync(join(tmpdir(), prefix));
}

function makeFakeBackend({ legacy = '', unified = '', failVerify = false } = {}) {
  const store = { legacy, unified };
  const calls = [];
  return {
    store,
    calls,
    read() {
      calls.push(['read']);
      return store.legacy ? inspectMacKeychainRaw(store.legacy).decodedJson : '';
    },
    write(secret) {
      calls.push(['write', secret]);
      store.legacy = secret;
    },
    remove() {
      calls.push(['remove']);
      const existed = Boolean(store.legacy);
      store.legacy = '';
      return existed;
    },
    readUnified() {
      calls.push(['readUnified']);
      return store.unified;
    },
    writeUnified(secret) {
      calls.push(['writeUnified', secret]);
      store.unified = failVerify ? 'go-keyring-base64:e30=' : secret;
    },
    removeUnified() {
      calls.push(['removeUnified']);
      const existed = Boolean(store.unified);
      store.unified = '';
      return existed;
    },
  };
}

test('prepareUnifiedTokenPayload & mergeUnifiedTokenPayload reject legacy tokens and preserve unified metadata', () => {
  assert.equal(KEYRING_USER_UNIFIED, 'antigravity-unified');
  const existingJson = JSON.stringify({
    token: {
      access_token: 'old-access',
      refresh_token: 'old-refresh-token-123456',
      token_type: 'Bearer',
      expiry: '2026-12-14T15:00:00.000Z',
      extra_token_meta: { scope: 'consumer', flags: [1, 2] },
    },
    auth_method: 'consumer',
    unified: true,
    writer_id: 'agy-desktop-old',
    id_token_email: 'old@example.com',
    id_token: 'stale-jwt-header.payload.sig',
    client_state: { version: 2, surfaces: ['desktop', 'cli'] },
  });
  const wrapped = `go-keyring-base64:${Buffer.from(existingJson, 'utf8').toString('base64')}`;

  // Legacy (non-unified) tokens MUST be rejected from unified helpers to prevent OAuth client mismatch.
  const legacyTargetJson = JSON.stringify({
    token: {
      access_token: 'legacy-access',
      refresh_token: 'legacy-refresh-token-987654',
      token_type: 'Bearer',
      expiry: '2026-12-12T18:00:00.000Z',
    },
    auth_method: 'consumer',
    id_token_email: 'legacy@example.com',
  });
  assert.equal(isUnifiedTokenPayload(legacyTargetJson), false);
  assert.throws(
    () => mergeUnifiedTokenPayload(wrapped, legacyTargetJson, { targetEmail: 'legacy@example.com' }),
    /LEGACY_TOKEN_FOR_UNIFIED_SLOT/
  );
  assert.throws(
    () => prepareUnifiedTokenPayload(legacyTargetJson, { targetEmail: 'legacy@example.com' }),
    /LEGACY_TOKEN_FOR_UNIFIED_SLOT/
  );

  // Unified target tokens preserve their own unified metadata & base64 wrapper.
  const unifiedTargetJson = JSON.stringify({
    token: {
      access_token: 'new-access',
      refresh_token: 'new-refresh-token-987654',
      token_type: 'Bearer',
      expiry: '2026-12-15T18:00:00.000Z',
    },
    auth_method: 'consumer',
    unified: true,
    writer_id: 'agy-desktop-new',
    id_token_email: 'new@example.com',
  });
  assert.equal(isUnifiedTokenPayload(unifiedTargetJson), true);

  const prepared = prepareUnifiedTokenPayload(unifiedTargetJson, { targetEmail: 'new@example.com' });
  assert.ok(prepared.base64Wrapped);
  assert.ok(prepared.secretToWrite.startsWith('go-keyring-base64:'));
  const preparedDecoded = JSON.parse(inspectMacKeychainRaw(prepared.secretToWrite).decodedJson);
  assert.equal(preparedDecoded.token.access_token, 'new-access');
  assert.equal(preparedDecoded.token.refresh_token, 'new-refresh-token-987654');
  assert.equal(preparedDecoded.unified, true);
  assert.equal(preparedDecoded.writer_id, 'agy-desktop-new');
  assert.equal(preparedDecoded.id_token_email, 'new@example.com');
  assert.equal(Object.hasOwn(preparedDecoded, 'id_token'), false);

  const merged = mergeUnifiedTokenPayload(wrapped, unifiedTargetJson, { targetEmail: 'new@example.com' });
  assert.ok(merged.base64Wrapped);
  const decoded = JSON.parse(inspectMacKeychainRaw(merged.secretToWrite).decodedJson);
  assert.equal(decoded.token.refresh_token, 'new-refresh-token-987654');
  assert.equal(decoded.writer_id, 'agy-desktop-new');
  assert.equal(decoded.id_token_email, 'new@example.com');
  assert.equal(Object.hasOwn(decoded, 'id_token'), false);
});

test('darwin slotted keyring handles full 2x2 unified/legacy switching, marker sync, read priority, and removal', () => {
  const root = makeTempDir();
  try {
    const geminiDir = join(root, '.gemini');
    const dataDir = join(root, 'data');
    mkdirSync(geminiDir, { recursive: true });
    const markerPath = join(geminiDir, 'antigravity-unified-session');
    writeFileSync(markerPath, '');
    const paths = {
      ...resolvePaths({}, { geminiDir, dataDir }),
      useKeyring: true,
    };

    const existingUnified = `go-keyring-base64:${Buffer.from(JSON.stringify({
      token: { access_token: 'old', refresh_token: 'old-refresh-token-1234', token_type: 'Bearer', expiry: '2026-12-15T00:00:00.000Z' },
      auth_method: 'consumer',
      unified: true,
      writer_id: 'writer-old',
      id_token_email: 'old@example.com',
    }), 'utf8').toString('base64')}`;
    const legacyStale = JSON.stringify({
      token: { access_token: 'stale', refresh_token: 'stale-refresh-token-1234', token_type: 'Bearer', expiry: '2026-12-14T00:00:00.000Z' },
      auth_method: 'consumer',
      id_token_email: 'stale@example.com',
    });
    const okBackend = makeFakeBackend({ unified: existingUnified, legacy: legacyStale });

    // Read prefers unified when unified marker is present.
    const readRes = readActiveTokenRaw(paths, {}, { runtime: 'darwin', keyringBackend: okBackend });
    assert.equal(readRes.present, true);
    assert.equal(readRes.source, 'keyring-unified');
    assert.equal(JSON.parse(readRes.raw).id_token_email, 'old@example.com');

    // 1. Unified -> Unified: writes antigravity-unified, keeps marker, clears stale legacy.
    const unifiedTarget = JSON.stringify({
      token: { access_token: 'new-acc', refresh_token: 'new-refresh-token-9999', token_type: 'Bearer', expiry: '2026-12-16T00:00:00.000Z' },
      auth_method: 'consumer',
      unified: true,
      writer_id: 'writer-target',
      id_token_email: 'target@example.com',
    });
    const writeRes = writeActiveTokenRaw(paths, unifiedTarget, {}, {
      runtime: 'darwin', keyringBackend: okBackend, targetEmail: 'target@example.com',
    });
    assert.equal(writeRes.target, 'keyring-unified');
    assert.equal(writeRes.unified, true);
    assert.equal(writeRes.verified, true);
    assert.equal(okBackend.store.legacy, '');
    assert.equal(existsSync(markerPath), true);

    const afterUnifiedRead = readActiveTokenRaw(paths, {}, { runtime: 'darwin', keyringBackend: okBackend });
    assert.equal(JSON.parse(afterUnifiedRead.raw).id_token_email, 'target@example.com');
    assert.equal(JSON.parse(afterUnifiedRead.raw).unified, true);
    assert.equal(JSON.parse(afterUnifiedRead.raw).writer_id, 'writer-target');

    // 2. Unified -> Legacy: writes legacy slot, removes antigravity-unified AND removes unified marker.
    const legacyTarget = JSON.stringify({
      token: { access_token: 'leg-acc', refresh_token: 'leg-refresh-token-5555', token_type: 'Bearer', expiry: '2026-12-12T00:00:00.000Z' },
      auth_method: 'consumer',
      writer_id: 'writer-legacy',
      id_token_email: 'legacy@example.com',
    });
    const toLegacyRes = writeActiveTokenRaw(paths, legacyTarget, {}, {
      runtime: 'darwin', keyringBackend: okBackend, targetEmail: 'legacy@example.com',
    });
    assert.equal(toLegacyRes.target, 'keyring');
    assert.equal(toLegacyRes.unified, false);
    assert.equal(toLegacyRes.unifiedRemoved, true);
    assert.equal(toLegacyRes.unifiedMarkerRemoved, true);
    assert.equal(toLegacyRes.verified, true);
    assert.equal(okBackend.store.unified, '');
    assert.equal(existsSync(markerPath), false);

    // Read prefers legacy when unified marker is absent.
    const afterLegacyRead = readActiveTokenRaw(paths, {}, { runtime: 'darwin', keyringBackend: okBackend });
    assert.equal(afterLegacyRead.source, 'keyring');
    assert.equal(JSON.parse(afterLegacyRead.raw).id_token_email, 'legacy@example.com');
    assert.equal(JSON.parse(afterLegacyRead.raw).unified, undefined);

    // 3. Legacy -> Unified (when antigravity-unified & marker are absent): writes unified, recreates marker, clears legacy!
    const backToUnifiedRes = writeActiveTokenRaw(paths, unifiedTarget, {}, {
      runtime: 'darwin', keyringBackend: okBackend, targetEmail: 'target@example.com',
    });
    assert.equal(backToUnifiedRes.target, 'keyring-unified');
    assert.equal(backToUnifiedRes.unified, true);
    assert.equal(backToUnifiedRes.unifiedMarkerWritten, true);
    assert.equal(backToUnifiedRes.verified, true);
    assert.equal(okBackend.store.legacy, '');
    assert.equal(existsSync(markerPath), true);

    // Verification mismatch on unified throws fail-closed error.
    const badVerifyBackend = makeFakeBackend({ unified: existingUnified, failVerify: true });
    assert.throws(
      () => writeActiveTokenRaw(paths, unifiedTarget, {}, {
        runtime: 'darwin', keyringBackend: badVerifyBackend, targetEmail: 'target@example.com',
      }),
      /UNIFIED_CREDENTIAL_VERIFY_FAILED/
    );

    // Removal for new-login clears unified entry, legacy entry, and unified marker file.
    const remRes = removeActiveTokenRaw(paths, {}, { runtime: 'darwin', keyringBackend: okBackend });
    assert.equal(remRes.unifiedRemoved, true);
    assert.equal(remRes.unifiedMarkerRemoved, true);
    assert.equal(existsSync(markerPath), false);
    assert.equal(okBackend.store.unified, '');
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('syncActiveAccountCredential upgrades stored legacy account to unified automatically', () => {
  const root = makeTempDir();
  try {
    const geminiDir = join(root, '.gemini');
    const dataDir = join(root, 'data');
    mkdirSync(geminiDir, { recursive: true });
    const paths = resolvePaths({}, { geminiDir, dataDir });

    const legacyRaw = JSON.stringify({
      token: { access_token: 'old', refresh_token: 'legacy-refresh-token-1111', token_type: 'Bearer', expiry: '2026-12-11T00:00:00.000Z' },
      auth_method: 'consumer',
      id_token_email: 'user@example.com',
    });
    writeFileSync(paths.tokenPath, legacyRaw, { mode: 0o600 });
    captureCurrentAccount(paths, { label: 'Main' });

    const unifiedRaw = JSON.stringify({
      token: { access_token: 'fresh', refresh_token: 'unified-refresh-token-2222', token_type: 'Bearer', expiry: '2026-12-16T01:00:00.000Z' },
      auth_method: 'consumer',
      unified: true,
      writer_id: 'writer-241',
      id_token_email: 'user@example.com',
    });
    const changed = syncActiveAccountCredential(paths, { email: 'user@example.com', rawJson: unifiedRaw });
    assert.equal(changed, true);

    const vault = loadVault(paths);
    const saved = vault.accounts.find((a) => a.email === 'user@example.com');
    assert.equal(isUnifiedTokenPayload(saved.tokenRaw), true);
    assert.equal(JSON.parse(saved.tokenRaw).token.refresh_token, 'unified-refresh-token-2222');

    // Second call with identical credential is a no-op.
    assert.equal(syncActiveAccountCredential(paths, { email: 'user@example.com', rawJson: unifiedRaw }), false);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('parseAndValidateTokenRaw preserves nested metadata while stripping prototype keys', () => {
  const raw = JSON.stringify({
    token: {
      access_token: 'acc',
      refresh_token: 'valid-refresh-token-12345',
      token_type: 'Bearer',
      expiry: '2026-12-16T00:00:00.000Z',
      expires_in: 3599,
      nested_meta: { scope: 'consumer', list: ['a', 'b'] },
    },
    auth_method: 'consumer',
    id_token_email: 'nested@example.com',
    client_meta: { unified: true },
  });
  const parsed = parseAndValidateTokenRaw(raw);
  const out = JSON.parse(parsed.rawJson);
  assert.deepEqual(out.token.nested_meta, { scope: 'consumer', list: ['a', 'b'] });
  assert.deepEqual(out.client_meta, { unified: true });
  assert.equal(out.token.expires_in, 3599);
});

test('cleanStaleSessionCaches removes regular session caches and skips symlinks', () => {
  const root = makeTempDir();
  try {
    const appSupport = join(root, 'AppSupport');
    const appData = join(root, 'AppData');
    mkdirSync(appSupport, { recursive: true });
    mkdirSync(appData, { recursive: true });

    const scopeFile = join(appSupport, 'credential-user-scope');
    const needsAuthFile = join(appSupport, 'needs-auth-cache.json');
    const decoyTarget = join(root, 'do-not-delete.txt');
    const symlinkCache = join(appData, 'credential-user-scope');

    writeFileSync(scopeFile, 'uac4fc615ddd912e1');
    writeFileSync(needsAuthFile, '{}');
    writeFileSync(decoyTarget, 'keep');
    symlinkSync(decoyTarget, symlinkCache);

    const res = cleanStaleSessionCaches(
      { appDataDir: appData },
      { ANTIGRAVITY_APP_STORAGE_PATH: join(appSupport, 'app_storage.json') },
      'darwin'
    );
    assert.equal(res.removed.length, 2);
    assert.equal(existsSync(scopeFile), false);
    assert.equal(existsSync(needsAuthFile), false);
    assert.equal(existsSync(decoyTarget), true);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('POST /api/dashboard returns unified account quotas in one request and exports sanitized telemetry', async () => {
  const root = makeTempDir();
  try {
    const geminiDir = join(root, '.gemini');
    const dataDir = join(root, 'data');
    const telemetryPath = join(root, 'shared', 'agy-telemetry.json');
    mkdirSync(geminiDir, { recursive: true });
    const paths = resolvePaths({ QUOTA_DECK_TELEMETRY_PATH: telemetryPath }, { geminiDir, dataDir });

    const tokenA = JSON.stringify({
      token: { access_token: 'acc-a', refresh_token: 'refresh-a-1234567890', token_type: 'Bearer', expiry: '2026-12-16T00:00:00.000Z' },
      auth_method: 'consumer',
      id_token_email: 'alpha@example.com',
    });
    const tokenB = JSON.stringify({
      token: { access_token: 'acc-b', refresh_token: 'refresh-b-1234567890', token_type: 'Bearer', expiry: '2026-12-16T00:00:00.000Z' },
      auth_method: 'consumer',
      id_token_email: 'beta@example.com',
    });

    writeFileSync(paths.tokenPath, tokenB);
    const savedB = captureCurrentAccount(paths, { label: 'Backup B', tierName: 'Google AI Pro' });
    upsertQuotaSnapshot(paths, {
      accountId: savedB.id,
      tierName: 'Google AI Pro',
      syncSource: 'test',
      capturedAt: new Date(Date.now() - 3600_000).toISOString(),
      summary: {
        groups: [
          {
            displayName: 'Gemini Models',
            buckets: [
              { bucketId: 'gemini-5h', window: '5h', remainingFraction: 0.82, resetTime: new Date(Date.now() + 7200_000).toISOString() },
              { bucketId: 'gemini-weekly', window: 'weekly', remainingFraction: 0.91, resetTime: new Date(Date.now() + 86400_000).toISOString() },
            ],
          },
        ],
      },
    });

    writeFileSync(paths.tokenPath, tokenA);
    const savedA = captureCurrentAccount(paths, { label: 'Main A', tierName: 'Google AI Ultra' });

    const routes = new Map();
    const fakeSdk = {
      SidecarApp: class {
        page() {}
        api(path, handler) { routes.set(path, handler); }
        async run() {}
        async close() {}
      },
      Response: class {
        constructor(body, init) {
          this.body = body;
          this.status = init?.status ?? 200;
        }
      },
    };

    const liveReset = new Date(Date.now() + 5400_000).toISOString();
    const srv = await createApp({
      sidecarSdk: fakeSdk,
      uiToken: 'test-token',
      watchTriggers: false,
      env: { QUOTA_DECK_TELEMETRY_PATH: telemetryPath },
      pathOverrides: { geminiDir, dataDir, telemetryExportPath: telemetryPath },
      getUserStatus: async () => ({ lsConnected: true, email: 'alpha@example.com', tierName: 'Google AI Ultra' }),
      callLsRpc: async (_env, method) => {
        if (method === 'RetrieveUserQuotaSummary') {
          return {
            groups: [
              {
                displayName: 'Gemini Models',
                buckets: [
                  { bucketId: 'gemini-5h', window: '5h', remainingFraction: 0.45, resetTime: liveReset },
                  { bucketId: 'gemini-weekly', window: 'weekly', remainingFraction: 0.76, resetTime: new Date(Date.now() + 172800_000).toISOString() },
                ],
              },
              {
                displayName: 'Claude and GPT models',
                buckets: [
                  { bucketId: '3p-5h', window: '5h', remainingFraction: 0.60, resetTime: liveReset },
                ],
              },
            ],
          };
        }
        return null;
      },
    });

    try {
      const dashHandler = routes.get('/api/dashboard');
      assert.equal(typeof dashHandler, 'function');
      const res = await dashHandler({ forceRefresh: false });
      assert.equal(res.status, 200);
      const data = JSON.parse(res.body);
      assert.equal(data.ok, true);
      assert.equal(data.accounts.length, 2);
      assert.equal(data.usageById[savedA.id].source, 'live');
      assert.equal(data.usageById[savedB.id].source, 'snapshot');
      assert.equal(data.poolSummary.totalAccounts, 2);
      assert.equal(data.poolSummary.healthyBackupCount, 1);
      assert.equal(data.poolSummary.bestBackupId, savedB.id);

      // Sanitized telemetry file must exist and must NOT leak raw emails or tokens.
      assert.equal(existsSync(telemetryPath), true);
      const rawExport = readFileSync(telemetryPath, 'utf8');
      assert.equal(rawExport.includes('alpha@example.com'), false);
      assert.equal(rawExport.includes('beta@example.com'), false);
      assert.equal(rawExport.includes('refresh-a'), false);
      const exported = JSON.parse(rawExport);
      assert.equal(exported.v, 1);
      assert.equal(exported.accounts.length, 2);
      assert.equal(exported.activeAccountId, savedA.id);
    } finally {
      await srv.close();
    }
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('inheritLegacyVaultIfNeeded copies legacy encrypted vault without mutating source', () => {
  const root = makeTempDir();
  try {
    const legacyDir = join(root, 'legacy');
    const newDir = join(root, 'new');
    mkdirSync(legacyDir, { recursive: true });
    writeFileSync(join(legacyDir, 'vault.enc.json'), '{"v":1,"stub":true}\n');
    writeFileSync(join(legacyDir, 'quota-snapshots.json'), '{"v":1,"accounts":{}}\n');

    const paths = resolvePaths({}, { geminiDir: join(root, '.gemini'), dataDir: newDir, legacyDataDir: legacyDir });
    const res = inheritLegacyVaultIfNeeded(paths);
    assert.equal(res.migrated, true);
    assert.equal(readFileSync(paths.vaultPath, 'utf8'), '{"v":1,"stub":true}\n');
    assert.equal(readFileSync(paths.quotaSnapshotsPath, 'utf8'), '{"v":1,"accounts":{}}\n');
    // Second run is a no-op.
    assert.equal(inheritLegacyVaultIfNeeded(paths).migrated, false);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});
