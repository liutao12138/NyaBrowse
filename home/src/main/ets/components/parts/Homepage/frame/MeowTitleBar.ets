import { defaultItemRadius } from "../../../../catstypicalframework/utils/ui";
import { meowUiHost } from "../../../../hosts/system/windows/classes/meowUiHost";
import { MooTextModifier } from "../../../common/MooTextModifier";
import { defaultMooSymbolSize, standardComponentHeight, standardSpacing, textInputSlimHeight, titleTopLeftRightMargin, UnifiedButtonsType } from "../../../constants";
import { defaultAnimation, secondRowAutoCollapse, titleBarPositionBottom } from "../../../settings";
import { MeowButtonsSlot } from "../../MeowButtons/MeowButtonsSlot";
import { MeowAddressBar } from "../addressBar/MeowAddressBar";

// Compact, fixed top-bar button sets. They override persisted button slots so
// old/extension buttons never sneak back into the single-row bar on a foldable
// phone (folded or unfolded), while the settings data itself stays untouched.
const compactControlButtons: string[] = [
  UnifiedButtonsType.BACKWARD, UnifiedButtonsType.FORWARD,
  UnifiedButtonsType.REFRESH, UnifiedButtonsType.HOME
];
// The right-hand title bar keeps only the tabs button and the menu; the three
// page-action buttons (bookmark / reopen-tab / reader) moved to the second row.
const compactTitleButtons: string[] = [
  UnifiedButtonsType.TABS, UnifiedButtonsType.MORE
];
// The second row under the title bar: page-action buttons that used to sit in
// the top-right corner. Shown only while the row is expanded.
const secondRowButtons: string[] = [
  UnifiedButtonsType.ADD_BOOKMARK, UnifiedButtonsType.REOPEN_TAB, UnifiedButtonsType.READER
];

@Builder
export function MeowTitleBar(myUi: meowUiHost, onToggleSecondRow?: () => void) {
  Column({ space: standardSpacing * 0.5 }) {
    Row({ space: standardSpacing * 0.125 }) {
      MeowButtonsSlot(myUi, 76, compactControlButtons);

      // Compact incognito badge - a small pill with just the eye-slash glyph,
      // so the single-row bar never overflows on narrow screens.
      // Tapping it exits private browsing: closing the last private tab is what
      // wipes the session traces (see meowTabsBunch.closeTab), so the badge is
      // the one-click "leave incognito" affordance.
      if (myUi.myTabs.currentTab?.isIncognito) {
        SymbolGlyph($r('sys.symbol.eye_slash'))
          .fontSize(14)
          .fontColor([$r('app.color.nya_brand')])
          .padding(6)
          .borderRadius(textInputSlimHeight / 2)
          .backgroundColor($r('app.color.nya_button_active_bg'))
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => {
            animateToImmediately(defaultAnimation(), () => {
              myUi.myTabs.closeCurrent();
            });
          });
      }

      // The address bar lives IN the title bar so the whole top area stays ONE row.
      if (!myUi.dropHover) {
        MeowAddressBar({ myUi: myUi });
      } else {
        Text($r('app.string.ScratchingBoard_drop')).attributeModifier(new MooTextModifier()).layoutWeight(1).textAlign(TextAlign.Center).height(standardComponentHeight);
      }

      // New tab / incognito live in the tab switcher sheet (tabs button) and the more panel.

      // Dedicated handle for the second row: a chevron that flips with the
      // row state. The address bar swallows taps on the middle of the bar, so
      // the row toggle lives here instead of on the bar itself.
      SymbolGlyph(myUi.secondRowExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
        .width(defaultMooSymbolSize)
        .height(defaultMooSymbolSize)
        .align(Alignment.Center)
        .padding(5)
        .borderRadius(defaultMooSymbolSize / 2)
        .fontSize(21)
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          onToggleSecondRow?.();
        })
        .fontColor([$r('app.color.nya_button_ink')])

      MeowButtonsSlot(myUi, 79, compactTitleButtons);
    }
    .padding(myUi.titleTopCanShift && !titleBarPositionBottom() && (!myUi.showTabs || myUi.showingVerticalTabs) ? titleTopLeftRightMargin : 0)
    .height(textInputSlimHeight)
    .width('100%')

    // Second row: page-action buttons under the title bar. Collapsed by
    // default; tapping the title bar toggles it, and choosing a button here
    // collapses it again when the auto-collapse setting is on.
    if (myUi.secondRowExpanded) {
      Row({ space: standardSpacing * 0.125 }) {
        MeowButtonsSlot(myUi, 79, secondRowButtons);
      }
      .height(textInputSlimHeight)
      .width('100%')
      .justifyContent(FlexAlign.End)
      .padding(myUi.titleTopCanShift && !titleBarPositionBottom() && (!myUi.showTabs || myUi.showingVerticalTabs) ? titleTopLeftRightMargin : 0)
      .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }));
    }
  }
  .width('100%')
  // Pure-browser style: slide the title bar away when scrolling down a real page.
  // The new tab page always keeps it.
  .translate({ y: myUi.titleBarHidden && !titleBarPositionBottom() && myUi.myTabs.currentTab?.url ? -(textInputSlimHeight + standardSpacing * 2) : 0 })
  .opacity(myUi.titleBarHidden && !titleBarPositionBottom() && myUi.myTabs.currentTab?.url ? 0 : 1)
  .animation({ duration: 220, curve: Curve.EaseOut });
}
