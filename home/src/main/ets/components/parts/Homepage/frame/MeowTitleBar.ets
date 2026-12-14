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
          .fontSize(14)
          .fontColor(['#FFFFFF'])
          .opacity(0.95);
        Text($r('app.string.TitleBar_incognitoOn'))
          .fontSize(12)
          .fontColor('#FFFFFF')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
      .padding({ left: standardSpacing * 0.75, right: standardSpacing * 0.75, top: 4, bottom: 4 })
      .borderRadius(defaultItemRadius * 2)
      .backgroundColor('#7B5CD6')
      .hoverEffect(HoverEffect.None)
      .hitTestBehavior(HitTestMode.None);
    }

    if (meowButtonsTitle().length > 0) {
      MeowButtonsSlot(myUi, 79);
    }
  }
  .padding(myUi.titleTopCanShift && !titleBarPositionBottom() && (!myUi.showTabs || myUi.showingVerticalTabs) ? titleTopLeftRightMargin : 0)
  .height(textInputSlimHeight)
  .width('100%');
}
