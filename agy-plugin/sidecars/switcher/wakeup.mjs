import { execFile } from 'node:child_process';
import { existsSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';
import { promisify } from 'node:util';

const execFileAsync = promisify(execFile);

export function resolveAgyCliBinary(env = process.env) {
  const explicit = typeof env?.ANTIGRAVITY_CLI_BIN === 'string' ? env.ANTIGRAVITY_CLI_BIN.trim() : '';
  if (explicit && existsSync(explicit)) return explicit;

  const home = env?.HOME || homedir();
  const candidates = [
    join(home, '.local', 'bin', 'agy'),
    '/opt/homebrew/bin/agy',
    '/usr/local/bin/agy',
  ];
  for (const p of candidates) {
    if (existsSync(p)) return p;
  }
  return 'agy';
}

// Sends a minimal 1-token official `agy -p` turn against the currently signed-in account
// so its reset 5h / weekly quota clock starts ticking immediately without touching any project files.
export async function pingActiveAccountWithAgy({
  env = process.env,
  timeoutMs = 45_000,
  execFileFn = execFileAsync,
} = {}) {
  const agyBin = resolveAgyCliBinary(env);
  const startedAt = Date.now();
  const safeCwd = tmpdir();
  const args = [
    '-p',
    '1',
    '--effort',
    'none',
    '--disable-slash-commands',
    '--print-timeout',
    '30s',
  ];

  try {
    await execFileFn(agyBin, args, {
      cwd: safeCwd,
      timeout: timeoutMs,
      maxBuffer: 1024 * 1024,
      env: { ...env },
      windowsHide: true,
    });
    return { ok: true, elapsedMs: Date.now() - startedAt, agyBin };
  } catch (err) {
    const code = err?.code === 'ENOENT' ? 'AGY_CLI_NOT_FOUND' : (err?.killed ? 'WAKEUP_TIMEOUT' : 'WAKEUP_PING_FAILED');
    return {
      ok: false,
      code,
      elapsedMs: Date.now() - startedAt,
      agyBin,
      error: err?.message || code,
    };
  }
}
