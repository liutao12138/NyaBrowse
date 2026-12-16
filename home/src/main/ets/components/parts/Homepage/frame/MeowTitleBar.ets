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

    if (myUi.myLayout.wideMode && !myUi.dropHover) {
      MeowAddressBar({ myUi: myUi });
    } else {
      if (myUi.myLayout.wideMode && myUi.dropHover) {
        Text($r('app.string.ScratchingBoard_drop')).attributeModifier(new MooTextModifier()).layoutWeight(1).textAlign(TextAlign.Center).height(standardComponentHeight);
      } else {
        Blank();
      }
    }

    // New tab / incognito now live in the more panel (slimmed-down title bar).

    // Prominent incognito status badge - incognito tabs must be obviously distinguishable.
    if (myUi.myTabs.currentTab?.isIncognito) {
      Row({ space: standardSpacing * 0.5 }) {
        SymbolGlyph($r('sys.symbol.eye_slash'))
          .fontSize(13)
          .fontColor([$r('app.color.nya_brand')]);
        Text($r('app.string.TitleBar_incognitoOn'))
          .fontSize(12)
          .fontColor($r('app.color.nya_brand'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
      .padding({ left: standardSpacing, right: standardSpacing * 1.25, top: 4, bottom: 4 })
      .borderRadius(textInputSlimHeight / 2)
      .backgroundColor($r('app.color.nya_button_active_bg'))
      .hoverEffect(HoverEffect.None)
      .hitTestBehavior(HitTestMode.None);
    }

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
