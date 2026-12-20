import { MooCapsuleButton } from "../../../../components/common/MooCapsuleButton";
import { MooSwitch } from "../../../../components/common/MooSwitch";
import { MooTextModifier } from "../../../../components/common/MooTextModifier";
import { UniContentCard } from "../../../../components/common/UniContentCard";
import { mooTextType, standardSpacing } from "../../../../components/constants";
import { getMySettings } from "../../../../components/settings";
import { domainOf } from "../../../../catstypicalframework/utils/url";
import { readerFontSize } from "../../../../hosts/app/tabs/settings";
import { openDialogRequestType } from "../../../../hosts/system/dialogs/classes/meowDialogManager";
import { requestDialog } from "../../../../hosts/system/dialogs/scripts/dialog";
import { meowUiHost } from "../../../../hosts/system/windows/classes/meowUiHost";
import { meowManagedSettings } from "../../../../hosts/userdata/settings/classes/meowManagedSettings";

@ComponentV2
struct SettingsExperience {
  @Param @Require myUi: meowUiHost;
  @Local mySettings: meowManagedSettings = getMySettings();

  build() {
    Column({ space: standardSpacing }) {
      Text($r('app.string.Settings_category_experience'))
        .attributeModifier(new MooTextModifier(mooTextType.TITLE))
        .width('100%')
        .opacity(0.8)
        .padding({ left: standardSpacing / 2 });

      // Downloads
      UniContentCard({ title: $r('app.string.Settings_category_experience_downloads'), icon: $r('sys.symbol.download') }) {
        MooSwitch({
          text: $r('app.string.Settings_category_experience_downloads_openOnFinish'),
          isOn: this.mySettings.settingsData[73].value as boolean,
          onChange: (r) => {
            this.mySettings.setByIndex(73, r);
          }
        });
      };

      // Reader mode
      UniContentCard({ title: $r('app.string.Reader_fontSize'), icon: $r('sys.symbol.doc_text') }) {
        Text($r('app.string.Reader_fontSize_desc')).attributeModifier(new MooTextModifier());
        Row({ space: standardSpacing }) {
          MooCapsuleButton({
            text: 'A-',
            clickAction: () => {
              this.mySettings.setByIndex(95, Math.max(75, readerFontSize() - 10));
            }
          });
          Text(`${readerFontSize()}%`).attributeModifier(new MooTextModifier());
          MooCapsuleButton({
            text: 'A+',
            clickAction: () => {
              this.mySettings.setByIndex(95, Math.min(175, readerFontSize() + 10));
            }
          });
          MooCapsuleButton({
            text: $r('app.string.Reader_fontSize_reset'),
            clickAction: () => {
              this.mySettings.setByIndex(95, 100);
            }
          });
        };
      };

      // Advanced (per-site lists). The per-site dialogs are reachable without
      // settings too, via the per-tab action menu - this is just the short way in.
      UniContentCard({ title: $r('app.string.Settings_category_experience_advanced'), icon: $r('sys.symbol.fast') }) {
        MooCapsuleButton({
          text: $r('app.string.Settings_category_experience_advanced_adblocker_manage'),
          clickAction: () => {
            requestDialog(this.myUi.myDialog, openDialogRequestType.ADBLOCKER, domainOf(this.myUi.myTabs.currentTab?.url), true);
          }
        });
        MooCapsuleButton({
          text: $r('app.string.Settings_category_experience_advanced_webImages_manage'),
          clickAction: () => {
            requestDialog(this.myUi.myDialog, openDialogRequestType.WEB_IMAGES, domainOf(this.myUi.myTabs.currentTab?.url), true);
          }
        });
        MooCapsuleButton({
          text: $r('app.string.Settings_category_experience_advanced_Js_manage'),
          clickAction: () => {
            requestDialog(this.myUi.myDialog, openDialogRequestType.WEB_JAVASCRIPTS, domainOf(this.myUi.myTabs.currentTab?.url), true);
          }
        });
      };
    };
  }
}

export { SettingsExperience };
