/**
 * The new tab page: a big search bar, shortcut tiles, and actions (new tab / incognito).
 */

import { AppStorageV2 } from '@kit.ArkUI';
import { defaultInnerRadius } from '../../../../catstypicalframework/utils/ui';
import { openDialogRequestType } from '../../../../hosts/system/dialogs/classes/meowDialogManager';
import { requestDialog } from '../../../../hosts/system/dialogs/scripts/dialog';
import { meowAppHost } from '../../../../hosts/system/windows/classes/meowAppHost';
import { meowUiHost } from '../../../../hosts/system/windows/classes/meowUiHost';
import { getCreateMyApp } from '../../../../hosts/system/windows/scripts/helpers';
import { meowAppMessageType } from '../../../../hosts/system/windows/scripts/messaging';
import { meowBookmarkItem } from '../../../../hosts/userdata/bookmarks/classes/meowBookmarkItem';
import { meowBookmarkStash } from '../../../../hosts/userdata/bookmarks/classes/meowBookmarkStash';
import { concatSearchWithEngine } from '../../../../hosts/app/tabs/scripts/searchEngines';
import { MooTextModifier } from '../../../common/MooTextModifier';
import { meowThemeColorType, standardSpacing } from '../../../constants';
import { defaultAnimation, getColor, inDarkMode, shortcutsHeight, shortcutsPath, shortcutsShouldBeOnTheRight, useEffects } from '../../../settings';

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
    Stack({ alignContent: Alignment.Bottom }) {
      Scroll() {
        Column() {
          // Big search bar
          this.searchBar();

          // Shortcuts grid
          this.shortcutsGrid();
        }
        .width('100%')
        .padding({ top: standardSpacing * 2, bottom: standardSpacing })
      }
      .scrollBar(BarState.Off)
      .width('100%')
      .height('100%')
      .edgeEffect(EdgeEffect.Spring)

      // Bottom action bar
      this.actionBar();
    }
    .width('100%')
    .height('100%')
    .padding(standardSpacing);
  }

  @Builder
  searchBar() {
    Row({ space: standardSpacing }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(fontSizeSearch)
        .fontColor([this.searchIconColor()])
        .margin({ left: standardSpacing });

      TextInput({ text: this.searchText, placeholder: this.searchPlaceholder() })
        .layoutWeight(1)
        .backgroundColor(Color.Transparent)
        .border({ width: 0 })
        .fontColor(getColor(meowThemeColorType.FONT))
        .placeholderColor(getColor(meowThemeColorType.FONT))
        .caretColor(getColor(meowThemeColorType.FONT))
        .fontSize(fontSizeSearch)
        .height(searchBarHeight)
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
          .fontSize(fontSizeSearch)
          .fontColor([getColor(meowThemeColorType.FONT)])
          .opacity(0.5)
          .margin({ right: standardSpacing * 0.5 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => {
            this.searchText = '';
          });
      }

      // Search button
      SymbolGlyph($r('sys.symbol.arrow_up_right'))
        .fontSize(fontSizeSearch)
        .fontColor([getColor(meowThemeColorType.FONT)])
        .opacity(this.searchText.length > 0 ? 1 : 0.3)
        .margin({ right: standardSpacing * 0.5 })
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          this.submitSearch();
        });
    }
    .width('100%')
    .constraintSize({ maxWidth: searchBarMaxWidth })
    .height(searchBarHeight)
    .borderRadius(searchBarHeight / 2)
    .border({
      width: this.isSearchFocused ? 2 : 1,
      color: this.isSearchFocused ? getColor(meowThemeColorType.FONT) : $r('sys.color.icon_fourth')
    })
    .backgroundColor(getColor(meowThemeColorType.SECONDARY))
    .useEffect(useEffects(), EffectType.WINDOW_EFFECT)
    .margin({ bottom: standardSpacing * 2 });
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
    .columnsGap(standardSpacing)
    .rowsGap(standardSpacing)
    .width('100%')
    .height('100%');
  }

  @Builder
  actionBar() {
    Row({ space: standardSpacing }) {
      // New tab button
      this.actionChip($r('sys.symbol.plus'), $r('app.string.NewTab_newTab'), () => {
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.myTabs.newTabWrapped();
        });
      });

      // Incognito button
      this.actionChip($r('sys.symbol.eye_slash'), $r('app.string.NewTab_incognito'), () => {
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.openIncognitoTab();
        });
      });
    }
    .padding({ top: standardSpacing, bottom: standardSpacing });
  }

  @Builder
  actionChip(icon: Resource, label: Resource, action: () => void) {
    Row({ space: standardSpacing * 0.5 }) {
      SymbolGlyph(icon)
        .fontSize(fontSizeChip)
        .fontColor([getColor(meowThemeColorType.FONT)]);
      Text(label)
        .attributeModifier(new MooTextModifier())
        .fontSize(fontSizeChip);
    }
    .padding({ left: standardSpacing * 1.5, right: standardSpacing * 1.5, top: standardSpacing * 0.75, bottom: standardSpacing * 0.75 })
    .borderRadius(standardSpacing * 1.5)
    .border({ width: 1, color: $r('sys.color.icon_fourth') })
    .backgroundColor(getColor(meowThemeColorType.SECONDARY))
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      action();
    });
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

  searchIconColor(): ResourceColor {
    return this.isSearchFocused ? getColor(meowThemeColorType.FONT) : getColor(meowThemeColorType.FONT);
  }

  columnsTemplate(): string {
    const w = this.myUi.myLayout.width;
    if (w > 900) {
      return 'repeat(4, 1fr)';
    } else if (w > 600) {
      return 'repeat(3, 1fr)';
    } else {
      return 'repeat(2, 1fr)';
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
  // UI
  @Param paddingValue: number = 0;
  @Local isHover: boolean = false;
  // Events
  @Event requestVisit: (item: meowBookmarkItem) => void;

  build() {
    Column({ space: standardSpacing * 0.75 }) {
      Text(this.getLabel()).attributeModifier(new MooTextModifier())
        .brightness(this.isHover ? (inDarkMode() ? 1.1 : 0.9) : 1)
        .animation(defaultAnimation())
        .onHover((isHover) => {
          if (isHover != this.isHover) {
            this.isHover = isHover;
          }
        })
        .useEffect(useEffects(), EffectType.WINDOW_EFFECT)
        .border({ radius: defaultInnerRadius, width: (useEffects() ? 1 : 0), color: $r('sys.color.icon_fourth') })
        .padding(standardSpacing * 1.25)
        .backgroundColor(getColor(meowThemeColorType.SECONDARY))
        .fontColor(getColor(meowThemeColorType.FONT))
        .onClick(() => {
          if (this.item.isFolder) {
            animateToImmediately(defaultAnimation(), () => {
              this.showingChildren = !this.showingChildren;
            });
          } else {
            this.requestVisit(this.item);
          }
        });

      // Children of folder
      if (this.item.isFolder && this.showingChildren && this.item.children.length > 0) {
        Repeat(this.getChildren())
          .each((item) => {
            MeowShortcutItem({ item: item.item, paddingValue: standardSpacing * 2.33, requestVisit: this.requestVisit });
          });
      }
    }
    .padding(shortcutsShouldBeOnTheRight() ? { right: this.paddingValue } : { left: this.paddingValue })
    .alignItems(shortcutsShouldBeOnTheRight() ? HorizontalAlign.End : HorizontalAlign.Start)
    .animation(defaultAnimation())
    .width('100%');
  }

  /**
   * Get the item's label (name).
   * @returns The label of the item.
   */
  getLabel() {
    this.refreshFlag;
    return `${this.item.isFolder ? (this.showingChildren ? '󰃛  ' : '󰃅  ') : ''}${this.item.title}`;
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

export { MeowNewTabPage };

const fontSizeSearch = 20;
const fontSizeChip = 16;
const searchBarHeight = 56;
const searchBarMaxWidth = 720;