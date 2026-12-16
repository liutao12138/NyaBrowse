import { defaultItemRadius } from "../../../../catstypicalframework/utils/ui";
import { meowUiHost } from "../../../../hosts/system/windows/classes/meowUiHost";
import { MooTextModifier } from "../../../common/MooTextModifier";
import { standardComponentHeight, standardSpacing, textInputSlimHeight, titleTopLeftRightMargin } from "../../../constants";
import { meowButtonsControl, meowButtonsTitle, titleBarPositionBottom } from "../../../settings";
import { MeowButtonsSlot } from "../../MeowButtons/MeowButtonsSlot";
import { MeowAddressBar } from "../addressBar/MeowAddressBar";

@Builder
export function MeowTitleBar(myUi: meowUiHost) {
  Row({ space: standardSpacing * 0.125 }) {
    if (meowButtonsControl().length > 0) {
      MeowButtonsSlot(myUi, 76);
    }

    // Compact incognito badge - a small pill with just the eye-slash glyph,
    // so the single-row bar never overflows on narrow screens.
    if (myUi.myTabs.currentTab?.isIncognito) {
      SymbolGlyph($r('sys.symbol.eye_slash'))
        .fontSize(14)
        .fontColor([$r('app.color.nya_brand')])
        .padding(6)
        .borderRadius(textInputSlimHeight / 2)
        .backgroundColor($r('app.color.nya_button_active_bg'))
        .hoverEffect(HoverEffect.None)
        .hitTestBehavior(HitTestMode.None);
    }

    // The address bar lives IN the title bar so the whole top area stays ONE row.
    if (!myUi.dropHover) {
      MeowAddressBar({ myUi: myUi });
    } else {
      Text($r('app.string.ScratchingBoard_drop')).attributeModifier(new MooTextModifier()).layoutWeight(1).textAlign(TextAlign.Center).height(standardComponentHeight);
    }

    // New tab / incognito live in the tab switcher sheet (tabs button) and the more panel.

    if (meowButtonsTitle().length > 0) {
      MeowButtonsSlot(myUi, 79);
    }
  }
  .padding(myUi.titleTopCanShift && !titleBarPositionBottom() && (!myUi.showTabs || myUi.showingVerticalTabs) ? titleTopLeftRightMargin : 0)
  .height(textInputSlimHeight)
  .width('100%')
  // Pure-browser style: slide the title bar away when scrolling down a real page.
  // The new tab page always keeps it.
  .translate({ y: myUi.titleBarHidden && !titleBarPositionBottom() && myUi.myTabs.currentTab?.url ? -(textInputSlimHeight + standardSpacing * 2) : 0 })
  .opacity(myUi.titleBarHidden && !titleBarPositionBottom() && myUi.myTabs.currentTab?.url ? 0 : 1)
  .animation({ duration: 220, curve: Curve.EaseOut });
}
