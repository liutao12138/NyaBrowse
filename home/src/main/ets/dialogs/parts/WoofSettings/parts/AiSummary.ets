import { MooTextInputV2 } from '../../../../components/common/MooTextInputV2';
import { MooTextModifier } from '../../../../components/common/MooTextModifier';
import { UniContentCard } from '../../../../components/common/UniContentCard';
import { mooTextType, standardSpacing } from '../../../../components/constants';
import { getMySettings } from '../../../../components/settings';
import { meowUiHost } from '../../../../hosts/system/windows/classes/meowUiHost';
import { meowManagedSettings } from '../../../../hosts/userdata/settings/classes/meowManagedSettings';

@ComponentV2
struct SettingsAiSummary {
  // Hosts
  @Param @Require myUi: meowUiHost;
  @Local mySettings: meowManagedSettings = getMySettings();

  build() {
    Column({ space: standardSpacing }) {
      Text($r('app.string.Settings_category_ai'))
        .attributeModifier(new MooTextModifier(mooTextType.TITLE))
        .width('100%')
        .opacity(0.8)
        .padding({ left: standardSpacing / 2 });

      UniContentCard({ title: $r('app.string.Settings_category_ai_summary'), icon: $r('sys.symbol.wand_and_stars') }) {
        Text($r('app.string.Settings_category_ai_endpoint'))
          .attributeModifier(new MooTextModifier());
        MooTextInputV2({
          text: this.mySettings.settingsData[99].value as string,
          placeholder: 'https://api.openai.com/v1',
          onChange: (c) => {
            this.mySettings.setByIndex(99, c);
          }
        });

        Text($r('app.string.Settings_category_ai_model'))
          .attributeModifier(new MooTextModifier());
        MooTextInputV2({
          text: this.mySettings.settingsData[100].value as string,
          placeholder: 'gpt-4o-mini',
          onChange: (c) => {
            this.mySettings.setByIndex(100, c);
          }
        });

        Text($r('app.string.Settings_category_ai_apiKey'))
          .attributeModifier(new MooTextModifier());
        MooTextInputV2({
          text: this.mySettings.settingsData[101].value as string,
          placeholder: $r('app.string.Settings_category_ai_apiKey_placeholder'),
          onChange: (c) => {
            this.mySettings.setByIndex(101, c);
          }
        });

        Text($r('app.string.Settings_category_ai_hint'))
          .attributeModifier(new MooTextModifier())
          .fontSize(12)
          .opacity(0.5)
          .width('100%');
      };
    };
  }
}

export { SettingsAiSummary };