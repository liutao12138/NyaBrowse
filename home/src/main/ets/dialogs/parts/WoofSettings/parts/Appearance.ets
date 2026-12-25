import { MooCapsuleButton } from "../../../../components/common/MooCapsuleButton";
import { MooSwitch } from "../../../../components/common/MooSwitch";
import { MooTextInputV2 } from "../../../../components/common/MooTextInputV2";
import { MooTextModifier } from "../../../../components/common/MooTextModifier";
import { UniContentCard } from "../../../../components/common/UniContentCard";
import { defaultInnerRadius } from "../../../../catstypicalframework/utils/ui";
import { meowFlexOptions, mooTextType, standardSpacing } from "../../../../components/constants";
import { getMySettings, isTabsStyleVertical } from "../../../../components/settings";
import { forceWebDarkMode } from "../../../../hosts/app/tabs/settings";
import { openDialogRequestType } from "../../../../hosts/system/dialogs/classes/meowDialogManager";
import { requestDialog } from "../../../../hosts/system/dialogs/scripts/dialog";
import { meowResources, meowBackgroundPreset } from "../../../../hosts/system/resources/classes/meowResources";
import { getMyResource } from "../../../../hosts/system/resources/scripts/helpers";
import { meowUiHost } from "../../../../hosts/system/windows/classes/meowUiHost";
import { globalMessage, meowAppMessageType } from "../../../../hosts/system/windows/scripts/messaging";
import { meowManagedSettings } from "../../../../hosts/userdata/settings/classes/meowManagedSettings";

/** Side length, in vp, of a backdrop thumbnail. */
const swatchSize: number = 132;

@ComponentV2
struct SettingsAppearance {
  @Local mySettings: meowManagedSettings = getMySettings();
  @Local myResource: meowResources = getMyResource();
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
        MooSwitch({
          text: $r('app.string.Settings_category_appearance_layout_secondRowAutoCollapse'),
          isOn: this.mySettings.settingsData[115].value as boolean,
          onChange: (r) => {
            this.mySettings.setByIndex(115, r);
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
        MooSwitch({
          text: $r('app.string.Settings_category_appearance_colors_nightAutoToggle'),
          isOn: this.mySettings.settingsData[96].value as boolean,
          onChange: (r) => {
            this.mySettings.setByIndex(96, r);
          }
        });
        // Manual dark window: hours, independent of sunrise / sunset.
        MooSwitch({
          text: $r('app.string.Settings_category_appearance_colors_nightManual'),
          isOn: this.mySettings.settingsData[105].value as boolean,
          onChange: (r) => {
            this.mySettings.setByIndex(105, r);
          }
        });
        if (this.mySettings.settingsData[105].value as boolean) {
          Row({ space: standardSpacing }) {
            MooTextInputV2({
              text: `${this.mySettings.settingsData[106].value as number}`,
              onChange: (c) => {
                const n = parseInt(c);
                if (!isNaN(n) && n >= 0 && n <= 23) {
                  this.mySettings.setByIndex(106, n);
                }
              }
            });
            Text('→').attributeModifier(new MooTextModifier());
            MooTextInputV2({
              text: `${this.mySettings.settingsData[107].value as number}`,
              onChange: (c) => {
                const n = parseInt(c);
                if (!isNaN(n) && n >= 0 && n <= 23) {
                  this.mySettings.setByIndex(107, n);
                }
              }
            });
          };
          Text($r('app.string.Settings_category_appearance_colors_nightManualHint')).attributeModifier(new MooTextModifier()).opacity(0.6).width('100%');
        }
      };

      // Backdrop. Thumbnails rather than a list of names: a gradient has to be
      // seen to be chosen, and this used to be reachable only from the developer
      // card, which regular installs never open.
      //
      // `expanded: true` on purpose: this card is the only place to pick the
      // backdrop. Leaving it collapsed (the component default for titled cards)
      // hid the picker behind a title tap, which read as "nothing changed".
      UniContentCard({ title: $r('app.string.Settings_category_appearance_background'), icon: $r('sys.symbol.dot_grid_2x2'), expanded: true }) {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          // None
          this.backgroundSwatch($r('app.string.Background_none'), undefined, this.myResource.presetIndex == -1 && !this.myResource.isCustomBackground, () => {
            this.myResource.useNoBackground();
          });
          // Bundled presets
          Repeat(this.myResource.presets)
            .each((obj: RepeatItem<meowBackgroundPreset>) => {
              this.backgroundSwatch(obj.item.label, obj.item.source,
                !this.myResource.isCustomBackground && this.myResource.presetIndex == obj.index,
                () => {
                  this.myResource.usePreset(obj.index);
                });
            });
        }.width('100%');

        // The user's own file, if there is one.
        Flex(meowFlexOptions) {
          MooCapsuleButton({
            text: $r('app.string.Settings_category_appearance_background_fromFiles'),
            clickAction: () => {
              this.myResource.pickBackgroundImageFromDocuments();
            }
          });
          MooCapsuleButton({
            text: $r('app.string.Settings_category_appearance_background_fromGallery'),
            clickAction: () => {
              this.myResource.pickBackgroundImageFromGallery();
            }
          });
        }
        if (this.myResource.isCustomBackground) {
          Text($r('app.string.Settings_category_appearance_background_customActive'))
            .attributeModifier(new MooTextModifier())
            .fontSize(13)
            .opacity(0.5);
        }
      };
    };
  }

  /**
   * One square in the backdrop picker. `source === undefined` means "no image".
   */
  @Builder
  backgroundSwatch(label: Resource, source: Resource | undefined, isSelected: boolean, onClick: () => void) {
    Column({ space: standardSpacing * 0.4 }) {
      Stack() {
        if (source) {
          Image(source)
            .objectFit(ImageFit.Cover)
            .width(swatchSize)
            .height(swatchSize * 0.62)
            .borderRadius(defaultInnerRadius);
        } else {
          Row() {
            Text($r('app.string.Background_none'))
              .fontSize(11)
              .opacity(0.45);
          }
          .justifyContent(FlexAlign.Center)
          .width(swatchSize)
          .height(swatchSize * 0.62)
          .borderRadius(defaultInnerRadius)
          .backgroundColor($r('app.color.nya_surface'))
          .border({ width: 1, color: $r('sys.color.icon_fourth'), radius: defaultInnerRadius });
        }
        if (isSelected) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(18)
            .fontColor([$r('app.color.nya_brand')])
            .offset({ x: swatchSize * 0.5 - 9, y: swatchSize * 0.31 - 9 });
        }
      }
      Text(label)
        .attributeModifier(new MooTextModifier())
        .fontSize(12)
        .opacity(isSelected ? 0.9 : 0.55)
        .maxLines(1);
    }
    .alignItems(HorizontalAlign.Center)
    .padding(standardSpacing * 0.3)
    .borderRadius(defaultInnerRadius)
    .backgroundColor(isSelected ? $r('app.color.nya_button_active_bg') : Color.Transparent)
    .hoverEffect(HoverEffect.Highlight)
    .onClick(onClick);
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
