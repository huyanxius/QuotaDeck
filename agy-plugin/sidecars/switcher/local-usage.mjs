import { DatabaseSync } from 'node:sqlite';
import {
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join } from 'node:path';
import { homedir } from 'node:os';

// Pricing catalog aligned 1:1 with macos-app/Core/PricingEngine.swift (USD per 1M tokens).
function estimateCostUsd({ model = '', netInput = 0, cachedRead = 0, totalOutput = 0 }) {
  const m = String(model).toLowerCase();
  let inRate = 2.0;
  let cacheRate = 0.2;
  let outRate = 12.0;

  if (m.includes('opus')) {
    inRate = 5.0;
    cacheRate = 0.5;
    outRate = 25.0;
  } else if (m.includes('sonnet')) {
    inRate = 3.0;
    cacheRate = 0.3;
    outRate = 15.0;
  } else if (m.includes('haiku')) {
    inRate = 1.0;
    cacheRate = 0.1;
    outRate = 5.0;
  } else if (m.includes('flash-lite') || m.includes('2.0-flash')) {
    inRate = 0.10;
    cacheRate = 0.025;
    outRate = 0.40;
  } else if (m.includes('flash')) {
    inRate = 0.30;
    cacheRate = 0.03;
    outRate = 2.50;
  } else if (m.includes('gemini-2.5-pro')) {
    const longCtx = netInput + cachedRead > 200_000;
    inRate = longCtx ? 2.50 : 1.25;
    cacheRate = longCtx ? 0.25 : 0.125;
    outRate = longCtx ? 15.0 : 10.0;
  } else if (m.includes('gemini')) {
    const longCtx = netInput + cachedRead > 200_000;
    inRate = longCtx ? 4.0 : 2.0;
    cacheRate = longCtx ? 0.4 : 0.2;
    outRate = longCtx ? 18.0 : 12.0;
  } else if (m.includes('gpt-5') || m.includes('codex')) {
    inRate = 1.75;
    cacheRate = 0.175;
    outRate = 14.0;
  }

  return (
    (Math.max(0, netInput) * inRate +
      Math.max(0, cachedRead) * cacheRate +
      Math.max(0, totalOutput) * outRate) /
    1_000_000
  );
}

function iterateProtoFields(buf, handler) {
  let offset = 0;
  const len = buf.length;

  function readVarint() {
    let result = 0n;
    let shift = 0n;
    while (offset < len && shift < 64n) {
      const b = buf[offset++];
      result |= BigInt(b & 0x7f) << shift;
      if ((b & 0x80) === 0) return result;
      shift += 7n;
    }
    return null;
  }

  while (offset < len) {
    const tagBig = readVarint();
    if (tagBig === null) break;
    const fieldNum = Number(tagBig >> 3n);
    const wireType = Number(tagBig & 7n);
    if (fieldNum <= 0) break;

    if (wireType === 0) {
      const v = readVarint();
      if (v === null) return;
      handler(fieldNum, 0, Number(v));
    } else if (wireType === 1) {
      if (offset + 8 > len) return;
      offset += 8;
    } else if (wireType === 2) {
      const lBig = readVarint();
      if (lBig === null) return;
      const l = Number(lBig);
      if (l < 0 || offset + l > len) return;
      const slice = buf.subarray(offset, offset + l);
      offset += l;
      handler(fieldNum, 2, slice);
    } else if (wireType === 5) {
      if (offset + 4 > len) return;
      offset += 4;
    } else {
      return;
    }
  }
}

// 1:1 mirror of macos-app/Core/AntigravityCollector.swift parseGenMetadataProto.
export function parseGenMetadataProto(buf) {
  if (!buf || !buf.length) return null;
  let chatSlice = null;
  iterateProtoFields(buf, (fieldNum, wireType, val) => {
    if (fieldNum === 1 && wireType === 2) {
      chatSlice = val;
    }
  });
  if (!chatSlice) return null;

  let model = 'gemini';
  let timestampSec = 0;
  let newInput = 0;
  let totalOutput = 0;
  let cacheRead = 0;
  let textOutput = 0;
  let reasoningOutput = 0;
  let responseId = '';
  let hasUsage = false;

  iterateProtoFields(chatSlice, (fieldNum, wireType, val) => {
    if (fieldNum === 19 && wireType === 2) {
      const s = Buffer.from(val).toString('utf8');
      if (s) model = s;
    } else if (fieldNum === 9 && wireType === 2) {
      iterateProtoFields(val, (mf, mw, mv) => {
        if (mf === 4 && mw === 2) {
          iterateProtoFields(mv, (tf, tw, tv) => {
            if (tf === 1 && tw === 0) timestampSec = tv;
          });
        }
      });
    } else if (fieldNum === 4 && wireType === 2) {
      hasUsage = true;
      iterateProtoFields(val, (uf, uw, uv) => {
        if (uf === 2 && uw === 0) newInput = uv;
        else if (uf === 3 && uw === 0) totalOutput = uv;
        else if (uf === 5 && uw === 0) cacheRead = uv;
        else if (uf === 9 && uw === 0) textOutput = uv;
        else if (uf === 10 && uw === 0) reasoningOutput = uv;
        else if (uf === 11 && uw === 2) responseId = Buffer.from(uv).toString('utf8');
      });
    }
  });

  if (!hasUsage) return null;
  return {
    model,
    timestampSec,
    newInput: Math.max(0, newInput),
    totalOutput: Math.max(0, totalOutput),
    cacheRead: Math.max(0, cacheRead),
    textOutput: Math.max(0, textOutput),
    reasoningOutput: Math.max(0, reasoningOutput),
    responseId,
  };
}

function emptyBucket() {
  return {
    inputTokens: 0,
    cachedReadTokens: 0,
    outputTokens: 0,
    reasoningTokens: 0,
    costUsd: 0,
    requestCount: 0,
  };
}

function addInto(target, src) {
  target.inputTokens += src.inputTokens || 0;
  target.cachedReadTokens += src.cachedReadTokens || 0;
  target.outputTokens += src.outputTokens || 0;
  target.reasoningTokens += src.reasoningTokens || 0;
  target.costUsd += src.costUsd || 0;
  target.requestCount += src.requestCount || 0;
}

function totalTokensOf(b) {
  return (b.inputTokens || 0) + (b.cachedReadTokens || 0) + (b.outputTokens || 0);
}

function formatDayKey(date) {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

function parseConversationDb(dbPath, fallbackDate, recentHourlyCutoffKey) {
  const hasWal = existsSync(`${dbPath}-wal`);
  const encodedUri = `file:${encodeURI(dbPath).replace(/\?/g, '%3F').replace(/#/g, '%23')}?immutable=1`;
  const attempts = hasWal ? [dbPath, encodedUri] : [encodedUri, dbPath];

  let db = null;
  let rows = null;
  for (const target of attempts) {
    try {
      db = new DatabaseSync(target, { readOnly: true });
      const stmt = db.prepare('SELECT data FROM gen_metadata');
      rows = stmt.all();
      break;
    } catch {
      try {
        db?.close();
      } catch {
        // ignore
      }
      db = null;
    }
  }

  if (!db || !rows) {
    return { byDay: {}, byModel: {}, hourlyByDay: {} };
  }

  try {
    const seenIds = new Set();
    const byDay = {};
    const byModel = {};
    const hourlyByDay = {};
    const fallbackKey = formatDayKey(fallbackDate);
    const fallbackHour = fallbackDate.getHours();

    for (const row of rows) {
      const data = row?.data;
      if (!data) continue;
      const buf = data instanceof Uint8Array ? data : Buffer.from(data);
      const rec = parseGenMetadataProto(buf);
      if (!rec) continue;
      if (rec.responseId) {
        if (seenIds.has(rec.responseId)) continue;
        seenIds.add(rec.responseId);
      }

      const d = rec.timestampSec > 0 ? new Date(rec.timestampSec * 1000) : fallbackDate;
      const dk = rec.timestampSec > 0 ? formatDayKey(d) : fallbackKey;
      const hr = rec.timestampSec > 0 ? d.getHours() : fallbackHour;
      const effectiveOut = rec.totalOutput > 0 ? rec.totalOutput : rec.textOutput + rec.reasoningOutput;
      const costUsd = estimateCostUsd({
        model: rec.model,
        netInput: rec.newInput,
        cachedRead: rec.cacheRead,
        totalOutput: effectiveOut,
      });

      const inc = {
        inputTokens: rec.newInput,
        cachedReadTokens: rec.cacheRead,
        outputTokens: effectiveOut,
        reasoningTokens: rec.reasoningOutput,
        costUsd,
        requestCount: 1,
      };

      if (!byDay[dk]) byDay[dk] = emptyBucket();
      addInto(byDay[dk], inc);

      if (!byModel[rec.model]) byModel[rec.model] = emptyBucket();
      addInto(byModel[rec.model], inc);

      if (dk >= recentHourlyCutoffKey) {
        if (!hourlyByDay[dk]) hourlyByDay[dk] = {};
        if (!hourlyByDay[dk][hr]) hourlyByDay[dk][hr] = emptyBucket();
        addInto(hourlyByDay[dk][hr], inc);
      }
    }

    return { byDay, byModel, hourlyByDay };
  } finally {
    try {
      db.close();
    } catch {
      // ignore
    }
  }
}

let memCache = null;

function loadDiskCache(cachePath) {
  if (memCache && memCache.path === cachePath) return memCache.entries;
  try {
    if (existsSync(cachePath)) {
      const parsed = JSON.parse(readFileSync(cachePath, 'utf8'));
      if (parsed?.v === 1 && parsed.entries && typeof parsed.entries === 'object') {
        memCache = { path: cachePath, entries: parsed.entries };
        return parsed.entries;
      }
    }
  } catch {
    // rebuild cache on error
  }
  memCache = { path: cachePath, entries: {} };
  return memCache.entries;
}

function saveDiskCache(cachePath, entries) {
  try {
    mkdirSync(dirname(cachePath), { recursive: true, mode: 0o700 });
    writeFileSync(cachePath, JSON.stringify({ v: 1, entries }), { encoding: 'utf8', mode: 0o600 });
  } catch {
    // non-fatal
  }
}

export function collectLocalAgyUsage({ homeDir = homedir(), now = new Date(), days = 365 } = {}) {
  const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const cutoffMs = todayStart.getTime() - (Math.max(1, days) - 1) * 86_400_000;
  const todayKey = formatDayKey(now);
  const recentHourlyCutoffKey = formatDayKey(new Date(todayStart.getTime() - 2 * 86_400_000));

  const cachePath = join(homeDir, '.local', 'share', 'quota-deck', 'agy-usage-cache-v1.json');
  const cache = loadDiskCache(cachePath);
  let dirty = false;

  const dirs = [
    join(homeDir, '.gemini', 'antigravity', 'conversations'),
    join(homeDir, '.gemini', 'antigravity-cli', 'conversations'),
  ];

  const byDay = {};
  const byModel = {};
  const todayByHour = {};

  for (const dir of dirs) {
    if (!existsSync(dir)) continue;
    let names;
    try {
      names = readdirSync(dir);
    } catch {
      continue;
    }

    for (const name of names) {
      if (!name.endsWith('.db')) continue;
      const fullPath = join(dir, name);
      let st;
      try {
        st = statSync(fullPath);
      } catch {
        continue;
      }
      if (!st.isFile() || st.mtimeMs < cutoffMs) continue;

      const mtime = Math.round(st.mtimeMs);
      const size = st.size;
      let entry = cache[fullPath];
      if (!entry || entry.mtime !== mtime || entry.size !== size) {
        const parsed = parseConversationDb(fullPath, new Date(st.mtimeMs), recentHourlyCutoffKey);
        entry = { mtime, size, ...parsed };
        cache[fullPath] = entry;
        dirty = true;
      }

      for (const [dk, bucket] of Object.entries(entry.byDay || {})) {
        if (!byDay[dk]) byDay[dk] = emptyBucket();
        addInto(byDay[dk], bucket);
      }
      for (const [mk, bucket] of Object.entries(entry.byModel || {})) {
        if (!byModel[mk]) byModel[mk] = emptyBucket();
        addInto(byModel[mk], bucket);
      }
      const hoursToday = entry.hourlyByDay?.[todayKey];
      if (hoursToday) {
        for (const [hr, bucket] of Object.entries(hoursToday)) {
          if (!todayByHour[hr]) todayByHour[hr] = emptyBucket();
          addInto(todayByHour[hr], bucket);
        }
      }
    }
  }

  if (dirty) {
    saveDiskCache(cachePath, cache);
  }

  const todayRaw = byDay[todayKey] || emptyBucket();
  const today = {
    costUsd: Number(todayRaw.costUsd.toFixed(4)),
    totalTokens: totalTokensOf(todayRaw),
    inputTokens: todayRaw.inputTokens,
    cachedReadTokens: todayRaw.cachedReadTokens,
    outputTokens: todayRaw.outputTokens,
    requestCount: todayRaw.requestCount,
  };

  const activeDayKeys = Object.keys(byDay)
    .filter((k) => byDay[k].costUsd > 0 || totalTokensOf(byDay[k]) > 0)
    .sort();

  let allCost = 0;
  let allTokens = 0;
  let peakDay = null;
  const monthBuckets = {};

  for (const dk of activeDayKeys) {
    const b = byDay[dk];
    const t = totalTokensOf(b);
    allCost += b.costUsd;
    allTokens += t;
    if (!peakDay || b.costUsd > peakDay.costUsd) {
      peakDay = { dayKey: dk, costUsd: Number(b.costUsd.toFixed(2)), totalTokens: t };
    }
    const mk = dk.slice(0, 7);
    if (!monthBuckets[mk]) monthBuckets[mk] = { costUsd: 0, totalTokens: 0 };
    monthBuckets[mk].costUsd += b.costUsd;
    monthBuckets[mk].totalTokens += t;
  }

  const rangeLabel = activeDayKeys.length
    ? `${activeDayKeys[0].slice(5).replace('-', '/')} → ${activeDayKeys[activeDayKeys.length - 1].slice(5).replace('-', '/')}`
    : '暂无记录';

  const buildDenseSeries = (nDays) => {
    const arr = [];
    for (let offset = -(nDays - 1); offset <= 0; offset++) {
      const d = new Date(todayStart.getTime() + offset * 86_400_000);
      const dk = formatDayKey(d);
      const b = byDay[dk];
      arr.push({
        dayKey: dk,
        label: offset === 0 ? '今天' : `${d.getMonth() + 1}/${d.getDate()}`,
        costUsd: b ? Number(b.costUsd.toFixed(3)) : 0,
        totalTokens: b ? totalTokensOf(b) : 0,
      });
    }
    return arr;
  };

  const todayHourly = Array.from({ length: 24 }, (_, hr) => {
    const b = todayByHour[String(hr)];
    return {
      hour: hr,
      label: String(hr).padStart(2, '0'),
      costUsd: b ? Number(b.costUsd.toFixed(3)) : 0,
      totalTokens: b ? totalTokensOf(b) : 0,
    };
  });

  const monthly = Object.keys(monthBuckets)
    .sort()
    .map((mk) => ({
      monthKey: mk,
      label: `${Number(mk.slice(5))}月`,
      costUsd: Number(monthBuckets[mk].costUsd.toFixed(2)),
      totalTokens: monthBuckets[mk].totalTokens,
    }));

  const topModels = Object.entries(byModel)
    .map(([model, b]) => ({
      model: model.replace(/^models\//, ''),
      costUsd: Number(b.costUsd.toFixed(2)),
      totalTokens: totalTokensOf(b),
      requestCount: b.requestCount,
    }))
    .filter((m) => m.costUsd > 0 || m.totalTokens > 0)
    .sort((a, b) => (Math.abs(b.costUsd - a.costUsd) > 0.01 ? b.costUsd - a.costUsd : b.totalTokens - a.totalTokens))
    .slice(0, 10);

  return {
    updatedAt: now.toISOString(),
    today,
    allTime: {
      costUsd: Number(allCost.toFixed(2)),
      totalTokens: allTokens,
      activeDays: activeDayKeys.length,
      rangeLabel,
      peakDay,
    },
    todayHourly,
    daily7: buildDenseSeries(7),
    daily30: buildDenseSeries(30),
    heatmap: buildDenseSeries(112), // 16 weeks x 7 days
    monthly,
    topModels,
  };
}
