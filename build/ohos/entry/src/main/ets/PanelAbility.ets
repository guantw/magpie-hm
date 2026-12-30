import { UIAbility } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';

// A subwindow follows its hidden parent. The tray needs the quick panel
// even while the main window is closed.
export default class PanelAbility extends UIAbility {
  static current?: PanelAbility;
  private panel?: window.Window;

  async onWindowStageCreate(stage: window.WindowStage): Promise<void> {
    const link = AppStorage.get<string>('link');
    if (!link) {
      this.context.terminateSelf();
      return;
    }
    PanelAbility.current = this;
    try {
      const panel = await stage.getMainWindow();
      this.panel = panel;
      const screen = display.getDefaultDisplaySync();
      const scale = screen.densityPixels;
      panel.setWindowDecorVisible(false);
      await this.fit(560);
      await panel.moveWindowTo(Math.max(0, screen.width - Math.round(456 * scale)), Math.round(48 * scale));
      const data = new LocalStorage();
      data.setOrCreate('url', link + '&mode=panel');
      await stage.loadContent('pages/Window', data);
      panel.on('windowEvent', (event) => {
        if (event === window.WindowEventType.WINDOW_INACTIVE) {
          this.context.terminateSelf();
        }
      });
    } catch {
      // A failed panel must leave the main window reachable from the tray.
      await this.context.startAbility({ bundleName: this.context.abilityInfo.bundleName, abilityName: 'EntryAbility' });
      this.context.terminateSelf();
    }
  }

  async fit(height: number): Promise<void> {
    const screen = display.getDefaultDisplaySync();
    const scale = screen.densityPixels;
    await this.panel?.resize(Math.round(440 * scale), Math.min(Math.round(height * scale), screen.height));
  }

  onDestroy(): void {
    if (PanelAbility.current === this) {
      PanelAbility.current = undefined;
    }
  }
}
