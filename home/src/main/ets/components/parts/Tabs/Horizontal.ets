import { defaultInnerRadius } from "../../../catstypicalframework/utils/ui";
import { meowUiHost } from "../../../hosts/system/windows/classes/meowUiHost";
import { MooSymbolButton } from "../../common/MooSymbolButton";
import { MooSymbolButtonSmall } from "../../common/MooSymbolButtonSmall";
import { MooTextModifier } from "../../common/MooTextModifier";
import { defaultMooSymbolSize, meowThemeColorType, standardComponentHeight, standardSpacing, textInputSlimHeight } from "../../constants";
import { defaultAnimation, getColor, isPreferRightHand, useEffects } from "../../settings";

@ComponentV2
struct MeowTabsHorizontal {
  @Param @Require myUi: meowUiHost;
  // Local
  @Local myWidth: number = this.myUi.myLayout.width;
  mySpacing = standardSpacing * 0.75;

  build() {
    Row({ space: this.mySpacing }) {
      if (this.myUi.myTabs.tabs.length == 0) {
        Text($r('app.string.General_empty')).attributeModifier(new MooTextModifier()).opacity(0.75).padding(standardSpacing * 0.5);
      } else {
        List({ space: this.mySpacing }) {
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
                  // Show the title, unless is the selected tab in a tight situation
                  if (!(this.tight && this.myUi.myTabs.currentTab == item.item)) {
                    Text(item.item.title || 'Meow').attributeModifier(new MooTextModifier()).maxLines(1).wordBreak(WordBreak.BREAK_ALL).layoutWeight(1).textOverflow({ overflow: TextOverflow.Clip }).padding(standardSpacing * 0.6);
                  }
                  // Show the close button if not in tight button,
                  // Or is the selected tab (even if in a tight situation)
                  if (!this.tight || this.myUi.myTabs.currentTab == item.item) {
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
                }
                .opacity(item.item.isActive ? 1 : 0.65)
                .height(textInputSlimHeight)
                .justifyContent(isPreferRightHand() ? FlexAlign.End : FlexAlign.Start)
                .width(this.widthEachTab - this.mySpacing)
                .hoverEffect(HoverEffect.Highlight)
                .padding(this.tight ? 1 : standardSpacing * 0.25)
                // Native-browser tab card: elevated white chip when active, quiet surface when not.
                .backgroundColor(this.myUi.myTabs.currentTab == item.item
                  ? $r('app.color.nya_card')
                  : getColor(meowThemeColorType.PRIMARY))
                .borderRadius(defaultInnerRadius)
                .shadow(this.myUi.myTabs.currentTab == item.item
                  ? { radius: 6, color: '#14000000', offsetX: 0, offsetY: 2 }
                  : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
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
        .clip(false)
        .scrollBar(BarState.Off)
        .alignListItem(ListItemAlign.Center)
        .height('100%')
        .width('auto')
        .listDirection(Axis.Horizontal);

        Row(); // Space
      }
      // Buttons
      Row({ space: standardSpacing * 0.25 }) {
        // New tab
        MooSymbolButton({
          icon: $r('sys.symbol.plus_square'),
          clickAction: () => {
            animateToImmediately(defaultAnimation(), () => {
              this.myUi.myTabs.newTabWrapped();
            });
          }
        });
        // Incognito (private tab) - configured here in the tab manager row
        MooSymbolButton({
          icon: $r('sys.symbol.eye_slash'),
          clickAction: () => {
            animateToImmediately(defaultAnimation(), () => {
              this.myUi.openIncognitoTab();
            });
          }
        });
        // Sleep
        MooSymbolButton({
          icon: $r('sys.symbol.moon_z'),
          onHold: this.myUi.tabsSelectingSleep,
          clickAction: () => {
            // Enter sleep select mode.
            this.myUi.tabsSelectingSleep = !this.myUi.tabsSelectingSleep;
          }
        });
      };
    }
    .direction(isPreferRightHand() ? Direction.Ltr : Direction.Rtl)
    .justifyContent(FlexAlign.End)
    .onAreaChange((o, n) => {
      if (o.width != n.width) {
        animateToImmediately(defaultAnimation(), () => {
          this.myWidth = n.width as number;
        });
      }
    })
    .height(textInputSlimHeight)
    .width('100%')
    .onDrop((event) => {
      this.myUi.myTabs.receiveTabFromMyAppTunnel();
      event.setResult(DragResult.DRAG_SUCCESSFUL);
    });
  }

  @Computed
  get widthEachTab() {
    // 3 buttons on the right: new tab / incognito / sleep.
    return (this.myWidth - defaultMooSymbolSize * 3 - this.mySpacing) / this.myUi.myTabs.tabs.length;
  }

  get tight() {
    return this.widthEachTab < standardComponentHeight;
  }
}

export { MeowTabsHorizontal };
