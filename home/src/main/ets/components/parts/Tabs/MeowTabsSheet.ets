import { defaultInnerRadius } from "../../../catstypicalframework/utils/ui";
import { meowTabInfo } from "../../../hosts/app/tabs/classes/meowTabInfo";
import { meowUiHost } from "../../../hosts/system/windows/classes/meowUiHost";
import { MooSymbolButtonSmall } from "../../common/MooSymbolButtonSmall";
import { MooTextInputV2 } from "../../common/MooTextInputV2";
import { MooTextModifier } from "../../common/MooTextModifier";
import { meowThemeColorType, standardSpacing, textInputSlimHeight } from "../../constants";
import { defaultAnimation, getColor, useEffects } from "../../settings";

/**
 * The tab switcher sheet - a standalone overlay that lets the user pick a tab
 * (Pure-browser style). Opened by the tabs button in the single-row title bar.
 *
 * Features:
 * - Grid of tab cards (title / favicon-less domain hint + incognito badge).
 * - Active tab highlighted with the brand-blue border.
 * - Close button on every card (closes the last tab when there is only one).
 * - Footer actions: new tab & incognito tab.
 */
@ComponentV2
struct MeowTabsSheet {
  @Param @Require myUi: meowUiHost;
  // Search filter for the tab grid.
  @Local searchKey: string = '';
  // Event
  @Event closeMe: () => void;

  build() {
    Column() {
      // Header: count + search + close (sheet dismiss)
      Row() {
        Text(`${this.myUi.myTabs.tabs.length}`)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.nya_button_ink'))
          .margin({ left: standardSpacing * 0.5 });
        // Tab search - filters the grid by title / url / group.
        MooTextInputV2({
          icon: $r('sys.symbol.magnifyingglass'),
          placeholder: $r('app.string.TabsSheet_search'),
          onChange: (value) => {
            this.searchKey = value;
          }
        })
          .layoutWeight(1)
          .margin({ left: standardSpacing * 0.5, right: standardSpacing * 0.5 });
        MooSymbolButtonSmall($r('sys.symbol.xmark'), () => {
          this.closeMe();
        }, undefined, 10);
      }
      .width('100%')
      .height(40)
      .padding({ left: standardSpacing * 0.5, right: standardSpacing * 0.25 });

      // Action row - lives at the TOP of the sheet so tab management and the
      // incognito button are the first thing the thumb reaches, not a footer.
      Row({ space: standardSpacing * 0.5 }) {
        this.FooterButton($r('sys.symbol.plus_square'), $r('app.string.TabsSheet_newTab'), () => {
          animateToImmediately(defaultAnimation(), () => {
            this.myUi.myTabs.newTabWrapped();
          });
          this.closeMe();
        });
        this.FooterButton($r('sys.symbol.eye_slash'), $r('app.string.TabsSheet_incognito'), () => {
          animateToImmediately(defaultAnimation(), () => {
            this.myUi.openIncognitoTab();
          });
          this.closeMe();
        });
        if (this.myUi.myTabs.recentlyClosed.length > 0) {
          this.FooterButton($r('sys.symbol.undo'), $r('app.string.TabsSheet_reopen'), () => {
            animateToImmediately(defaultAnimation(), () => {
              this.myUi.myTabs.reopenLastClosedTab();
            });
            this.closeMe();
          });
        }
        Blank();
      }
      .width('100%')
      .height(56)
      .padding({ left: standardSpacing * 0.5 });

      // Tab grid
      if (this.myUi.myTabs.displayTabs(this.searchKey).length == 0) {
        Column({ space: standardSpacing * 0.5 }) {
          Text(this.searchKey ? $r('app.string.General_empty') : $r('app.string.General_empty'))
            .fontSize(13)
            .fontColor($r('sys.color.font_secondary'))
            .opacity(0.8);
        }
        .width('100%')
        .height(100)
        .justifyContent(FlexAlign.Center);
      } else {
        Grid() {
          Repeat(this.myUi.myTabs.displayTabs(this.searchKey))
            .each((item) => {
              GridItem() {
                this.TabCard(item.item);
              }
            })
            .key((item) => item.webStateId);
        }
        .columnsTemplate('1fr 1fr')
        .columnsGap(standardSpacing * 0.75)
        .rowsGap(standardSpacing * 0.75)
        .scrollBar(BarState.Off)
        .width('100%')
        .padding({ top: standardSpacing * 0.5 })
        .constraintSize({ maxHeight: 340 });
      }

    }
    .width('100%')
    .padding(standardSpacing)
    .constraintSize({ maxHeight: '70%' })
    .backgroundColor(useEffects() ? Color.Transparent : getColor(meowThemeColorType.PRIMARY))
    .borderRadius({ topLeft: defaultInnerRadius * 1.5, topRight: defaultInnerRadius * 1.5 })
    .shadow({ radius: 18, color: '#22000000', offsetX: 0, offsetY: -4 })
    .transition(TransitionEffect.move(TransitionEdge.BOTTOM).animation({ duration: 240, curve: Curve.EaseOut }));
  }

  @Builder
  TabCard(tab: meowTabInfo) {
    Row({ space: standardSpacing * 0.4 }) {
      // Pinned indicator
      if (tab.pinned) {
        SymbolGlyph($r('sys.symbol.pin_fill'))
          .fontSize(12)
          .fontColor([$r('app.color.nya_brand')]);
      }
      // Incognito indicator
      if (tab.isIncognito) {
        SymbolGlyph($r('sys.symbol.eye_slash'))
          .fontSize(12)
          .fontColor([$r('app.color.nya_brand')]);
      }
      Column({ space: 1 }) {
        Text(tab.title || $r('app.string.General_empty'))
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.nya_button_ink'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
        Text(tab.url || '')
          .fontSize(10)
          .fontColor($r('sys.color.font_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start);

      // Pin toggle
      MooSymbolButtonSmall(tab.pinned ? $r('sys.symbol.pin_fill') : $r('sys.symbol.pin'), () => {
        this.myUi.myTabs.togglePin(tab);
      }, undefined, 6);
      // Close
      MooSymbolButtonSmall($r('sys.symbol.xmark'), () => {
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.myTabs.closeTab(this.myUi.myTabs.tabs.indexOf(tab));
        });
        if (this.myUi.myTabs.tabs.length <= 1) {
          this.closeMe();
        }
      }, undefined, 6);
    }
    .width('100%')
    .height(54)
    .padding({ left: standardSpacing * 0.75, right: standardSpacing * 0.25 })
    .backgroundColor(this.myUi.myTabs.currentTab == tab ? $r('app.color.nya_card') : (useEffects() ? getColor(meowThemeColorType.SECONDARY) : $r('app.color.nya_surface')))
    .borderRadius(defaultInnerRadius)
    .shadow(this.myUi.myTabs.currentTab == tab
      ? { radius: 6, color: '#14000000', offsetX: 0, offsetY: 2 }
      : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
    .border(this.myUi.myTabs.currentTab == tab
      ? { width: 1.5, color: $r('app.color.nya_brand'), radius: defaultInnerRadius }
      : { width: 0, color: Color.Transparent, radius: defaultInnerRadius })
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      animateToImmediately(defaultAnimation(), () => {
        this.myUi.myTabs.switchTo(tab);
      });
      this.closeMe();
    });
  }

  @Builder
  FooterButton(icon: Resource, label: Resource, action: () => void) {
    Row({ space: standardSpacing * 0.4 }) {
      SymbolGlyph(icon)
        .fontSize(15)
        .fontColor([$r('app.color.nya_button_ink')]);
      Text(label)
        .fontSize(12.5)
        .fontColor($r('app.color.nya_button_ink'));
    }
    .padding({ left: standardSpacing * 1.25, right: standardSpacing * 1.25, top: 11, bottom: 11 })
    .borderRadius(textInputSlimHeight / 2)
    .backgroundColor($r('app.color.nya_button_hover'))
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      action();
    });
  }
}

export { MeowTabsSheet };