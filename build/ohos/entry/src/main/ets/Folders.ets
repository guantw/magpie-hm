import { common } from '@kit.AbilityKit';
import { fileShare, fileUri, picker } from '@kit.CoreFileKit';

// Documents selected on the PC have a file://docs URI. Keep the decoded
// path in magpie's existing settings and reconstruct the URI on restart.
export function documentUri(path: string): string {
  return 'file://docs' + path.split('/').map((part: string) => encodeURIComponent(part)).join('/');
}

function policy(uri: string, purpose: string): fileShare.PolicyInfo {
  let mode = fileShare.OperationMode.READ_MODE;
  if (purpose === 'backup') {
    mode |= fileShare.OperationMode.WRITE_MODE;
  }
  return { uri, operationMode: mode };
}

export async function activateFolder(path: string, purpose: string): Promise<void> {
  if (path.startsWith('/storage/')) {
    await fileShare.activatePermission([policy(documentUri(path), purpose)]);
  }
}

export async function chooseFolder(context: common.UIAbilityContext, purpose: string): Promise<string> {
  const options = new picker.DocumentSelectOptions();
  options.selectMode = picker.DocumentSelectMode.FOLDER;
  options.maxSelectNumber = 1;
  const folders = await new picker.DocumentViewPicker(context).select(options);
  if (!folders.length) {
    return '';
  }
  const uri = folders[0];
  const folder = new fileUri.FileUri(uri);
  if (!uri.startsWith('file://docs/storage/') || folder.isRemoteUri()) {
    throw new Error(context.resourceManager.getStringSync($r('app.string.local_folder').id));
  }
  if (purpose !== 'export') {
    await fileShare.persistPermission([policy(uri, purpose)]);
  }
  return folder.path;
}

// Only a user-selected public directory goes to Files. Never share the
// app's private settings directory or a sign-in link with another app.
export async function revealFolder(context: common.UIAbilityContext, path: string): Promise<void> {
  await context.openLink('filemanager://openDirectory', { parameters: { 'fileUri': documentUri(path) } });
}
