import { fileIo } from '@kit.CoreFileKit';

@Component
struct FileRow {
  path: string = '';
  enter: () => void = () => {};
  @State directory: boolean = false;
  @State fileSize: string = '';

  aboutToAppear(): void {
    // Do not follow links out of the directory opened by the gateway.
    fileIo.lstat(this.path).then((info: fileIo.Stat) => {
      this.directory = info.isDirectory();
      if (info.isFile()) {
        this.fileSize = info.size.toLocaleString() + ' B';
      }
    }).catch(() => { this.fileSize = '—'; });
  }

  build() {
    Row({ space: 12 }) {
      Text(this.path.slice(this.path.lastIndexOf('/') + 1)).layoutWeight(1)
      Text(this.directory ? '›' : this.fileSize).fontColor($r('sys.color.font_secondary'))
    }.width('100%').padding(10).onClick(() => {
      if (this.directory) {
        this.enter();
      }
    })
  }
}

// The config and sync folders are private. Only names and sizes appear in
// this native window. The web page receives no paths or file contents.
@Entry({ useSharedStorage: true })
@Component
struct Folder {
  @LocalStorageProp('folder') root: string = '';
  @State path: string = '';
  @State files: string[] = [];
  @State failed: boolean = false;

  aboutToAppear(): void {
    this.open(this.root);
  }

  private open(path: string): void {
    this.path = path;
    this.failed = false;
    this.files = [];
    fileIo.listFile(path).then((names: string[]) => {
      if (this.path === path) {
        this.files = names.sort().map((name: string) => path + '/' + name);
      }
    }).catch(() => {
      if (this.path === path) {
        this.failed = true;
      }
    });
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        if (this.path !== this.root) {
          Button($r('app.string.parent_folder')).onClick(() => this.open(this.path.slice(0, this.path.lastIndexOf('/'))))
        }
        Text(this.path).fontSize(14).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%')
      if (this.failed) {
        Text($r('app.string.file_error'))
      } else if (!this.files.length) {
        Text($r('app.string.folder_empty'))
      } else {
        List() {
          ForEach(this.files, (path: string) => {
            ListItem() {
              FileRow({ path, enter: () => this.open(path) })
            }
          }, (path: string) => path)
        }.width('100%').layoutWeight(1)
      }
    }.padding(16).width('100%').height('100%')
  }
}
