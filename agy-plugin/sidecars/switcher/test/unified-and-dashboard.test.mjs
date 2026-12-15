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
  mergeUnifiedTokenPayload,
  readActiveTokenRaw,
  removeActiveTokenRaw,
  writeActiveTokenRaw,
} from '../token-store.mjs';
import {
  captureCurrentAccount,
  inheritLegacyVaultIfNeeded,
  parseAndValidateTokenRaw,
  resolvePaths,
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

test('mergeUnifiedTokenPayload preserves client metadata, base64 wrapper, and clears stale id_token', () => {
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
    writer_id: 'agy-desktop-2.40',
    id_token_email: 'old@example.com',
    id_token: 'stale-jwt-header.payload.sig',
    client_state: { version: 2, surfaces: ['desktop', 'cli'] },
  });
  const wrapped = `go-keyring-base64:${Buffer.from(existingJson, 'utf8').toString('base64')}`;
  const targetJson = JSON.stringify({
    token: {
      access_token: 'new-access',
      refresh_token: 'new-refresh-token-987654',
      token_type: 'Bearer',
      expiry: '2026-12-15T18:00:00.000Z',
    },
    auth_method: 'consumer',
    id_token_email: 'new@example.com',
  });

  const merged = mergeUnifiedTokenPayload(wrapped, targetJson, { targetEmail: 'new@example.com' });
  assert.ok(merged.base64Wrapped);
  assert.ok(merged.secretToWrite.startsWith('go-keyring-base64:'));

  const decoded = JSON.parse(inspectMacKeychainRaw(merged.secretToWrite).decodedJson);
  assert.equal(decoded.token.access_token, 'new-access');
  assert.equal(decoded.token.refresh_token, 'new-refresh-token-987654');
  assert.equal(decoded.token.expiry, '2026-12-15T18:00:00.000Z');
  assert.equal(decoded.token.expires_in, 3599);
  assert.deepEqual(decoded.token.extra_token_meta, { scope: 'consumer', flags: [1, 2] });
  assert.equal(decoded.auth_method, 'consumer');
  assert.equal(decoded.unified, true);
  assert.equal(decoded.writer_id, 'agy-desktop-2.40');
  assert.deepEqual(decoded.client_state, { version: 2, surfaces: ['desktop', 'cli'] });
  assert.equal(decoded.id_token_email, 'new@example.com');
  assert.equal(Object.hasOwn(decoded, 'id_token'), false);
});

test('darwin unified keyring read, in-place write with verify, fail-closed, and full removal', () => {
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

    // Fail-closed when marker exists but unified keychain entry is missing.
    const emptyBackend = makeFakeBackend();
    assert.throws(
      () => writeActiveTokenRaw(paths, JSON.stringify({
        token: { access_token: 'a', refresh_token: 'refresh-token-valid-1234', token_type: 'Bearer', expiry: '2026-12-16T00:00:00.000Z' },
        auth_method: 'consumer',
        id_token_email: 'target@example.com',
      }), {}, { runtime: 'darwin', keyringBackend: emptyBackend, targetEmail: 'target@example.com' }),
      /UNIFIED_CREDENTIAL_UNAVAILABLE/
    );

    // Fail-closed when unified entry is malformed (missing token object).
    const brokenBackend = makeFakeBackend({ unified: JSON.stringify({ foo: 'bar' }) });
    assert.throws(
      () => writeActiveTokenRaw(paths, JSON.stringify({
        token: { access_token: 'a', refresh_token: 'refresh-token-valid-1234', token_type: 'Bearer', expiry: '2026-12-16T00:00:00.000Z' },
        auth_method: 'consumer',
        id_token_email: 'target@example.com',
      }), {}, { runtime: 'darwin', keyringBackend: brokenBackend, targetEmail: 'target@example.com' }),
      /UNSUPPORTED_UNIFIED_CREDENTIAL/
    );

    // Successful unified read + write + verify.
    const existingUnified = `go-keyring-base64:${Buffer.from(JSON.stringify({
      token: { access_token: 'old', refresh_token: 'old-refresh-token-1234', token_type: 'Bearer', expiry: '2026-12-15T00:00:00.000Z' },
      auth_method: 'consumer',
      unified: true,
      id_token_email: 'old@example.com',
    }), 'utf8').toString('base64')}`;
    const legacyStale = JSON.stringify({
      token: { access_token: 'stale', refresh_token: 'stale-refresh-token-1234', token_type: 'Bearer', expiry: '2026-12-14T00:00:00.000Z' },
      auth_method: 'consumer',
      id_token_email: 'stale@example.com',
    });
    const okBackend = makeFakeBackend({ unified: existingUnified, legacy: legacyStale });

    // Read prefers unified over stale legacy.
    const readRes = readActiveTokenRaw(paths, {}, { runtime: 'darwin', keyringBackend: okBackend });
    assert.equal(readRes.present, true);
    assert.equal(readRes.source, 'keyring-unified');
    assert.equal(JSON.parse(readRes.raw).id_token_email, 'old@example.com');

    // Write updates unified in-place, verifies readback, and clears stale legacy entry.
    const writeRes = writeActiveTokenRaw(paths, JSON.stringify({
      token: { access_token: 'new-acc', refresh_token: 'new-refresh-token-9999', token_type: 'Bearer', expiry: '2026-12-16T00:00:00.000Z' },
      auth_method: 'consumer',
      id_token_email: 'target@example.com',
    }), {}, { runtime: 'darwin', keyringBackend: okBackend, targetEmail: 'target@example.com' });
    assert.equal(writeRes.target, 'keyring-unified');
    assert.equal(writeRes.unified, true);
    assert.equal(writeRes.verified, true);
    assert.equal(okBackend.store.legacy, '');

    const afterRead = readActiveTokenRaw(paths, {}, { runtime: 'darwin', keyringBackend: okBackend });
    assert.equal(JSON.parse(afterRead.raw).id_token_email, 'target@example.com');
    assert.equal(JSON.parse(afterRead.raw).unified, true);

    // Verification mismatch throws fail-closed error.
    const badVerifyBackend = makeFakeBackend({ unified: existingUnified, failVerify: true });
    assert.throws(
      () => writeActiveTokenRaw(paths, JSON.stringify({
        token: { access_token: 'new-acc', refresh_token: 'new-refresh-token-9999', token_type: 'Bearer', expiry: '2026-12-16T00:00:00.000Z' },
        auth_method: 'consumer',
        id_token_email: 'target@example.com',
      }), {}, { runtime: 'darwin', keyringBackend: badVerifyBackend, targetEmail: 'target@example.com' }),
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
