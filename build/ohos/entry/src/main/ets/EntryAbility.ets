import { UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { statusBarManager } from '@kit.DeskTopExtensionKit';
import { image } from '@kit.ImageKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { i18n } from '@kit.LocalizationKit';
import launcher from 'liblauncher.so';
import PanelAbility from './PanelAbility';
import { activateFolder, chooseFolder, revealFolder } from './Folders';
import { GatewayPower } from './GatewayPower';

export default class EntryAbility extends UIAbility {
  private socket: number = -1;
  private tray: boolean = false;
  private power: GatewayPower = new GatewayPower();

  private restarting: boolean = false;
  private stage?: window.WindowStage;
  private remote?: window.Window;
  private files?: window.Window;

  onCreate(): void {
    AppStorage.setOrCreate('noTray', false);
    this.startGateway();
  }

  private startGateway(): void {
    AppStorage.setOrCreate('link', '');
    this.socket = launcher.start(this.context.filesDir, this.context.tempDir, (message: string) => {
      if (this.restarting && !message) {
        // Wait for the old child's stderr to close after its normal drain.
        this.restarting = false;
        this.startGateway();
      } else if (this.socket >= 0) {
        if (message) {
          this.receive(JSON.parse(message) as string[]);
        } else {
          this.stopGateway();
          AppStorage.setOrCreate('link', '');
          AppStorage.setOrCreate('stopped', true);
        }
      }
    });
    AppStorage.setOrCreate('stopped', this.socket < 0);
  }

  private send(action: string, value: string = '', error: string = ''): void {
    if (this.socket >= 0) {
      launcher.send(this.socket, JSON.stringify({ action, value, error }));
    }
  }

  private async receive(args: string[]): Promise<void> {
    const op = args[0];
    const value = args[1];
    const socket = this.socket;
    let result = '';
    try {
      switch (op) {
        case 'ready':
          AppStorage.setOrCreate('link', value);
          this.requestMenu();
          return;
        case 'tray':
          this.requestMenu();
          return;
        case 'awake':
          this.power.set(value);
          return;
        case 'menu':
          this.updateMenu(args);
          return;
        case 'panel':
          if (PanelAbility.current) {
            await PanelAbility.current.context.terminateSelf();
          } else {
            await this.context.startAbility({ bundleName: this.context.abilityInfo.bundleName, abilityName: 'PanelAbility' });
          }
          return;
        case 'fit':
          await PanelAbility.current?.fit(Number(value));
          return;
        case 'hide':
          await PanelAbility.current?.context.terminateSelf();
          return;
        case 'main':
          this.showMain(value);
          return;
        case 'quit':
          this.quit();
          return;
        case 'remote':
          await this.openWindow(op, value, args[2]);
          return;
        case 'activate':
          await activateFolder(value, args[2]);
          break;
        case 'pick':
          result = await chooseFolder(this.context, value);
          break;
        case 'reveal':
          await revealFolder(this.context, value);
          break;
        case 'backups':
        case 'folder':
          const label = op === 'backups' ? $r('app.string.backups') : $r('app.string.private_files');
          await this.openWindow(op, value, this.context.resourceManager.getStringSync(label.id));
          break;
        default:
          return;
      }
    } catch (error) {
      if (socket !== this.socket) {
        return;
      }
      if (['activate', 'pick', 'reveal', 'backups', 'folder'].includes(op)) {
        this.send('reply', '', (error as Error).message || this.context.resourceManager.getStringSync($r('app.string.file_error').id));
      } else if (op === 'panel') {
        this.showMain('');
      } else if (op === 'menu') {
        console.warn('Magpie could not update the status bar menu');
      } else if (op === 'remote') {
        this.stage?.getMainWindowSync().getUIContext().getPromptAction().showToast({ message: $r('app.string.remote_error') });
      }
      return;
    }
    if (socket === this.socket) {
      this.send('reply', result);
    }
  }

  private async openWindow(kind: string, value: string, title: string): Promise<void> {
    if (!this.stage) {
      throw new Error('Window unavailable');
    }
    const remote = kind === 'remote';
    const previous = remote ? this.remote : this.files;
    if (previous) {
      await previous.destroyWindow();
    }
    const child = await this.stage.createSubWindowWithOptions(kind, { title, decorEnabled: true });
    if (remote) {
      this.remote = child;
    } else {
      this.files = child;
    }
    child.on('windowEvent', (event) => {
      if (event === window.WindowEventType.WINDOW_DESTROYED) {
        if (this.remote === child) {
          this.remote = undefined;
        }
        if (this.files === child) {
          this.files = undefined;
        }
      }
    });
    const scale = this.stage.getMainWindowSync().getUIContext().vp2px(1);
    await child.resize(Math.round((remote ? 1100 : 560) * scale), Math.round((remote ? 760 : 420) * scale));
    const data = new LocalStorage();
    if (remote) {
      data.setOrCreate('url', value);
      data.setOrCreate('remote', true);
      await child.loadContent('pages/Window', data);
    } else {
      data.setOrCreate('folder', value);
      await child.loadContent(kind === 'backups' ? 'pages/Backups' : 'pages/Folder', data);
    }
    await child.showWindow();
  }

  private showMain(view: string): void {
    PanelAbility.current?.context.terminateSelf();
    this.context.showAbility().catch(() => this.stage?.getMainWindowSync().showWindow());
    if (view) {
      AppStorage.setOrCreate('view', view);
    }
  }

  private quit(): void {
    this.restarting = false;
    this.stopGateway();
    PanelAbility.current?.context.terminateSelf();
    this.context.terminateSelf();
  }

  private requestMenu(): void {
    if (this.tray && AppStorage.get<string>('link')) {
      this.send('tray', i18n.System.getSystemLanguage());
    }
  }

  private updateMenu(labels: string[]): void {
    const item = (title: string, code: string): statusBarManager.StatusBarMenuItem => {
      return { title, menuCode: code, menuAction: { abilityName: 'EntryAbility', notifyOnly: true } };
    };
    statusBarManager.updateStatusBarMenu(this.context, [
      [item(labels[1], 'open')], [item(labels[2], labels[6])],
      [item(labels[3], 'version'), item(labels[4], 'restart')], [item(labels[5], 'quit')]
    ]);
  }

  private menuAction(code: string): void {
    switch (code) {
      case 'open':
        this.showMain('');
        break;
      case 'pause':
      case 'resume':
        this.send(code);
        break;
      case 'restart':
        if (this.restarting) {
          return;
        }
        if (this.socket < 0) {
          this.startGateway();
        } else {
          PanelAbility.current?.context.terminateSelf();
          this.restarting = true;
          this.stopGateway();
          AppStorage.setOrCreate('link', '');
        }
        break;
      case 'quit':
        this.quit();
        break;
    }
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    this.stage = stage;
    this.power.attach(stage.getMainWindowSync());
    stage.loadContent('pages/Index', (error) => {
      if (error && error.code) {
        this.stopGateway();
        this.context.terminateSelf();
        return;
      }
      this.addTray(stage);
    });
  }

  private async addTray(stage: window.WindowStage): Promise<void> {
    try {
      if (deviceInfo.apiAvailable('26.0.0')) {
        if (!await statusBarManager.isStatusBarCapabilitySupported(this.context)) {
          AppStorage.setOrCreate('noTray', true);
          return;
        }
      }
      const main = await stage.getMainWindow();
      const data = await this.context.resourceManager.getMediaContent($r('app.media.tray').id);
      const icons = await this.trayIcons(data.buffer as ArrayBuffer);
      statusBarManager.addToStatusBar(this.context, {
        icons,
        quickOperation: { title: 'Magpie', height: 1, abilityName: '' },
        hoverTips: 'Magpie'
      }, (error) => {
        if (error) {
          AppStorage.setOrCreate('noTray', true);
          return;
        }
        this.tray = true;
        statusBarManager.on('statusBarIconClick', () => {
          if (AppStorage.get<string>('link')) {
            this.send('click');
          } else {
            this.showMain('');
          }
        });
        statusBarManager.on('rightMenuClick', (event) => {
          if (event.data) {
            this.menuAction(event.data['menuCode'] as string);
          }
        });
        this.requestMenu();
        // Intercept close only after the icon can reopen the window.
        main.on('windowWillClose', async (): Promise<boolean> => {
          if (this.socket < 0 || AppStorage.get<boolean>('noTray')) {
            return false;
          }
          await this.context.hideAbility().catch(() => AppStorage.setOrCreate('noTray', true));
          return true;
        });
      });
    } catch {
      AppStorage.setOrCreate('noTray', true);
    }
  }

  private async trayIcons(data: ArrayBuffer): Promise<statusBarManager.StatusBarIcon> {
    const source = image.createImageSource(data);
    const black = await source.createPixelMap();
    const white = await source.createPixelMap({ editable: true, desiredPixelFormat: image.PixelMapFormat.RGBA_8888 });
    await source.release();
    const buffer = new ArrayBuffer(white.getPixelBytesNumber());
    await white.readPixelsToBuffer(buffer);
    const bytes = new Uint8Array(buffer);
    for (let i = 0; i < bytes.length; i += 4) {
      bytes[i] = bytes[i + 1] = bytes[i + 2] = bytes[i + 3];
    }
    await white.writeBufferToPixels(buffer);

    return { white, black };
  }

  private stopGateway(): void {
    this.power.set('off');
    if (this.socket >= 0) {
      launcher.stop(this.socket);
      this.socket = -1;
    }
  }

  onDestroy(): void {
    this.restarting = false;
    this.stopGateway();
    this.power.close();
    AppStorage.setOrCreate('link', '');
    if (this.tray) {
      statusBarManager.off('statusBarIconClick');
      statusBarManager.off('rightMenuClick');
      try {
        statusBarManager.removeFromStatusBar(this.context);
      } catch {
        console.warn('Magpie could not remove the status bar icon');
      }
    }
  }
}
