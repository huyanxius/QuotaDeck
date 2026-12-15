(function () {
  'use strict';

  const SVG_NS = 'http://www.w3.org/2000/svg';
  const AUTO_REFRESH_INTERVAL_MS = 30_000;
  const TOAST_DURATION_MS = 3800;
  const PREVIEW_RESET_DELAY_MS = 650;
  const STAGE_THEME_STORAGE_KEY = 'quota-deck-stage-theme';

  const ICON_PATHS = {
    switch: ['M7 16V4m0 0-3 3m3-3 3 3', 'M17 8v12m0 0-3-3m3 3 3-3'],
    wakeup: ['M13 2 4.8 13.4h6.4L10.5 22l8.7-11.4h-6.4L13 2Z'],
    rename: ['M12 20h9', 'M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4 12.5-12.5Z'],
    remove: ['M3 6h18', 'M8 6V4h8v2', 'M19 6l-1 14H6L5 6', 'M10 11v6', 'M14 11v6'],
  };

  function createIconSvg(kind) {
    const svg = document.createElementNS(SVG_NS, 'svg');
    svg.setAttribute('viewBox', '0 0 24 24');
    svg.setAttribute('class', 'ic');
    svg.setAttribute('aria-hidden', 'true');
    for (const d of ICON_PATHS[kind] || []) {
      const p = document.createElementNS(SVG_NS, 'path');
      p.setAttribute('d', d);
      svg.appendChild(p);
    }
    return svg;
  }

  function createRowIconButton({ kind, title, ariaLabel, extraClass = '', disabled = false, onClick }) {
    const btn = makeEl('button', `row-icon-btn ${extraClass}`.trim());
    btn.type = 'button';
    btn.title = title;
    btn.setAttribute('aria-label', ariaLabel || title);
    btn.disabled = disabled;
    btn.appendChild(createIconSvg(kind));
    btn.addEventListener('click', (ev) => {
      ev.stopPropagation();
      onClick(ev);
    });
    return btn;
  }

  const state = {
    revealEmails: false,
    sortBy: 'quota',
    modelView: 'gemini',
    activeView: 'accounts',
    usageRange: '30d',
    usageMetric: 'cost',
    localUsage: null,
    localUsageLoading: false,
    hoveredBarIdx: -1,
    previewAccountId: '',
    previewTimer: null,
    stageThemeOverride: '',
    hostTheme: '',
    stage: null,
    data: null,
    loading: false,
    busyAction: false,
    lastSyncAtMs: 0,
    toastTimer: null,
    renameTargetId: '',
    confirmHandler: null,
  };

  const el = (id) => document.getElementById(id);

  function createMiniRing(pct, levelCls, isActive) {
    const svg = document.createElementNS(SVG_NS, 'svg');
    svg.setAttribute('viewBox', '0 0 20 20');
    svg.setAttribute('class', 'row-ring');
    svg.setAttribute('aria-hidden', 'true');

    const radius = 7.4;
    const circumference = 2 * Math.PI * radius;

    const track = document.createElementNS(SVG_NS, 'circle');
    track.setAttribute('cx', '10');
    track.setAttribute('cy', '10');
    track.setAttribute('r', String(radius));
    track.setAttribute('class', 'row-ring-track');
    svg.appendChild(track);

    if (pct !== null && pct !== undefined && pct > 0) {
      const clamped = Math.min(100, Math.max(0, pct));
      const arc = document.createElementNS(SVG_NS, 'circle');
      arc.setAttribute('cx', '10');
      arc.setAttribute('cy', '10');
      arc.setAttribute('r', String(radius));
      arc.setAttribute('class', ['row-ring-arc', levelCls].filter(Boolean).join(' '));
      arc.setAttribute('stroke-dasharray', circumference.toFixed(2));
      arc.setAttribute('stroke-dashoffset', (circumference * (1 - clamped / 100)).toFixed(2));
      svg.appendChild(arc);
    }

    if (isActive) {
      const core = document.createElementNS(SVG_NS, 'circle');
      core.setAttribute('cx', '10');
      core.setAttribute('cy', '10');
      core.setAttribute('r', '2.4');
      core.setAttribute('class', 'row-ring-core');
      svg.appendChild(core);
    }

    return svg;
  }

  function createWeeklyResetPips(resetInfo) {
    const svg = document.createElementNS(SVG_NS, 'svg');
    svg.setAttribute('viewBox', '0 0 38 10');
    svg.setAttribute('class', 'reset-pips');
    svg.setAttribute('aria-hidden', 'true');

    const elapsedDays = resetInfo.elapsedDays;
    const fillStateCls = resetInfo.isReset ? 'is-ready' : resetInfo.isSoon ? 'is-soon' : '';

    for (let i = 0; i < 7; i++) {
      const x = (1 + i * 5.4).toFixed(1);

      const track = document.createElementNS(SVG_NS, 'rect');
      track.setAttribute('x', x);
      track.setAttribute('y', '1');
      track.setAttribute('width', '3.6');
      track.setAttribute('height', '8');
      track.setAttribute('rx', '1');
      track.setAttribute('class', 'pip-track');
      svg.appendChild(track);

      if (elapsedDays !== null) {
        const frac = Math.min(1, Math.max(0, elapsedDays - i));
        if (frac > 0.08) {
          const h = Math.max(2, Math.min(8, frac * 8));
          const y = 9 - h;
          const fill = document.createElementNS(SVG_NS, 'rect');
          fill.setAttribute('x', x);
          fill.setAttribute('y', y.toFixed(1));
          fill.setAttribute('width', '3.6');
          fill.setAttribute('height', h.toFixed(1));
          fill.setAttribute('rx', '1');
          fill.setAttribute('class', ['pip-fill', fillStateCls].filter(Boolean).join(' '));
          svg.appendChild(fill);
        }
      }
    }

    return svg;
  }

  function resolveEffectiveTheme() {
    if (state.stageThemeOverride === 'dark' || state.stageThemeOverride === 'light') {
      return state.stageThemeOverride;
    }
    if (state.hostTheme === 'dark' || state.hostTheme === 'light') {
      return state.hostTheme;
    }
    const attr = document.documentElement.getAttribute('data-theme');
    if (attr === 'dark' || attr === 'light') return attr;
    return window.matchMedia?.('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
  }

  function applyStageTheme() {
    const theme = resolveEffectiveTheme();
    document.documentElement.setAttribute('data-theme', theme);
    const isDark = theme === 'dark';
    const btn = el('stage-theme-btn');
    if (btn) {
      btn.setAttribute('aria-pressed', String(isDark));
      btn.title = isDark ? '切换到白天舞台' : '切换到夜里舞台';
    }
    state.stage?.setTheme(isDark);
  }

  function loadSavedThemeOverride() {
    try {
      const saved = window.localStorage?.getItem(STAGE_THEME_STORAGE_KEY);
      if (saved === 'dark' || saved === 'light') state.stageThemeOverride = saved;
    } catch {
      // Storage may be unavailable inside restricted webviews.
    }
  }

  function toggleStageTheme() {
    const next = resolveEffectiveTheme() === 'dark' ? 'light' : 'dark';
    state.stageThemeOverride = next;
    try {
      window.localStorage?.setItem(STAGE_THEME_STORAGE_KEY, next);
    } catch {
      // Best-effort persistence.
    }
    applyStageTheme();
  }

  async function apiPost(path, body = {}) {
    const fetcher = window.sidecar?.fetch ? window.sidecar.fetch.bind(window.sidecar) : window.fetch.bind(window);
    const resp = await fetcher(path, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    });
    const text = await resp.text();
    let parsed = {};
    try {
      parsed = text ? JSON.parse(text) : {};
    } catch {
      parsed = { error: text || '响应解析失败' };
    }
    if (!resp.ok) {
      const err = new Error(parsed.error || `请求失败（${resp.status}）`);
      err.code = parsed.code || '';
      err.status = resp.status;
      err.payload = parsed;
      throw err;
    }
    return parsed;
  }

  function showToast(message, { isError = false } = {}) {
    const box = el('toast');
    if (!box) return;
    box.textContent = message;
    box.classList.toggle('is-error', isError);
    box.classList.remove('hidden');
    clearTimeout(state.toastTimer);
    state.toastTimer = setTimeout(() => {
      box.classList.add('hidden');
    }, isError ? 5500 : TOAST_DURATION_MS);
  }

  function roundPct(fraction) {
    if (typeof fraction !== 'number' || !Number.isFinite(fraction)) return null;
    return Math.round(Math.min(1, Math.max(0, fraction)) * 100);
  }

  function levelClass(pct, threshold = 10) {
    if (pct === null || pct === undefined) return 'is-muted';
    if (pct <= Math.max(15, threshold)) return 'is-danger';
    if (pct <= 40) return 'is-warn';
    return '';
  }

  function pad2(n) {
    return String(n).padStart(2, '0');
  }

  function formatExactResetTime(iso, nowMs = Date.now()) {
    if (!iso) return '';
    const targetMs = Date.parse(iso);
    if (!Number.isFinite(targetMs)) return '';
    const target = new Date(targetMs);
    const now = new Date(nowMs);
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    const targetDayStart = new Date(target.getFullYear(), target.getMonth(), target.getDate()).getTime();
    const dayDiff = Math.round((targetDayStart - todayStart) / 86_400_000);
    const hhmm = `${pad2(target.getHours())}:${pad2(target.getMinutes())}`;
    if (dayDiff === 0) return `今天 ${hhmm}`;
    if (dayDiff === 1) return `明天 ${hhmm}`;
    return `${target.getMonth() + 1}/${target.getDate()} ${hhmm}`;
  }

  function formatCountdown(iso, { nowMs = Date.now(), compact = false } = {}) {
    if (!iso) return '';
    const targetMs = Date.parse(iso);
    if (!Number.isFinite(targetMs)) return '';
    const diffSec = Math.floor((targetMs - nowMs) / 1000);
    if (diffSec <= 0) return compact ? '已到点' : '即将重置';
    const days = Math.floor(diffSec / 86400);
    const hours = Math.floor((diffSec % 86400) / 3600);
    const mins = Math.floor((diffSec % 3600) / 60);
    if (days > 0) return compact ? `${days}天${hours}时` : `${days}天${hours}小时`;
    if (hours > 0) return compact ? `${hours}时${mins}分` : `${hours}小时${mins}分`;
    return compact ? `${Math.max(1, mins)}分` : `${Math.max(1, mins)}分钟`;
  }

  function formatBucketReset(bucket, { nowMs = Date.now(), compact = true } = {}) {
    if (!bucket) {
      return { text: '--', exact: '', isReset: false, isSoon: false, isMuted: true, elapsedDays: null };
    }
    if (bucket.estimatedReset) {
      const exact = bucket.resetTime ? formatExactResetTime(bucket.resetTime, nowMs) : '';
      return { text: '已重置', exact, isReset: true, isSoon: false, isMuted: false, elapsedDays: 7 };
    }
    if (!bucket.resetTime) {
      const pct = roundPct(bucket.remainingFraction);
      return {
        text: pct !== null && pct >= 100 ? '满额' : '--',
        exact: '',
        isReset: false,
        isSoon: false,
        isMuted: true,
        elapsedDays: null,
      };
    }
    const targetMs = Date.parse(bucket.resetTime);
    if (!Number.isFinite(targetMs)) {
      return { text: '--', exact: '', isReset: false, isSoon: false, isMuted: true, elapsedDays: null };
    }
    const exact = formatExactResetTime(bucket.resetTime, nowMs);
    const remainMs = targetMs - nowMs;
    if (remainMs <= 0) {
      return { text: '即将重置', exact, isReset: true, isSoon: true, isMuted: false, elapsedDays: 7 };
    }
    const remainDays = Math.min(7, Math.max(0, remainMs / 86_400_000));
    const elapsedDays = Math.min(7, Math.max(0, 7 - remainDays));
    const cd = formatCountdown(bucket.resetTime, { nowMs, compact });
    return {
      text: cd || exact,
      exact,
      isReset: false,
      isSoon: remainMs < 86_400_000,
      isMuted: false,
      elapsedDays,
    };
  }

  function shortenTier(tierName) {
    if (!tierName) return '';
    if (/ultra/i.test(tierName)) return 'Ultra';
    if (/pro/i.test(tierName)) return 'Pro';
    return tierName.replace(/^Google\s+AI\s+/i, '');
  }

  function extractWindowBuckets(group) {
    const buckets = Array.isArray(group?.buckets) ? group.buckets : [];
    let fiveH = null;
    let weekly = null;
    for (const b of buckets) {
      if (b.disabled) continue;
      const win = String(b.window || '').toLowerCase();
      const bid = String(b.bucketId || '').toLowerCase();
      if (!fiveH && (win === '5h' || bid.includes('5h'))) fiveH = b;
      else if (!weekly && (win === 'weekly' || bid.includes('weekly'))) weekly = b;
    }
    if (!fiveH && !weekly && buckets.length > 0) {
      fiveH = buckets[0];
      weekly = buckets[1] || null;
    }
    return { fiveH, weekly };
  }

  function projectLiveBuckets(usageEntry, nowMs) {
    if (!usageEntry?.usage?.groups?.length) return [];
    return usageEntry.usage.groups.map((grp) => {
      const buckets = (grp.buckets || []).map((b) => {
        const resetMs = b.resetTime ? Date.parse(b.resetTime) : NaN;
        const estimatedReset = Boolean(
          b.estimatedReset ||
            (usageEntry.source !== 'live' && !b.disabled && Number.isFinite(resetMs) && resetMs <= nowMs)
        );
        return {
          ...b,
          estimatedReset,
          remainingFraction: estimatedReset ? 1 : b.remainingFraction,
        };
      });
      return { ...grp, buckets };
    });
  }

  function findGroupForModelView(groups, modelView) {
    if (!Array.isArray(groups) || !groups.length) return null;
    if (modelView === '3p') {
      return groups.find((g) => /claude|gpt|3p/i.test(g.displayName || '')) || null;
    }
    return groups.find((g) => /gemini/i.test(g.displayName || '')) || groups[0];
  }

  function computeSortMetrics(account, usageEntry, modelView, nowMs) {
    const groups = projectLiveBuckets(usageEntry, nowMs);
    const targetGrp = findGroupForModelView(groups, modelView);
    const { weekly } = extractWindowBuckets(targetGrp);

    const weeklyRemain =
      weekly && !weekly.disabled && typeof weekly.remainingFraction === 'number'
        ? weekly.remainingFraction
        : -1;

    let weeklyResetMs = Infinity;
    if (weekly?.resetTime && !weekly.estimatedReset) {
      const ms = Date.parse(weekly.resetTime);
      if (Number.isFinite(ms) && ms > nowMs) weeklyResetMs = ms;
    }

    return {
      weeklyRemain,
      weeklyResetMs,
    };
  }

  function sortAccounts(accounts, usageById, sortBy, modelView, nowMs) {
    return [...accounts].sort((a, b) => {
      if (a.isActive !== b.isActive) return a.isActive ? -1 : 1;
      const ma = computeSortMetrics(a, usageById?.[a.id], modelView, nowMs);
      const mb = computeSortMetrics(b, usageById?.[b.id], modelView, nowMs);
      if (sortBy === 'reset') {
        if (ma.weeklyResetMs !== mb.weeklyResetMs) return ma.weeklyResetMs - mb.weeklyResetMs;
        return mb.weeklyRemain - ma.weeklyRemain;
      }
      if (mb.weeklyRemain !== ma.weeklyRemain) return mb.weeklyRemain - ma.weeklyRemain;
      return ma.weeklyResetMs - mb.weeklyResetMs;
    });
  }

  function makeEl(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined && text !== null) node.textContent = text;
    return node;
  }

  function renderTopbar(data) {
    const connected = Boolean(data?.active?.lsConnected);
    const connEl = el('ls-status-text');
    if (connEl) {
      connEl.classList.toggle('hidden', connected);
    }

    const revealBtn = el('toggle-reveal-btn');
    if (revealBtn) {
      revealBtn.setAttribute('aria-pressed', String(state.revealEmails));
      revealBtn.title = state.revealEmails ? '隐藏完整邮箱' : '显示完整邮箱';
    }
  }

  function renderUnsavedStrip(data) {
    const strip = el('unsaved-strip');
    const desc = el('unsaved-desc');
    const form = el('capture-form');
    const active = data?.active || {};
    const accounts = data?.accounts || [];
    const hasActiveSaved = accounts.some((a) => a.isActive);
    const displayEmail = state.revealEmails ? (active.email || active.maskedEmail) : active.maskedEmail;

    if (!hasActiveSaved && active.present && active.valid) {
      desc.textContent = `当前账号 ${displayEmail || '未知邮箱'} 尚未加入看板，保存后即可纳入监控与切换。`;
      form.classList.remove('hidden');
      strip.classList.remove('hidden');
      return;
    }
    if (!hasActiveSaved && active.present && !active.valid && !active.lsConnected) {
      desc.textContent = '本机登录凭证异常，点击「添加」通过官方 Google 登录重建会话。';
      form.classList.add('hidden');
      strip.classList.remove('hidden');
      return;
    }
    strip.classList.add('hidden');
  }

  function deriveLedTag(acc, activeState) {
    const candidates = [
      acc?.label,
      (acc?.email || acc?.maskedEmail || activeState?.maskedEmail || '').split('@')[0],
    ];
    for (const raw of candidates) {
      const cleaned = String(raw || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
      if (cleaned.length >= 2) return cleaned.slice(0, 7);
    }
    return acc?.isActive ? 'ACTIVE' : 'ACC';
  }

  function renderHeroStage(data, nowMs) {
    const accounts = data?.accounts || [];
    const activeAcc = accounts.find((a) => a.isActive) || null;
    const previewAcc = state.previewAccountId
      ? accounts.find((a) => a.id === state.previewAccountId) || null
      : null;
    const focusAcc = previewAcc || activeAcc;
    const isPreviewingOther = Boolean(previewAcc && (!activeAcc || previewAcc.id !== activeAcc.id));
    const activeState = data?.active || {};
    const threshold = data?.settings?.thresholdPercent ?? 10;

    el('hero-name').textContent = focusAcc?.label || (focusAcc ? '未命名账号' : activeState.maskedEmail || '未登录');
    el('hero-tier').textContent = shortenTier(focusAcc?.tierName || activeState.tierName || '');

    const usageEntry = focusAcc
      ? data?.usageById?.[focusAcc.id]
      : data?.activeUsage
        ? { source: 'live', usage: data.activeUsage }
        : null;
    const groups = projectLiveBuckets(usageEntry, nowMs);
    const targetGrp = findGroupForModelView(groups, state.modelView);
    const { fiveH, weekly } = extractWindowBuckets(targetGrp);

    const sourceEl = el('hero-source');
    if (isPreviewingOther) {
      sourceEl.textContent = '预览';
      sourceEl.className = 'source-tag is-preview';
    } else if (usageEntry?.source === 'live') {
      sourceEl.textContent = '实时';
      sourceEl.className = 'source-tag';
    } else if (usageEntry?.source === 'snapshot') {
      sourceEl.textContent = '快照';
      sourceEl.className = 'source-tag';
    } else {
      sourceEl.textContent = '';
      sourceEl.className = 'source-tag';
    }

    const weeklyPct = roundPct(weekly?.remainingFraction);
    const fiveHPct = roundPct(fiveH?.remainingFraction);

    const wkReset = formatBucketReset(weekly, { nowMs, compact: true });
    const wkEl = el('stage-weekly-text');
    if (!weekly) {
      wkEl.textContent = '周重置 --';
    } else if (wkReset.isReset || wkReset.isMuted) {
      wkEl.textContent = `周额度${wkReset.text}`;
    } else {
      wkEl.textContent = `${wkReset.text}后周重置`;
    }
    wkEl.title = wkReset.exact ? `精确重置时间：${wkReset.exact}` : '';
    wkEl.className = `placard-weekly${wkReset.isReset ? ' is-reset' : ''}`;

    const fhReset = formatBucketReset(fiveH, { nowMs, compact: true });
    const fhPctTxt = fiveHPct === null ? '--' : `${fiveHPct}%`;
    const fhEl = el('stage-5h-text');
    fhEl.textContent = `5h ${fhPctTxt} · ${fhReset.text}`;
    fhEl.title = fhReset.exact ? `5h 重置时间：${fhReset.exact}` : '';

    // Official sidecar_sdk UI hook: reflect active Weekly / 5h remaining right in AGY's side-pane tab title.
    if (!isPreviewingOther && typeof window.sidecar?.ui?.setTabTitle === 'function') {
      const wTitle = weeklyPct === null ? '--' : `${weeklyPct}%`;
      const fTitle = fiveHPct === null ? '' : ` / 5h ${fiveHPct}%`;
      try {
        window.sidecar.ui.setTabTitle(`Quota Deck · ${wTitle}${fTitle}`);
      } catch {
        // Ignore if host rejects tab title update
      }
    }

    state.stage?.setData({
      id: focusAcc?.id || 'unregistered',
      modelView: state.modelView,
      weeklyPct,
      fiveHourPct: fiveHPct,
      weeklyEstimated: Boolean(weekly?.estimatedReset),
      threshold,
      isActive: Boolean(focusAcc?.isActive),
      accountTag: deriveLedTag(focusAcc, activeState),
    });

    const pool = data?.poolSummary || {};
    el('pool-summary').textContent = `${pool.healthyBackupCount ?? 0} 备用`;

    const quickAuto = el('quick-auto-switch');
    quickAuto.setAttribute('aria-pressed', String(Boolean(data?.settings?.autoSwitchEnabled)));
    quickAuto.disabled = state.busyAction;

    const smartBtn = el('smart-switch-btn');
    const smartLbl = el('smart-switch-label');
    const hasBackup = accounts.some((a) => !a.isActive);
    smartBtn.disabled = !hasBackup || Boolean(data?.switching) || state.busyAction;
    smartBtn.title = data?.switching ? '正在切换账号…' : '按余量自动切换最优备用号';
    if (smartLbl) smartLbl.textContent = data?.switching ? '切换中' : '换号';

    // Update one-click wakeup icon button + numeric reset badge
    const wakeBtn = el('wakeup-pool-btn');
    const wakeBadge = el('wakeup-badge');
    if (wakeBtn) {
      const resetAccounts = findResetAccounts(data, nowMs);
      wakeBtn.disabled = !accounts.length || Boolean(data?.switching) || state.busyAction;
      wakeBtn.classList.toggle('has-reset', resetAccounts.length > 0);
      wakeBtn.title =
        resetAccounts.length > 0
          ? `一键唤醒 ${resetAccounts.length} 个已重置账号，开启新额度周期`
          : '免重启唤醒当前账号，开启新周期';
      if (wakeBadge) {
        wakeBadge.textContent = resetAccounts.length > 0 ? String(resetAccounts.length) : '';
        wakeBadge.classList.toggle('hidden', resetAccounts.length === 0);
      }
    }
  }

  function formatUsd(val) {
    const n = Number(val) || 0;
    if (n >= 1000) return `$${n.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
    return `$${n.toFixed(2)}`;
  }

  function formatCompactTokens(val) {
    const n = Number(val) || 0;
    if (n >= 1e9) return `${(n / 1e9).toFixed(2)}B`;
    if (n >= 1e6) return `${(n / 1e6).toFixed(1)}M`;
    if (n >= 1e3) return `${(n / 1e3).toFixed(1)}K`;
    return String(Math.round(n));
  }

  function findResetAccounts(data, nowMs) {
    const accounts = data?.accounts || [];
    return accounts.filter((acc) => {
      const entry = data?.usageById?.[acc.id];
      const groups = projectLiveBuckets(entry, nowMs);
      const grp = findGroupForModelView(groups, 'gemini');
      const { weekly } = extractWindowBuckets(grp);
      return Boolean(weekly?.estimatedReset || entry?.estimatedAnyReset);
    });
  }

  function syncPreviewRowClasses() {
    for (const row of document.querySelectorAll('.account-row')) {
      const id = row.dataset.accountId || '';
      row.classList.toggle('is-previewing', Boolean(state.previewAccountId && id === state.previewAccountId));
    }
  }

  function setPreviewAccount(accountId) {
    clearTimeout(state.previewTimer);
    if (state.previewAccountId === accountId) return;
    state.previewAccountId = accountId;
    syncPreviewRowClasses();
    if (state.data) renderHeroStage(state.data, Date.now());
  }

  function schedulePreviewReset() {
    clearTimeout(state.previewTimer);
    state.previewTimer = setTimeout(() => {
      if (!state.previewAccountId) return;
      state.previewAccountId = '';
      syncPreviewRowClasses();
      if (state.data) renderHeroStage(state.data, Date.now());
    }, PREVIEW_RESET_DELAY_MS);
  }

  function renderAccountRow(acc, usageEntry, threshold, nowMs) {
    const isPreviewing = Boolean(state.previewAccountId && state.previewAccountId === acc.id);
    const li = makeEl('li', `account-row${acc.isActive ? ' is-active' : ''}${isPreviewing ? ' is-previewing' : ''}`);
    li.dataset.accountId = acc.id;
    li.addEventListener('pointerenter', () => setPreviewAccount(acc.id));
    li.addEventListener('focusin', () => setPreviewAccount(acc.id));

    const groups = projectLiveBuckets(usageEntry, nowMs);
    const selectedGroup = findGroupForModelView(groups, state.modelView);
    const { weekly } = extractWindowBuckets(selectedGroup);
    const weeklyPct = roundPct(weekly?.remainingFraction);
    const weeklyLvl = levelClass(weeklyPct, threshold);

    const grid = makeEl('div', 'account-grid');

    const ident = makeEl('div', 'row-ident');
    ident.appendChild(createMiniRing(weeklyPct, weeklyLvl, acc.isActive));

    const nameWrap = makeEl('div', 'row-name-wrap');
    const nameLine = makeEl('div', 'row-name-line');
    nameLine.appendChild(makeEl('span', 'account-name', acc.label || '未命名账号'));
    if (acc.isActive) {
      nameLine.appendChild(makeEl('span', 'row-active-mark', '当前'));
    }
    nameWrap.appendChild(nameLine);

    if (state.revealEmails) {
      nameWrap.appendChild(makeEl('span', 'account-email', acc.email || acc.maskedEmail));
    }
    ident.appendChild(nameWrap);
    grid.appendChild(ident);

    const pctTxt = weeklyPct === null ? '--' : (weekly?.estimatedReset ? `~${weeklyPct}%` : `${weeklyPct}%`);
    grid.appendChild(makeEl('span', `row-pct ${weeklyLvl}`.trim(), pctTxt));

    const right = makeEl('div', 'row-right');
    const resetInfo = formatBucketReset(weekly, { nowMs, compact: true });
    const resetWrap = makeEl('div', 'row-reset-wrap');
    if (resetInfo.exact) {
      resetWrap.title = `周重置：${resetInfo.exact}`;
    }
    resetWrap.appendChild(createWeeklyResetPips(resetInfo));
    resetWrap.appendChild(
      makeEl(
        'span',
        `row-reset${resetInfo.isReset ? ' is-reset' : ''}${resetInfo.isSoon ? ' is-soon' : ''}${resetInfo.isMuted ? ' is-muted' : ''}`,
        resetInfo.text
      )
    );
    right.appendChild(resetWrap);

    const actions = makeEl('div', 'row-actions');
    const busy = Boolean(state.data?.switching) || state.busyAction;
    const accName = acc.label || acc.maskedEmail;

    if (!acc.isActive) {
      const switchBtn = makeEl('button', 'row-switch-pill', '切换');
      switchBtn.type = 'button';
      switchBtn.title = `切换到 ${accName}`;
      switchBtn.disabled = busy;
      switchBtn.addEventListener('click', (ev) => {
        ev.stopPropagation();
        promptSwitchAccount(acc);
      });
      actions.appendChild(switchBtn);
    }

    actions.appendChild(
      createRowIconButton({
        kind: 'wakeup',
        title: acc.isActive ? '免重启唤醒当前账号，立即开启新周期' : `唤醒 ${accName} 开启新周期后自动切回`,
        disabled: busy,
        onClick: () => promptWakeupAccounts([acc]),
      })
    );

    actions.appendChild(
      createRowIconButton({
        kind: 'rename',
        title: `重命名 ${accName}`,
        onClick: () => openRenameDialog(acc),
      })
    );

    if (!acc.isActive) {
      actions.appendChild(
        createRowIconButton({
          kind: 'remove',
          title: `移除 ${accName}`,
          extraClass: 'is-danger',
          onClick: () => promptRemoveAccount(acc),
        })
      );
    }

    right.appendChild(actions);
    grid.appendChild(right);
    li.appendChild(grid);
    return li;
  }

  function renderAccountsList(data, nowMs) {
    const accounts = data?.accounts || [];
    const list = el('accounts-list');
    el('accounts-count').textContent = String(accounts.length);

    if (!accounts.length) {
      list.replaceChildren(makeEl('li', 'empty-state', '暂无已保存账号，点击上方「添加」或保存当前账号。'));
      return;
    }

    const threshold = data?.settings?.thresholdPercent ?? 10;
    const sorted = sortAccounts(accounts, data?.usageById, state.sortBy, state.modelView, nowMs);
    list.replaceChildren(...sorted.map((acc) => renderAccountRow(acc, data?.usageById?.[acc.id], threshold, nowMs)));
  }

  function renderSettings(data) {
    const s = data?.settings || {};
    const autoOn = Boolean(s.autoSwitchEnabled);
    el('setting-auto-switch').checked = autoOn;
    el('setting-auto-resume').checked = autoOn && Boolean(s.autoResumeEnabled);
    el('setting-auto-resume').disabled = !autoOn;
    el('setting-auto-resume-row').classList.toggle('is-disabled', !autoOn);
    el('setting-alert-enabled').checked = Boolean(s.alertEnabled);

    const threshold = s.thresholdPercent ?? 10;
    el('setting-threshold').value = String(threshold);
    el('setting-threshold-val').textContent = `${threshold}%`;

    el('setting-watch-5h').checked = Boolean(s.watch5h);
    el('setting-watch-weekly').checked = Boolean(s.watchWeekly);
    el('setting-dynamic-threshold').checked = autoOn && Boolean(s.dynamicThresholdEnabled);
    el('setting-dynamic-threshold').disabled = !autoOn;
    el('setting-dynamic-row').classList.toggle('is-disabled', !autoOn);

    el('setting-natural-pause').checked = Boolean(s.naturalPauseEnabled);
    el('setting-skip-onboarding').checked = Boolean(s.skipOnboardingPrompt);

    const delaySec = s.switchDelaySec ?? 3;
    el('setting-delay').value = String(delaySec);
    el('setting-delay-val').textContent = `${delaySec} 秒`;

    const logs = Array.isArray(data?.logs) && data.logs.length ? data.logs.join('\n') : '暂无切号记录';
    el('switch-logs').textContent = logs;
  }

  function syncModelTabs() {
    for (const t of document.querySelectorAll('.model-tab')) {
      const active = (t.dataset.model || 'gemini') === state.modelView;
      t.classList.toggle('active', active);
      t.setAttribute('aria-selected', String(active));
    }
  }

  function setModelView(nextView) {
    const view = nextView === '3p' ? '3p' : 'gemini';
    if (state.modelView === view) return;
    state.modelView = view;
    syncModelTabs();
    if (state.data) renderAll();
  }

  function renderAll() {
    if (!state.data) return;
    const nowMs = Date.now();
    renderTopbar(state.data);
    renderUnsavedStrip(state.data);
    renderHeroStage(state.data, nowMs);
    renderAccountsList(state.data, nowMs);
    renderUsageSection();
    renderSettings(state.data);
    el('footer-version').textContent = state.data.pluginVersion ? `v${state.data.pluginVersion}` : '';
  }

  function setActiveView(viewName) {
    state.activeView = viewName === 'usage' ? 'usage' : 'accounts';
    for (const tab of document.querySelectorAll('.view-tab')) {
      const active = tab.dataset.view === state.activeView;
      tab.classList.toggle('active', active);
      tab.setAttribute('aria-selected', String(active));
    }
    el('accounts-view')?.classList.toggle('hidden', state.activeView !== 'accounts');
    el('usage-section')?.classList.toggle('hidden', state.activeView !== 'usage');
    if (state.activeView === 'usage' && !state.localUsage && !state.localUsageLoading) {
      void loadLocalUsage();
    } else if (state.activeView === 'usage') {
      renderUsageSection();
    }
  }

  async function loadLocalUsage() {
    if (state.localUsageLoading) return;
    state.localUsageLoading = true;
    try {
      const res = await apiPost('/api/local-usage', {});
      if (res?.usage) {
        state.localUsage = res.usage;
        renderUsageSection();
        if (state.data) renderHeroStage(state.data, Date.now());
      }
    } catch {
      // Non-fatal
    } finally {
      state.localUsageLoading = false;
    }
  }

  function renderUsageSection() {
    const kpiBox = el('usage-kpis');
    if (!kpiBox) return;
    const u = state.localUsage;
    if (!u) {
      kpiBox.replaceChildren(makeEl('div', 'empty-state', '正在读取本地 Antigravity 历史记录…'));
      return;
    }

    const peak = u.allTime?.peakDay;
    const kpis = [
      { val: formatUsd(u.today?.costUsd), lbl: '今日等效', sub: `${formatCompactTokens(u.today?.totalTokens)} · ${u.today?.requestCount || 0}次` },
      { val: formatUsd(u.allTime?.costUsd), lbl: '累计等效', sub: u.allTime?.rangeLabel || '--' },
      {
        val: formatCompactTokens(u.allTime?.totalTokens),
        lbl: `累计 ${u.allTime?.activeDays || 0} 天`,
        sub: peak ? `峰值 ${formatUsd(peak.costUsd)}` : '--',
      },
    ];
    kpiBox.replaceChildren(
      ...kpis.map((k) => {
        const cell = makeEl('div', 'kpi-cell');
        cell.appendChild(makeEl('span', 'kpi-val', k.val));
        cell.appendChild(makeEl('span', 'kpi-lbl', k.lbl));
        cell.appendChild(makeEl('span', 'kpi-sub', k.sub));
        return cell;
      })
    );

    renderUsageBarChart(u);
    renderUsageHeatmap(u);
    renderUsageModels(u);
  }

  function renderUsageBarChart(u) {
    const sumEl = el('usage-chart-summary');
    const host = el('usage-bar-chart');
    if (!sumEl || !host) return;

    let series = [];
    if (state.usageRange === 'today') {
      series = (u.todayHourly || []).map((h) => ({
        label: h.hour % 4 === 0 ? h.label : '',
        title: `今日 ${h.label}:00`,
        cost: h.costUsd || 0,
        tokens: h.totalTokens || 0,
      }));
    } else if (state.usageRange === '7d') {
      series = (u.daily7 || []).map((d) => ({
        label: d.label,
        title: d.dayKey,
        cost: d.costUsd || 0,
        tokens: d.totalTokens || 0,
      }));
    } else if (state.usageRange === 'all') {
      series = (u.monthly || []).map((m) => ({
        label: m.label,
        title: m.monthKey,
        cost: m.costUsd || 0,
        tokens: m.totalTokens || 0,
      }));
    } else {
      const list = u.daily30 || [];
      series = list.map((d, idx) => ({
        label: idx === 0 || idx === 9 || idx === 19 || idx === list.length - 1 ? d.label : '',
        title: d.dayKey,
        cost: d.costUsd || 0,
        tokens: d.totalTokens || 0,
      }));
    }

    const totalCost = series.reduce((acc, s) => acc + s.cost, 0);
    const totalTokens = series.reduce((acc, s) => acc + s.tokens, 0);
    const vals = series.map((s) => (state.usageMetric === 'cost' ? s.cost : s.tokens));
    const maxVal = Math.max(0.001, ...vals);

    const setSummary = (item) => {
      if (item) {
        sumEl.replaceChildren(
          makeEl('span', 'chart-sum-main', state.usageMetric === 'cost' ? formatUsd(item.cost) : formatCompactTokens(item.tokens)),
          makeEl('span', 'chart-sum-meta', `${item.title} · ${state.usageMetric === 'cost' ? formatCompactTokens(item.tokens) : formatUsd(item.cost)}`)
        );
      } else {
        sumEl.replaceChildren(
          makeEl('span', 'chart-sum-main', state.usageMetric === 'cost' ? formatUsd(totalCost) : formatCompactTokens(totalTokens)),
          makeEl('span', 'chart-sum-meta', state.usageMetric === 'cost' ? `${formatCompactTokens(totalTokens)} tokens` : `等效 ${formatUsd(totalCost)}`)
        );
      }
    };
    setSummary(null);

    const W = 320;
    const H = 102;
    const chartH = 78;
    const n = Math.max(1, series.length);
    const slotW = W / n;
    const barW = Math.max(4, Math.min(20, slotW * 0.56));
    const rx = Math.min(4, barW / 2);

    const svg = document.createElementNS(SVG_NS, 'svg');
    svg.setAttribute('viewBox', `0 0 ${W} ${H}`);
    svg.setAttribute('class', 'usage-bar-svg');
    const barEls = [];

    series.forEach((item, idx) => {
      const cx = idx * slotW + slotW / 2;
      const v = state.usageMetric === 'cost' ? item.cost : item.tokens;

      const track = document.createElementNS(SVG_NS, 'rect');
      track.setAttribute('x', (cx - barW / 2).toFixed(1));
      track.setAttribute('y', String(chartH - 3));
      track.setAttribute('width', barW.toFixed(1));
      track.setAttribute('height', '3');
      track.setAttribute('rx', '1.5');
      track.setAttribute('class', 'bar-track');
      svg.appendChild(track);

      if (v > 0) {
        const bh = Math.max(5, (v / maxVal) * (chartH - 4));
        const rect = document.createElementNS(SVG_NS, 'rect');
        rect.setAttribute('x', (cx - barW / 2).toFixed(1));
        rect.setAttribute('y', (chartH - bh).toFixed(1));
        rect.setAttribute('width', barW.toFixed(1));
        rect.setAttribute('height', bh.toFixed(1));
        rect.setAttribute('rx', rx.toFixed(1));
        rect.setAttribute('class', 'bar-fill');
        svg.appendChild(rect);
        barEls.push({ idx, rect });
      }

      if (item.label) {
        const txt = document.createElementNS(SVG_NS, 'text');
        txt.setAttribute('x', cx.toFixed(1));
        txt.setAttribute('y', String(H - 4));
        txt.setAttribute('class', `bar-label${item.label === '今天' ? ' is-today' : ''}`);
        txt.textContent = item.label;
        svg.appendChild(txt);
      }

      const hit = document.createElementNS(SVG_NS, 'rect');
      hit.setAttribute('x', (idx * slotW).toFixed(1));
      hit.setAttribute('y', '0');
      hit.setAttribute('width', slotW.toFixed(1));
      hit.setAttribute('height', String(H));
      hit.setAttribute('class', 'bar-hit');
      hit.addEventListener('pointerenter', () => {
        setSummary(item);
        for (const b of barEls) {
          b.rect.setAttribute('opacity', b.idx === idx ? '1' : '0.32');
        }
      });
      svg.appendChild(hit);
    });

    svg.addEventListener('pointerleave', () => {
      setSummary(null);
      for (const b of barEls) {
        b.rect.setAttribute('opacity', '1');
      }
    });

    host.replaceChildren(svg);
  }

  function renderUsageHeatmap(u) {
    const host = el('usage-heatmap');
    const detailEl = el('usage-heat-detail');
    if (!host || !detailEl) return;
    const days = u.heatmap || [];
    if (!days.length) {
      host.replaceChildren(makeEl('div', 'empty-state', '暂无活跃记录'));
      return;
    }

    const weeks = Math.ceil(days.length / 7);
    const maxCost = Math.max(1, ...days.map((d) => d.costUsd || 0));
    const activeCount = days.filter((d) => (d.costUsd || 0) > 0 || (d.totalTokens || 0) > 0).length;
    const defaultHint = `${activeCount} / ${days.length} 天活跃`;
    detailEl.textContent = defaultHint;
    detailEl.classList.remove('is-highlight');

    const cell = 15;
    const gap = 3.5;
    const W = weeks * (cell + gap) - gap;
    const H = 7 * (cell + gap) - gap;

    const svg = document.createElementNS(SVG_NS, 'svg');
    svg.setAttribute('viewBox', `0 0 ${W.toFixed(1)} ${H.toFixed(1)}`);
    svg.setAttribute('class', 'usage-heatmap-svg');

    days.forEach((d, i) => {
      const col = Math.floor(i / 7);
      const row = i % 7;
      const ratio = (d.costUsd || 0) / maxCost;
      let lvl = 'heat-l0';
      if ((d.costUsd || 0) > 0.001 || (d.totalTokens || 0) > 0) {
        if (ratio < 0.12) lvl = 'heat-l1';
        else if (ratio < 0.35) lvl = 'heat-l2';
        else if (ratio < 0.65) lvl = 'heat-l3';
        else lvl = 'heat-l4';
      }
      const rect = document.createElementNS(SVG_NS, 'rect');
      rect.setAttribute('x', (col * (cell + gap)).toFixed(1));
      rect.setAttribute('y', (row * (cell + gap)).toFixed(1));
      rect.setAttribute('width', String(cell));
      rect.setAttribute('height', String(cell));
      rect.setAttribute('rx', '3.5');
      rect.setAttribute('class', `heat-cell ${lvl}`);
      rect.addEventListener('pointerenter', () => {
        detailEl.textContent = `${d.dayKey} · ${formatUsd(d.costUsd)} · ${formatCompactTokens(d.totalTokens)}`;
        detailEl.classList.add('is-highlight');
      });
      svg.appendChild(rect);
    });

    svg.addEventListener('pointerleave', () => {
      detailEl.textContent = defaultHint;
      detailEl.classList.remove('is-highlight');
    });

    host.replaceChildren(svg);
  }

  function renderUsageModels(u) {
    const host = el('usage-models');
    if (!host) return;
    const models = (u.topModels || []).slice(0, 7);
    if (!models.length) {
      host.replaceChildren(makeEl('div', 'empty-state', '暂无模型调用明细'));
      return;
    }
    const maxCost = Math.max(0.01, ...models.map((m) => m.costUsd || 0));

    host.replaceChildren(
      ...models.map((m) => {
        const row = makeEl('div', 'model-row');
        const top = makeEl('div', 'model-row-top');
        top.appendChild(makeEl('span', 'model-name', m.model));
        const meta = makeEl('span', 'model-meta');
        meta.appendChild(makeEl('span', 'model-tok', formatCompactTokens(m.totalTokens)));
        meta.appendChild(makeEl('span', 'model-usd', formatUsd(m.costUsd)));
        top.appendChild(meta);
        row.appendChild(top);

        const pct = Math.max(3, Math.min(100, ((m.costUsd || 0) / maxCost) * 100));
        const svg = document.createElementNS(SVG_NS, 'svg');
        svg.setAttribute('viewBox', '0 0 100 5');
        svg.setAttribute('preserveAspectRatio', 'none');
        svg.setAttribute('class', 'model-bar-svg');
        const trk = document.createElementNS(SVG_NS, 'rect');
        trk.setAttribute('x', '0');
        trk.setAttribute('y', '0');
        trk.setAttribute('width', '100');
        trk.setAttribute('height', '5');
        trk.setAttribute('rx', '2.5');
        trk.setAttribute('class', 'bar-track');
        const fill = document.createElementNS(SVG_NS, 'rect');
        fill.setAttribute('x', '0');
        fill.setAttribute('y', '0');
        fill.setAttribute('width', pct.toFixed(1));
        fill.setAttribute('height', '5');
        fill.setAttribute('rx', '2.5');
        fill.setAttribute('class', 'bar-fill');
        svg.append(trk, fill);
        row.appendChild(svg);
        return row;
      })
    );
  }

  function updateRefreshStamp() {
    const stamp = el('auto-refresh-meta');
    if (!stamp) return;
    if (!state.lastSyncAtMs) {
      stamp.textContent = '30s';
      return;
    }
    const d = new Date(state.lastSyncAtMs);
    stamp.textContent = `${pad2(d.getHours())}:${pad2(d.getMinutes())} · 30s`;
  }

  async function loadDashboard({ forceRefresh = false, silent = false } = {}) {
    if (state.loading) return;
    state.loading = true;
    const refreshBtn = el('refresh-btn');
    if (refreshBtn) {
      refreshBtn.classList.add('is-spinning');
      if (!silent) refreshBtn.disabled = true;
    }
    try {
      state.data = await apiPost('/api/dashboard', {
        revealEmails: state.revealEmails,
        forceRefresh,
      });
      state.lastSyncAtMs = Date.now();
      updateRefreshStamp();
      renderAll();
      if (state.activeView === 'usage') {
        void loadLocalUsage();
      }
    } catch (err) {
      if (!silent) {
        showToast(err.message || '加载看板失败', { isError: true });
      }
    } finally {
      state.loading = false;
      if (refreshBtn) {
        refreshBtn.classList.remove('is-spinning');
        refreshBtn.disabled = false;
      }
    }
  }

  function hasBlockingOverlayOpen() {
    if (el('confirm-dialog')?.open || el('rename-dialog')?.open) return true;
    if (!el('settings-drawer')?.classList.contains('hidden')) return true;
    return false;
  }

  function openConfirm({ title, message, detail = '', okText = '确认', danger = false, onConfirm }) {
    const dlg = el('confirm-dialog');
    el('confirm-title').textContent = title;
    el('confirm-message').textContent = message;
    const detailEl = el('confirm-detail');
    if (detail) {
      detailEl.textContent = detail;
      detailEl.classList.remove('hidden');
    } else {
      detailEl.classList.add('hidden');
    }
    const okBtn = el('confirm-ok-btn');
    okBtn.textContent = okText;
    okBtn.className = danger ? 'btn btn-danger' : 'btn btn-primary';
    state.confirmHandler = onConfirm;
    dlg.showModal();
  }

  async function executeSwitch(endpoint, payload, retryTitle) {
    if (state.busyAction) return;
    state.busyAction = true;
    renderAll();
    try {
      const res = await apiPost(endpoint, payload);
      showToast(res.message || '正在重启并切换账号…');
      await loadDashboard({ forceRefresh: false });
    } catch (err) {
      if (err.code === 'ACTIVE_WORK_RUNNING' && !payload.force) {
        openConfirm({
          title: retryTitle || '检测到运行中的任务',
          message: `${err.message}\n\n确认要中断当前任务并强制执行吗？`,
          okText: '强制执行',
          danger: true,
          onConfirm: () => executeSwitch(endpoint, { ...payload, force: true }, retryTitle),
        });
      } else {
        showToast(err.message || '操作失败', { isError: true });
      }
    } finally {
      state.busyAction = false;
      renderAll();
    }
  }

  function promptSwitchAccount(acc) {
    const name = acc.label || acc.maskedEmail;
    openConfirm({
      title: `切换到 ${name}`,
      message: '将自动备份当前账号、更新统一会话凭证并重启 Antigravity 窗口，数秒后自动重开。',
      detail: `${acc.maskedEmail}${acc.tierName ? ` · ${acc.tierName}` : ''}`,
      okText: '确认切换',
      onConfirm: () => executeSwitch('/api/accounts/switch', { id: acc.id, force: false }, `强制切换到 ${name}`),
    });
  }

  function promptWakeupAccounts(targets) {
    if (!targets || !targets.length) {
      showToast('目前没有可唤醒的账号', { isError: true });
      return;
    }
    const onlyActive = targets.length === 1 && targets[0].isActive;
    const names = targets.map((a) => a.label || a.maskedEmail).join('、');
    if (onlyActive) {
      openConfirm({
        title: `免重启唤醒 ${names}`,
        message: '将通过官方 agy CLI 发送极简 1-token 探针请求，免重启窗口直接启动新的 5h / 周额度周期，并同步最新重置倒计时。',
        okText: '立即唤醒',
        onConfirm: async () => {
          if (state.busyAction) return;
          state.busyAction = true;
          renderAll();
          showToast(`正在唤醒 ${names}…`);
          try {
            const res = await apiPost('/api/accounts/wakeup', {
              ids: [targets[0].id],
              revealEmails: state.revealEmails,
            });
            if (res?.accounts) state.data = res;
            showToast(res?.message || `已唤醒 ${names}`);
            await loadDashboard({ forceRefresh: true });
          } catch (err) {
            showToast(err.message || '唤醒失败', { isError: true });
          } finally {
            state.busyAction = false;
            renderAll();
          }
        },
      });
      return;
    }

    openConfirm({
      title: `一键唤醒 ${targets.length} 个账号`,
      message: '将依次切入以下已重置账号，通过官方 agy CLI 发送极简探针开启新的 5h / 周额度循环周期，并在全部完成后自动切回你当前的原账号。',
      detail: names,
      okText: '开始唤醒队列',
      onConfirm: () =>
        executeSwitch(
          '/api/accounts/wakeup',
          { ids: targets.map((a) => a.id), force: false, revealEmails: state.revealEmails },
          '强制执行唤醒队列'
        ),
    });
  }

  function handleWakeupPool() {
    if (state.busyAction || !state.data) return;
    const nowMs = Date.now();
    const resets = findResetAccounts(state.data, nowMs);
    if (resets.length > 0) {
      promptWakeupAccounts(resets);
      return;
    }
    const active = (state.data.accounts || []).find((a) => a.isActive);
    if (active) {
      promptWakeupAccounts([active]);
    } else {
      showToast('暂无可唤醒的已保存账号', { isError: true });
    }
  }

  async function handleSmartSwitch() {
    if (state.busyAction) return;
    try {
      const res = await apiPost('/api/accounts/best', { revealEmails: state.revealEmails });
      if (!res.ok || !res.candidate) {
        showToast(res.message || '暂无可切换的备用账号', { isError: true });
        return;
      }
      const c = res.candidate;
      const name = c.label || c.maskedEmail;
      const detailParts = [state.revealEmails ? (c.email || c.maskedEmail) : c.maskedEmail];
      if (c.tierName) detailParts.push(shortenTier(c.tierName));
      if (c.fiveHourPercent !== null && c.fiveHourPercent !== undefined) detailParts.push(`5h ${Math.round(c.fiveHourPercent)}%`);
      if (c.weeklyPercent !== null && c.weeklyPercent !== undefined) detailParts.push(`周 ${Math.round(c.weeklyPercent)}%`);
      if (c.estimatedReset) detailParts.push('预计已重置');
      openConfirm({
        title: `按余量切换到 ${name}`,
        message: '已根据本地实时投影挑出余量最充裕的备用账号，确认后将关闭并重开 Antigravity。',
        detail: detailParts.join(' · '),
        okText: '立即切换',
        onConfirm: () => executeSwitch('/api/accounts/switch', { id: c.id, force: false }, `强制切换到 ${name}`),
      });
    } catch (err) {
      showToast(err.message || '无法选出备用账号', { isError: true });
    }
  }

  function promptAddAccount() {
    openConfirm({
      title: '添加新账号',
      message: '将先备份当前账号，随后清理本地登录态并重启 Antigravity 进入官方 Google 登录页。',
      okText: '备份并重启登录',
      onConfirm: () => executeSwitch('/api/accounts/new-login', { force: false }, '强制重启以添加账号'),
    });
  }

  function promptRemoveAccount(acc) {
    const name = acc.label || acc.maskedEmail;
    openConfirm({
      title: `移除 ${name}`,
      message: '将从本机加密账号库中删除该账号及其配额快照，不会影响 Google 账号本身。',
      okText: '移除',
      danger: true,
      onConfirm: async () => {
        try {
          await apiPost('/api/accounts/remove', { id: acc.id, revealEmails: state.revealEmails });
          showToast(`已移除 ${name}`);
          await loadDashboard({ forceRefresh: false });
        } catch (err) {
          showToast(err.message || '移除失败', { isError: true });
        }
      },
    });
  }

  function openRenameDialog(acc) {
    state.renameTargetId = acc.id;
    el('rename-sub').textContent = acc.maskedEmail;
    const input = el('rename-input');
    input.value = acc.label || '';
    el('rename-dialog').showModal();
    input.focus();
    input.select();
  }

  async function updateSettings(patch) {
    try {
      const res = await apiPost('/api/settings/update', { ...patch, revealEmails: state.revealEmails });
      if (state.data) {
        state.data.settings = res.settings;
        renderAll();
      }
      showToast('设置已保存');
    } catch (err) {
      showToast(err.message || '保存设置失败', { isError: true });
      await loadDashboard({ forceRefresh: false });
    }
  }

  function setDrawerOpen(open) {
    const drawer = el('settings-drawer');
    const btn = el('open-settings-btn');
    drawer.classList.toggle('hidden', !open);
    btn.classList.toggle('is-active', open);
    btn.setAttribute('aria-expanded', String(open));
  }

  function initRingStage() {
    const canvas = el('ring-stage-canvas');
    const host = el('ring-stage-host');
    if (canvas && host && window.QuotaRingStage?.mount) {
      state.stage = window.QuotaRingStage.mount({ canvas, host });
    }
    loadSavedThemeOverride();
    applyStageTheme();

    const toggleModel = () => setModelView(state.modelView === 'gemini' ? '3p' : 'gemini');
    host?.addEventListener('click', toggleModel);
    host?.addEventListener('keydown', (ev) => {
      if (ev.key === 'Enter' || ev.key === ' ') {
        ev.preventDefault();
        toggleModel();
      }
    });
  }

  function bindEvents() {
    el('stage-theme-btn').addEventListener('click', toggleStageTheme);

    el('toggle-reveal-btn').addEventListener('click', () => {
      state.revealEmails = !state.revealEmails;
      void loadDashboard({ forceRefresh: false });
    });

    el('refresh-btn').addEventListener('click', () => {
      void loadDashboard({ forceRefresh: true });
    });

    el('open-settings-btn').addEventListener('click', () => {
      const isHidden = el('settings-drawer').classList.contains('hidden');
      setDrawerOpen(isHidden);
    });

    el('close-settings-btn').addEventListener('click', () => setDrawerOpen(false));

    el('smart-switch-btn').addEventListener('click', () => void handleSmartSwitch());
    el('add-account-btn').addEventListener('click', () => promptAddAccount());

    el('quick-auto-switch').addEventListener('click', () => {
      const next = el('quick-auto-switch').getAttribute('aria-pressed') !== 'true';
      void updateSettings({ autoSwitchEnabled: next });
    });

    el('wakeup-pool-btn')?.addEventListener('click', () => handleWakeupPool());
    el('stage-spend-btn')?.addEventListener('click', () => setActiveView('usage'));

    for (const tab of document.querySelectorAll('.view-tab')) {
      tab.addEventListener('click', () => setActiveView(tab.dataset.view || 'accounts'));
    }

    for (const tab of document.querySelectorAll('[data-range]')) {
      tab.addEventListener('click', () => {
        state.usageRange = tab.dataset.range || '30d';
        for (const t of document.querySelectorAll('[data-range]')) {
          t.classList.toggle('active', t === tab);
        }
        renderUsageSection();
      });
    }

    for (const tab of document.querySelectorAll('[data-metric]')) {
      tab.addEventListener('click', () => {
        state.usageMetric = tab.dataset.metric || 'cost';
        for (const t of document.querySelectorAll('[data-metric]')) {
          t.classList.toggle('active', t === tab);
        }
        renderUsageSection();
      });
    }

    el('accounts-list').addEventListener('pointerleave', schedulePreviewReset);

    el('capture-form').addEventListener('submit', async (ev) => {
      ev.preventDefault();
      const label = el('capture-label').value.trim();
      try {
        const res = await apiPost('/api/accounts/capture', { label, revealEmails: state.revealEmails });
        el('capture-label').value = '';
        showToast(res.message || '已保存当前账号');
        await loadDashboard({ forceRefresh: true });
      } catch (err) {
        showToast(err.message || '保存账号失败', { isError: true });
      }
    });

    for (const tab of document.querySelectorAll('.model-tab')) {
      tab.addEventListener('click', () => setModelView(tab.dataset.model || 'gemini'));
    }

    for (const tab of document.querySelectorAll('.sort-tab')) {
      tab.addEventListener('click', () => {
        state.sortBy = tab.dataset.sort || 'quota';
        for (const t of document.querySelectorAll('.sort-tab')) {
          const active = t === tab;
          t.classList.toggle('active', active);
          t.setAttribute('aria-pressed', String(active));
        }
        renderAll();
      });
    }

    el('setting-auto-switch').addEventListener('change', (ev) => {
      void updateSettings({ autoSwitchEnabled: ev.target.checked });
    });
    el('setting-auto-resume').addEventListener('change', (ev) => {
      void updateSettings({ autoResumeEnabled: ev.target.checked });
    });
    el('setting-alert-enabled').addEventListener('change', (ev) => {
      void updateSettings({ alertEnabled: ev.target.checked });
    });
    el('setting-watch-5h').addEventListener('change', (ev) => {
      void updateSettings({ watch5h: ev.target.checked });
    });
    el('setting-watch-weekly').addEventListener('change', (ev) => {
      void updateSettings({ watchWeekly: ev.target.checked });
    });
    el('setting-dynamic-threshold').addEventListener('change', (ev) => {
      void updateSettings({ dynamicThresholdEnabled: ev.target.checked });
    });
    el('setting-natural-pause').addEventListener('change', (ev) => {
      void updateSettings({ naturalPauseEnabled: ev.target.checked });
    });
    el('setting-skip-onboarding').addEventListener('change', (ev) => {
      void updateSettings({ skipOnboardingPrompt: ev.target.checked });
    });
    el('setting-threshold').addEventListener('input', (ev) => {
      el('setting-threshold-val').textContent = `${ev.target.value}%`;
    });
    el('setting-threshold').addEventListener('change', (ev) => {
      void updateSettings({ thresholdPercent: Number(ev.target.value) });
    });
    el('setting-delay').addEventListener('input', (ev) => {
      el('setting-delay-val').textContent = `${ev.target.value} 秒`;
    });
    el('setting-delay').addEventListener('change', (ev) => {
      void updateSettings({ switchDelaySec: Number(ev.target.value) });
    });

    el('confirm-cancel-btn').addEventListener('click', () => {
      state.confirmHandler = null;
      el('confirm-dialog').close();
    });
    el('confirm-ok-btn').addEventListener('click', () => {
      const fn = state.confirmHandler;
      state.confirmHandler = null;
      el('confirm-dialog').close();
      if (typeof fn === 'function') void fn();
    });

    el('rename-cancel-btn').addEventListener('click', () => el('rename-dialog').close());
    el('rename-form').addEventListener('submit', async (ev) => {
      ev.preventDefault();
      const id = state.renameTargetId;
      const label = el('rename-input').value.trim();
      el('rename-dialog').close();
      if (!id) return;
      try {
        await apiPost('/api/accounts/rename', { id, label, revealEmails: state.revealEmails });
        showToast('已更新备注名');
        await loadDashboard({ forceRefresh: false });
      } catch (err) {
        showToast(err.message || '重命名失败', { isError: true });
      }
    });

    window.addEventListener('message', (ev) => {
      if (ev.source && ev.source !== window.parent && ev.source !== window) return;
      if (ev.data?.type === 'theme-change' && ev.data.theme) {
        state.hostTheme = ev.data.theme === 'dark' ? 'dark' : 'light';
        applyStageTheme();
      }
    });

    window.matchMedia?.('(prefers-color-scheme: dark)').addEventListener?.('change', () => {
      applyStageTheme();
    });

    // Auto-refresh live quota every 30s when panel is visible & idle
    setInterval(() => {
      if (document.hidden || state.busyAction || state.loading || hasBlockingOverlayOpen()) {
        if (state.data) renderAll();
        return;
      }
      void loadDashboard({ forceRefresh: true, silent: true });
    }, AUTO_REFRESH_INTERVAL_MS);

    document.addEventListener('visibilitychange', () => {
      if (!document.hidden && !state.busyAction && !state.loading) {
        if (Date.now() - state.lastSyncAtMs >= 15_000) {
          void loadDashboard({ forceRefresh: true, silent: true });
        }
      }
    });
  }

  document.addEventListener('DOMContentLoaded', () => {
    bindEvents();
    initRingStage();
    void loadDashboard({ forceRefresh: false });
  });
})();
