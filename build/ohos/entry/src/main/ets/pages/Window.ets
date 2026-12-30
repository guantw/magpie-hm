import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';

@Entry({ useSharedStorage: true })
@Component
struct Window {
  @LocalStorageProp('url') url: string = '';
  @LocalStorageProp('remote') remote: boolean = false;
  private controller: webview.WebviewController = new webview.WebviewController();

  build() {
    Column() {
      Web({ src: this.url, controller: this.controller, incognitoMode: this.remote })
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .fileAccess(false)
        .multiWindowAccess(false)
        .onOverrideUrlLoading((request) => {
          if (!request.isMainFrame()) {
            return false;
          }
          const url = request.getRequestUrl();
          const origin = this.url.split('/').slice(0, 3).join('/') + '/';
          if (url.startsWith(origin)) {
            return false;
          }
          if (request.isRequestGesture() && /^https?:\/\//i.test(url)) {
            const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
            context.openLink(url);
          }
          return true;
        })
        .width('100%').height('100%')
    }.width('100%').height('100%')
  }
}
