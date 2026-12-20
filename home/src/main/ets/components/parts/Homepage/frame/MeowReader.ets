/**
 * The reader mode overlay.
 *
 * Renders the article extracted by readerMode.ets (see meowTabInfo.openReader)
 * in its own Web component: clean typography, no nav / ads / comments, and —
 * when the article spans several pages — pre-fetched and concatenated, with
 * page navigation in the bar.
 *
 * Layout mirrors MeowVideoPlayer: dimmed backdrop + a content column with an
 * info / control bar at the bottom. Dark mode follows the system theme
 * (WebDarkMode.Auto + forceDark), same as the main web.
 */

import lazy { webview } from '@kit.ArkWeb';
import { defaultInnerRadius } from '../../../../catstypicalframework/utils/ui';
import lazy { meow, meowLevel } from '../../../../catstypicalframework/utils/catsLogger';
import { meowTabInfo } from '../../../../hosts/app/tabs/classes/meowTabInfo';
import { readerBodyMaxWidth, readerCssOverride, readerPageHtml } from '../../../../hosts/app/tabs/scripts/readerMode';
import { readerFontSize } from '../../../../hosts/app/tabs/settings';
import { getMySettings, getColor, useEffects } from '../../../settings';
import { MooSymbolButton } from '../../../common/MooSymbolButton';
import { MooTextModifier } from '../../../common/MooTextModifier';
import {
  meowThemeColorType,
  defaultMooSymbolSize,
  standardSpacing
} from '../../../constants';

@ComponentV2
struct MeowReader {
  @Param @Require pk: meowTabInfo;
  // Local
  @Local readerWeb: webview.WebviewController = new webview.WebviewController();
  @Local readerReady: boolean = false;
  // Mirror pk.readerIndex locally so we can force re-render on change
  @Local readerIndex: number = 0;
  // Internal state (for reactivity tracking)
  @Local lastPage: number = -1;
  // Reader typography: font size in percent + wide reading measure.
  @Local fontPercent: number = 100;
  @Local wideMode: boolean = false;
  // Events
  @Event onClose: () => void;
  @Event onPageChanged: () => void = () => {}; // Called after pagination changes

  aboutToAppear() {
    this.fontPercent = readerFontSize();
    this.wideMode = false;
    this.readerIndex = this.pk.readerIndex;
  }

  build() {
    Stack() {
      // Dimmed backdrop
      Column()
        .backgroundColor(Color.Black)
        .opacity(0.75)
        .width('100%')
        .height('100%');

      // The article card.
      Column({ space: 0 }) {
        // The article web
        Web({ src: '', controller: this.readerWeb })
          .layoutWeight(1)
          .width('100%')
          .darkMode(WebDarkMode.Auto)
          .mixedMode(MixedMode.All)
          .fileAccess(true)
          .zoomControlAccess(false)
          .onControllerAttached(() => {
            // Load a minimal shell; content is injected via runJavaScript.
            this.readerWeb.loadData('<html><head><meta charset="utf-8"/></head><body></body></html>', 'text/html', 'utf-8');
          })
        .onPageEnd(() => {
          this.readerReady = true;
          this.readerIndex = this.pk.readerIndex; // sync local mirror
          this.lastPage = -1;
          this.loadArticle();
        })
        // The shell's own background: before the first injection lands the Web
        // is blank, and a blank ArkWeb surface lets the page behind show
        // through, so the overlay looked empty.
        .backgroundColor(getColor(meowThemeColorType.PRIMARY));

        // Info & control bar
        Row({ space: standardSpacing }) {
          Column({ space: standardSpacing * 0.25 }) {
            Text(this.pk.readerTitle || $r('app.string.Reader_untitled'))
              .attributeModifier(new MooTextModifier())
              .maxLines(1)
              .wordBreak(WordBreak.BREAK_ALL)
              .fontWeight(FontWeight.Medium);
            Text($r('app.string.Reader_subtitle'))
              .attributeModifier(new MooTextModifier())
              .fontSize(12)
              .maxLines(1)
              .opacity(0.6);
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1);

          // Typography: font size & measure controls.
          Row({ space: standardSpacing * 0.5 }) {
            Text(`${this.fontPercent}%`)
              .attributeModifier(new MooTextModifier())
              .fontSize(12)
              .opacity(0.7)
              .width(34)
              .textAlign(TextAlign.Center);
            MooSymbolButton({
              icon: $r('sys.symbol.minus'),
              isEnabled: this.fontPercent > 75,
              clickAction: () => {
                this.setFontPercent(this.fontPercent - 10);
              }
            });
            MooSymbolButton({
              icon: $r('sys.symbol.plus'),
              isEnabled: this.fontPercent < 175,
              clickAction: () => {
                this.setFontPercent(this.fontPercent + 10);
              }
            });
            MooSymbolButton({
              icon: $r('sys.symbol.arrow_up_and_down_square_portrait'),
              isEnabled: true,
              clickAction: () => {
                this.wideMode = !this.wideMode;
                this.lastPage = -1;
                this.loadArticle();
              }
            });
          }

          // Pagination
          if (this.pk.readerParts.length > 1) {
            Text(`${this.readerIndex + 1} / ${this.pk.readerParts.length}`)
              .attributeModifier(new MooTextModifier())
              .fontSize(12)
              .opacity(0.7)
              .padding({ left: standardSpacing * 0.5, right: standardSpacing * 0.5 });
            MooSymbolButton({
              icon: $r('sys.symbol.arrow_left'),
              isEnabled: this.readerIndex > 0,
              clickAction: () => {
                this.pk.readerPrevPage();
                this.readerIndex = this.pk.readerIndex;
                this.lastPage = -1; // force re-render
                this.loadArticle();
              }
            });
            MooSymbolButton({
              icon: $r('sys.symbol.arrow_right'),
              isEnabled: this.readerIndex < this.pk.readerParts.length - 1,
              clickAction: () => {
                this.pk.readerNextPage();
                this.readerIndex = this.pk.readerIndex;
                this.lastPage = -1; // force re-render
                this.loadArticle();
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
        .height(defaultMooSymbolSize + standardSpacing)
        // Without a plate of its own this bar is transparent: the article's
        // images show straight through it and the label turns illegible.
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

  /**
   * Change the reader font size (percent) and re-render the current page.
   * Persists to settings (#95) so the choice survives restarts.
   */
  setFontPercent(percent: number) {
    const clamped = percent < 75 ? 75 : (percent > 175 ? 175 : percent);
    this.fontPercent = clamped;
    getMySettings().setByIndex(95, clamped);
    this.lastPage = -1;
    this.loadArticle();
  }

  /**
   * Render the CURRENT page of the article by injecting HTML via runJavaScript.
   * The empty shell is loaded once (onControllerAttached), then content is
   * written into the live DOM — sidesteps loadData's truncation issues.
   * Uses JSON.stringify for safe string escaping (handles quotes, newlines, etc.)
   */
  loadArticle() {
    if (!this.readerReady) return;
    const page = this.readerIndex;
    if (page === this.lastPage && this.pk.readerParts.length > 0) return; // Already rendered this page
    this.lastPage = page;
    meow(`loadArticle called: page ${page + 1}/${this.pk.readerParts.length}`, 'MeowReader][loadArticle', meowLevel.INFO);

    try {
      const html = readerPageHtml(this.pk.readerParts, this.readerIndex, this.pk.readerTitle);
      meow(`loadArticle: page ${this.readerIndex + 1}/${this.pk.readerParts.length}, html length = ${html.length}`, 'MeowReader][loadArticle', meowLevel.INFO);

      // Extract just the body content + style from the full document
      const cssMatch = html.match(/<style>([\s\S]*?)<\/style>/);
      const css = cssMatch ? cssMatch[1] : '';
      // Typography overrides: user font size + reading measure width.
      const cssFinal = css + readerCssOverride(this.fontPercent, readerBodyMaxWidth(this.wideMode));
      const bodyMatch = html.match(/<body>([\s\S]*?)<\/body>/);
      const bodyContent = bodyMatch ? bodyMatch[1] : html;

      // Write CSS + content into the live DOM via JSON.stringify'd literals.
      // The injected style carries an id so re-renders REPLACE it instead of
      // stacking up style nodes on every pagination / font-size change.
      const js = `
        (function() {
          var old = document.getElementById('moo-reader-style');
          if (old) old.parentNode.removeChild(old);
          var s = document.createElement('style');
          s.id = 'moo-reader-style';
          s.textContent = ${JSON.stringify(cssFinal)};
          document.head.appendChild(s);
          document.body.innerHTML = ${JSON.stringify(bodyContent)};
          return 'ok:' + document.body.innerHTML.length;
        })();
      `;
      this.readerWeb.runJavaScript(js).then((result: string) => {
        meow(`loadArticle: injected, result = ${result}`, 'MeowReader][loadArticle', meowLevel.INFO);
      });
    } catch (e) {
      meow(`loadArticle failed: ${e}`, 'MeowReader][loadArticle', meowLevel.ERROR);
    }
  }
}

export { MeowReader };