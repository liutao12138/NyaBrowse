/**
 * The in-page video player overlay.
 * Opens a Web component that loads the sniffed video URL directly
 * (ArkWeb renders a native player for video/* URLs).
 */

import lazy { webview } from '@kit.ArkWeb';
import { defaultInnerRadius } from '../../../../catstypicalframework/utils/ui';
import { meowUiHost } from '../../../../hosts/system/windows/classes/meowUiHost';
import { MooSymbolButton } from '../../../common/MooSymbolButton';
import { MooTextModifier } from '../../../common/MooTextModifier';
import { meowThemeColorType, standardSpacing, textInputSlimHeight } from '../../../constants';
import { getColor, useEffects } from '../../../settings';

@ComponentV2
struct MeowVideoPlayer {
  @Param @Require myUi: meowUiHost;
  @Param @Require videoUrl: string;
  @Param @Require videoTitle: string;
  // Local
  @Local playerController: webview.WebviewController = new webview.WebviewController();
  // Events
  @Event onClose: () => void;

  build() {
    Stack() {
      // Dimmed backdrop
      Column()
        .backgroundColor(Color.Black)
        .opacity(0.75)
        .width('100%')
        .height('100%');

      Column({ space: standardSpacing }) {
        // The video web
        Web({ src: this.videoUrl, controller: this.playerController })
          .layoutWeight(1)
          .width('100%')
          .mediaPlayGestureAccess(false)
          .backgroundColor(Color.Black)
          .domStorageAccess(true)
          .fileAccess(true)
          .mixedMode(MixedMode.All)
          .zoomAccess(false);

        // Info & control bar
        Row({ space: standardSpacing }) {
          Column({ space: standardSpacing * 0.25 }) {
            Text(this.videoTitle)
              .attributeModifier(new MooTextModifier())
              .maxLines(1)
              .wordBreak(WordBreak.BREAK_ALL)
              .fontWeight(FontWeight.Medium);
            Text(this.videoUrl)
              .attributeModifier(new MooTextModifier())
              .fontSize(12)
              .maxLines(1)
              .wordBreak(WordBreak.BREAK_ALL)
              .opacity(0.6);
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1);

          MooSymbolButton({
            icon: $r('sys.symbol.xmark'),
            clickAction: () => {
              this.onClose();
            }
          });
        }
        .width('100%')
        .height(textInputSlimHeight)
        .useEffect(useEffects(), EffectType.WINDOW_EFFECT)
        .backgroundColor(getColor(meowThemeColorType.PRIMARY))
        .borderRadius(defaultInnerRadius)
        .padding({ left: standardSpacing, right: standardSpacing });
      }
      .margin(this.myUi.myLayout.wideMode ? standardSpacing * 4 : standardSpacing * 2)
      .width('100%')
      .height('100%');
    }
    .width('100%')
    .height('100%');
  }
}

export { MeowVideoPlayer };