/**
 * The new tab page, styled after the native Huawei browser:
 * a centered greeting, a big pill search bar, and a grid of circular shortcut icons.
 */

import { AppStorageV2 } from '@kit.ArkUI';
import { defaultInnerRadius } from '../../../../catstypicalframework/utils/ui';
import { openDialogRequestType } from '../../../../hosts/system/dialogs/classes/meowDialogManager';
import { requestDialog } from '../../../../hosts/system/dialogs/scripts/dialog';
import { meowAppHost } from '../../../../hosts/system/windows/classes/meowAppHost';
import { meowUiHost } from '../../../../hosts/system/windows/classes/meowUiHost';
import { getCreateMyApp } from '../../../../hosts/system/windows/scripts/helpers';
import { getMyResource } from '../../../../hosts/system/resources/scripts/helpers';
import { meowAppMessageType } from '../../../../hosts/system/windows/scripts/messaging';
import { meowBookmarkItem } from '../../../../hosts/userdata/bookmarks/classes/meowBookmarkItem';
import { meowBookmarkStash } from '../../../../hosts/userdata/bookmarks/classes/meowBookmarkStash';
import { concatSearchWithEngine } from '../../../../hosts/app/tabs/scripts/searchEngines';
import { MooTextModifier } from '../../../common/MooTextModifier';
import { standardSpacing } from '../../../constants';
import { defaultAnimation, useEffects, shortcutsPath } from '../../../settings';

@ComponentV2
struct MeowNewTabPage {
  @Param @Require myUi: meowUiHost;
  // Host
  @Local myBookmarks: meowBookmarkStash = AppStorageV2.connect(meowBookmarkStash)!;
  @Local myApp: meowAppHost = getCreateMyApp();
  // Local
  @Local refreshFlag: boolean = true;
  @Local searchText: string = '';
  // UI
  @Local isSearchFocused: boolean = false;
  // Events
  @Event requestVisit: (item: meowBookmarkItem) => void;

  build() {
    Scroll() {
      Column() {
        // Brand title
        Row({ space: standardSpacing * 1.5 }) {
          SymbolGlyph($r('sys.symbol.link'))
            .fontSize(34)
            .fontColor([$r('app.color.nya_brand')]);
          Column({ space: 2 }) {
            Text($r('app.string.NewTab_welcome')).attributeModifier(new MooTextModifier())
              .fontSize(22)
              .fontWeight(FontWeight.Medium)
              .fontColor(getColorText());
            Text($r('app.string.NewTab_welcomeSub'))
              .fontSize(13)
              .fontColor(getMyResource().prefersLightOverlayText ? $r('app.color.nya_ink_on_dark') : $r('sys.color.font_secondary'))
              .opacity(getMyResource().prefersLightOverlayText ? 0.8 : 1);
          }
          .alignItems(HorizontalAlign.Start);
        }
        .margin({ bottom: standardSpacing * 4 })
        .padding({ top: standardSpacing * 3 });

        // Big pill search bar
        this.searchBar();

        // Shortcuts grid
        this.shortcutsGrid();
      }
      .width('100%')
      .constraintSize({ maxWidth: searchBarMaxWidth })
      .padding({ top: 0, bottom: standardSpacing })
    }
    .scrollBar(BarState.Off)
    .width('100%')
    .height('100%')
    .edgeEffect(EdgeEffect.Spring)
    .padding(standardSpacing * 2);
  }

  @Builder
  searchBar() {
    Row({ space: standardSpacing }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(20)
        .fontColor([$r('sys.color.font_secondary')])
        .margin({ left: standardSpacing * 1.75 });

      TextInput({ text: this.searchText, placeholder: this.searchPlaceholder() })
        .layoutWeight(1)
        .backgroundColor(Color.Transparent)
        .border({ width: 0 })
        .fontColor(getColorText())
        .placeholderColor($r('sys.color.font_secondary'))
        .caretColor($r('app.color.nya_brand'))
        .fontSize(16)
        .height(searchBarHeight - 4)
        .onFocus(() => {
          this.isSearchFocused = true;
        })
        .onBlur(() => {
          this.isSearchFocused = false;
        })
        .onChange((c) => {
          this.searchText = c;
        })
        .onSubmit(() => {
          this.submitSearch();
        })

      // Clear button (only when there is text)
      if (this.searchText.length > 0) {
        SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
          .fontSize(20)
          .fontColor([$r('sys.color.font_secondary')])
          .margin({ right: standardSpacing * 0.5 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => {
            this.searchText = '';
          });
      }

      // Search button
      SymbolGlyph($r('sys.symbol.arrow_up_right'))
        .fontSize(24)
        .fontColor([this.searchText.length > 0 ? $r('app.color.nya_brand') : $r('sys.color.font_fourth')])
        .margin({ right: standardSpacing * 0.75 })
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          this.submitSearch();
        });
    }
    .width('100%')
    .height(searchBarHeight)
    .borderRadius(searchBarHeight / 2)
    .backgroundColor($r('app.color.nya_card'))
    .shadow(useEffects()
      ? { radius: 12, color: '#14000000', offsetX: 0, offsetY: 3 }
      : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
    .border({
      width: this.isSearchFocused ? 1.5 : 0,
      color: $r('app.color.nya_brand')
    })
    .margin({ bottom: standardSpacing * 4 });
  }

  @Builder
  shortcutsGrid() {
    Grid() {
      Repeat(this.getFolder())
        .each((item) => {
          GridItem() {
            MeowShortcutItem({
              item: item.item,
              requestVisit: (bookmark) => {
                this.requestVisit(bookmark);
              }
            });
          }
        });
    }
    .columnsTemplate(this.columnsTemplate())
    .columnsGap(standardSpacing * 2)
    .rowsGap(standardSpacing * 2.5)
    .width('100%');
  }

  // Actions

  submitSearch() {
    const content = this.searchText.trim();
    if (content.length === 0) {
      return;
    }
    // Unify to url / search
    let target = content;
    if (!this.isProbablyUrl(content)) {
      target = concatSearchWithEngine(content).result;
    } else if (!this.hasScheme(content)) {
      target = `https://${content}`;
    }
    animateToImmediately(defaultAnimation(), () => {
      this.myUi.submitSearchOrLoad(target);
    });
  }

  isProbablyUrl(s: string): boolean {
    return s.includes('.') && !s.includes(' ');
  }

  hasScheme(s: string): boolean {
    return s.includes('://');
  }

  searchPlaceholder(): ResourceStr {
    return $r('app.string.NewTab_searchOrUrl');
  }

  columnsTemplate(): string {
    const w = this.myUi.myLayout.width;
    if (w > 900) {
      return 'repeat(6, 1fr)';
    } else if (w > 600) {
      return 'repeat(4, 1fr)';
    } else {
      return 'repeat(4, 1fr)';
    }
  }

  getFolder() {
    this.refreshFlag; // To trigger refresh!
    const folder = this.myBookmarks.getFolder(shortcutsPath());
    if (folder == undefined) {
      return []; // Wrong path. Return empty array.
    }
    return Array.from(folder.children);
  }

  @Monitor('myApp.crossAppMessageTunnel')
  receiveMessage() {
    const msgType = this.myApp.crossAppMessageTunnel?.type;
    if (msgType == meowAppMessageType.BOOKMARKS_REFRESH || msgType == meowAppMessageType.BOOKMARKS_PICKED) {
      this.refreshFlag = !this.refreshFlag;
    }
  }
}

@ComponentV2
struct MeowShortcutItem {
  @Param @Require item: meowBookmarkItem;
  // Host
  @Local myApp: meowAppHost = getCreateMyApp(); // For event receiving.
  // Data
  @Local showingChildren: boolean = false;
  @Local refreshFlag: boolean = true;
  // Events
  @Event requestVisit: (item: meowBookmarkItem) => void;

  build() {
    Column({ space: standardSpacing * 0.75 }) {
      // Circular icon tile, native-browser style
      Stack() {
        if (this.item.isFolder) {
          SymbolGlyph($r('sys.symbol.folder_fill'))
            .fontSize(26)
            .fontColor(['#FF8F1F']);
        } else {
          Text(this.getLetter())
            .fontSize(22)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF');
        }
      }
      .width(56)
      .height(56)
      .borderRadius(28)
      .backgroundColor(this.item.isFolder ? '#FFF3E0' : this.getTileColor())
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => {
        if (this.item.isFolder) {
          animateToImmediately(defaultAnimation(), () => {
            this.showingChildren = !this.showingChildren;
          });
        } else {
          this.requestVisit(this.item);
        }
      });

      // Label
      Text(this.getDisplayLabel()).attributeModifier(new MooTextModifier())
        .fontSize(13)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor(getColorText())
        .width(64)
        .textAlign(TextAlign.Center);

      // Children of folder
      if (this.item.isFolder && this.showingChildren && this.item.children.length > 0) {
        Repeat(this.getChildren())
          .each((item) => {
            MeowShortcutItem({ item: item.item, requestVisit: this.requestVisit });
          });
      }
    }
    .width('100%')
    .animation(defaultAnimation());
  }

  /**
   * The single letter shown on the circular tile.
   */
  getLetter(): string {
    this.refreshFlag;
    const title = this.item.title;
    if (title.length === 0) {
      return '?';
    }
    // ASCII letter/number takes the first char; otherwise the first CJK char.
    const first = title.charAt(0);
    return first.toUpperCase();
  }

  getDisplayLabel(): string {
    this.refreshFlag;
    return this.item.title;
  }

  /**
   * Deterministic color per site, so tiles look lively but stable.
   */
  getTileColor(): string {
    this.refreshFlag;
    const palette = ['#0A59F7', '#00B0B9', '#3C9E4D', '#FF8F1F', '#E53935', '#7B5CD6', '#1E88E5', '#F4511E'];
    let hash = 0;
    for (let i = 0; i < this.item.title.length; i++) {
      hash = (hash * 31 + this.item.title.charCodeAt(i)) >>> 0;
    }
    return palette[hash % palette.length];
  }

  getChildren() {
    this.refreshFlag;
    return Array.from(this.item.children);
  }

  @Monitor('myApp.crossAppMessageTunnel')
  receiveMessage() {
    const msgType = this.myApp.crossAppMessageTunnel?.type;
    if (msgType == meowAppMessageType.BOOKMARKS_REFRESH || msgType == meowAppMessageType.BOOKMARKS_PICKED) {
      this.refreshFlag = !this.refreshFlag;
    }
  }
}

/**
 * Colour for text that sits directly on the backdrop, with no plate behind it.
 * The dark presets (night blue) need light text regardless of what the system
 * theme says — a black greeting on a near-black gradient is unreadable.
 */
function getColorText(): ResourceColor {
  return getMyResource().prefersLightOverlayText ? $r('app.color.nya_ink_on_dark') : $r('sys.color.font_primary');
}

export { MeowNewTabPage };

const searchBarHeight = 56;
const searchBarMaxWidth = 680;