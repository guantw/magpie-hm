import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';

@Entry
@Component
struct Index {
  @StorageLink('link') link: string = '';
  @StorageLink('stopped') stopped: boolean = false;
  @StorageLink('noTray') noTray: boolean = false;
  @StorageLink('view') @Watch('showView') view: string = '';
  private controller: webview.WebviewController = new webview.WebviewController();

  private showView(): void {
    if (this.view && this.link) {
      this.controller.loadUrl(this.link + '&view=' + this.view);
      this.view = '';
    }
  }

  build() {
    Column() {
      if (this.noTray) {
        Text($r('app.string.no_tray')).padding(8)
      }
      if (this.stopped) {
        Text($r('app.string.stopped')).padding(24)
      } else if (this.link) {
        Web({ src: this.link, controller: this.controller })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .fileAccess(false)
          .multiWindowAccess(false)
          .onOverrideUrlLoading((request) => {
            const url = request.getRequestUrl();
            if (!request.isMainFrame() || url.startsWith(this.link.split('?')[0])) {
              return false;
            }
            if (request.isRequestGesture() && /^https?:\/\//i.test(url)) {
              const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
              context.openLink(url);
            }
            return true;
          })
          .width('100%').layoutWeight(1)
      } else {
        LoadingProgress().width(36).height(36)
      }
    }.width('100%').height('100%').justifyContent(FlexAlign.Center)
  }
}
