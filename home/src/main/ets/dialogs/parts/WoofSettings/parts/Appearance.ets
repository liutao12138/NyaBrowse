import { MooCapsuleButton } from "../../../../components/common/MooCapsuleButton";
import { MooSwitch } from "../../../../components/common/MooSwitch";
import { MooTextModifier } from "../../../../components/common/MooTextModifier";
import { UniContentCard } from "../../../../components/common/UniContentCard";
import { mooTextType, standardSpacing } from "../../../../components/constants";
import { getMySettings, isTabsStyleVertical } from "../../../../components/settings";
import { forceWebDarkMode } from "../../../../hosts/app/tabs/settings";
import { openDialogRequestType } from "../../../../hosts/system/dialogs/classes/meowDialogManager";
import { requestDialog } from "../../../../hosts/system/dialogs/scripts/dialog";
import { meowUiHost } from "../../../../hosts/system/windows/classes/meowUiHost";
import { globalMessage, meowAppMessageType } from "../../../../hosts/system/windows/scripts/messaging";
import { meowManagedSettings } from "../../../../hosts/userdata/settings/classes/meowManagedSettings";

@ComponentV2
struct SettingsAppearance {
  @Local mySettings: meowManagedSettings = getMySettings();
  @Param @Require myUi: meowUiHost;

  build() {
    Column({ space: standardSpacing }) {
      Text($r('app.string.Settings_category_appearance'))
        .attributeModifier(new MooTextModifier(mooTextType.TITLE))
        .width('100%')
        .opacity(0.8)
        .padding({ left: standardSpacing / 2 });

      // Avoid and navigation indicator
      UniContentCard() {
        MooSwitch({
          text: $r('app.string.Settings_category_appearance_bottomAvoid'),
          isOn: this.mySettings.settingsData[5].value as boolean,
          onChange: (r) => {
            this.mySettings.setByIndex(5, r);
          }
        });
        MooSwitch({
          text: $r('app.string.Settings_category_appearance_navigationIndicator'),
          isOn: this.mySettings.settingsData[6].value as boolean,
          onChange: (r) => {
            globalMessage(meowAppMessageType.SETTINGS_NAV_INDICATOR_UPDATE);
            this.mySettings.setByIndex(6, r);
          }
        });
      };

      // Side area
      UniContentCard({ title: $r('app.string.Settings_category_appearance_layout'), icon: $r('sys.symbol.rectangle_4_group_1') }) {
        // Side-area contents are edited by long-pressing a sidebar button itself
        // (SlotEditButton), so there is no editor entry down here anymore.
        MooSwitch({
          text: $r('app.string.Settings_category_appearance_layout_shrinkSideAreaButton'),
          isOn: this.mySettings.settingsData[15].value as boolean,
          onChange: (r) => {
            this.mySettings.setByIndex(15, r);
          }
        });
        MooSwitch({
          text: $r('app.string.Settings_category_appearance_layout_shrinkSideAreaAuto'),
          isOn: this.mySettings.settingsData[14].value as boolean,
          onChange: (r) => {
            this.mySettings.setByIndex(14, r);
          }
        });
        MooSwitch({
          text: $r('app.string.Settings_category_appearance_layout_shrinkSideAreaNoPush'),
          isOn: this.mySettings.settingsData[84].value as boolean,
          onChange: (r) => {
            this.mySettings.setByIndex(84, r);
          }
        });
      };

      // Web appearance
      UniContentCard({ icon: $r('sys.symbol.paintpalette') }) {
        MooSwitch({
          text: $r('app.string.Settings_category_appearance_colors_forceDarkMode'),
          isOn: forceWebDarkMode(),
          onChange: (r) => {
            this.mySettings.setByIndex(60, r);
          }
        });
        MooCapsuleButton({
          text: $r('app.string.Settings_category_appearance_colors_forceDarkMode_manage'),
          clickAction: () => {
            requestDialog(this.myUi.myDialog, openDialogRequestType.DARK, undefined, true);
          }
        });
      };
    };
  }

  /**
   * Kept because the side-area switches above interact with vertical tabs:
   * showing both a vertical tab bar and the sidebar is a layout clash.
   */
  @Monitor('myUi.showSidebar')
  avoidSidebarAndVerticalTabsClash() {
    if (!this.myUi.myLayout.wideMode && this.myUi.showSidebar && this.myUi.showTabs && isTabsStyleVertical(this.myUi)) {
      this.myUi.showSidebar = false;
    }
  }
}

export { SettingsAppearance };
