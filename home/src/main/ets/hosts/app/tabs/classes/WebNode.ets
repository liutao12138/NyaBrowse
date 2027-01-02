import { BuilderNode, FrameNode, NodeController, UIContext } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import lazy { antiHijackDocumentStartScript, isOwnScriptUrl, isScriptInjection } from '../scripts/antiHijack';
import lazy { adCosmeticDocumentStartScript, isAdImageRequest } from '../scripts/adCosmetic';
import lazy { videoSnifferScript, meowVideoSniffItem } from '../scripts/videoSniffer';
import lazy { readerExtractScript } from '../scripts/readerMode';
import lazy { formAutofillScript } from '../scripts/formAutofill';
import lazy { passwordAutofillScript } from '../scripts/passwordAutofill';
import lazy { addElementGuardSignature, elementGuardDocumentStartScript, elementGuardSignaturesJson } from '../scripts/elementGuard';
import lazy { fingerprintGuardScript } from '../scripts/fingerprintGuard';
import lazy { swipeNavigateDecision, SwipeNavDecision } from '../scripts/swipeNavigate';
import lazy { MeowVideoPlayer } from '../../../../components/parts/Homepage/frame/MeowVideoPlayer';
import lazy { MeowReader } from '../../../../components/parts/Homepage/frame/MeowReader';
import lazy { meow, meowLevel } from '../../../../catstypicalframework/utils/catsLogger';
import lazy { copyText } from '../../../../catstypicalframework/utils/clipboard';
import lazy { defaultInnerRadius, measureTextWidth, meowPx2vp } from '../../../../catstypicalframework/utils/ui';
import lazy { isLegalUrl } from '../../../../catstypicalframework/utils/url';
import lazy { AppStorageV2 } from '@kit.ArkUI';
import lazy { meowPasswordVault } from '../../../../hosts/userdata/passwords/classes/meowPasswordVault';
import lazy { MooSoloWeb } from '../../../../components/common/MooSoloWeb';
import lazy { MooSymbolButton } from '../../../../components/common/MooSymbolButton';
import lazy { MooTextButton } from '../../../../components/common/MooTextButton';
import { MooTextModifier } from '../../../../components/common/MooTextModifier';
import lazy { fontSizeSmall, meowThemeColorType, mooTextType, standardSpacing } from '../../../../components/constants';
import lazy { oopsPreviewActionsImage } from '../../../../components/parts/WebContextMenu/oopsPreviewActionsImage';
import lazy { oopsPreviewActionsText } from '../../../../components/parts/WebContextMenu/oopsPreviewActionsText';
import lazy { oopsPreviewImage } from '../../../../components/parts/WebContextMenu/oopsPreviewImage';
import lazy { oopsPreviewQrResults } from '../../../../components/parts/WebContextMenu/oopsPreviewQrResults';
import lazy { defaultAnimation, getColor, getMySettings, isPreferRightHand, useEffects } from '../../../../components/settings';
import lazy { getCreateMyApp } from '../../../system/windows/scripts/helpers';
import lazy { contextMenuImagePreview, contextMenuStripText, contextMenuWebHeight, contextMenuWebPreview } from '../settings';
import { meowTabInfo } from './meowTabInfo';
import { KeyCode } from '@kit.InputKit';
import { common } from '@kit.AbilityKit';

@ComponentV2
struct MeowWeb {
  @Param @Require pk: meowTabInfo;
  // Local
  @Local areaChangeTimeout: number | undefined = undefined;
  // For swipe-to-navigate via .onTouch: the tracked touch's start point and
  // whether a touch sequence is being tracked. (A PanGesture attached to the
  // Web component starves its native touch handling entirely — taps and
  // scrolls never reach the page — so the swipe is detected from raw
  // touch events instead.)
  @Local swipeStartX: number = 0;
  @Local swipeStartY: number = 0;
  @Local swipeTracking: boolean = false;

  aboutToDisappear(): void {
    clearTimeout(this.areaChangeTimeout); // Clear the area change timeout on disappear.
  }

  /**
   * Whether the swipe-to-navigate gesture should take over from ArkWeb's own
   * horizontal scrolling. Requires the setting (#98) to be on.
   */
  get swipeNavigateEnabled() {
    return getMySettings().settingsData[98].value as boolean;
  }

  /**
   * Resolves the Web dark-mode enum.
   *
   * `WebDarkMode.Auto` follows the *system* setting, which means forcible dark
   * (`forceDarkAccess`) is effectively ignored while the system is light — that
   * defeats the per-site dark logic (#102 dark-sites list, #60 global switch):
   * a site forced dark on a light system would stay light. So when the tab's
   * `pk.forceDark` is on we pin the mode to `On` instead of `Auto`, letting the
   * per-site decision win over the system setting. `On` also feeds the page
   * `prefers-color-scheme: dark`, which is what "always dark" should mean.
   */
  get webDarkMode(): WebDarkMode {
    return this.pk.forceDark ? WebDarkMode.On : WebDarkMode.Auto;
  }

  /**
   * Handles a finished horizontal swipe: enough distance to the left goes back,
   * to the right goes forward. Returns true when the gesture was consumed.
   */
  handleSwipeNavigate(offsetX: number, offsetY: number): boolean {
    const decision = swipeNavigateDecision(
      offsetX, offsetY, this.swipeNavigateEnabled,
      this.pk.myUi.myTabs.currentTabCanBack ?? false, this.pk.myUi.myTabs.currentTabCanForw ?? false);
    if (decision === SwipeNavDecision.BACK) {
      this.pk.myUi.myTabs.goBackCurrent(); // Swipe left -> back
      return true;
    }
    if (decision === SwipeNavDecision.FORWARD) {
      this.pk.myUi.myTabs.goForwardCurrent(); // Swipe right -> forward
      return true;
    }
    return false;
  }

  /**
   * The document-start injection scripts, including the optional fingerprint
   * guard (privacy #111). Built as a typed array because ArkTS rejects spread
   * and untyped object literals in this position.
   */
  private documentStartScripts(): ScriptItem[] {
    const scripts: ScriptItem[] = [
      { script: antiHijackDocumentStartScript(), scriptRules: ['*'] }, // Anti-redirect / anti-hijack guard
      { script: adCosmeticDocumentStartScript(), scriptRules: ['*'] }, // Cosmetic ad filter (same-origin ad containers / popups)
      { script: videoSnifferScript(), scriptRules: ['*'] }, // Video resource sniffer
      { script: readerExtractScript(), scriptRules: ['*'] }, // Reader mode extractor
      { script: formAutofillScript(), scriptRules: ['*'] }, // Sign-in form autofill (remember account per origin)
      { script: passwordAutofillScript(), scriptRules: ['*'] }, // Password autofill (vault-backed)
      { script: this.passwordBridgeScript(), scriptRules: ['*'] }, // Password bridge (get/fill over __meowPasswordVault)
      { script: elementGuardDocumentStartScript(), scriptRules: ['*'] }, // Long-press element guard (enhanced ad defense)
    ];
    if (getMySettings().settingsData[111].value as boolean) {
      scripts.push({ script: fingerprintGuardScript(), scriptRules: ['*'] }); // Fingerprint noise (privacy #111)
    }
    return scripts;
  }

  /**
   * The password bridge installed into every page: lets the injected
   * passwordAutofill script read / fill the vault credential of the page's
   * origin without any ArkTS polling. The vault entries are mirrored into
   * `window.__meowPasswordVault` by ArkTS (see syncPasswordVaultToPage).
   */
  private passwordBridgeScript(): string {
    return `
(function() {
  if (window.__meowPasswordBridge) return;
  window.__meowPasswordBridge = {
    get: function(domain) {
      try {
        var v = window.__meowPasswordVault;
        if (!v) return null;
        var d = (domain || '').toLowerCase();
        var best = null;
        for (var i = 0; i < v.length; i++) {
          var e = v[i];
          if (!e || !e.domain) continue;
          var ed = e.domain.toLowerCase();
          if (ed === d) return e;
          if (d.endsWith('.' + ed) && (!best || ed.length > best.domain.length)) best = e;
        }
        return best;
      } catch (e) { return null; }
    },
    fill: function(domain, pass) {
      try {
        var forms = document.querySelectorAll('form');
        for (var i = 0; i < forms.length; i++) {
          var f = forms[i];
          var el = f.querySelector('input[type=password]');
          if (el) {
            el.value = pass;
            try { el.dispatchEvent(new Event('input', { bubbles: true })); } catch (e) {}
            return;
          }
        }
      } catch (e) {}
    }
  };
})();
`;
  }

  /**
   * Mirrors the vault entries into the page so the bridge can read them.
   * Called from onPageEnd (the bridge itself is installed at document start).
   */
  private syncPasswordVaultToPage(): void {
    const vault = AppStorageV2.connect(meowPasswordVault);
    if (!vault) return;
    const list = vault.entries.map((e) => `{"domain":"${e.domain}","pass":"${e.pass}"}`).join(',');
    this.pk.safeRunJs(`window.__meowPasswordVault = [${list}]; 'ok';`, 'passwordVaultSync');
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Web({ src: this.pk.url || '', controller: this.pk.controller })
        .width('100%')
        .height('100%')
        .mediaPlayGestureAccess(false)
        .geolocationAccess(true)
        .databaseAccess(true)
        .fileAccess(true)
        .domStorageAccess(true)
        .multiWindowAccess(true)
        .mixedMode(MixedMode.All)
        .allowWindowOpenMethod(true)
        .mediaOptions({ audioExclusive: false })
        .darkMode(this.webDarkMode) // Dark mode: On when the tab forces dark, Auto otherwise.
        .forceDarkAccess(this.pk.forceDark) // Force dark mode — #102 per-site list / #60 global switch
        .javaScriptAccess(!this.pk.xJS)
        .imageAccess(!this.pk.xImage)
        .onlineImageAccess(!this.pk.xImage)
        .zoomControlAccess(getMySettings().settingsData[87].value as boolean) // Allow / block zoom
        .onKeyEvent((event) => {
          // Listen to ctrl +-. The 10ms deferral lets the Web component's own
          // key handling settle first, so the zoom level it reports is already
          // updated when we re-read it. Not elegant, but ordering is what matters.
          setTimeout(() => {
            let ctrl: boolean | undefined = false;
            try {
              ctrl = event.type === KeyType.Down && event.getModifierKeyState && event.getModifierKeyState(['Ctrl']);
            } catch (e) {
              // something went wrong. perhaps getModifierKeyState is not happy? Ignore it.
            }
            const plusMinus = event.keyCode === KeyCode.KEYCODE_MINUS || event.keyCode === KeyCode.KEYCODE_EQUALS || event.keyCode === KeyCode.KEYCODE_NUMPAD_SUBTRACT || event.keyCode === KeyCode.KEYCODE_NUMPAD_ADD;
            if (ctrl && plusMinus) {
              // Perhaps a Zoom event!
              this.pk.updateWebZoomLevel();
            }
          }, 10);
        })
        .onDrop(() => {
          clearTimeout(this.pk.myUi.dropHoverFlipTimeoutId);
          animateToImmediately(defaultAnimation(), () => {
            this.pk.myUi.dropHover = false;
          });
        })
        .onControllerAttached(() => {
          this.pk.onControllerAttached();
        })
        .onSearchResultReceive((event) => {
          // In-page search results (searchAllAsync). The old search died here:
          // nobody consumed this callback, so the counter stayed 0/0 forever.
          this.pk.onSearchResultReceive(event.activeMatchOrdinal, event.numberOfMatches, event.isDoneCounting);
        })
        .onTitleReceive(() => {
          this.pk.onTitle();
        })
        .onPageBegin(() => {
          this.pk.onPageBegin();
          // Pure-browser style: a new page always restores the title bar.
          this.pk.myUi.titleBarHidden = false;
          this.pk.lastWebScrollY = undefined;
        })
        .onPageEnd(() => {
          this.pk.onPageEndLoadFinished();
          this.syncPasswordVaultToPage();
        })
        .onLoadFinished(() => {
          this.pk.onPageEndLoadFinished();
        })
        .onProgressChange((event) => {
          this.pk.progress = event.newProgress;
          if (this.pk.progress == 100) {
            this.pk.progress = -1;
            // onPageEnd or onLoadFinished (duringLoad()) will be triggered, so we don't need to do anything here.
          } else {
            this.pk.onProgressChange();
          }
        })
        .onFullScreenEnter((event) => {
          this.pk.requestFullScreen(event);
        })
        .onFullScreenExit(() => {
          this.pk.requestFullScreenExit();
        })
        .onPrompt((e) => {
          return this.pk.requestPrompt(e);
        })
        .onConfirm((e) => {
          return this.pk.requestConfirm(e);
        })
        .onAlert((e) => {
          return this.pk.requestAlert(e);
        })
        .onSslErrorEvent((e) => {
          this.pk.requestSslError(e);
        })
        .onClientAuthenticationRequest((event) => {
          this.pk.requestClientAuthentication(event);
        })
        .onVerifyPin((event) => {
          this.pk.requestVerifyPin(event);
        })
        .onLoadIntercept((event) => {
          return this.pk.requestLoad(event);
        })
        .onScroll((event: OnScrollEvent) => {
          // Pure-browser style title bar auto-hide: scrolling down hides the top
          // bar, scrolling up brings it back. Debounced against scroll jitter.
          if (this.pk.myUi.myLayout.wideMode || !(getMySettings().settingsData[90].value as boolean)) {
            return;
          }
          const y = event.yOffset;
          const lastY = this.pk.lastWebScrollY;
          if (lastY === undefined) {
            this.pk.lastWebScrollY = y;
            return;
          }
          const delta = y - lastY;
          if (Math.abs(delta) < 12) {
            return; // Ignore tiny jitters.
          }
          this.pk.lastWebScrollY = y;
          this.pk.myUi.titleBarHidden = delta > 0 && y > 60; // Down (and not near the very top)
        })
        // Swipe-to-navigate from raw touch events: an attached PanGesture
        // (even parallel) starves the Web's native touch handling, so taps
        // and scrolls never reach the page. Track the first touch instead.
        .onTouch((event: TouchEvent) => {
          if (event.touches.length === 0) {
            return;
          }
          const point = event.touches[0];
          if (event.type === TouchType.Down) {
            this.swipeStartX = point.x;
            this.swipeStartY = point.y;
            this.swipeTracking = true;
            return;
          }
          if (event.type === TouchType.Up && this.swipeTracking) {
            this.swipeTracking = false;
            // Only judge a swipe when the setting is on; otherwise the page
            // keeps its own horizontal scrolling untouched.
            if (this.swipeNavigateEnabled) {
              // TouchEvent coordinates are physical px; the decision works in vp.
              this.handleSwipeNavigate(meowPx2vp(point.x - this.swipeStartX), meowPx2vp(point.y - this.swipeStartY));
            }
          }
        })
        .runJavaScriptOnDocumentStart(this.documentStartScripts())
        .onInterceptRequest((event) => {
          // Element guard signature feed (virtual URL fetched by the injected script).
          if (event.request.getRequestUrl().endsWith('/__meow_element_guard__.json')) {
            meow(`Element guard feed hit: ${event.request.getRequestUrl()}`, 'WebNode][onInterceptRequest');
            const resp = new WebResourceResponse();
            resp.setResponseData(elementGuardSignaturesJson());
            resp.setResponseMimeType('application/json');
            return resp;
          }
          // Block ad images from the rhpeda ad CDN (same-origin ad cards).
          // Accept header distinguishes <img> (image/...) from script
          // requests (*/*), so disguised filenames are caught too.
          let acceptHeader = '';
          try {
            for (const h of event.request.getRequestHeader()) {
              if (h.headerKey && h.headerKey.toLowerCase() === 'accept') {
                acceptHeader = h.headerValue || '';
                break;
              }
            }
          } catch (e) { /* headers unavailable: URL rules only */ }
          if (isAdImageRequest(event.request.getRequestUrl(), acceptHeader)) {
            meow(`Blocked ad image: ${event.request.getRequestUrl()} (accept=${acceptHeader})`, 'WebNode][onInterceptRequest');
            const blocked = new WebResourceResponse();
            blocked.setResponseData('');
            blocked.setResponseMimeType('image/gif');
            return blocked;
          }
          // Block dynamically injected scripts (hijack / redirect scripts).
          if (isScriptInjection(event.request, this.pk.url || '', isOwnScriptUrl)) {
            meow(`Blocked injected script: ${event.request.getRequestUrl()}`, 'WebNode][onInterceptRequest');
            const blocked = new WebResourceResponse();
            blocked.setResponseData('');
            blocked.setResponseMimeType('text/javascript');
            return blocked;
          }
          // Video sniffing, channel 3: the request URL itself.
          //
          // OnInterceptRequestEvent carries ONLY the request (no response mime),
          // so sniff by URL extension instead. This is the channel that catches
          // players living inside an iframe (maccms / AliPlayer sites), where the
          // injected DOM scanner never sees the <video>, and streams served from
          // a different host than the page.
          this.pk.sniffFromRequestUrl(event.request.getRequestUrl());
          return undefined;
        })
        .onAdsBlocked((event) => {
          // event.url is the main-frame page; event.adsBlocked lists the blocked resource URLs.
          for (const blockedUrl of event.adsBlocked) {
            meow(`AdsBlocked on ${event.url}: ${blockedUrl}`, 'WebNode][onAdsBlocked');
          }
        })
        .onBeforeUnload(() => {
          // The anti-hijack script calls preventDefault() on beforeunload as a
          // last resort; without this handler the navigation hangs forever
          // (e.g. /jump interstitials stuck on "Loading..."). The location
          // Proxy's confirm() still guards programmatic redirects.
          return true;
        })
        .onConfirm(() => {
          // The anti-hijack location Proxy asks confirm() before every
          // programmatic location.href write; without this handler confirm()
          // defaults to false and every such navigation is silently blocked
          // (e.g. video cards using window.open() then location.href).
          // The script-table blocking is the main defense; accept here.
          return true;
        })
        .onPermissionRequest((event) => {
          this.pk.requestWebPermissions(event, this.getUIContext().getHostContext() as common.UIAbilityContext);
        })
        .onScreenCaptureRequest((event) => {
          this.pk.requestScreenCapture(event);
        })
        .onGeolocationShow((event) => {
          this.pk.requestGeolocation(event, this.getUIContext().getHostContext() as common.UIAbilityContext);
        })
        .onHttpAuthRequest((event) => {
          this.pk.requestHttpAuth(event);
          return true;
        })
        .onActivateContent(() => {
          this.pk.requestActivateContent();
        })
        .onWindowExit(() => {
          this.pk.requestExit();
        })
        .onWindowNew((event) => {
          if (!event) {
            return;
          }

          // Overlay alert / dialog
          if (event.isAlert) {
            this.pk.requestNewPopup(event);
            return;
          }

          // Non-alert webs
          let popController: webview.WebviewController = new webview.WebviewController();
          event.handler.setWebController(popController);
          this.pk.requestNewTab(event.targetUrl, popController, true);

          // Meow
          meow(`onWindowNew: ${event.targetUrl} -> ${popController}`, 'WebNode][onWindowNew');
        })
        .onContextMenuShow((event) => {
          if (!event) return false;
          if (this.pk.showMenu) return false; // You need to close the existing one first.
          // Data
          this.pk.contextMenuResult = event.result;
          this.pk.linkUrl = event.param.getLinkUrl();
          this.pk.sourceUrl = event.param.getSourceUrl();
          this.pk.unfilteredUrl = event.param.getUnfilteredLinkUrl();
          this.pk.isEditable = event.param.isEditable();
          this.pk.hasImage = event.param.existsImageContents();
          let t = event.param.getSelectionText();
          this.pk.selectedText = contextMenuStripText() ? t.trim() : t;
          // Ui
          this.pk.offsetX = meowPx2vp(event?.param.x() ?? 0);
          this.pk.offsetY = meowPx2vp(event?.param.y() ?? 0);
          this.pk.showMenu = true;
          this.pk.editMenuOpen = false; // Reset the second-level submenu on each open.
          return true;
        })
        .bindContextMenu(this.pk.showMenu, this.MenuBuilder, {
          enableArrow: false,
          placement: Placement.BottomRight,
          anchorPosition: { x: this.pk.offsetX, y: this.pk.offsetY },
          onDidDisappear: () => {
            this.pk.showMenu = false;
            this.pk.editMenuOpen = false;
            this.pk.contextMenuResult?.closeContextMenu();
            this.pk.contextMenuResult = undefined;
          },
          backgroundColor: useEffects() ? Color.Transparent : getColor(meowThemeColorType.PRIMARY),
          backgroundBlurStyle: useEffects() ? BlurStyle.COMPONENT_ULTRA_THICK : BlurStyle.NONE,
          hapticFeedbackMode: HapticFeedbackMode.AUTO,
        });

      // Popup
      if (this.pk.showingPopup) {
        Stack() {
          // Background padding.
          Column()
            .backgroundColor(Color.Black)
            .opacity(0.75)
            .width('100%')
            .height('100%');

          Column({ space: standardSpacing }) {
            // Web.
            MooSoloWeb({
              myUi: this.pk.myUi,
              userAgent: this.pk.uaInTheory,
              url: '',
              controllerMeow: this.pk.popupController,
              onUrlUpdate: (url) => {
                this.pk.popupUrl = url;
                try {
                  this.pk.popupTitle = this.pk.popupController?.getTitle() || '...';
                } catch (e) {
                  meow(`Error getting title: ${e}`, 'WebNode][onWindowNew', meowLevel.ERROR);
                }
              },
              onWindowExit: () => {
                this.pk.popupController = undefined;
                animateToImmediately(defaultAnimation(), () => {
                  this.pk.showingPopup = false;
                });
              }
            })
              .clip(true)
              .border({ radius: defaultInnerRadius, width: useEffects() ? 1 : 0, color: $r('sys.color.icon_fourth') })
              .layoutWeight(1);

            // Info & Control.
            Row() {
              Column({ space: standardSpacing * 0.75 }) {
                Text(this.pk.popupTitle).attributeModifier(new MooTextModifier(mooTextType.TITLE)).maxLines(1).wordBreak(WordBreak.BREAK_ALL);
                Text(this.pk.popupUrl).attributeModifier(new MooTextModifier()).maxLines(1).wordBreak(WordBreak.BREAK_ALL);
              }
              .padding(standardSpacing * 0.5)
              .alignItems(isPreferRightHand() ? HorizontalAlign.Start : HorizontalAlign.End)
              .layoutWeight(1);

              MooSymbolButton({
                icon: $r('sys.symbol.xmark'),
                clickAction: () => {
                  animateToImmediately(defaultAnimation(), () => {
                    this.pk.showingPopup = false;
                  });
                  this.pk.popupController = undefined;
                }
              });
            }
            .direction(isPreferRightHand() ? Direction.Ltr : Direction.Rtl)
            .useEffect(useEffects(), EffectType.WINDOW_EFFECT)
            .backgroundColor(getColor(meowThemeColorType.PRIMARY))
            .border({ radius: defaultInnerRadius, width: useEffects() ? 1 : 0, color: $r('sys.color.icon_fourth') })
            .padding(standardSpacing);
          }
          .margin(this.pk.myUi.myLayout.wideMode ? standardSpacing * 6 : standardSpacing);
        }
        .width('100%')
        .height('100%');
      }

      // Blocked-navigation hint: a small top-right chip, replacing the old
      // full-screen JUMP dialog. Tap the body to let it through, the x to drop.
      if (this.pk.jumpHintUrl) {
        Column() {
          Row({ space: standardSpacing * 0.5 }) {
            SymbolGlyph($r('sys.symbol.arrow_up_right'))
              .fontSize(fontSizeJumpHint)
              .fontColor([getColor(meowThemeColorType.FONT)]);
            Text(this.pk.jumpHintUrl)
              .attributeModifier(new MooTextModifier())
              .fontSize(fontSizeJumpHint)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 180 });
            Text($r('app.string.General_confirm'))
              .attributeModifier(new MooTextModifier())
              .fontSize(fontSizeJumpHint)
              .fontColor(getColor(meowThemeColorType.FONT))
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                animateToImmediately(defaultAnimation(), () => {
                  this.pk.acceptJumpHint();
                });
              });
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(fontSizeJumpHint)
              .fontColor([getColor(meowThemeColorType.FONT)])
              .opacity(0.6)
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                animateToImmediately(defaultAnimation(), () => {
                  this.pk.dismissJumpHint();
                });
              });
          }
          .width('100%');
        }
        .padding({
          left: standardSpacing * 0.75,
          right: standardSpacing * 0.75,
          top: standardSpacing * 0.5,
          bottom: standardSpacing * 0.5
        })
        // The parent Stack aligns TopStart, so pin this chip to the top-right
        // explicitly rather than fighting the alignment.
        .position({ x: '100%', y: standardSpacing * 2 })
        .markAnchor({ x: '100%', y: 0 })
        .borderRadius(defaultInnerRadius)
        .border({ width: useEffects() ? 1 : 0, color: $r('sys.color.icon_fourth') })
        .backgroundColor(getColor(meowThemeColorType.PRIMARY))
        .useEffect(useEffects(), EffectType.WINDOW_EFFECT)
        .constraintSize({ maxWidth: 300 })
        .alignItems(HorizontalAlign.Start);
      }

      // Video sniffer prompt: a compact top-right chip. Tap the body to open
      // the full sniffed-video list panel; x dismisses it for this page.
      if (this.pk.showVideoSniffPrompt && this.pk.sniffedVideos.length > 0 && !this.pk.videoPlayerUrl) {
        Row({ space: standardSpacing * 0.5 }) {
          SymbolGlyph($r('sys.symbol.video'))
            .fontSize(fontSizeSniffChip)
            .fontColor([getColor(meowThemeColorType.FONT)]);
          Text($r('app.string.VideoSniffer_found'))
            .attributeModifier(new MooTextModifier())
            .fontSize(fontSizeSniffChip);
          Text(`${this.pk.sniffedVideos.length}`)
            .attributeModifier(new MooTextModifier())
            .fontSize(fontSizeSniffChip)
            .fontWeight(FontWeight.Bold);
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(fontSizeSniffChip)
            .fontColor([getColor(meowThemeColorType.FONT)])
            .opacity(0.6)
            .hoverEffect(HoverEffect.Highlight)
            .onClick(() => {
              this.pk.dismissSniffPrompt();
            });
        }
        .padding({
          left: standardSpacing * 0.75,
          right: standardSpacing * 0.75,
          top: standardSpacing * 0.5,
          bottom: standardSpacing * 0.5
        })
        .position({ x: '100%', y: standardSpacing * 2 })
        .markAnchor({ x: '100%', y: 0 })
        .borderRadius(defaultInnerRadius)
        .border({ width: useEffects() ? 1 : 0, color: $r('sys.color.icon_fourth') })
        .backgroundColor(getColor(meowThemeColorType.PRIMARY))
        .useEffect(useEffects(), EffectType.WINDOW_EFFECT)
        .constraintSize({ maxWidth: 300 })
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          this.pk.openSniffPanel();
        });
      }

      // Sniffed-video list panel: right-side sheet listing every hit, each
      // with play / copy URL, plus a clear-all. Opened from the corner prompt
      // or the sniffer button in the player's top bar.
      if (this.pk.sniffPanelOpen && this.pk.sniffedVideos.length > 0) {
        Stack({ alignContent: Alignment.TopEnd }) {
          Column()
            .backgroundColor(Color.Black)
            .opacity(0.5)
            .width('100%')
            .height('100%')
            .onClick(() => {
              this.pk.closeSniffPanel();
            });

          Column({ space: standardSpacing }) {
            Row({ space: standardSpacing * 0.5 }) {
              SymbolGlyph($r('sys.symbol.video'))
                .fontSize(fontSizeSniffChip)
                .fontColor([getColor(meowThemeColorType.FONT)]);
              Text($r('app.string.VideoSniffer_found'))
                .attributeModifier(new MooTextModifier())
                .fontSize(fontSizeSniffChip)
                .fontWeight(FontWeight.Medium);
              Blank();
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(fontSizeSniffChip)
                .fontColor([getColor(meowThemeColorType.FONT)])
                .opacity(0.6)
                .hoverEffect(HoverEffect.Highlight)
                .onClick(() => {
                  this.pk.closeSniffPanel();
                });
            }
            .width('100%');

            Scroll() {
              Column({ space: standardSpacing * 0.5 }) {
                ForEach(this.pk.sniffedVideos, (item: meowVideoSniffItem) => {
                  Row({ space: standardSpacing * 0.5 }) {
                    SymbolGlyph($r('sys.symbol.play_round_triangle'))
                      .fontSize(fontSizeSniffItem)
                      .fontColor([getColor(meowThemeColorType.FONT)]);
                    Column({ space: 0 }) {
                      Text(item.label || item.url)
                        .attributeModifier(new MooTextModifier())
                        .fontSize(fontSizeSniffItem)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis });
                      Text(item.url)
                        .attributeModifier(new MooTextModifier())
                        .fontSize(12)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .opacity(0.6);
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1);

                    SymbolGlyph($r('sys.symbol.doc_text_2'))
                      .fontSize(fontSizeSniffItem)
                      .fontColor([getColor(meowThemeColorType.FONT)])
                      .opacity(0.7)
                      .hoverEffect(HoverEffect.Highlight)
                      .onClick(() => {
                        copyText(item.url);
                      });
                  }
                  .width('100%')
                  .padding({ top: standardSpacing * 0.5, bottom: standardSpacing * 0.5 })
                  .hoverEffect(HoverEffect.Highlight)
                  .onClick(() => {
                    this.pk.playSniffedVideo(item.url, this.pk.title);
                  });
                }, (item: meowVideoSniffItem) => item.url);
              }
              .width('100%');
            }
            .layoutWeight(1)
            .scrollBar(BarState.Off);

            Row({ space: standardSpacing * 0.5 }) {
              Text($r('app.string.VideoSniffer_clear'))
                .attributeModifier(new MooTextModifier())
                .fontSize(fontSizeSniffChip)
                .fontColor(getColor(meowThemeColorType.FONT))
                .hoverEffect(HoverEffect.Highlight)
                .onClick(() => {
                  this.pk.clearSniffedVideos();
                });
              Blank();
              Text($r('app.string.VideoSniffer_close'))
                .attributeModifier(new MooTextModifier())
                .fontSize(fontSizeSniffChip)
                .fontColor(getColor(meowThemeColorType.FONT))
                .hoverEffect(HoverEffect.Highlight)
                .onClick(() => {
                  this.pk.closeSniffPanel();
                });
            }
            .width('100%');
          }
          .width('88%')
          .height('100%')
          .padding(standardSpacing)
          .backgroundColor(getColor(meowThemeColorType.PRIMARY))
          .useEffect(useEffects(), EffectType.WINDOW_EFFECT)
          .borderRadius({ topLeft: defaultInnerRadius, bottomLeft: defaultInnerRadius })
          .alignItems(HorizontalAlign.Start);
        }
        .width('100%')
        .height('100%');
      }

      // Password save offer: floating chip (top-right) after a sign-in submit.
      if (this.pk.passwordOfferPass) {
        Column() {
          Row({ space: standardSpacing * 0.5 }) {
            SymbolGlyph($r('sys.symbol.lock'))
              .fontSize(fontSizeSniffChip)
              .fontColor([getColor(meowThemeColorType.FONT)]);
            Text($r('app.string.PasswordOffer_save'))
              .attributeModifier(new MooTextModifier())
              .fontSize(fontSizeSniffChip);
            Blank();
            Text($r('app.string.General_confirm'))
              .attributeModifier(new MooTextModifier())
              .fontSize(fontSizeSniffChip)
              .fontColor(getColor(meowThemeColorType.FONT))
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                animateToImmediately(defaultAnimation(), () => {
                  this.pk.acceptPasswordOffer();
                });
              });
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(fontSizeSniffChip)
              .fontColor([getColor(meowThemeColorType.FONT)])
              .opacity(0.6)
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                animateToImmediately(defaultAnimation(), () => {
                  this.pk.dismissPasswordOffer();
                });
              });
          }
          .width('100%');
        }
        .padding({
          left: standardSpacing * 0.75,
          right: standardSpacing * 0.75,
          top: standardSpacing * 0.5,
          bottom: standardSpacing * 0.5
        })
        .position({ x: '100%', y: standardSpacing * 2 })
        .markAnchor({ x: '100%', y: 0 })
        .borderRadius(defaultInnerRadius)
        .border({ width: useEffects() ? 1 : 0, color: $r('sys.color.icon_fourth') })
        .backgroundColor(getColor(meowThemeColorType.PRIMARY))
        .useEffect(useEffects(), EffectType.WINDOW_EFFECT)
        .constraintSize({ maxWidth: 300 })
        .alignItems(HorizontalAlign.Start);
      }

      // Video player overlay (opened by clicking a sniffed video).
      if (this.pk.videoPlayerUrl) {
        MeowVideoPlayer({
          pk: this.pk,
          videoUrl: this.pk.videoPlayerUrl,
          videoTitle: this.pk.videoPlayerTitle,
          onClose: () => {
            this.pk.closeVideoPlayer();
          },
          onSniffList: () => {
            this.pk.openSniffPanel();
          }
        });
      }

      // Reader mode overlay (opened by the doc_text button).
      if (this.pk.readerOpen) {
        MeowReader({
          pk: this.pk,
          onClose: () => {
            this.pk.closeReader();
          }
        });
      }
    }
    .onAreaChange((o, n) => {
      if ((o.width as number) == (n.width as number)) {
        return;
      }
      clearTimeout(this.areaChangeTimeout);
      this.areaChangeTimeout = setTimeout(() => {
        this.pk.updateSlimOrHostUA();
      }, 1000);
    });
  }

  @Builder
  MenuBuilder() {
    Column() {
      Row() {
        MooSymbolButton({
          icon: $r('sys.symbol.arrow_left'), isEnabled: this.pk.myUi.myTabs.currentTabCanBack, clickAction: () => {
            this.pk.myUi.myTabs.goBackCurrent();
            this.pk.showMenu = false;
          }
        }); // Backward
        MooSymbolButton({
          icon: $r('sys.symbol.arrow_right'), isEnabled: this.pk.myUi.myTabs.currentTabCanForw, clickAction: () => {
            this.pk.myUi.myTabs.goForwardCurrent();
            this.pk.showMenu = false;
          }
        }); // Forward
        MooSymbolButton({
          icon: $r('sys.symbol.arrow_clockwise'), clickAction: () => {
            this.pk.myUi.myTabs.refreshCurrent();
            this.pk.showMenu = false;
          }
        }); // Refresh
        MooSymbolButton({
          icon: $r('sys.symbol.trash'), clickAction: () => {
            this.removeLongPressedElement();
            this.pk.showMenu = false;
          }
        }); // Remove element (enhanced ad defense)
        MooSymbolButton({
          icon: $r('sys.symbol.list_bullet'), clickAction: () => {
            this.pk.editMenuOpen = !this.pk.editMenuOpen;
          }
        }); // Edit submenu toggle
        MooSymbolButton({
          icon: $r('sys.symbol.screenshot'), clickAction: () => {
            this.pk.captureWholePage();
            this.pk.showMenu = false;
          }
        }); // Whole-page screenshot
      }; // Always-on buttons of web control and edit.
      // Second-level edit submenu (rarely used editing actions).
      if (this.pk.editMenuOpen) {
        Row() {
          MooSymbolButton({
            icon: $r('sys.symbol.selector'), isEnabled: this.pk.isEditable, clickAction: () => {
              this.pk.contextMenuResult?.selectAll();
              this.pk.showMenu = false;
            }
          }); // Select all
          MooSymbolButton({
            icon: $r('sys.symbol.plus_square_dashed_on_square'), isEnabled: this.pk.isEditable, clickAction: () => {
              this.pk.contextMenuResult?.paste();
              this.pk.showMenu = false;
            }
          }); // Paste
          MooSymbolButton({
            icon: $r('sys.symbol.cut'), isEnabled: this.pk.isEditable, clickAction: () => {
              this.pk.contextMenuResult?.cut();
              this.pk.showMenu = false;
            }
          }); // Cut
          MooSymbolButton({
            icon: $r('sys.symbol.undo'), isEnabled: this.pk.isEditable, clickAction: () => {
              this.pk.contextMenuResult?.undo();
              this.pk.showMenu = false;
            }
          }); // Undo
          MooSymbolButton({
            icon: $r('sys.symbol.redo'), isEnabled: this.pk.isEditable, clickAction: () => {
              this.pk.contextMenuResult?.redo();
              this.pk.showMenu = false;
            }
          }); // Redo
        }; // Second-level edit buttons.
      }
      // Specific panels
      if (this.pk.selectedText) {
        this.contentCardBuilder(this.pk.selectedText);
      }
      if (this.pk.linkUrl) {
        this.contentCardBuilder(this.pk.linkUrl);
      }
      if (this.pk.sourceUrl && !this.pk.hasImage) {
        this.contentCardBuilder(this.pk.sourceUrl); // If has image, then don't show this duplicated url address.
      }
      if (this.pk.unfilteredUrl && this.pk.linkUrl != this.pk.unfilteredUrl) {
        this.contentCardBuilder(this.pk.unfilteredUrl);
      }
      if (this.pk.hasImage) {
        this.imageCardBuilder(this.pk.sourceUrl);
      }
    }
    .alignItems(HorizontalAlign.Start)
    .padding(1)
    .onTouch((event) => {
      // Stop the menu from being closed.
      event.stopPropagation();
    });
  }

  /**
   * Removes the element under the long-press point from the live page and
   * persists its signature so the same kind of element stays hidden on later
   * loads. The signature mirrors elementGuard.ets: tag#host|src (or a#host|href).
   */
  removeLongPressedElement(): void {
    const x = this.pk.offsetX;
    const y = this.pk.offsetY;
    const script = `(function () {
      var el = document.elementFromPoint(${x}, ${y});
      if (!el) return '';
      var tag = el.tagName ? el.tagName.toLowerCase() : '';
      var host = location.host || '';
      var sig = '';
      if (tag === 'img' || tag === 'iframe' || tag === 'video' || tag === 'source') {
        var src = el.getAttribute('src') || '';
        sig = src ? tag + '#' + host + '|' + src : '';
      } else if (tag === 'a') {
        var href = el.getAttribute('href') || '';
        sig = href ? 'a#' + host + '|' + href : '';
      }
      if (sig) {
        el.style.display = 'none';
        var arr = [];
        try { arr = JSON.parse(localStorage.getItem('__meowElGuard') || '[]'); } catch (e) { arr = []; }
        if (arr.indexOf(sig) < 0) { arr.push(sig); localStorage.setItem('__meowElGuard', JSON.stringify(arr)); }
      }
      return sig;
    })()`;
    this.pk.safeRunJs(script, 'elementGuard').then((sig: string | undefined) => {
      if (sig) {
        const filesDir = this.getUIContext().getHostContext()?.filesDir;
        if (filesDir) {
          addElementGuardSignature(filesDir, sig);
        }
      }
    });
  }

  /**
   * If the window is in free window or wide mode. We would have many space to put more things!
   */
  get largeSpace() {
    return this.pk.myUi.myLayout.wideMode || getCreateMyApp().freeWindow;
  }

  @Builder
  contentCardBuilder(content: string) {
    Flex({ direction: this.largeSpace ? FlexDirection.Row : FlexDirection.Column }) {
      Column() {
        // The text
        MooTextButton({
          text: content, maxLines: this.largeSpace ? 5 : 3,
          clickAction: () => {
            if (isLegalUrl(content)[0]) {
              this.pk.myUi.openNewTab(content);
            } else {
              copyText(content);
            }
            this.pk.showMenu = false;
          }
        });

        // The row of copy, visit and things.
        oopsPreviewActionsText({
          text: content, requestCloseMenu: () => {
            this.pk.showMenu = false;
          }, requestVisit: (u) => {
            this.pk.myUi.openNewTab(u);
          }, requestNewTab: (u) => {
            // Explicitly open in a background new tab: the current tab keeps
            // its page and focus.
            this.pk.myUi.openNewTabBackground(u);
          }
        });
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(this.largeSpace && isLegalUrl(content)[0] && contextMenuWebPreview() ? 1 : undefined);

      // Web preview
      if (isLegalUrl(content)[0] && contextMenuWebPreview()) {
        MooSoloWeb({ myUi: this.pk.myUi, url: content, radius: defaultInnerRadius - standardSpacing * 0.25, autoLoadUrlOnControllerAttached: true })
          .hoverEffect(HoverEffect.Highlight)
          .height(contextMenuWebHeight())
          .padding(standardSpacing * 0.5)
          .borderRadius(defaultInnerRadius)
          .layoutWeight(getCreateMyApp().freeWindow ? 3 : this.pk.myUi.myLayout.wideMode ? 2 : undefined);
      }
    }.width('auto');
  }

  @Builder
  imageCardBuilder(source: string) {
    Flex({ direction: this.largeSpace ? FlexDirection.Row : FlexDirection.Column }) {
      Column() {
        MooTextButton({
          text: source, maxLines: this.largeSpace ? 5 : 3, clickAction: () => {
            this.pk.myUi.openNewTab(source);
            this.pk.showMenu = false;
          }
        });

        // The row of copy image, save and things.
        oopsPreviewActionsImage({
          tabInfo: this.pk,
          content: source,
          requestVisit: (url) => {
            this.pk.myUi.openNewTab(url);
          },
          requestCloseMenu: () => {
            this.pk.showMenu = false;
          },
          requestCopyImage: () => {
            this.pk.contextMenuResult?.copyImage();
          },
          requestCopyUrl: () => {
            copyText(source);
          }
        });

        // The QR scan results.
        oopsPreviewQrResults({
          tabInfo: this.pk,
          requestVisit: (url) => {
            this.pk.myUi.openNewTab(url);
          },
          requestCloseMenu: () => {
            this.pk.showMenu = false;
          },
          requestCopy: (url) => {
            copyText(url);
          }
        });
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(this.largeSpace ? 1 : undefined)
      .constraintSize(!this.largeSpace || (this.pk.linkUrl && (this.pk.linkUrl != this.pk.sourceUrl))
        ? {} : { maxWidth: measureTextWidth(source, this.getUIContext(), fontSizeSmall, FontWeight.Normal) / 2 + 20 });

      // Image display
      if (contextMenuImagePreview()) {
        oopsPreviewImage({
          source: source,
          localImagePath: this.pk.imagePath,
          requestVisit: (url) => {
            this.pk.myUi.openNewTab(url);
          },
          requestCloseMenu: () => {
            this.pk.showMenu = false;
          }
        });
      }
    }.width('auto');
  }
}

@Builder
function WebBuilder(pk: meowTabInfo) {
  MeowWeb({ pk: pk });
}

const fontSizeSniffChip = 15;
const fontSizeJumpHint = 13;
const fontSizeSniffItem = 13;

export class TabNodeController extends NodeController {
  private builderNode: BuilderNode<[meowTabInfo]> | null | undefined = null;
  private rootNode: FrameNode | null = null;

  constructor(uiContext: UIContext, tab: meowTabInfo) {
    super();
    let builderNode: BuilderNode<[meowTabInfo]> = new BuilderNode(uiContext); // 创建 BuilderNode
    builderNode.build(wrapBuilder<[meowTabInfo]>(WebBuilder), tab); // 创建动态 Web 组件
    this.builderNode = builderNode;
  }

  // 必须要重写的方法，用于构建节点数、返回节点挂载在对应NodeContainer中
  // 在对应NodeContainer创建的时候调用或者通过rebuild方法调用刷新
  makeNode(uiContext: UIContext): FrameNode | null {
    // 该节点会被挂载在NodeContainer的父节点下
    console.log(`[WebNode][makeNode] OK! uiContext: ${uiContext}`);
    return this.rootNode;
  }

  attachWeb(): void {
    if (this.builderNode) {
      let frameNode: FrameNode | null = this.builderNode.getFrameNode();
      if (frameNode?.getParent() != null) {
        console.error(`[WebNode][attachWeb] Failed! FrameNode already has a parent!`);
        return;
      }
      this.rootNode = this.builderNode.getFrameNode();
    }
  }

  // 卸载Webview
  detachWeb(): void {
    this.rootNode = null;
  }

  // 解除当前builderNode与后端实体的引用关系
  dispose() {
    if (this.builderNode) {
      this.builderNode.dispose();
      console.log(`[WebNode][dispose] OK!`);
    } else {
      console.warn(`[WebNode][dispose] Failed!`);
    }
  }
}
