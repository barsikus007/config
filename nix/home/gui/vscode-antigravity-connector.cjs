const { readFileSync, unwatchFile, watchFile } = require('node:fs');
const vscode = require('vscode');

exports.activate = context => {
  const { gatewayTokenFile } = context.extension.packageJSON;
  const register = () => {
    try {
      const connectionToken = readFileSync(gatewayTokenFile, 'utf8').trim();
      if (!/^[\w-]{43}$/.test(connectionToken)) throw new Error('Invalid gateway token');
      context.subscriptions.push(vscode.chat.registerRemoteAgentHost({
        name: 'Google Antigravity',
        address: '127.0.0.1:8765/ahp',
        connectionToken,
      }));
    } catch (error) {
      if (error.code === 'ENOENT') return;
      console.error('Cannot register the Antigravity gateway:', error.message);
    }
    unwatchFile(gatewayTokenFile, register);
  };
  watchFile(gatewayTokenFile, { persistent: false, interval: 1000 }, register);
  context.subscriptions.push({ dispose: () => unwatchFile(gatewayTokenFile, register) });
  register();
};
