import { randomBytes } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const [gatewayDefaults, command] = process.argv.slice(2);
const state = process.env.STATE_DIRECTORY;
const tokenPath = join(state, 'token');
const defaults = JSON.parse(readFileSync(gatewayDefaults, 'utf8'));
let token;
try {
  token = readFileSync(tokenPath, 'utf8').trim();
} catch (error) {
  if (error.code !== 'ENOENT') throw error;
  token = randomBytes(32).toString('base64url');
  writeFileSync(tokenPath, `${token}\n`, { flag: 'wx', mode: 0o600 });
}
if (!/^[\w-]{43}$/.test(token)) throw new Error('Invalid Antigravity gateway token');

const config = {
  version: 1,
  listener: {
    host: '127.0.0.1',
    port: 8765,
    path: '/ahp',
    allowAnyOrigin: false,
    allowedOrigins: ['vscode-file://agents', 'vscode-file://vscode-app'],
  },
  auth: { token },
  database: { path: join(state, 'sessions.db') },
  providers: [
    ...defaults.providers.map(({ id }) => ({ id, enabled: false })),
    { id: 'antigravity', displayName: 'Google Antigravity', command, args: ['acp'] },
  ],
};
writeFileSync(join(process.env.RUNTIME_DIRECTORY, 'config.json'), JSON.stringify(config), { mode: 0o600 });
