import { MooCapsuleButton } from '../../../../components/common/MooCapsuleButton';
import { MooSwitch } from '../../../../components/common/MooSwitch';
import { MooTextModifier } from '../../../../components/common/MooTextModifier';
import { UniContentCard } from '../../../../components/common/UniContentCard';
import { mooTextType, standardSpacing } from '../../../../components/constants';
import { getMySettings } from '../../../../components/settings';
import { openDialogRequestType } from '../../../../hosts/system/dialogs/classes/meowDialogManager';
import { requestDialog } from '../../../../hosts/system/dialogs/scripts/dialog';
import { meowUiHost } from '../../../../hosts/system/windows/classes/meowUiHost';
import { meowManagedSettings } from '../../../../hosts/userdata/settings/classes/meowManagedSettings';

@ComponentV2
struct SettingsAccessibility {
  @Local mySettings: meowManagedSettings = getMySettings();
  @Param @Require myUi: meowUiHost;

  build() {
    Column({ space: standardSpacing }) {
      Text($r('app.string.Settings_category_accessibility'))
        .attributeModifier(new MooTextModifier(mooTextType.TITLE))
        .width('100%')
        .opacity(0.8)
        .padding({ left: standardSpacing / 2 });

      // Back
      UniContentCard() {
        MooSwitch({
          text: $r('app.string.Settings_category_accessibility_webBack'),
          isOn: this.mySettings.settingsData[10].value as boolean,
          onChange: (r) => {
            this.mySettings.setByIndex(10, r);
          }
        });
        MooSwitch({
          text: $r('app.string.Settings_category_accessibility_webKeys'),
          isOn: this.mySettings.settingsData[11].value as boolean,
          onChange: (r) => {
            this.mySettings.setByIndex(11, r);
          }
        });
      };

      UniContentCard({ title: $r('app.string.Settings_category_accessibility_keyShortcuts'), icon: $r('sys.symbol.keyboard') }) {
        MooCapsuleButton({
          text: $r('app.string.Settings_category_accessibility_keyShortcuts_manage'),
          clickAction: () => {
            requestDialog(this.myUi.myDialog, openDialogRequestType.KEY_SHORTCUTS, undefined, true);
          }
        });
      };
    };
  }
}
export { SettingsAccessibility };
