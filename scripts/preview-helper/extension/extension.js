const vscode = require('vscode');

const previewUrl = 'http://127.0.0.1:8081';

function activate(context) {
  const handler = vscode.window.registerUriHandler({
    async handleUri(uri) {
      if (uri.path !== '/open') {
        return;
      }

      await vscode.commands.executeCommand(
        'simpleBrowser.api.open',
        vscode.Uri.parse(previewUrl),
        {
          viewColumn: vscode.ViewColumn.Beside,
          preserveFocus: false,
        },
      );
    },
  });

  context.subscriptions.push(handler);
}

function deactivate() {}

module.exports = { activate, deactivate };
