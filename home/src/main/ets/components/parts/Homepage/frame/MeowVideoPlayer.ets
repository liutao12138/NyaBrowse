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
import { image } from '@kit.ImageKit';
import lazy { arrayBuffer_2_pixelMap } from '../../../../catstypicalframework/utils/storage';
import lazy { meow, meowLevel } from '../../../../catstypicalframework/utils/catsLogger';
import { defaultInnerRadius } from '../../../../catstypicalframework/utils/ui';
import { meowTabInfo } from '../../../../hosts/app/tabs/classes/meowTabInfo';
import { videoMediaBridgeScript } from '../../../../hosts/app/tabs/scripts/videoSniffer';
import {
  playerSeekTargetForOffset,
  playerSeekApplyInertia,
  playerVerticalValueForOffset,
  playerVerticalSensitivity,
  playerTimeLabel
} from '../../../../hosts/app/tabs/scripts/playerSeek';
import { MooSymbolButton } from '../../../common/MooSymbolButton';
import { MooTextModifier } from '../../../common/MooTextModifier';
import {
  meowThemeColorType,
  standardSpacing,
  defaultMooSymbolSize
} from '../../../constants';
import { getColor, useEffects } from '../../../settings';

/**
 * How long the transport controls stay visible after the last interaction
 * (tap / gesture / control use). Past this, the controls fade out so the
 * video runs full-bleed; any tap brings them back.
 */
const playerControlsIdleMs = 3000;

/**
 * Seconds to skip backwards / forwards from the transport buttons.
 */
const playerSkipSeconds = 10;

/**
 * Playback-rate ladder cycled by the transport bar's speed button. 1 = normal.
 */
const playerRateSteps: number[] = [0.5, 0.75, 1, 1.25, 1.5, 2, 3];

/**
 * Format a playback rate as a compact label (1 -> "1x", 1.25 -> "1.25x").
 */
function playerRateLabel(rate: number): string {
  return `${Number(rate.toFixed(2))}x`;
}

// Vertical gesture sensitivity / mapping lives in playerSeek.ets
// (playerVerticalValueForOffset / playerVerticalSensitivity). The value is
// always derived from the value captured at gesture start, so repeated
// onActionUpdate events do not compound the cumulative offset.

/**
 * Pure-ArkTS base64 decode (cross-check for util.Base64Helper, which on the
 * emulator returns corrupted bytes for some inputs). Returns the decoded bytes.
 */
function meowBase64Decode(b64: string): ArrayBuffer {
  const table = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const clean = b64.replace(/[^A-Za-z0-9+/]/g, '');
  const out = new Uint8Array(Math.floor(clean.length * 3 / 4));
  let o = 0;
  for (let i = 0; i < clean.length; i += 4) {
    const c0 = table.indexOf(clean[i]);
    const c1 = table.indexOf(clean[i + 1]);
    const c2 = table.indexOf(clean[i + 2]);
    const c3 = table.indexOf(clean[i + 3]);
    out[o++] = (c0 << 2) | (c1 >> 4);
    if (c2 >= 0) out[o++] = ((c1 & 15) << 4) | (c2 >> 2);
    if (c3 >= 0) out[o++] = ((c2 & 3) << 6) | c3;
  }
  return out.buffer.slice(0, o);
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
  @Event onSniffList: () => void;

  // Controls auto-hide: true while the transport bar / title row are shown.
  @Local controlsVisible: boolean = true;
  // Timer that hides the controls after playerControlsIdleMs of no activity.
  private controlsIdleTimer: number = -1;

  aboutToDisappear(): void {
    clearTimeout(this.controlsIdleTimer);
  }

  /**
   * Show the controls and restart the idle timer, so they hide again after
   * playerControlsIdleMs of no interaction.
   */
  private pokeControls(): void {
    this.controlsVisible = true;
    clearTimeout(this.controlsIdleTimer);
    this.controlsIdleTimer = setTimeout(() => {
      this.controlsVisible = false;
    }, playerControlsIdleMs);
  }

  /**
   * Tap on the video toggles the controls; when showing, restart the idle
   * timer, when hiding, cancel it.
   */
  private toggleControls(): void {
    this.controlsVisible = !this.controlsVisible;
    clearTimeout(this.controlsIdleTimer);
    if (this.controlsVisible) {
      this.controlsIdleTimer = setTimeout(() => {
        this.controlsVisible = false;
      }, playerControlsIdleMs);
    }
  }

  /**
   * Height of the gesture layer (the video area), used to normalise pan
   * offsets into a 0..1 drag fraction. Falls back to a rough vp estimate.
   */
  private gestureAreaHeight(): number {
    return this.gestureAreaHeightVp > 0 ? this.gestureAreaHeightVp : 400;
  }

  @Local gestureAreaHeightVp: number = 0;

  /**
   * True when the active pan is dominated by horizontal movement, i.e. the
   * user is seeking rather than adjusting volume / brightness.
   */
  private isHorizontalSeek(e: GestureEvent): boolean {
    return Math.abs(e.offsetX) > Math.abs(e.offsetY);
  }

  /**
   * Map a horizontal pan to a seek target. Dragging right advances, dragging
   * left rewinds; the offset is scaled so a full-width drag sweeps the whole
   * duration. The HUD shows the target time; the actual seek lands on release.
   */
  private applyHorizontalSeek(e: GestureEvent): void {
    const dur = this.pk.playerDuration > 0 ? this.pk.playerDuration : 1;
    const target = playerSeekTargetForOffset(e.offsetX, this.gestureAreaWidth(),
      this.pk.playerSeekStart, dur);
    this.pk.playerGesture = 'seek';
    this.pk.playerSeekTarget = target;
    this.pk.playerGestureValue = dur > 0 ? target / dur : 0;
    // Sample the release velocity for the inertia jump on finishGesture.
    this.seekReleaseVelocity = e.velocityX;
  }

  private gestureAreaWidth(): number {
    return this.gestureAreaWidthVp > 0 ? this.gestureAreaWidthVp : 800;
  }

  @Local gestureAreaWidthVp: number = 0;

  // Horizontal release velocity (vp/s) of the active seek gesture, sampled on
  // the last onActionUpdate. Used to add an inertia jump on release.
  private seekReleaseVelocity: number = 0;

  // Volume / brightness captured when the vertical gesture started. Every
  // onActionUpdate derives the new value from this (not from the previous
  // update), so the cumulative offset is applied exactly once.
  private gestureStartVolume: number = 0;
  private gestureStartBrightness: number = 0;
  // Last value actually pushed to the bridge, so a 60Hz pan does not fire a
  // runJavaScript / window-brightness call per pixel of movement.
  private lastSentVolume: number = -1;
  private lastSentBrightness: number = -1;

  /**
   * Apply a vertical-drag target for volume: update the HUD every time, but
   * only push to the <video> bridge when the value moved by at least 1%.
   */
  private applyVolumeGesture(offsetY: number): void {
    const target = playerVerticalValueForOffset(offsetY, this.gestureAreaHeight(),
      this.gestureStartVolume, playerVerticalSensitivity);
    this.pk.playerGestureValue = target;
    if (Math.abs(target - this.lastSentVolume) >= 0.01) {
      this.lastSentVolume = target;
      this.pk.setPlayerVolume(target);
    }
  }

  /**
   * Apply a vertical-drag target for brightness: HUD every time, window
   * brightness only when the value moved by at least 1%.
   */
  private applyBrightnessGesture(offsetY: number): void {
    const target = playerVerticalValueForOffset(offsetY, this.gestureAreaHeight(),
      this.gestureStartBrightness, playerVerticalSensitivity);
    this.pk.playerGestureValue = target;
    if (Math.abs(target - this.lastSentBrightness) >= 0.01) {
      this.lastSentBrightness = target;
      this.pk.setPlayerBrightness(target);
    }
  }

  // Long-press preview frame (PixelMap) shown above the progress bar, and the
  // playback time it corresponds to. Undefined = no preview.
  @Local previewPixel: image.PixelMap | undefined = undefined;
  @Local previewTime: number = 0;
  // Timer that fires when the finger has held on the slider for 600ms.
  private previewTimer: number = -1;
  // Latest slider value while dragging; the preview follows it so the frame
  // tracks the finger instead of staying at the long-press point.
  private previewTarget: number = 0;
  // How long to wait after the last drag update before grabbing a frame.
  // Debounces the seek so a moving finger does not spam the bridge.
  private previewDebounceMs: number = 200;

  /**
   * End the active gesture. For a horizontal seek, commit the target; for
   * volume / brightness just keep the HUD visible briefly after release.
   */
  private finishGesture(zone: string): void {
    if (this.pk.playerGesture === 'seek') {
      const dur = this.pk.playerDuration > 0 ? this.pk.playerDuration : 1;
      // Fast flick: add an inertia jump proportional to the release velocity.
      const target = playerSeekApplyInertia(this.pk.playerSeekTarget,
        this.seekReleaseVelocity, dur);
      this.pk.seekPlayerVideo(target);
      this.seekReleaseVelocity = 0;
    }
    setTimeout(() => {
      if (this.pk.playerGesture === zone || this.pk.playerGesture === 'seek') {
        this.pk.playerGesture = '';
      }
    }, 1500);
    this.pokeControls();
  }

  /**
   * Decode a base64 PNG body (from the media bridge) into a PixelMap and show
   * it as the long-press preview frame. ArkUI Image() renders a PixelMap but
   * not a runtime dataURL string, so the bridge hands over raw bytes.
   */
  private setPreviewPixel(b64: string): void {
    if (!b64 || b64.length < 100) return;
    // util.Base64Helper corrupts bytes on some builds, so decode in pure ArkTS.
    const buf = meowBase64Decode(b64);
    arrayBuffer_2_pixelMap(buf).then((pm: image.PixelMap | undefined) => {
      if (pm) this.previewPixel = pm;
    }).catch((e: Error) => {
      meow(`preview pixel failed: ${e?.message || e}`, 'meowPlayer', meowLevel.WARN);
    });
  }

  /**
   * Grab the preview frame for `seconds` and, once the bridge returns it,
   * show it with the time it belongs to. While the finger keeps moving the
   * preview follows via refreshPreview; while held still the label stays on
   * the captured time.
   */
  private grabPreviewFrame(seconds: number): void {
    this.previewTime = seconds;
    this.pk.grabPlayerFrame(seconds, (b64: string) => {
      this.setPreviewPixel(b64);
    });
  }

  /**
   * Follow the drag: after a short pause, grab the frame at the latest
   * slider value so the preview tracks the finger instead of freezing at
   * the long-press point.
   */
  private refreshPreview(seconds: number): void {
    this.previewTarget = seconds;
    clearTimeout(this.previewTimer);
    this.previewTimer = setTimeout(() => {
      this.grabPreviewFrame(this.previewTarget);
    }, this.previewDebounceMs);
  }

  build() {
    // Full-bleed immersive player: the video Web fills the whole surface
    // (no margin, no info bar eating the bottom). The transport controls
    // and the title / close row float on top and auto-hide after idle.
    Stack() {
      Web({ src: this.videoUrl, controller: this.playerController })
        .width('100%')
        .height('100%')
        .mediaPlayGestureAccess(false)
        .backgroundColor(Color.Black)
        .domStorageAccess(true)
        .fileAccess(true)
        .mixedMode(MixedMode.All)
        .zoomAccess(false)
        .hitTestBehavior(HitTestMode.None)
        .runJavaScriptOnDocumentStart([
          { script: videoMediaBridgeScript(), scriptRules: ['*'] }, // Media bridge for the custom controls
        ])
        .onAppear(() => {
          // Hand the controller over so meowTabInfo can poll / seek this Web.
          this.pk.playerMediaController = this.playerController;
          this.pk.startPlayerMediaPolling();
          this.pokeControls();
        })
        .onDisAppear(() => {
          this.pk.playerMediaController = undefined;
          this.pk.stopPlayerMediaPolling();
        });

      // Gesture layer: horizontal drag seeks; vertical drag on the left
      // half adjusts brightness, on the right half adjusts volume.
      // (The layer sits above the video; it also eats taps to toggle the
      // controls, via the onClick handlers on each half below.)
      Row() {
        // Left half — brightness zone
        Column()
          .layoutWeight(1)
          .height('100%')
          .backgroundColor(Color.Transparent)
          .onClick(() => {
            this.toggleControls();
          })
          .gesture(
            PanGesture()
              .onActionStart(() => {
                this.pk.playerSeekStart = this.pk.playerTime;
                this.pk.playerGesture = 'brightness';
                this.gestureStartBrightness = this.pk.playerBrightness;
                this.lastSentBrightness = this.gestureStartBrightness;
                this.pk.playerGestureValue = this.pk.playerBrightness;
              })
              .onActionUpdate((e: GestureEvent) => {
                if (this.isHorizontalSeek(e)) {
                  this.applyHorizontalSeek(e);
                } else {
                  this.applyBrightnessGesture(e.offsetY);
                }
              })
              .onActionEnd(() => {
                this.finishGesture('brightness');
              })
          );
        // Right half — volume zone
        Column()
          .layoutWeight(1)
          .height('100%')
          .backgroundColor(Color.Transparent)
          .onClick(() => {
            this.toggleControls();
          })
          .gesture(
            PanGesture()
              .onActionStart(() => {
                this.pk.playerSeekStart = this.pk.playerTime;
                this.pk.playerGesture = 'volume';
                this.gestureStartVolume = this.pk.playerVolume;
                this.lastSentVolume = this.gestureStartVolume;
                this.pk.playerGestureValue = this.pk.playerVolume;
              })
              .onActionUpdate((e: GestureEvent) => {
                if (this.isHorizontalSeek(e)) {
                  this.applyHorizontalSeek(e);
                } else {
                  this.applyVolumeGesture(e.offsetY);
                }
              })
              .onActionEnd(() => {
                this.finishGesture('volume');
              })
          );
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_o, n) => {
        this.gestureAreaHeightVp = n.height as number;
        this.gestureAreaWidthVp = n.width as number;
      });

      // HUD pill: shown while a gesture is active. Kept large and bold so
      // the target time stays readable mid-drag.
      if (this.pk.playerGesture) {
        Row({ space: standardSpacing * 0.5 }) {
          Text(this.pk.playerGesture === 'volume' ? '🔊'
            : this.pk.playerGesture === 'seek' ? '⏩' : '☀')
            .fontSize(28);
          Text(this.pk.playerGesture === 'seek'
            ? `${playerTimeLabel(this.pk.playerSeekTarget)} / ${playerTimeLabel(this.pk.playerDuration)}`
            : `${Math.round(this.pk.playerGestureValue * 100)}%`)
            .attributeModifier(new MooTextModifier())
            .fontSize(20)
            .fontWeight(FontWeight.Bold);
        }
        .padding({ left: standardSpacing, right: standardSpacing, top: standardSpacing * 0.75, bottom: standardSpacing * 0.75 })
        .backgroundColor(Color.Black)
        .opacity(0.85)
        .borderRadius(defaultInnerRadius)
        .position({ x: '50%', y: '45%' })
        .markAnchor({ x: '50%', y: '50%' })
        .alignItems(VerticalAlign.Center);
      }

      // Floating top bar: title + video-list + close, auto-hiding with the
      // controls. Kept translucent so it never hides the video badly.
      if (this.controlsVisible) {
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

          if (this.pk.sniffedVideos.length > 0) {
            MooSymbolButton({
              icon: $r('sys.symbol.video'),
              clickAction: () => {
                this.pokeControls();
                this.onSniffList();
              }
            });
          }
          MooSymbolButton({
            icon: $r('sys.symbol.xmark'),
            clickAction: () => {
              this.onClose();
            }
          });
        }
        .width('100%')
        .padding({ left: standardSpacing, right: standardSpacing, top: standardSpacing, bottom: standardSpacing })
        .backgroundColor(Color.Black)
        .opacity(0.7)
        .position({ x: 0, y: 0 })
        .markAnchor({ x: 0, y: 0 });
      }

      // Floating transport controls: the native bar's slider does not follow
      // a drag, so seek / play / pause are driven from here instead.
      if (this.controlsVisible) {
        Stack({ alignContent: Alignment.Top }) {
        Row({ space: standardSpacing * 0.5 }) {
          MooSymbolButton({
            icon: this.pk.playerPaused
              ? $r('sys.symbol.play_round_triangle_fill')
              : $r('sys.symbol.pause_round_triangle_fill'),
            clickAction: () => {
              this.pk.togglePlayerVideo();
              this.pokeControls();
            }
          });

          MooSymbolButton({
            icon: $r('sys.symbol.gobackward_10'),
            clickAction: () => {
              this.pk.seekPlayerVideo(Math.max(0, this.pk.playerTime - playerSkipSeconds));
              this.pokeControls();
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
              this.pokeControls();
            }
          });

          // Speed button: cycles the playback-rate ladder, mirroring into the
          // <video> element through the media bridge. The label doubles as the
          // current-rate readout.
          MooSymbolButton({
            icon: $r('sys.symbol.video_speed'),
            clickAction: () => {
              // Exact hit advances one step; an off-ladder rate (a site that
              // set its own playbackRate) lands on the nearest step instead of
              // snapping back to 1x.
              const cur = playerRateSteps.indexOf(this.pk.playerRate);
              let idx: number;
              if (cur >= 0) {
                idx = cur;
              } else {
                idx = 0;
                for (let i = 1; i < playerRateSteps.length; i++) {
                  if (Math.abs(playerRateSteps[i] - this.pk.playerRate) <
                    Math.abs(playerRateSteps[idx] - this.pk.playerRate)) idx = i;
                }
              }
              this.pk.setPlayerRate(playerRateSteps[(idx + 1) % playerRateSteps.length]);
              this.pokeControls();
            }
          });

          Text(playerRateLabel(this.pk.playerRate))
            .attributeModifier(new MooTextModifier())
            .fontSize(12)
            .opacity(this.pk.playerRate === 1 ? 0.45 : 0.9)
            .padding({ left: standardSpacing * 0.25, right: standardSpacing * 0.25 });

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
                this.previewTarget = value;
                // Long-press detection: if the finger stays put for 600ms,
                // treat it as a long-press and show a preview frame. Once the
                // preview is live, further drags keep it following.
                clearTimeout(this.previewTimer);
                this.previewTimer = setTimeout(() => {
                  this.grabPreviewFrame(this.previewTarget);
                }, 600);
              } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                this.pk.playerSeeking = false;
                this.pk.seekPlayerVideo(value);
                clearTimeout(this.previewTimer);
                this.previewPixel = undefined;
              } else {
                // Moving: follow the finger — keep the preview frame and its
                // label tracking the drag target once the preview is live.
                this.pk.playerTime = value;
                if (this.previewPixel) this.refreshPreview(value);
              }
            });
        }
        .width('100%')
        .height(defaultMooSymbolSize + standardSpacing)
        .padding({ left: standardSpacing * 0.5, right: standardSpacing * 0.5 });

        // Long-press preview frame, floated above the progress bar. Kept
        // large so the frame and its target time are easy to read mid-drag.
        if (this.previewPixel) {
          Column({ space: standardSpacing * 0.25 }) {
            Image(this.previewPixel)
              .width(320)
              .height(180)
              .objectFit(ImageFit.Cover)
              .borderRadius(defaultInnerRadius * 0.5);
            Text(`${playerTimeLabel(this.previewTime)} / ${playerTimeLabel(this.pk.playerDuration)}`)
              .attributeModifier(new MooTextModifier())
              .fontSize(18)
              .fontWeight(FontWeight.Bold);
          }
          .padding(standardSpacing * 0.75)
          .backgroundColor(Color.Black)
          .opacity(0.9)
          .borderRadius(defaultInnerRadius)
          .margin({ bottom: defaultMooSymbolSize + standardSpacing });
        }
        }
        .width('100%')
        .padding({ left: standardSpacing * 0.5, right: standardSpacing * 0.5, bottom: standardSpacing })
        .backgroundColor(Color.Black)
        .opacity(0.7)
        .position({ x: 0, y: '100%' })
        .markAnchor({ x: 0, y: '100%' });
      }
    }
    .width('100%')
    .height('100%');
  }
}

export { MeowVideoPlayer };
