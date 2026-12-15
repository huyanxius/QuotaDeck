import { dirname } from 'node:path';
import { pickBestBackupAccount } from './quota-guard.mjs';
import { atomicWriteFile, ensureSecureDir } from './vault.mjs';

function roundPct(fraction) {
  if (typeof fraction !== 'number' || !Number.isFinite(fraction)) return null;
  return Math.round(Math.min(1, Math.max(0, fraction)) * 1000) / 10;
}

function summarizeAccountUsage(entry, nowMs) {
  if (!entry?.usage?.groups?.length) {
    return {
      hasSnapshot: false,
      source: 'none',
      capturedAt: '',
      isStale: false,
      estimatedAnyReset: false,
      minRemainingPercent: null,
      earliestResetAt: '',
      usage: null,
    };
  }
  let minFrac = Infinity;
  let earliestMs = Infinity;
  let earliestResetAt = '';
  for (const grp of entry.usage.groups) {
    for (const b of grp.buckets || []) {
      if (b.disabled) continue;
      if (typeof b.remainingFraction === 'number' && Number.isFinite(b.remainingFraction)) {
        if (b.remainingFraction < minFrac) minFrac = b.remainingFraction;
      }
      const rMs = b.resetTime ? Date.parse(b.resetTime) : NaN;
      if (Number.isFinite(rMs) && rMs > nowMs && rMs < earliestMs) {
        earliestMs = rMs;
        earliestResetAt = b.resetTime;
      }
    }
  }
  return {
    hasSnapshot: true,
    source: entry.source || 'snapshot',
    capturedAt: entry.capturedAt || '',
    isStale: Boolean(entry.isStale),
    estimatedAnyReset: Boolean(entry.estimatedAnyReset),
    minRemainingPercent: Number.isFinite(minFrac) ? roundPct(minFrac) : null,
    earliestResetAt,
    usage: entry.usage,
  };
}

export function buildPoolSummary({ accounts = [], usageMap = new Map(), activeAccountId = '', activeEmail = '', thresholdPercent = 10, nowMs = Date.now() }) {
  const best = pickBestBackupAccount(accounts, usageMap, {
    activeAccountId,
    activeEmail,
    thresholdPercent,
  });

  let healthyBackupCount = 0;
  let earliestMs = Infinity;
  let earliestResetAt = '';

  for (const acc of accounts) {
    const entry = usageMap.get(acc.id);
    if (!entry?.usage?.groups?.length) continue;
    const summary = summarizeAccountUsage(entry, nowMs);
    if (summary.earliestResetAt) {
      const rMs = Date.parse(summary.earliestResetAt);
      if (Number.isFinite(rMs) && rMs < earliestMs) {
        earliestMs = rMs;
        earliestResetAt = summary.earliestResetAt;
      }
    }
    if (!acc.isActive && summary.minRemainingPercent !== null && summary.minRemainingPercent > thresholdPercent) {
      healthyBackupCount += 1;
    }
  }

  return {
    totalAccounts: accounts.length,
    healthyBackupCount,
    bestBackupId: best?.id || '',
    bestBackup: best || null,
    earliestResetAt,
  };
}

export function buildUsageByIdRecord(accounts = [], usageMap = new Map(), nowMs = Date.now()) {
  const out = {};
  for (const acc of accounts) {
    out[acc.id] = summarizeAccountUsage(usageMap.get(acc.id), nowMs);
  }
  return out;
}

// Writes a strictly sanitized telemetry file for external consumers (macOS widget); never includes emails or tokens.
export function exportSanitizedTelemetry(paths, { accounts = [], usageById = {}, poolSummary = null, lsConnected = false, activeAccountId = '', nowIso = new Date().toISOString() } = {}) {
  if (!paths?.telemetryExportPath) return false;
  const sanitizedAccounts = accounts.map((acc) => {
    const info = usageById[acc.id] || {};
    const groups = (info.usage?.groups || []).map((grp) => ({
      displayName: grp.displayName || '',
      buckets: (grp.buckets || []).map((b) => ({
        bucketId: b.bucketId || '',
        displayName: b.displayName || '',
        window: b.window || '',
        remainingFraction: typeof b.remainingFraction === 'number' ? b.remainingFraction : null,
        resetTime: b.resetTime || '',
        disabled: Boolean(b.disabled),
        estimatedReset: Boolean(b.estimatedReset),
      })),
    }));
    return {
      id: acc.id,
      label: acc.label || '',
      maskedEmail: acc.maskedEmail || '',
      tierName: acc.tierName || '',
      isActive: Boolean(acc.isActive),
      lastUsedAt: acc.lastUsedAt || '',
      source: info.source || 'none',
      capturedAt: info.capturedAt || '',
      isStale: Boolean(info.isStale),
      estimatedAnyReset: Boolean(info.estimatedAnyReset),
      minRemainingPercent: info.minRemainingPercent ?? null,
      earliestResetAt: info.earliestResetAt || '',
      groups,
    };
  });

  const payload = {
    v: 1,
    updatedAt: nowIso,
    lsConnected: Boolean(lsConnected),
    activeAccountId: activeAccountId || '',
    poolSummary: poolSummary
      ? {
          totalAccounts: poolSummary.totalAccounts || 0,
          healthyBackupCount: poolSummary.healthyBackupCount || 0,
          bestBackupId: poolSummary.bestBackupId || '',
          earliestResetAt: poolSummary.earliestResetAt || '',
        }
      : { totalAccounts: sanitizedAccounts.length, healthyBackupCount: 0, bestBackupId: '', earliestResetAt: '' },
    accounts: sanitizedAccounts,
  };

  try {
    ensureSecureDir(dirname(paths.telemetryExportPath));
    atomicWriteFile(paths.telemetryExportPath, JSON.stringify(payload, null, 2) + '\n', 0o600);
    return true;
  } catch {
    return false;
  }
}
