import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { parseGenMetadataProto, collectLocalAgyUsage } from '../local-usage.mjs';
import { pingActiveAccountWithAgy, resolveAgyCliBinary } from '../wakeup.mjs';
import { prepareWakeupJob, resolvePaths, saveVault } from '../vault.mjs';

function encodeVarint(value) {
  let v = BigInt(value);
  const bytes = [];
  while (true) {
    let b = Number(v & 0x7fn);
    v >>= 7n;
    if (v > 0n) b |= 0x80;
    bytes.push(b);
    if (v === 0n) break;
  }
  return Buffer.from(bytes);
}

function encodeLengthDelimited(fieldNum, payloadBuf) {
  return Buffer.concat([encodeVarint((fieldNum << 3) | 2), encodeVarint(payloadBuf.length), payloadBuf]);
}

function encodeVarintField(fieldNum, val) {
  return Buffer.concat([encodeVarint((fieldNum << 3) | 0), encodeVarint(val)]);
}

test('parseGenMetadataProto mirrors Swift field layout and avoids double-counting total output', () => {
  const usageBuf = Buffer.concat([
    encodeVarintField(2, 12000),  // newInput
    encodeVarintField(3, 4500),   // totalOutput
    encodeVarintField(5, 80000),  // cacheRead
    encodeVarintField(9, 1500),   // textOutput (subset of #3)
    encodeVarintField(10, 3000),  // reasoningOutput (subset of #3)
    encodeLengthDelimited(11, Buffer.from('resp-123', 'utf8')),
  ]);
  const tsBuf = encodeVarintField(1, 1797350000);
  const metaBuf = encodeLengthDelimited(4, tsBuf);
  const chatBuf = Buffer.concat([
    encodeLengthDelimited(4, usageBuf),
    encodeLengthDelimited(9, metaBuf),
    encodeLengthDelimited(19, Buffer.from('gemini-4-neon', 'utf8')),
  ]);
  const rootBuf = encodeLengthDelimited(1, chatBuf);

  const rec = parseGenMetadataProto(rootBuf);
  assert.ok(rec);
  assert.equal(rec.model, 'gemini-4-neon');
  assert.equal(rec.newInput, 12000);
  assert.equal(rec.totalOutput, 4500);
  assert.equal(rec.cacheRead, 80000);
  assert.equal(rec.timestampSec, 1797350000);
  assert.equal(rec.responseId, 'resp-123');
});

test('collectLocalAgyUsage returns clean empty aggregates when home has no DBs', () => {
  const dir = mkdtempSync(join(tmpdir(), 'qd-usage-empty-'));
  try {
    const out = collectLocalAgyUsage({ homeDir: dir, now: new Date('2026-12-16T01:00:00Z') });
    assert.equal(out.today.costUsd, 0);
    assert.equal(out.today.totalTokens, 0);
    assert.equal(out.daily7.length, 7);
    assert.equal(out.daily30.length, 30);
    assert.equal(out.heatmap.length, 112);
    assert.equal(out.todayHourly.length, 24);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('pingActiveAccountWithAgy invokes official agy -p with effort none and clean timeout', async () => {
  let called = null;
  const res = await pingActiveAccountWithAgy({
    env: { HOME: '/tmp' },
    execFileFn: async (bin, args, opts) => {
      called = { bin, args, opts };
      return { stdout: '1', stderr: '' };
    },
  });
  assert.equal(res.ok, true);
  assert.ok(called);
  assert.ok(called.args.includes('-p'));
  assert.ok(called.args.includes('--effort'));
  assert.ok(called.args.includes('none'));
  assert.ok(called.args.includes('--disable-slash-commands'));
  assert.equal(resolveAgyCliBinary({ ANTIGRAVITY_CLI_BIN: '/nonexistent' }).endsWith('agy'), true);
});

test('prepareWakeupJob creates encrypted multi-account wakeup-queue with returnAccount', () => {
  const dir = mkdtempSync(join(tmpdir(), 'qd-wakeup-job-'));
  try {
    const paths = resolvePaths({}, { dataDir: dir, appDataDir: dir, useKeyring: false });
    const id1 = '11111111-1111-4111-8111-111111111111';
    const id2 = '22222222-2222-4222-8222-222222222222';
    saveVault(paths, {
      v: 1,
      accounts: [
        {
          id: id1,
          email: 'a@example.com',
          label: 'Main',
          tokenRaw: JSON.stringify({ auth_method: 'consumer', refresh_token: '1//mock-main-refresh-token', email: 'a@example.com', unified: true }),
          createdAt: '2026-12-01T00:00:00Z',
          updatedAt: '2026-12-01T00:00:00Z',
          lastUsedAt: '2026-12-15T00:00:00Z',
        },
        {
          id: id2,
          email: 'b@example.com',
          label: 'BackupX',
          tokenRaw: JSON.stringify({ auth_method: 'consumer', refresh_token: '1//mock-backup-refresh-token', email: 'b@example.com', unified: true }),
          createdAt: '2026-12-01T00:00:00Z',
          updatedAt: '2026-12-01T00:00:00Z',
          lastUsedAt: '2026-12-10T00:00:00Z',
        },
      ],
    }, { SWITCHER_TOKEN_STORE: 'file', SWITCHER_KEY_STORE: 'file' }, { useKeyring: false });

    const job = prepareWakeupJob(paths, {
      accountIds: [id2],
      returnAccountId: id1,
      fallbackEmail: 'a@example.com',
      env: { SWITCHER_TOKEN_STORE: 'file', SWITCHER_KEY_STORE: 'file' },
      tokenStoreOpts: { useKeyring: false },
      keyStoreOpts: { useKeyring: false },
    });
    assert.equal(job.stepsCount, 1);
    assert.deepEqual(job.stepLabels, ['BackupX']);
    assert.ok(job.returnMaskedEmail.includes('@example.com'));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
