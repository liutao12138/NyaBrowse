import { defaultInnerRadius } from "../../../catstypicalframework/utils/ui";
import { meowUiHost } from "../../../hosts/system/windows/classes/meowUiHost";
import { MooSymbolButton } from "../../common/MooSymbolButton";
import { MooSymbolButtonSmall } from "../../common/MooSymbolButtonSmall";
import { MooTextModifier } from "../../common/MooTextModifier";
import { defaultTabsVerticalShrunkWidth, defaultTabsVerticalWidth, meowThemeColorType, standardSpacing } from "../../constants";
import { defaultAnimation, getColor, sideareaShouldBeOnTheRight, sideAreaShrinkAuto, sideAreaShrinkButton, titleBarPositionBottom, useEffects } from "../../settings";
import { shrinkButton } from "../Sidebar/SidebarShrinkButton";

@ComponentV2
struct MeowTabsVertical {
  @Param @Require myUi: meowUiHost;
  // Local
  listController: ListScroller = new ListScroller();
  // Event
  @Event onDropMe: () => void;
  @Event onDragLeaveSidebar: () => void;

  build() {
    Column({ space: standardSpacing * 0.75 }) {
      // Shrink button
      if (sideAreaShrinkButton() && !titleBarPositionBottom()) {
        shrinkButton(this.myUi);
      }

      Column() {
        List({ space: standardSpacing * 0.75, scroller: this.listController }) {
          Repeat(this.myUi.myTabs.displayTabs())
            .each((item) => {
              ListItem() {
                // Tab item
                Row() {
                  // Pinned indicator - a pin floats to the top and marks the tab.
                  if (item.item.pinned) {
                    SymbolGlyph($r('sys.symbol.pin_fill'))
                      .fontSize(11)
                      .fontColor([$r('app.color.nya_brand')])
                      .margin({ left: 2, right: 2 });
                  }
                  // Incognito indicator - makes private tabs obvious so they can be closed to exit.
                  if (item.item.isIncognito) {
                    SymbolGlyph($r('sys.symbol.eye_slash'))
                      .fontSize(11)
                      .fontColor([$r('app.color.nya_brand')])
                      .margin({ left: 2, right: 2 });
                  }
                  Text(item.item.title || 'Meow')
                    .attributeModifier(new MooTextModifier())
                    .textAlign(sideareaShouldBeOnTheRight() ? TextAlign.Start : TextAlign.End)
                    .maxLines(1).wordBreak(WordBreak.BREAK_ALL).layoutWeight(1).padding(standardSpacing * 0.5);

                  // Web state saving / history punching indicator
                  if (item.item.wsBackupReqTmId != undefined || item.item.saveHistoryTimeoutId != undefined) {
                    MooSymbolButtonSmall($r('sys.symbol.cup'), () => {
                      animateToImmediately(defaultAnimation(), () => {
                        this.myUi.myTabs.closeTab(this.myUi.myTabs.tabs.indexOf(item.item));
                      });
                    }, undefined, 6);
                  } else {
                    // Close
                    MooSymbolButtonSmall($r('sys.symbol.xmark'), () => {
                      animateToImmediately(defaultAnimation(), () => {
                        this.myUi.myTabs.closeTab(this.myUi.myTabs.tabs.indexOf(item.item));
                      });
                    }, undefined, 6);
                  }
                }
                .direction(sideareaShouldBeOnTheRight() ? Direction.Ltr : Direction.Rtl)
                .opacity(item.item.isActive ? 1 : 0.65)
                .hoverEffect(HoverEffect.Highlight)
                .padding(standardSpacing * 0.5)
                // Native-browser tab card: elevated chip when active.
                .backgroundColor(this.myUi.myTabs.currentTab == item.item
                  ? $r('app.color.nya_card')
                  : (useEffects() ? getColor(meowThemeColorType.PRIMARY) : getColor(meowThemeColorType.SECONDARY)))
                .borderRadius(defaultInnerRadius)
                .border(this.myUi.myTabs.currentTab == item.item
                  ? { width: 1.5, color: $r('app.color.nya_brand'), radius: defaultInnerRadius }
                  : { width: 0, color: Color.Transparent, radius: defaultInnerRadius })
                .onClick(() => {
                  // SLEEP
                  if (this.myUi.tabsSelectingSleep) {
                    this.myUi.myTabs.requestSleep(this.myUi.myTabs.tabs.indexOf(item.item));
                    return;
                  }
                  // SWITCH
                  animateToImmediately(defaultAnimation(), () => {
                    this.myUi.myTabs.switchTo(item.item);
                    // For slim (phone) views
                    if (!this.myUi.myLayout.wideMode) {
                      if (sideAreaShrinkAuto()) {
                        this.myUi.sideAreaShrinkExpect = true; // Auto shrink.
                      } else {
                        this.myUi.showTabs = false; // Auto close.
                      }
                    }
                  });
                });
              }
              .draggable(!item.item.restoringWebState)
              .onDragStart((event) => {
                const unifiedData = this.myUi.myTabs.dropTabIntoMyAppTunnel(item.item);
                event.setData(unifiedData);
              })
              .onDragEnd(() => {
                this.myUi.myTabs.sendFinish();
              });
            })
            .key((item) => item.webStateId);
        }
        .direction(sideareaShouldBeOnTheRight() ? Direction.Rtl : Direction.Ltr)
        .borderRadius(defaultInnerRadius)
        .width('100%')
        .height('auto');
      }
      .justifyContent(FlexAlign.End)
      .alignItems(sideareaShouldBeOnTheRight() ? HorizontalAlign.Start : HorizontalAlign.End)
      .width(this.verticalTabsWidth)
      .layoutWeight(1);

      Row() {
        // Shrink button
        if (sideAreaShrinkButton() && titleBarPositionBottom()) {
          shrinkButton(this.myUi);
        }
        // Sleep
        if (!this.myUi.sideAreaShrunkSummarized) {
          MooSymbolButton({
            icon: $r('sys.symbol.moon_z'),
            onHold: this.myUi.tabsSelectingSleep,
            clickAction: () => {
              // Enter sleep select mode.
              this.myUi.tabsSelectingSleep = !this.myUi.tabsSelectingSleep;
            }
          });
        }
        // New tab
        MooSymbolButton({
          icon: $r('sys.symbol.plus_square'),
          clickAction: () => {
            animateToImmediately(defaultAnimation(), () => {
              this.myUi.myTabs.newTabWrapped();
              if (!this.myUi.myLayout.wideMode) {
                this.myUi.sideAreaShrinkExpect = true;
              }
              this.listController.scrollToIndex(this.myUi.myTabs.tabs.length - 1);
            });
          }
        });
        // Incognito (private tab) - configured here in the tab manager row
        MooSymbolButton({
          icon: $r('sys.symbol.eye_slash'),
          clickAction: () => {
            animateToImmediately(defaultAnimation(), () => {
              this.myUi.openIncognitoTab();
              if (!this.myUi.myLayout.wideMode) {
                this.myUi.sideAreaShrinkExpect = true;
              }
            });
          }
        });
      }
      .width('100%')
      .justifyContent(sideareaShouldBeOnTheRight() ? FlexAlign.End : FlexAlign.Start);
    }
    .clip(true)
    .alignItems(sideareaShouldBeOnTheRight() ? HorizontalAlign.Start : HorizontalAlign.End)
    .height('100%')
    .width(this.myUi.sideAreaShrunkSummarized ? defaultTabsVerticalShrunkWidth : this.verticalTabsWidth)
    .onDragLeave(() => {
      this.onDragLeaveSidebar();
    })
    .onDrop((event) => {
      this.myUi.myTabs.receiveTabFromMyAppTunnel();
      event.setResult(DragResult.DRAG_SUCCESSFUL);
      this.onDropMe();
    });
  }

  /**
   * The width of the vertical tab.
   */
  get verticalTabsWidth() {
    return this.myUi.myLayout.wideMode ? defaultTabsVerticalWidth : Math.round((this.myUi.myLayout.width - 2 * standardSpacing) * 0.9);
  }
}

export { MeowTabsVertical };
