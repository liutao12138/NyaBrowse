/**
 * The in-page video player overlay.
 * Opens a Web component that loads the sniffed video URL directly
 * (ArkWeb renders a native player for video/* URLs).
 *
 * ArkWeb's native control bar can seek by clicking anywhere on its progress
 * bar, but a finger drag barely moves it. So this overlay draws its own
 * transport controls (play / pause, -10s, +10s, seek slider) and drives the
 * page's <video> element through the media bridge published by
 * videoMediaBridgeScript (see meowTabInfo.seekPlayerVideo / togglePlayerVideo).
 */

import lazy { webview } from '@kit.ArkWeb';
import { defaultInnerRadius } from '../../../../catstypicalframework/utils/ui';
import { meowTabInfo } from '../../../../hosts/app/tabs/classes/meowTabInfo';
import { videoMediaBridgeScript } from '../../../../hosts/app/tabs/scripts/videoSniffer';
import { MooSymbolButton } from '../../../common/MooSymbolButton';
import { MooTextModifier } from '../../../common/MooTextModifier';
import {
  meowThemeColorType,
  standardSpacing,
  textInputSlimHeight,
  defaultMooSymbolSize
} from '../../../constants';
import { getColor, useEffects } from '../../../settings';

/**
 * Seconds to skip backwards / forwards from the transport buttons.
 */
const playerSkipSeconds = 10;

/**
 * Format seconds as m:ss (falls back to 0:00 for NaN / Infinity).
 */
function playerTimeLabel(seconds: number): string {
  if (!isFinite(seconds) || seconds < 0) seconds = 0;
  const total = Math.floor(seconds);
  const m = Math.floor(total / 60);
  const s = total % 60;
  return `${m}:${s < 10 ? '0' : ''}${s}`;
}

@ComponentV2
struct MeowVideoPlayer {
  @Param @Require pk: meowTabInfo;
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
          .zoomAccess(false)
          .runJavaScriptOnDocumentStart([
            { script: videoMediaBridgeScript(), scriptRules: ['*'] }, // Media bridge for the custom controls
          ])
          .onAppear(() => {
            // Hand the controller over so meowTabInfo can poll / seek this Web.
            this.pk.playerMediaController = this.playerController;
            this.pk.startPlayerMediaPolling();
          })
          .onDisAppear(() => {
            this.pk.playerMediaController = undefined;
            this.pk.stopPlayerMediaPolling();
          });

        // Custom transport controls: the native bar's slider does not follow
        // a drag, so seek / play / pause are driven from here instead.
        Row({ space: standardSpacing * 0.5 }) {
          MooSymbolButton({
            icon: this.pk.playerPaused
              ? $r('sys.symbol.play_round_triangle_fill')
              : $r('sys.symbol.pause_round_triangle_fill'),
            clickAction: () => {
              this.pk.togglePlayerVideo();
            }
          });

          MooSymbolButton({
            icon: $r('sys.symbol.gobackward_10'),
            clickAction: () => {
              this.pk.seekPlayerVideo(Math.max(0, this.pk.playerTime - playerSkipSeconds));
            }
          });

          Text(`${playerTimeLabel(this.pk.playerTime)} / ${playerTimeLabel(this.pk.playerDuration)}`)
            .attributeModifier(new MooTextModifier())
            .fontSize(12)
            .opacity(0.7)
            .padding({ left: standardSpacing * 0.5, right: standardSpacing * 0.5 });

          MooSymbolButton({
            icon: $r('sys.symbol.goforward_10'),
            clickAction: () => {
              const dur = this.pk.playerDuration;
              const limit = dur > 0 ? dur : Number.MAX_VALUE;
              this.pk.seekPlayerVideo(Math.min(limit, this.pk.playerTime + playerSkipSeconds));
            }
          });

          Slider({
            value: this.pk.playerTime,
            min: 0,
            max: this.pk.playerDuration > 0 ? this.pk.playerDuration : 1,
            step: 0.1,
            style: SliderStyle.OutSet
          })
            .layoutWeight(1)
            .trackColor(useEffects() ? $r('app.color.blur_background_contrast') : getColor(meowThemeColorType.SECONDARY))
            .selectedColor(useEffects() ? $r('app.color.effects_emphasize') : getColor(meowThemeColorType.FONT))
            .blockColor(useEffects() ? getColor(meowThemeColorType.FONT) : getColor(meowThemeColorType.PRIMARY))
            .onChange((value: number, mode: SliderChangeMode) => {
              if (mode === SliderChangeMode.Begin) {
                this.pk.playerSeeking = true;
                this.pk.playerTime = value;
              } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.pk.playerSeeking = false;
                this.pk.seekPlayerVideo(value);
              } else {
                // Moving: preview the target position only.
                this.pk.playerTime = value;
              }
            });
        }
        .width('100%')
        .height(defaultMooSymbolSize + standardSpacing)
        .padding({ left: standardSpacing * 0.5, right: standardSpacing * 0.5 });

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
      .margin(this.pk.myUi.myLayout.wideMode ? standardSpacing * 4 : standardSpacing * 2)
      .width('100%')
      .height('100%');
    }
    .width('100%')
    .height('100%');
  }
}

export { MeowVideoPlayer };