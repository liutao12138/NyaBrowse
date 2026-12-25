import lazy { Context } from '@ohos.abilityAccessCtrl';
import lazy { meow, meowLevel } from '../../../catstypicalframework/utils/catsLogger';
import lazy { scanDefault } from '../../../catstypicalframework/utils/scan';
import lazy { defaultInnerRadius } from '../../../catstypicalframework/utils/ui';
import lazy { domainOf } from '../../../catstypicalframework/utils/url';
import lazy { scanCustom } from '../../../dialogs/public/WoofScan/WoofCustomScan';
import lazy { openDialogRequestType } from '../../../hosts/system/dialogs/classes/meowDialogManager';
import lazy { requestDialog } from '../../../hosts/system/dialogs/scripts/dialog';
import lazy { ALL_WINDOW_ORIENTATIONS, meowUiHost } from '../../../hosts/system/windows/classes/meowUiHost';
import lazy { globalMessage, meowAppMessageType } from '../../../hosts/system/windows/scripts/messaging';
import lazy { AddressBarStatuses } from '../../../hosts/system/windows/scripts/addressBarStatuses';
import { getCreateMyApp } from '../../../hosts/system/windows/scripts/helpers';
import lazy { getMyVpn } from '../../../hosts/app/vpn/scripts/helpers';
import lazy { meowManagedSettings } from '../../../hosts/userdata/settings/classes/meowManagedSettings';
import { defaultMooSymbolSize, fontSizeSymbol, getButtonIcon, meowThemeColorType, standardSpacing, UnifiedButtonsType } from '../../constants';
import { defaultAnimation, getColor, getMySettings, isTabsStyleVertical, secondRowAutoCollapse, useEffects } from '../../settings';

@ComponentV2
struct MeowButton {
  // Config
  @Param @Require type: string;
  // Hosts
  @Param @Require myUi: meowUiHost;
  @Local mySettings: meowManagedSettings = getMySettings();

  @Builder
  symbolButton() {
    // Fully circular native-style icon button: neutral ink glyph on transparent
    // surface; brand-blue tint only when active (toggle state).
    SymbolGlyph(this.myIcon)
      .width(defaultMooSymbolSize)
      .height(defaultMooSymbolSize)
      .align(Alignment.Center)
      .opacity(this.myEnabled ? 1 : 0.35)
      .enabled(this.myEnabled)
      .animation({ duration: 150, curve: Curve.Sharp })
      .backgroundColor(this.myOnHold ? $r('app.color.nya_button_active_bg') : Color.Transparent)
      .padding(5)
      .borderRadius(defaultMooSymbolSize / 2)
      .fontSize(21)
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => {
        this.myClickAction();
      })
      .fontColor([this.myOnHold ? $r('app.color.nya_brand') : $r('app.color.nya_button_ink')])
      .bindMenu(this.hasMenu ? this.myMenu : undefined, {
        backgroundColor: useEffects() ? Color.Transparent : getColor(meowThemeColorType.PRIMARY),
        backgroundBlurStyle: useEffects() ? BlurStyle.COMPONENT_ULTRA_THICK : BlurStyle.NONE,
      })
      .onTouch((event: TouchEvent) => {
        if (this.type != UnifiedButtonsType.MOVE) {
          return;
        }
        // Drag
        if (event.type === TouchType.Down) {
          if (canIUse('SystemCapability.Window.SessionManager')) {
            this.myUi.windowObj?.startMoving().then(() => {
              meow('Succeeded in starting moving window', 'MeowButton');
            }).catch((err: BusinessError) => {
              meow(`Failed to start moving. Cause code: ${err.code}, message: ${err.message}`, 'MeowButton', meowLevel.ERROR);
            });
          }
        }
      });
  }

  build() {
    if (this.showMe) {
      if (this.type == UnifiedButtonsType.TABS) {
        // Tabs button with a count badge for quick tab management.
        Stack({ alignContent: Alignment.TopEnd }) {
          this.symbolButton();
          if (this.myUi.myTabs.tabs.length > 0) {
            Text(`${this.myUi.myTabs.tabs.length}`)
              .fontSize(9)
              .fontColor('#FFFFFF')
              .fontWeight(FontWeight.Medium)
              .textAlign(TextAlign.Center)
              .backgroundColor($r('app.color.nya_badge'))
              .borderRadius(7.5)
              .padding({ left: 3.5, right: 3.5, top: 0.5, bottom: 0.5 })
              .constraintSize({ minWidth: 15, minHeight: 15 })
              .margin({ top: 0, right: 0 })
              .hitTestBehavior(HitTestMode.None);
          }
        }
        .width(defaultMooSymbolSize)
        .height(defaultMooSymbolSize);
      } else {
        this.symbolButton();
      }
    }
  }

  // Actions

  /**
   * Different things to happen after clicking the button.
   */
  async myClickAction() {
    // Second-row buttons collapse the row after they are chosen, when the
    // auto-collapse setting (#115) is on. The row only ever holds these three.
    if (this.type == UnifiedButtonsType.ADD_BOOKMARK || this.type == UnifiedButtonsType.REOPEN_TAB || this.type == UnifiedButtonsType.READER) {
      if (secondRowAutoCollapse()) {
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.secondRowExpanded = false;
        });
      }
    }
    // To be continued...
    switch (this.type) {
      case UnifiedButtonsType.MORE:
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.showMore = !this.myUi.showMore;
        });
        break;
      case UnifiedButtonsType.NEW_TAB:
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.myTabs.newTabWrapped();
        });
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.showMore = false;
        });
        break;
      case UnifiedButtonsType.INCOGNITO:
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.openIncognitoTab();
        });
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.showMore = false;
        });
        break;
      case UnifiedButtonsType.TABS:
        // Tabs now open as a standalone switcher sheet (Pure-browser style),
        // instead of expanding the horizontal tabs bar.
        globalMessage(meowAppMessageType.TABS_SHEET_TOGGLE);
        break;
      case UnifiedButtonsType.SIDEBAR:
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.showSidebar = !this.myUi.showSidebar;
          if (this.myUi.showSidebar) {
            // OFF => ON
            if (!this.myUi.myLayout.wideMode && this.myUi.showTabs && isTabsStyleVertical(this.myUi)) {
              this.myUi.showTabs = false;
              if (this.myUi.showSidebar) {
                this.myUi.sideAreaShrinkExpect = false;
              }
            }
          } else {
            // ON => OFF
          }
        });
        getMySettings().setByIndex(22, this.myUi.showTabs);
        getMySettings().setByIndex(82, this.myUi.showSidebar);
        break;
      case UnifiedButtonsType.BOOKMARKS:
        requestDialog(this.myUi.myDialog, openDialogRequestType.BOOKMARKS);
        break;
      case UnifiedButtonsType.DOWNLOADS:
        requestDialog(this.myUi.myDialog, openDialogRequestType.DOWNLOADS);
        break;
      case UnifiedButtonsType.SETTINGS:
        requestDialog(this.myUi.myDialog, openDialogRequestType.SETTINGS);
        break;
      case UnifiedButtonsType.ADBLOCKER:
        requestDialog(this.myUi.myDialog, openDialogRequestType.ADBLOCKER, domainOf(this.myUi.myTabs.currentTab?.url));
        break;
      case UnifiedButtonsType.JAVASCRIPTS:
        requestDialog(this.myUi.myDialog, openDialogRequestType.WEB_JAVASCRIPTS, domainOf(this.myUi.myTabs.currentTab?.url));
        break;
      case UnifiedButtonsType.IMAGES:
        requestDialog(this.myUi.myDialog, openDialogRequestType.WEB_IMAGES, domainOf(this.myUi.myTabs.currentTab?.url));
        break;
      case UnifiedButtonsType.DARK:
        requestDialog(this.myUi.myDialog, openDialogRequestType.DARK, domainOf(this.myUi.myTabs.currentTab?.url));
        break;
      case UnifiedButtonsType.HISTORIES:
        requestDialog(this.myUi.myDialog, openDialogRequestType.HISTORY);
        break;
      case UnifiedButtonsType.COOKIES:
        requestDialog(this.myUi.myDialog, openDialogRequestType.COOKIES, domainOf(this.myUi.myTabs.currentTab?.url));
        break;
      case UnifiedButtonsType.QRCODE:
        requestDialog(this.myUi.myDialog, openDialogRequestType.QR, [this.myUi.myTabs.currentTab?.title || 'Title', this.myUi.myTabs.currentTab?.url || 'URL']);
        break;
      case UnifiedButtonsType.USERAGENTS:
        this.myUi.requestAddressBarBlur(this.getUIContext());
        requestDialog(this.myUi.myDialog, openDialogRequestType.QUICK_UA, this.myUi.myTabs.currentTab);
        break;
      case UnifiedButtonsType.RE_SEARCH:
        this.myUi.requestAddressBarBlur(this.getUIContext());
        requestDialog(this.myUi.myDialog, openDialogRequestType.QUICK_SE);
        break;
      case UnifiedButtonsType.GO:
        this.myUi.submitSearchOrLoad();
        this.myUi.requestAddressBarBlur(this.getUIContext());
        break;
      case UnifiedButtonsType.ADDRESS_KEYWORD_SWITCH:
        const needFocus = this.myUi.addressBarFocused;
        animateToImmediately(defaultAnimation(), () => {
          if (this.myUi.addressBarStatus == AddressBarStatuses.CAN_SHIFT) {
            this.myUi.addressBarStatus = AddressBarStatuses.SHIFTED;
          } else if (this.myUi.addressBarStatus == AddressBarStatuses.SHIFTED) {
            this.myUi.addressBarStatus = AddressBarStatuses.CAN_SHIFT;
          }
        });
        this.myUi.requestHideAddressBarOverlay();
        if (needFocus) {
          this.myUi.requestAddressBarFocus(this.getUIContext());
        }
        break;
      case UnifiedButtonsType.ADDRESS_KEYWORD_EXPAND:
        const needFocus2 = this.myUi.addressBarFocused;
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.searchKeywordEntriesExpanded = !this.myUi.searchKeywordEntriesExpanded;
        });
        if (needFocus2) {
          this.myUi.requestAddressBarFocus(this.getUIContext());
          this.myUi.setCurrentFieldContent(this.myUi.searchKeywordEntries[0][1]); // Or the last input field of keywords would set this, as its onChange callback would be triggered.
        }
        this.myUi.requestHideAddressBarOverlay();
        break;
      case UnifiedButtonsType.SCRATCHING_BOARD:
        requestDialog(this.myUi.myDialog, openDialogRequestType.SCRATCHING_BOARD);
        break;
      case UnifiedButtonsType.BACKWARD:
        this.myUi.myTabs.goBackCurrent();
        break;
      case UnifiedButtonsType.FORWARD:
        this.myUi.myTabs.goForwardCurrent();
        break;
      case UnifiedButtonsType.REFRESH:
        this.myUi.myTabs.refreshStopCurrent();
        break;
      case UnifiedButtonsType.HOME:
        this.myUi.myTabs.goHomeCurrent();
        break;
      case UnifiedButtonsType.PRINT:
        this.myUi.myTabs.printCurrent();
        break;
      case UnifiedButtonsType.SAVE:
        this.myUi.myTabs.saveCurrent();
        break;
      case UnifiedButtonsType.ZOOM_IN:
        await this.myUi.myTabs.zoomInCurrent();
        break;
      case UnifiedButtonsType.ZOOM_OUT:
        await this.myUi.myTabs.zoomOutCurrent();
        break;
      case UnifiedButtonsType.PIN_SHORTCUT:
        // Grab basic info.
        if (!this.myUi.myTabs.currentTab) return;
        const url = this.myUi.myTabs.currentTab.url;
        if (!url) return;
        let title = this.myUi.myTabs.currentTab.title || domainOf(url);
        // Grab icon path.
        const iconPath = await this.myUi.myTabs.currentTab.pathOfShortcutIcon(this.getUIContext().getHostContext() as Context);
        if (!iconPath) {
          meow(`!iconPath, what happened?`, 'MeowButton', meowLevel.ERROR);
          break;
        }
        requestDialog(this.myUi.myDialog, openDialogRequestType.PIN_SHORTCUT, [url, `󰊴 ${title}`, iconPath]);
        break;
      case UnifiedButtonsType.WEB_STORAGE:
        // Open storage management page.
        requestDialog(this.myUi.myDialog, openDialogRequestType.WEB_STORAGE, domainOf(this.myUi.myTabs.currentTab?.url));
        break;
      case UnifiedButtonsType.SCAN:
        if (canIUse("SystemCapability.Multimedia.Scan.ScanBarcode")) {
          // Request default scan.
          const result = await scanDefault(this.getUIContext());
          let scanUrl = '';
          if (result) {
            scanUrl = result.originalValue;
          }
          if (scanUrl) {
            requestDialog(this.myUi.myDialog, openDialogRequestType.JUMP, ['', scanUrl]);
            meow(`scanResultData.originalValue = [${scanUrl}]!`, 'MeowButton][Scan', meowLevel.WARN);
          }
        } else {
          // Request custom scan.
          scanCustom(this.myUi);
        }
        break;
      case UnifiedButtonsType.PERMISSIONS_MANAGE:
        requestDialog(this.myUi.myDialog, openDialogRequestType.PERMISSIONS_MANAGE, domainOf(this.myUi.myTabs.currentTab?.url));
        break;
      case UnifiedButtonsType.VPN:
        requestDialog(this.myUi.myDialog, openDialogRequestType.VPN);
        break;
      case UnifiedButtonsType.ADD_BOOKMARK:
        this.myUi.requestAddressBarBlur(this.getUIContext());
        requestDialog(this.myUi.myDialog, openDialogRequestType.BOOKMARK_ADD);
        break;
      case UnifiedButtonsType.REOPEN_TAB:
        animateToImmediately(defaultAnimation(), () => {
          this.myUi.myTabs.reopenLastClosedTab();
        });
        break;
      case UnifiedButtonsType.READER:
        this.myUi.requestAddressBarBlur(this.getUIContext());
        this.myUi.myTabs.currentTab?.toggleReader();
        break;
      default:
        break;
    }
  }

  // Getters

  /**
   * Determines if this button should be displayed. (E.g. The Scratching Board button should only show up if it holds contents)
   * @returns True or false!
   */
  // @Computed
  get showMe() {
    switch (this.type) {
      case UnifiedButtonsType.ADDRESS_KEYWORD_SWITCH:
        return this.myUi.searchKeywordEntries.length > 0;
      case UnifiedButtonsType.ADDRESS_KEYWORD_EXPAND:
        return this.myUi.addressBarStatus == AddressBarStatuses.SHIFTED;
      default:
        return true;
    }
  }

  /**
   * Gets my icon.
   * @returns The Icon (Resource)
   */
  // @Computed
  get myIcon() {
    switch (this.type) {
      case UnifiedButtonsType.ADDRESS_KEYWORD_SWITCH:
        return this.myUi.addressBarStatus == AddressBarStatuses.SHIFTED ? $r('sys.symbol.text_and_t') : getButtonIcon(this.type);
      case UnifiedButtonsType.ADDRESS_KEYWORD_EXPAND:
        return this.myUi.searchKeywordEntriesExpanded ? $r('sys.symbol.line') : getButtonIcon(this.type);
      case UnifiedButtonsType.REFRESH:
        return this.myUi.myTabs.currentTab?.isLoading ? $r('sys.symbol.xmark') : getButtonIcon(this.type);
      default:
        return getButtonIcon(this.type);
    }
  }

  /**
   * Determines if this button is highlighted. (E.g. the Tabs button is highlighted if the tabs bar is being displayed)
   * @returns True, false or undefined.
   */
  // @Computed
  get myOnHold() {
    // To be continued...
    switch (this.type) {
      case UnifiedButtonsType.MORE:
        return this.myUi.showMore;
      case UnifiedButtonsType.TABS:
        // Highlight the tabs button while the switcher sheet is open.
        return this.myUi.showTabsSheet;
      case UnifiedButtonsType.SIDEBAR:
        return this.myUi.showSidebar;
      case UnifiedButtonsType.VPN:
        return getMyVpn().enabled;
      case UnifiedButtonsType.READER:
        return this.myUi.myTabs.currentTab?.readerOpen === true;
      case UnifiedButtonsType.ADDRESS_KEYWORD_SWITCH:
        return true;
      case UnifiedButtonsType.ZOOM_IN:
        return (this.myUi.myTabs.currentTab?.zoomLevel || 100) > 100;
      case UnifiedButtonsType.ZOOM_OUT:
        return (this.myUi.myTabs.currentTab?.zoomLevel || 100) < 100;
      default:
        return undefined;
    }
  }

  /**
   * Determines if current button is enabled.
   * @returns True or false.
   */
  // @Computed
  get myEnabled() {
    switch (this.type) {
      case UnifiedButtonsType.EXTENSIONS:
        return false;
      case UnifiedButtonsType.ADD_BOOKMARK:
        return this.myUi.myTabs.currentTab?.url != undefined && this.myUi.myTabs.currentTab?.url != '';
      case UnifiedButtonsType.REOPEN_TAB:
        return this.myUi.myTabs.recentlyClosed.length > 0;
      case UnifiedButtonsType.READER:
        return this.myUi.myTabs.currentTab != undefined &&
          this.myUi.myTabs.currentTab?.url != undefined && this.myUi.myTabs.currentTab?.url != '';
      case UnifiedButtonsType.BACKWARD:
        return this.myUi.myTabs.currentTabCanBack;
      case UnifiedButtonsType.FORWARD:
        return this.myUi.myTabs.currentTabCanForw;
      case UnifiedButtonsType.PRINT:
        return this.myUi.myTabs.currentTab != undefined;
      case UnifiedButtonsType.USERAGENTS:
        return this.myUi.myTabs.currentTab != undefined;
      case UnifiedButtonsType.SAVE:
        return this.myUi.myTabs.currentTab != undefined;
      case UnifiedButtonsType.QRCODE:
        return this.myUi.myTabs.currentTab != undefined;
      case UnifiedButtonsType.ZOOM_IN:
        return this.myUi.myTabs.currentTab != undefined && this.mySettings.settingsData[87].value as boolean;
      case UnifiedButtonsType.ZOOM_OUT:
        return this.myUi.myTabs.currentTab != undefined && this.mySettings.settingsData[87].value as boolean;
      case UnifiedButtonsType.PIN_SHORTCUT:
        return this.myUi.myTabs.currentTab != undefined && !this.myUi.myTabs.currentTab?.fetchingShortcutIcon;
      case UnifiedButtonsType.SCAN:
        return !getCreateMyApp().isCustomScanning; // Allow only one use of camera at a single moment.
      default:
        return true;
    }
  }

  /**
   * Determines if current button has a menu.
   */
  get hasMenu() {
    return this.type == UnifiedButtonsType.ORIENTATION || this.type == UnifiedButtonsType.FULLSCREEN;
  }

  // Builders

  /**
   * The general menu.
   */
  @Builder
  myMenu() {
    Menu() {
      if (this.type == UnifiedButtonsType.ORIENTATION) {
        Repeat(ALL_WINDOW_ORIENTATIONS).each((ori) => {
          MenuItem({
            content: $r('app.string.Orientation_select_'.concat(ori.index.toString()))
          })
            .contentFont({ weight: ori.item == this.myUi.orientation ? FontWeight.Bold : FontWeight.Normal })
            .onClick(() => {
              this.myUi.setOrientation(ori.item);
            })
            .backgroundColor(ori.item == this.myUi.orientation ? (useEffects() ? getColor(meowThemeColorType.PRIMARY) : getColor(meowThemeColorType.SECONDARY)) : undefined);
        });
      } else if (this.type == UnifiedButtonsType.FULLSCREEN) {
        MenuItem({
          content: $r('app.string.Fullscreen_full'),
        })
          .onClick(() => {
            this.myUi.fullscreenFull();
            // FULL fullscreen
          });
        MenuItem({
          content: $r('app.string.Fullscreen_windowed'),
        })
          .onClick(() => {
            this.myUi.fullscreenWindowed();
            // Windowed fullscreen
          });
      }
    }
    .fontColor(getColor(meowThemeColorType.FONT));
  }
}

export { MeowButton };
