import lazy { url } from '@kit.ArkTS';
import lazy { common } from '@kit.AbilityKit';
import lazy { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import lazy { meow, meowLevel } from '../../../../catstypicalframework/utils/catsLogger';
import lazy { copyText } from '../../../../catstypicalframework/utils/clipboard';
import lazy { requestUserPermission } from '../../../../catstypicalframework/utils/permission';
import lazy { measureTextWidth, toast } from '../../../../catstypicalframework/utils/ui';
import { meowUiHost } from '../../../../hosts/system/windows/classes/meowUiHost';
import { AddressBarStatuses } from '../../../../hosts/system/windows/scripts/addressBarStatuses';
import { MooTextModifier } from '../../../common/MooTextModifier';
import { fontSizeSmall, meowThemeColorType, standardSpacing, textInputSlimHeight } from '../../../constants';
import { getColor, isPreferRightHand, meowButtonsAddressBarOnFocus, showWindowTitle, useEffects, windowTitleOnAddressBar } from '../../../settings';
import { MeowButtonsSlot } from '../../MeowButtons/MeowButtonsSlot';

// Slot 78 (always-on address bar buttons) is intentionally empty: the link-style
// keyword switch, the shifted-state expand toggle and re-search were all dropped
// to keep the address bar clean. Hardcoded override so old installs' persisted
// slot 78 never brings them back; buttons remain reachable from the button manager.
const addressBarAlwaysButtons: string[] = [];

/**
 * The address bar.
 *
 * @todo FLUENT Switch between wide and non-wide mode. (Perhaps with custom node?)
 */
@ComponentV2
struct MeowAddressBar {
  // Hosts
  @Param @Require myUi: meowUiHost;
  // Local
  @Local barWidth: number = 10;

  build() {
    Row() {
      if (this.myUi.showAddressBarOverlay && windowTitleOnAddressBar() && showWindowTitle(this.myUi) && this.myUi.myTabs.currentTab?.url) {
        // Overlay title
        Text(this.myUi.myTabs.currentTab?.oneLineDesc)
          .opacity(0.9)
          .backgroundColor(getColor(meowThemeColorType.PRIMARY))
          .textAlign(TextAlign.Center).layoutWeight(1).attributeModifier(new MooTextModifier())
          .padding(standardSpacing).borderRadius(standardSpacing).maxLines(1)
          .hoverEffect(HoverEffect.Highlight)
          .height(useEffects() ? textInputSlimHeight - 1 : textInputSlimHeight)
          .margin(this.myUi.myLayout.wideMode ? { left: standardSpacing * 0.5, right: standardSpacing * 0.5 } : 0)
          .onClick(() => {
            this.myUi.requestHideAddressBarOverlay();
          });
      } else {
        // Space
        if (this.myUi.myLayout.wideMode) {
          Blank().width(standardSpacing * 0.75);
        }

        // Input (pill container: rounded surface behind the text input)
        Row({ space: 4 }) {
          if (this.myUi.addressBarStatus == AddressBarStatuses.SHIFTED) {
            this.AddressInputKeyword();
          } else {
            this.AddressInputNormal();
          }
          // Inline actions on the right edge of the pill: copy / paste / clear.
          // Shown while focused (keyboard up) so the unfocused bar stays clean.
          // Copy / clear only appear when there is content to act on.
          if (this.myUi.addressBarFocused && this.myUi.addressBarStatus != AddressBarStatuses.SHIFTED) {
            Row({ space: 2 }) {
              if (this.hasContent) {
                this.InlineAction($r('sys.symbol.doc_plaintext'), '复制', () => {
                  copyText(this.myUi.addressBarContentMajor);
                  toast('已复制', this.getUIContext());
                });
              }
              this.InlineAction($r('sys.symbol.doc_plaintext_and_pencil'), '粘贴', () => {
                this.pasteClipboard();
              });
              if (this.hasContent) {
                this.InlineAction($r('sys.symbol.clean'), '清空', () => {
                  this.myUi.setAddressBarContent('', true, true);
                  this.myUi.setCurrentFieldContent('');
                });
              }
            }
            .padding({ right: 6 })
          }
        }
        .layoutWeight(1)
        .height(textInputSlimHeight)
        .borderRadius(textInputSlimHeight / 2)
        .padding({ left: useEffects() ? 0 : 2, right: useEffects() ? 0 : 2 })
        .backgroundColor(useEffects() ? Color.Transparent : $r('app.color.nya_surface'));

        if (this.showOnFocusButtons || this.showAlwaysOnButtons) {
          Blank().width(standardSpacing * 0.75);
        }

        // On focus
        if (this.showOnFocusButtons) {
          MeowButtonsSlot(this.myUi, 77);
        }
        // Always on: intentionally empty (see addressBarAlwaysButtons).
        if (this.showAlwaysOnButtons) {
          MeowButtonsSlot(this.myUi, 78, addressBarAlwaysButtons);
        }

        if (!(this.showOnFocusButtons || this.showAlwaysOnButtons) && this.myUi.myLayout.wideMode) {
          Blank().width(standardSpacing * 0.75);
        }
      }
    }
    // Always elastic: in folded (narrow) mode the address pill must shrink to
    // leave room for the right-side tab/menu buttons instead of pushing them off-screen.
    .layoutWeight(1)
    .direction(isPreferRightHand() ? Direction.Ltr : Direction.Rtl);
  }

  @Builder
  AddressInputKeyword() {
    // Keyword view
    Scroll() {
      Row({ space: standardSpacing }) {
        Repeat(this.myUi.searchKeywordEntries)
          .each((it) => {
            if (this.myUi.searchKeywordEntriesExpanded || it.index == 0) {
              if (this.myUi.searchKeywordEntriesExpanded) {
                Text(`${it.item[0]}`).attributeModifier(new MooTextModifier());
              }
              TextInput({ text: it.item[1], placeholder: '󰒟  ...' })
                .allowDrop(null)
                .addressBarProps()
                .keyboardAppearance(KeyboardAppearance.IMMERSIVE)
                .id(it.index == 0 ? addressBarId : undefined)
                .width(it.index == 0 && this.hasFreeSpace || !this.myUi.searchKeywordEntriesExpanded ? undefined : 'auto')
                .layoutWeight(it.index == 0 && this.hasFreeSpace || !this.myUi.searchKeywordEntriesExpanded ? 1 : undefined)
                .onFocus(() => {
                  this.myUi.setCurrentFieldContent(it.item[1]);
                  this.myUi.reportAddressBarFocus();
                })
                .onBlur(() => {
                  this.myUi.reportAddressBarBlur();
                })
                .onChange((c) => {
                  it.item[1] = c;
                  try {
                    // The safest way to do so...
                    const newUrl = url.URL.parseURL(this.myUi.addressBarContentMajor);
                    newUrl.params.set(it.item[0], c);
                    this.myUi.setAddressBarContent(newUrl.toString(), false, true);
                  } catch (e) {
                    meow(`Invalid URL: ${this.myUi.addressBarContentMajor}`, 'MeowAddressBar][Keyword][onChange', meowLevel.WARN);
                  }
                  this.myUi.setCurrentFieldContent(it.item[1]);
                })
                .onSubmit(() => this.go());
            }
          });
      }
      .padding({ right: 2 })
      .width(this.hasFreeSpace ? this.barWidth : undefined);
    }
    .scrollBar(BarState.Off)
    .layoutWeight(1)
    .scrollable(this.hasFreeSpace ? ScrollDirection.None : ScrollDirection.Horizontal)
    .edgeEffect(EdgeEffect.Spring)
    .onAreaChange((oldValue, newValue) => {
      if (newValue.width != oldValue.width) {
        this.barWidth = newValue.width as number;
      }
    });
  }

  @Builder
  AddressInputNormal() {
    // Normal view
    Row() {
      TextInput({ text: this.myUi.addressBarContentMajor, placeholder: '󰀩  ...' })
        .allowDrop(null)
        .addressBarProps()
        .keyboardAppearance(KeyboardAppearance.IMMERSIVE)
        .layoutWeight(1)
        .id(addressBarId)
        .onFocus(() => {
          this.myUi.setCurrentFieldContent(this.myUi.addressBarContentMajor);
          this.myUi.reportAddressBarFocus();
        })
        .onBlur(() => {
          this.myUi.reportAddressBarBlur();
        })
        .onChange((c) => {
          this.myUi.setAddressBarContent(c, true, true);
          this.myUi.setCurrentFieldContent(c);
        })
        .onSubmit(() => this.go());
    }
    .layoutWeight(1); // with .border, the bare TextInput would appear to be a little bit longer than the actural length. Therefore we need an outer container to limit its size.
  }

  /**
   * Submit the search / load request.
   */
  go() {
    this.myUi.submitSearchOrLoad();
    this.myUi.requestAddressBarBlur(this.getUIContext());
  }

  /**
   * One inline action button inside the address pill (copy / paste / clear).
   * Small neutral glyph, brand tint on press feedback via hover effect.
   */
  @Builder
  InlineAction(icon: Resource, hint: string, action: () => void) {
    SymbolGlyph(icon)
      .fontSize(15)
      .width(26)
      .height(26)
      .align(Alignment.Center)
      .padding(4)
      .borderRadius(13)
      .fontColor([$r('sys.color.font_secondary')])
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => {
        action();
      })
      .accessibilityText(hint);
  }

  /**
   * Pastes the plain-text content of the system clipboard into the bar.
   * Replaces the whole content (address bar semantics), then triggers the
   * onChange pipeline by setting the field content so suggestions refresh.
   */
  async pasteClipboard() {
    try {
      // Reading the pasteboard needs READ_PASTEBOARD (user-grantable since API 12).
      // Request it on first use; the dialog only shows once.
      const ctx = this.getUIContext().getHostContext();
      if (ctx) {
        await requestUserPermission(ctx as common.UIAbilityContext, ['ohos.permission.READ_PASTEBOARD']);
      }
      const data = await pasteboard.getSystemPasteboard().getData();
      let text = '';
      if (data.hasMimeType(pasteboard.MIMETYPE_TEXT_PLAIN)) {
        text = data.getPrimaryText();
      }
      if (text.length == 0) {
        toast('剪贴板为空', this.getUIContext());
        return;
      }
      this.myUi.setAddressBarContent(text, true, true);
      this.myUi.setCurrentFieldContent(text);
    } catch (e) {
      const err = e as BusinessError;
      meow(`Paste failed: ${err.code} ${err.message}`, 'MeowAddressBar][pasteClipboard', meowLevel.ERROR);
      toast('粘贴失败', this.getUIContext());
    }
  }

  // Getters

  @Computed
  get hasContent() {
    return this.myUi.addressBarContentMajor.trim().length > 0;
  }

  @Computed
  get hasFreeSpace() {
    if (this.myUi.searchKeywordEntries.length == 0) {
      return true;
    }
    let needLength = 0;
    const paddingEachInput = 16 * 2;
    const spaceEachEntry = standardSpacing * 2;
    for (const entry of this.myUi.searchKeywordEntries) {
      needLength += measureTextWidth(entry[0], this.getUIContext(), fontSizeSmall, FontWeight.Normal);
      needLength += measureTextWidth(entry[1] ? entry[1] : '󰒟  ...', this.getUIContext(), fontSizeSmall, FontWeight.Normal);
      needLength += paddingEachInput + spaceEachEntry;
    }
    return this.barWidth - needLength > 0;
  }

  @Computed
  get showOnFocusButtons() {
    return this.myUi.addressBarFocused && meowButtonsAddressBarOnFocus().length > 0;
  }

  @Computed
  get showAlwaysOnButtons() {
    return addressBarAlwaysButtons.length > 0;
  }
}

export { MeowAddressBar };

@Extend(TextInput)
function addressBarProps() {
  .padding(useEffects() ? { left: 16, right: 16, top: 8, bottom: 7 } : { left: 16, right: 16, top: 8, bottom: 8 })
  .height('100%')
  .fontColor($r('sys.color.font_primary'))
  .caretColor($r('app.color.nya_brand'))
  .selectedBackgroundColor($r('sys.color.background_secondary'))
  // Native-browser style: the input itself is transparent; its parent Row paints the pill.
  .border({ width: 0 })
  .backgroundColor(Color.Transparent);
}

export const addressBarId = 'MeowAddressInput';
