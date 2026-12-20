import { AppStorageV2 } from "@kit.ArkUI";
import { meow, meowLevel } from "../../../catstypicalframework/utils/catsLogger";
import { resource2String } from "../../../catstypicalframework/utils/resource";
import { domainOf } from "../../../catstypicalframework/utils/url";
import { MooTextModifier } from "../../../components/common/MooTextModifier";
import { standardSpacing } from "../../../components/constants";
import { meowUiHost } from "../../../hosts/system/windows/classes/meowUiHost";
import { meowBookmarkItem } from "../../../hosts/userdata/bookmarks/classes/meowBookmarkItem";
import { meowBookmarkStash } from "../../../hosts/userdata/bookmarks/classes/meowBookmarkStash";
import { globalMessage, meowAppMessageType } from "../../../hosts/system/windows/scripts/messaging";
import { WoofUniFrame } from "../../WoofUniFrame";

@ComponentV2
struct WoofBookmarkAddPanel {
  @Param @Require controller: CustomDialogController;
  @Param @Require myUi: meowUiHost;
  // Hosts
  @Local myBookmarks: meowBookmarkStash = AppStorageV2.connect(meowBookmarkStash)!;
  // Info grabbed at appear time
  @Local theTitle: string = '';
  @Local theUrl: string = '';
  // UI: the folder the bookmark will be stored in (root by default)
  @Local pickedFolder: meowBookmarkItem | undefined = undefined;
  // UI: browsing level of the folder picker
  @Local browsingFolder: meowBookmarkItem | undefined = undefined;

  aboutToAppear(): void {
    const tab = this.myUi.myTabs.currentTab;
    this.theUrl = tab?.url || '';
    this.theTitle = tab?.title || domainOf(this.theUrl) || this.theUrl || '';
    this.pickedFolder = this.myBookmarks.root;
    this.browsingFolder = this.myBookmarks.root;
  }

  build() {
    WoofUniFrame({
      controller: this.controller,
      title: $r('app.string.Bookmarks'),
      myUi: this.myUi,
      shiftBackgroundColor: true,
      showConfirmButton: true,
      onConfirm: () => {
        this.submit();
      }
    }) {
      Column({ space: standardSpacing }) {
        // Page info
        Column({ space: standardSpacing * 0.5 }) {
          Text(this.theTitle || $r('app.string.General_empty'))
            .attributeModifier(new MooTextModifier()).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis });
          Text(this.theUrl).attributeModifier(new MooTextModifier()).opacity(0.75).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis });
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%');

        // Current pick path
        Text(this.pickPathText())
          .attributeModifier(new MooTextModifier()).opacity(0.75).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis });

        // Folder browser
        Scroll() {
          Column({ space: standardSpacing * 0.5 }) {
            // Up button (not shown at the root)
            if (this.browsingFolder && this.browsingFolder != this.myBookmarks.root) {
              this.FolderRow(this.myBookmarks.root.title, 'up', () => {
                this.browsingFolder = this.parentOf(this.browsingFolder!);
              });
            }
            Repeat(this.folderChildren())
              .key((item: meowBookmarkItem, index: number): string => `${item.title}#${index}`)
              .each((item: RepeatItem<meowBookmarkItem>) => {
                this.FolderRow(item.item.title, 'folder', () => {
                  this.pickedFolder = item.item;
                  this.browsingFolder = item.item;
                });
              });
          }
          .width('100%');
        }
        .width('100%')
        .constraintSize({ maxHeight: 220 })
        .scrollable(ScrollDirection.Vertical)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring);
      }
      .alignItems(HorizontalAlign.Start)
      .padding(standardSpacing);
    };
  }

  @Builder
  FolderRow(title: string, icon: string, action: () => void) {
    Row({ space: standardSpacing * 0.5 }) {
      Text(`${icon == 'up' ? '󰅁' : '󰃅'}  ${title}`)
        .attributeModifier(new MooTextModifier()).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis });
    }
    .width('100%')
    .height(34)
    .padding({ left: standardSpacing, right: standardSpacing })
    .borderRadius(standardSpacing)
    .backgroundColor(this.pickedFolder == this.browsingFolder && this.pickedFolder != undefined ? $r('app.color.nya_button_active_bg') : $r('app.color.nya_button_hover'))
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      action();
    });
  }

  folderOf(title: string): meowBookmarkItem | undefined {
    return this.browsingFolder?.children.find((c) => c.isFolder && c.title == title);
  }

  parentOf(child: meowBookmarkItem): meowBookmarkItem | undefined {
    return this.findParent(this.myBookmarks.root, child);
  }

  findParent(folder: meowBookmarkItem, child: meowBookmarkItem): meowBookmarkItem | undefined {
    for (const c of folder.children) {
      if (c == child) {
        return folder;
      }
      if (c.isFolder) {
        const found = this.findParent(c, child);
        if (found) {
          return found;
        }
      }
    }
    return undefined;
  }

  folderChildren(): meowBookmarkItem[] {
    const f = this.browsingFolder;
    if (!f) {
      return [];
    }
    return Array.from(f.children).filter((c) => c.isFolder);
  }

  pickPathText(): string {
    const f = this.pickedFolder;
    if (!f) {
      return '';
    }
    const names: string[] = [];
    let cursor: meowBookmarkItem | undefined = f;
    while (cursor && cursor != this.myBookmarks.root) {
      names.unshift(cursor.title);
      cursor = this.parentOf(cursor);
    }
    const rootLabel = resource2String($r('app.string.Bookmarks'), this.getUIContext().getHostContext()!);
    if (names.length == 0) {
      return `/${rootLabel}`;
    }
    return `/${rootLabel}/${names.join('/')}`;
  }

  submit() {
    if (!this.theUrl) {
      meow(`No url to bookmark!`, 'WoofBookmarkAdd][submit', meowLevel.WARN);
      this.controller.close();
      return;
    }
    const ok = this.myBookmarks.addBookmarkTo(this.pickedFolder, this.theTitle, this.theUrl);
    if (ok) {
      globalMessage(meowAppMessageType.BOOKMARKS_REFRESH);
    }
    this.controller.close();
  }
}

@CustomDialog
export struct WoofBookmarkAddDialog {
  controller: CustomDialogController;
  @Require myUi: meowUiHost;

  build() {
    WoofBookmarkAddPanel({ controller: this.controller, myUi: this.myUi });
  }
}