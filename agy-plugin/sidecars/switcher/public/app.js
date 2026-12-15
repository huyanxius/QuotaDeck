(function () {
  'use strict';

  const SVG_NS = 'http://www.w3.org/2000/svg';
  const TICK_INTERVAL_MS = 30_000;
  const TOAST_DURATION_MS = 3800;
  const PREVIEW_RESET_DELAY_MS = 650;
  const STAGE_THEME_STORAGE_KEY = 'quota-deck-stage-theme';

  const state = {
    revealEmails: false,
    sortBy: 'quota',
    modelView: 'gemini',
    previewAccountId: '',
    previewTimer: null,
    stageThemeOverride: '',
    hostTheme: '',
    stage: null,
    data: null,
    loading: false,
    busyAction: false,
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
    connEl.textContent = connected ? '' : '离线';
    connEl.classList.toggle('hidden', connected);

    const revealBtn = el('toggle-reveal-btn');
    revealBtn.setAttribute('aria-pressed', String(state.revealEmails));
    revealBtn.title = state.revealEmails ? '隐藏完整邮箱' : '显示完整邮箱';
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
    el('pool-summary').textContent = `${pool.healthyBackupCount ?? 0} 备用充裕`;

    const quickAuto = el('quick-auto-switch');
    quickAuto.setAttribute('aria-pressed', String(Boolean(data?.settings?.autoSwitchEnabled)));
    quickAuto.disabled = state.busyAction;

    const smartBtn = el('smart-switch-btn');
    const hasBackup = accounts.some((a) => !a.isActive);
    smartBtn.disabled = !hasBackup || Boolean(data?.switching) || state.busyAction;
    smartBtn.textContent = data?.switching ? '切换中…' : '按余量切换';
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
    if (!acc.isActive) {
      const switchBtn = makeEl('button', 'text-action row-action-primary', '切换');
      switchBtn.type = 'button';
      switchBtn.disabled = Boolean(state.data?.switching) || state.busyAction;
      switchBtn.addEventListener('click', (ev) => {
        ev.stopPropagation();
        promptSwitchAccount(acc);
      });
      actions.appendChild(switchBtn);
    }

    const renameBtn = makeEl('button', 'text-action', '改名');
    renameBtn.type = 'button';
    renameBtn.setAttribute('aria-label', `重命名 ${acc.label || acc.maskedEmail}`);
    renameBtn.addEventListener('click', (ev) => {
      ev.stopPropagation();
      openRenameDialog(acc);
    });
    actions.appendChild(renameBtn);

    if (!acc.isActive) {
      const delBtn = makeEl('button', 'text-action is-danger', '移除');
      delBtn.type = 'button';
      delBtn.setAttribute('aria-label', `移除 ${acc.label || acc.maskedEmail}`);
      delBtn.addEventListener('click', (ev) => {
        ev.stopPropagation();
        promptRemoveAccount(acc);
      });
      actions.appendChild(delBtn);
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
    renderSettings(state.data);
    el('footer-version').textContent = state.data.pluginVersion ? `v${state.data.pluginVersion}` : '';
  }

  async function loadDashboard({ forceRefresh = false } = {}) {
    if (state.loading) return;
    state.loading = true;
    const refreshBtn = el('refresh-btn');
    refreshBtn.textContent = '同步中';
    refreshBtn.disabled = true;
    try {
      state.data = await apiPost('/api/dashboard', {
        revealEmails: state.revealEmails,
        forceRefresh,
      });
      renderAll();
    } catch (err) {
      showToast(err.message || '加载看板失败', { isError: true });
    } finally {
      state.loading = false;
      refreshBtn.textContent = '刷新';
      refreshBtn.disabled = false;
    }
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

    setInterval(() => {
      if (state.data) renderAll();
    }, TICK_INTERVAL_MS);
  }

  document.addEventListener('DOMContentLoaded', () => {
    bindEvents();
    initRingStage();
    void loadDashboard({ forceRefresh: false });
  });
})();
