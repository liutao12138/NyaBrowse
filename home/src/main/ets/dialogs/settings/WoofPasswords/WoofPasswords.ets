import lazy { AppStorageV2 } from "@kit.ArkUI";
import lazy { meow, meowLevel } from "../../../catstypicalframework/utils/catsLogger";
import { copyText } from "../../../catstypicalframework/utils/clipboard";
import { MooCapsuleButton } from "../../../components/common/MooCapsuleButton";
import { MooSymbolButton } from "../../../components/common/MooSymbolButton";
import { MooTextButton } from "../../../components/common/MooTextButton";
import { standardComponentHeight, standardSpacing } from "../../../components/constants";
import { meowPasswordVault } from "../../../hosts/userdata/passwords/classes/meowPasswordVault";
import { meowUiHost } from "../../../hosts/system/windows/classes/meowUiHost";
import { WoofUniFrame } from "../../WoofUniFrame";

/**
 * The password manager dialog: lists every saved credential (domain +
 * account), with per-entry delete and a clear-all button. Passwords are
 * revealed on tap (copied to the clipboard at the same time).
 */
@ComponentV2
struct PasswordsPanel {
  // Hosts
  @Param @Require myUi: meowUiHost;
  // Local
  @Local vault: meowPasswordVault = AppStorageV2.connect(meowPasswordVault)!;

  build() {
    Stack() {
      // Entries
      List() {
        if (this.vault.entries.length > 0) {
          Repeat(this.vault.entries)
            .each((item) => {
              ListItem() {
                Row({ space: standardSpacing * 0.5 }) {
                  Column({ space: standardSpacing * 0.25 }) {
                    Text(item.item.domain)
                      .fontSize(15)
                      .fontColor($r('sys.color.font_primary'));
                    Text(item.item.user || $r('app.string.General_username'))
                      .fontSize(13)
                      .fontColor($r('sys.color.font_secondary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis });
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1);
                  MooSymbolButton({
                    icon: $r('sys.symbol.eye'),
                    clickAction: () => {
                      // Copy the password to the clipboard.
                      copyText(item.item.pass);
                    }
                  });
                  MooSymbolButton({
                    icon: $r('sys.symbol.trash'),
                    clickAction: () => {
                      this.vault.remove(item.item.domain);
                      meow(`Removed password of ${item.item.domain}.`, 'WoofPasswordsDialog', meowLevel.INFO);
                    }
                  });
                }
                .width('100%')
                .padding({ top: standardSpacing * 0.5, bottom: standardSpacing * 0.5 });
              };
            });
        } else {
          MooTextButton({ text: $r('app.string.General_empty') });
        }
      }
      .height('auto')
      .width('100%')
      .margin({ bottom: standardComponentHeight + standardSpacing * 2 });

      // Bottom bar
      Column({ space: standardSpacing }) {
        MooCapsuleButton({
          text: $r('app.string.Password_clearAll'),
          needDoubleConfirm: true,
          clickAction: () => {
            const n = this.vault.clearAll();
            meow(`Cleared ${n} saved password(s).`, 'WoofPasswordsDialog', meowLevel.INFO);
          }
        });
      }.alignItems(HorizontalAlign.Start);
    }
    .padding(standardSpacing)
    .alignContent(Alignment.Bottom);
  }
}

@CustomDialog
struct WoofPasswordsDialog {
  controller: CustomDialogController;
  @Require myUi: meowUiHost;

  build() {
    WoofUniFrame({ controller: this.controller, title: $r('app.string.Password'), shiftBackgroundColor: true, myUi: this.myUi, }) {
      PasswordsPanel({ myUi: this.myUi });
    };
  }
}

export { WoofPasswordsDialog };