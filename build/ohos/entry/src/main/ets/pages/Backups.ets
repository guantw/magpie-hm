import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';

// Files cannot browse the private default backup directory. Show just
// this directory and copy a selected backup through the system picker.
@Entry({ useSharedStorage: true })
@Component
struct Backups {
  @LocalStorageProp('folder') folder: string = '';
  @State names: string[] = [];
  @State failed: boolean = false;

  aboutToAppear(): void {
    fileIo.listFile(this.folder).then((files: string[]) => {
      this.names = files.filter((name: string) => /^magpie-\d{8}-\d{6}-.*\.json$/.test(name)).sort().reverse();
    }).catch(() => { this.failed = true; });
  }

  private async save(name: string): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = [name];
    const files = await new picker.DocumentViewPicker(context).save(options);
    if (!files.length) {
      return;
    }
    const path = this.folder + '/' + name;
    if (!(await fileIo.lstat(path)).isFile()) {
      throw new Error('Invalid backup file');
    }
    const out = await fileIo.open(files[0], fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      await fileIo.copyFile(path, out.fd);
    } finally {
      await fileIo.close(out);
    }
  }

  build() {
    Column() {
      if (this.failed) {
        Text($r('app.string.file_error'))
      } else if (!this.names.length) {
        Text($r('app.string.no_backups'))
      } else {
        List({ space: 12 }) {
          ForEach(this.names, (name: string) => {
            ListItem() {
              Row({ space: 12 }) {
                Text(name).layoutWeight(1)
                Button($r('app.string.save_as')).onClick(() => {
                  this.save(name).catch(() => {
                    this.getUIContext().getPromptAction().showToast({ message: $r('app.string.file_error') });
                  });
                })
              }.width('100%')
            }
          }, (name: string) => name)
        }.width('100%').layoutWeight(1)
      }
    }.padding(20).width('100%').height('100%').justifyContent(FlexAlign.Center)
  }
}
