import { common } from "@kit.AbilityKit";
import { jumpExternalUri } from "../../../catstypicalframework/utils/url";
import { meowTabInfo } from "../../../hosts/app/tabs/classes/meowTabInfo";
import { MooTextAreaV2 } from "../../../components/common/MooTextAreaV2";
import { standardSpacing } from "../../../components/constants";
import { meowUiHost } from "../../../hosts/system/windows/classes/meowUiHost";
import { WoofUniFrame } from "../../WoofUniFrame";

@ComponentV2
struct WoofJumpPanel {
  @Param @Require controller: CustomDialogController;
  @Param @Require myUi: meowUiHost;
  // Info
  @Local source: string = '';
  @Local uri: string = '';
  // The tab whose navigation was intercepted (undefined for QR-scan jumps).
  @Local sourceTab: meowTabInfo | undefined = undefined;
  // The intercepted URL, replayed inside the source tab when confirmed.
  @Local pendingUrl: string = '';

  aboutToAppear(): void {
    const req = this.myUi.myDialog.lastRequest;
    if (req) {
      const p = req.param as (string | meowTabInfo | undefined)[];
      this.source = p[0] as string || '';
      this.uri = p[1] as string || '';
      // The intercepted tab is passed by the caller as the third param.
      this.sourceTab = p[2] as meowTabInfo | undefined;
      // The URL to replay inside that tab when the user confirms.
      this.pendingUrl = p[3] as string || '';
    }
  }

  build() {
    WoofUniFrame({
      controller: this.controller, title: $r('app.string.Jump_title'), myUi: this.myUi, showConfirmButton: true, showCancelButton: true, shiftBackgroundColor: true,
      onConfirm: () => {
        const tab = this.sourceTab;
        if (tab && this.pendingUrl) {
          // Replay the blocked navigation inside the tab that asked.
          tab.pendingRedirectUrl = this.pendingUrl;
          tab.onRedirectPassed();
        } else {
          jumpExternalUri(this.uri, this.getUIContext().getHostContext()! as common.UIAbilityContext);
        }
        this.controller.close();
      },
      onCancel: () => {
        // The user declines: drop the pending replay so a later confirm of
        // this dialog never reloads a stale URL.
        const tab = this.sourceTab;
        if (tab) {
          tab.pendingRedirectUrl = '';
        }
        this.controller.close();
      }
    }) {
      // Column({ space: standardSpacing }) {
      MooTextAreaV2({
        text: this.uri,
        onChange: (value: string) => {
          this.uri = value;
        }
      })
        // MooCapsuleButton({
        //   text: $r('app.string.General_copyLink'),
        //   clickAction: () => {
        //     copyText(this.uri);
        //   }
        // });
        // }
        .padding(standardSpacing);
    };
  }
}

@CustomDialog
export struct WoofJumpDialog {
  controller: CustomDialogController;
  @Require myUi: meowUiHost;

  build() {
    WoofJumpPanel({ controller: this.controller, myUi: this.myUi });
  }
}
