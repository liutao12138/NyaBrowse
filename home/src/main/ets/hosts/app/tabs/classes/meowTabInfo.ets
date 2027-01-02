import { common } from "@kit.AbilityKit";
import lazy { fastbuffer, url, util } from "@kit.ArkTS";
import { AppStorageV2, UIContext, window } from "@kit.ArkUI";
import { webview } from "@kit.ArkWeb";
import lazy { certificateManager, certificateManagerDialog } from "@kit.DeviceCertificateKit";
import lazy { image } from "@kit.ImageKit";
import lazy { scanBarcode } from "@kit.ScanKit";
import lazy { meow, meowLevel } from "../../../../catstypicalframework/utils/catsLogger";
import { requestUserPermission, requestUserPermissionFromProtectedResourceTypes } from "../../../../catstypicalframework/utils/permission";
import lazy { icoArrayBufferToPixelMap } from "../../../../catstypicalframework/utils/resource";
import lazy { addUnitsToSize, downloadFileHttp, packToFileFromPixelMap, readArrayBuffer, saveHybridSafe, saveImageToAlbum, unlinkFile } from "../../../../catstypicalframework/utils/storage";
import lazy { toast } from "../../../../catstypicalframework/utils/ui";
import lazy { findAllIndices } from "../../../../catstypicalframework/utils/strings";
import lazy { belongsToDomain, domainOf } from "../../../../catstypicalframework/utils/url";
import lazy { maximumWebScaleLevel, minimumWebScaleLevel, WebPermissionEntry, WebPermissionOption, webPermissionProtectedResources } from "../../../../components/constants";
import lazy { defaultAnimation, getMySettings } from "../../../../components/settings";
import lazy { openDialogRequestType } from "../../../system/dialogs/classes/meowDialogManager";
import lazy { requestDialog } from "../../../system/dialogs/scripts/dialog";
import lazy { meowUiFullscreenStatus, meowUiHost } from "../../../system/windows/classes/meowUiHost";
import lazy { globalMessage, meowAppMessageType } from "../../../system/windows/scripts/messaging";
import lazy { meowHistorian } from "../../../userdata/history/classes/meowHistorian";
import lazy { meowHistoryEntry } from "../../../userdata/history/classes/meowHistoryEntry";
import lazy { meowPasswordVault } from "../../../userdata/passwords/classes/meowPasswordVault";
import lazy { getMyDawn } from "../../downloads/scripts/helper";
import lazy { enterIncognitoCookies } from "../scripts/incognito";
import lazy { disableImages, disableJS, forceDark, viewableSchemes } from "../scripts/helpers";
import lazy { jumpExternalUri } from "../../../../catstypicalframework/utils/url";
import lazy { getCurrentAppUserAgent, intelligentTrackingPrevention, recordNewHistoryFromSettings, useAdBlock, userAgent4Slim, userAgent4SlimEnabled, userAgentRuleList, userHomeUrl, userNewTabUrl } from "../settings";
import lazy { injectAntiHijackScript, installAntiHijackBridge, logOwnScripts, resetOwnScripts } from "../scripts/antiHijack";
import lazy { meowVideoSniffItem, isVideoMimeType, videoLabelFromUrl, isDirectVideoUrl } from "../scripts/videoSniffer";
import lazy { pageVideoPauseScript, pageVideoResumeScript } from "../scripts/pageVideoPause";
import lazy { adCosmeticDocumentStartScript } from "../scripts/adCosmetic";
import lazy { meowReaderArticlePart, readerEligible, readerPagedJs } from "../scripts/readerMode";
import lazy { llmConfigured, llmSummarize } from "../../../../catstypicalframework/utils/llm";
import lazy { getMyVpn } from "../../vpn/scripts/helpers";
import lazy { snapshotFileName } from "../scripts/pageSnapshot";
import lazy { describeRedirectChain, isFullPageUrl, redirectChainOf, redirectGuardClear, redirectGuardVerdict } from "../scripts/redirectGuard";
import lazy { TabNodeController } from "./WebNode";
interface getZoomLevelResult {
  code: string,
  message: string,
  zoomLevel: number;
}

interface SniffResult {
  url: string;
  kind: string;
}

/**
 * The media state published by videoMediaBridgeScript (see `window.__meowMediaState`).
 */
interface PlayerMediaState {
  t: number; // currentTime, seconds
  d: number; // duration, seconds (0 when unknown / live)
  p: boolean; // paused
  r: number; // playbackRate (1 = normal)
}

/**
 * The paged-extraction result published by readerPagedJs (see `window.__meowReader`).
 */
interface ReaderPagedResult {
  parts: meowReaderArticlePart[];
  ok: boolean;
}

/**
 * Per-origin web-permission memory (privacy #114). When the "remember camera /
 * mic / location per site" switch is on, a grant for an origin is recorded
 * here so later tabs of the same origin are auto-allowed without re-asking.
 * Keyed by origin (scheme + host), value is the granted Protected Resource
 * Types. In-memory only for now (survives tabs, not app restarts).
 */
export const sitePermissionMemory: Map<string, string[]> = new Map<string, string[]>();

interface PasswordCred {
  user: string;
  pass: string;
}

@ObservedV2
export class meowTabInfo {
  @Trace myUi: meowUiHost; // NOTE: Should be updated once this tab is sent to other window!
  @Trace controller: WebviewController | undefined;
  @Trace node: TabNodeController | undefined;
  // Web States
  webStateId: string;
  @Trace restoringWebState: boolean = false; // Will be initially set true if this tab needs restoration.
  // True once the first-attach repaint refresh has been scheduled (see
  // onControllerAttached). Plain field: no UI depends on it.
  firstAttachRefreshed: boolean = false;
  @Trace wsBackupReqTmId: number | undefined;
  @Trace isIncognito: boolean = false; // Incognito (private) tab: no history / webstate is recorded or persisted.
  // Tab grouping / pinning. A group is a named bucket the tab belongs to; an
  // empty group means "ungrouped". Pinned tabs float to the top of every view.
  // Both are persisted next to the web state (see saveWebState / loadAllStatesFromDir).
  @Trace group: string = '';
  @Trace pinned: boolean = false;
  // UI info
  @Trace endOfLoadTimestamp: number = Number.MAX_VALUE; // Requests to save history / webstate after this time should be rejected.
  // Guards the deferred end-of-load work (sniff collect, password restore,
  // probe timer, history punch): onPageEnd and onLoadFinished both call
  // onPageEndLoadFinished, and running that block twice re-armed every timer
  // and re-ran the same work for one page.
  private pageEndWorkDone: boolean = false;
  @Trace title: string | undefined;
  @Trace url: string | undefined = userNewTabUrl();
  @Trace domain: string | undefined; // Updated with url.
  @Trace uaInTheory: string = getCurrentAppUserAgent();
  @Trace progress: number = -1; // -1 for not loading, other positive values from 0 ~ 100 is the progress for loading.
  @Trace canBack: boolean = false;
  @Trace canForw: boolean = false;
  @Trace zoomLevel: number = 100; // This is only a record of status, changing this won't trigger any action.
  lastWebScrollY: number | undefined = undefined; // Last known web scroll offset, for title bar auto-hide direction detection.
  // Per-site zoom memory: domain -> last zoom level (percent, e.g. 130).
  // Survives navigation within the same site and across tabs of the same site,
  // so zooming in on site A is remembered when A is opened again.
  static zoomMemory: Map<string, number> = new Map();
  // Popup
  @Trace showingPopup: boolean = false;
  @Trace popupController: WebviewController | undefined;
  @Trace popupUrl: string = '';
  @Trace popupTitle: string = '';
  // Web settings
  @Trace forceDark: boolean = true;
  @Trace xJS: boolean = false;
  @Trace xImage: boolean = false;
  @Trace lockedOverrideUA: string | undefined; // The UA with highest priority.
  @Trace inHostUA: boolean = false; // Secont priority.
  @Trace inSlimUA: boolean = false; // Third priority.
  // Permissions
  allowedWebPermissions: string[] = [];
  autoDenyWebPermissions: string[] = [];
  sslPolicy: WebPermissionOption = WebPermissionOption.ASK_EACH_TIME;
  geolocationPolicy: WebPermissionOption = WebPermissionOption.ASK_EACH_TIME;
  screenCapturePolicy: WebPermissionOption = WebPermissionOption.ASK_EACH_TIME;
  // History
  @Trace saveHistoryTimeoutId: number | undefined;
  lastSavedHistoryEntries: meowHistoryEntry[] = [];
  // In-page search (Ctrl+F)
  @Trace searchInputKey: string = ''; // Text currently in the search box.
  @Trace searchedSearchKey: string = ''; // The query the last search ran for.
  @Trace isSearching: boolean = false; // A search is active (matches highlighted).
  @Trace searchResultIdx: number = -1; // Active match ordinal (0-based), -1 = none.
  @Trace searchResultCount: number = 0; // Total matches.
  // Context menu UI
  @Trace offsetX: number = 0;
  @Trace offsetY: number = 0;
  @Trace showMenu: boolean = false;
  @Trace editMenuOpen: boolean = false; // Second-level edit submenu of the long-press menu
  // Context menu data
  contextMenuResult: WebContextMenuResult | undefined;
  @Trace linkUrl: string = '';
  @Trace sourceUrl: string = '';
  @Trace unfilteredUrl: string = '';
  @Trace selectedText: string = '';
  @Trace isEditable: boolean = false;
  // Context menu image
  @Trace hasImage: boolean = false;
  @Trace imageUriOrData: string = '';
  @Trace imageArrayBuffer: ArrayBuffer | undefined;
  @Trace imagePixelMap: image.PixelMap | undefined;
  @Trace imageFilename: string = '';
  @Trace imagePath: string = '';
  @Trace imageInfo: image.ImageInfo | undefined;
  @Trace imageQrResults: scanBarcode.ScanResult[] | undefined;
  // Fav icon
  @Trace fetchingShortcutIcon: boolean = false;
  // Video sniffer
  @Trace   sniffedVideos: meowVideoSniffItem[] = [];
  @Trace showVideoSniffPrompt: boolean = false;
  @Trace sniffPanelOpen: boolean = false;
  @Trace videoPlayerUrl: string = '';
  @Trace videoPlayerTitle: string = '';
  // Password autofill
  @Trace passwordOfferUser: string = ''; // Account of a pending "save password?" offer.
  @Trace passwordOfferPass: string = ''; // Password of the pending offer.
  @Trace passwordOfferDomain: string = ''; // Domain the offer is for.
  // Reader mode
  @Trace readerOpen: boolean = false;
  @Trace readerLoading: boolean = false;
  @Trace readerTitle: string = '';
  @Trace readerParts: meowReaderArticlePart[] = [];
  @Trace readerIndex: number = 0;
  // Reader AI summary (#99-#101 llm settings). Empty = not summarised yet.
  @Trace readerSummary: string = '';
  @Trace readerSummaryLoading: boolean = false;
  // In-page video player state, mirrored from the page's <video> element
  // by the media bridge script (videoMediaBridgeScript). Drives the custom
  // progress bar / play-pause controls drawn by MeowVideoPlayer.
  @Trace playerTime: number = 0;
  @Trace playerDuration: number = 0;
  @Trace playerPaused: boolean = true;
  playerPollingTimerId: number | undefined = undefined;
  // The overlay's own Web controller, handed over by MeowVideoPlayer so this
  // class can poll / seek without owning the Web component itself.
  playerMediaController: webview.WebviewController | undefined = undefined;
  // Whether the custom slider is being dragged. While true, the poller keeps
  // its hands off playerTime so the thumb does not snap back mid-drag.
  playerSeeking: boolean = false;
  // Gesture-driven volume (0..1), mirrored into the <video> element by the
  // media bridge. Adjusted by dragging on the right half of the video.
  @Trace playerVolume: number = 1;
  // Playback rate of the overlay video (1 = normal). Cycled by the transport
  // bar's speed button; mirrored into the <video> element by the media bridge.
  @Trace playerRate: number = 1;
  // Gesture-driven brightness (0..1). Adjusted by dragging on the left half;
  // applied to the window via window.setWindowBrightness.
  @Trace playerBrightness: number = 1;
  // Cached window for setWindowBrightness, so a pan gesture does not resolve
  // getLastWindow() on every update.
  private cachedBrightnessWindow: window.Window | undefined = undefined;
  // Which gesture zone is active: 'volume' (right half) / 'brightness' (left
  // half) / 'seek' (horizontal drag) / '' (none). Drives the HUD overlay in
  // MeowVideoPlayer.
  @Trace playerGesture: string = '';
  // 0..1 progress of the active gesture, for the HUD bar. For 'seek' this is
  // the target position as a fraction of playerDuration.
  @Trace playerGestureValue: number = 0;
  // Target seconds for the active horizontal seek gesture, applied on release.
  @Trace playerSeekTarget: number = 0;
  // Playback position (seconds) when a horizontal seek gesture started, used
  // as the baseline the drag offset is added to.
  @Trace playerSeekStart: number = 0;
  sniffSeenUrls: Set<string> = new Set<string>();
  sniffPromptDismissed: boolean = false;
  // The video-playback probe's interval. Held as a field so sleep() can stop
  // it; otherwise it keeps firing at a destroyed web.
  probeTimerId: number | undefined = undefined;
  // Redirect guard (abnormal-redirect / loop / chain detection)
  @Trace redirectChainLength: number = 0; // Length of the current navigation chain, for UI / logs.
  pendingRedirectUrl: string = ''; // A blocked navigation the user may still load (JUMP dialog → OK).
  // Corner hint for a blocked / non-http navigation. Replaces the old full-screen
  // JUMP dialog: the user asked for a small top-right notice instead.
  @Trace jumpHintUrl: string = ''; // Empty = no hint shown.
  jumpHintTimerId: number | undefined = undefined;

  constructor(myUi: meowUiHost, controller?: WebviewController, incognito: boolean = false) {
    this.myUi = myUi;
    // this.inSlimUA = !this.myUi.myLayout.wideMode;
    this.isIncognito = incognito;
    this.webStateId = this.refreshWebStateId();
    this.controller = controller;
  }

  // Statuses / getters

  get isLoading() {
    return this.progress != -1;
  }

  get isActive() {
    return this.node != undefined;
  }

  get oneLineDesc() {
    return `${this.title || 'Meow'}｜${this.domain}｜${this.myUi.windowAlias}`;
  }

  // Video sniffer

  /**
   * Record a sniffed media resource. Deduplicates by absolute URL.
   * @param url The media URL (absolute or relative to the current page).
   * @param kind 'video' | 'audio'.
   * @param label A display label (file name / path fragment).
   */
  addSniffedVideo(inputUrl: string, kind: string, label: string) {
    if (!inputUrl) return;
    if (this.isIncognito) return; // Never record sniffed media in incognito tabs.
    let abs = inputUrl;
    try {
      abs = url.URL.parseURL(inputUrl, this.url || '').toString();
    } catch (e) {
      abs = inputUrl;
    }
    if (this.sniffSeenUrls.has(abs)) return;
    this.sniffSeenUrls.add(abs);
    const displayLabel = label || videoLabelFromUrl(abs);
    this.sniffedVideos.push(new meowVideoSniffItem(abs, kind, displayLabel));
    // Surface the corner prompt once per page: if it is already open (or
    // dismissed by the user), leave it alone so new hits just accumulate
    // behind the count badge instead of re-popping the card.
    if (!this.showVideoSniffPrompt && !this.sniffPromptDismissed) {
      animateToImmediately(defaultAnimation(), () => {
        this.showVideoSniffPrompt = true;
      });
    }
    meow(`Video sniffed: [${abs}] (${kind})`, 'meowTabInfo][addSniffedVideo', meowLevel.INFO);
  }

  /**
   * Record a video-ish network response detected in onInterceptRequest.
   * @param url The request URL.
   * @param mimeType The response mime type (may be empty).
   */
  sniffFromResponse(url: string, mimeType: string) {
    if (!isVideoMimeType(mimeType)) return;
    this.addSniffedVideo(url, 'video', '');
  }

  /**
   * Record a media resource seen in onInterceptRequest, judged by URL only.
   *
   * OnInterceptRequestEvent exposes just the request, so there is no response
   * mime to test; the URL extension is the available signal. This is the one
   * channel that still fires for players hidden inside an iframe (maccms sites
   * whose player is a document.write'd <iframe> around AliPlayer) and for
   * streams hosted on a different domain than the page.
   * @param url The request URL.
   */
  sniffFromRequestUrl(url: string) {
    if (!url) return;
    if (!isDirectVideoUrl(url)) return;
    this.addSniffedVideo(url, 'video', '');
  }

  /**
   * Open the in-page video player overlay for a sniffed URL.
   * @param url The media URL.
   * @param title The display title (defaults to page title).
   */
  playSniffedVideo(url: string, title?: string) {
    // Pause the page's own videos first: otherwise the original stream keeps
    // playing (and fetching) underneath the overlay. Only on first open —
    // re-opening must not overwrite the __meowWasPlaying markers.
    if (!this.videoPlayerUrl) {
      this.safeRunJs(pageVideoPauseScript(), 'pageVideoPause');
    }
    this.videoPlayerUrl = url;
    this.videoPlayerTitle = title || this.title || '';
    this.playerTime = 0;
    this.playerDuration = 0;
    this.playerPaused = true;
    this.playerSeeking = false;
    this.playerRate = 1;
    animateToImmediately(defaultAnimation(), () => {
      this.showVideoSniffPrompt = false;
      this.sniffPanelOpen = false;
    });
  }

  /**
   * Open the sniffed-video list panel (corner prompt tap / sniffer button).
   */
  openSniffPanel() {
    animateToImmediately(defaultAnimation(), () => {
      this.sniffPanelOpen = true;
      this.showVideoSniffPrompt = false;
    });
  }

  /**
   * Close the sniffed-video list panel.
   */
  closeSniffPanel() {
    animateToImmediately(defaultAnimation(), () => {
      this.sniffPanelOpen = false;
    });
  }

  /**
   * Drop all sniffed entries and hide the corner prompt for this page.
   */
  clearSniffedVideos() {
    this.sniffedVideos = [];
    this.sniffSeenUrls = new Set<string>();
    animateToImmediately(defaultAnimation(), () => {
      this.showVideoSniffPrompt = false;
      this.sniffPanelOpen = false;
    });
  }

  /**
   * Dismiss the corner prompt for this page without clearing the list; the
   * sniffer button stays available to reopen the panel later.
   */
  dismissSniffPrompt() {
    this.sniffPromptDismissed = true;
    animateToImmediately(defaultAnimation(), () => {
      this.showVideoSniffPrompt = false;
    });
  }

  /**
   * Close the in-page video player overlay.
   */
  closeVideoPlayer() {
    // Resume the page videos playSniffedVideo paused (only the ones that
    // were playing), so closing the overlay returns the page to its state.
    if (this.videoPlayerUrl) {
      this.safeRunJs(pageVideoResumeScript(), 'pageVideoResume');
    }
    animateToImmediately(defaultAnimation(), () => {
      this.videoPlayerUrl = '';
      this.videoPlayerTitle = '';
      this.playerTime = 0;
      this.playerDuration = 0;
      this.playerPaused = true;
      this.playerSeeking = false;
      this.playerRate = 1;
      this.playerGesture = '';
      this.playerGestureValue = 0;
      this.playerSeekTarget = 0;
      this.playerSeekStart = 0;
    });
  }

  /**
   * Poll the player overlay's media state while it is open, so the custom
   * progress bar tracks playback. Started from MeowVideoPlayer's Web
   * onAppear; the page side is videoMediaBridgeScript, which publishes
   * `window.__meowMediaState`.
   */
  startPlayerMediaPolling() {
    if (this.playerPollingTimerId != undefined) return;
    this.playerPollingTimerId = setInterval(() => {
      this.pollPlayerMediaState();
    }, 250);
  }

  stopPlayerMediaPolling() {
    if (this.playerPollingTimerId == undefined) return;
    clearInterval(this.playerPollingTimerId);
    this.playerPollingTimerId = undefined;
  }

  /**
   * Read the media state the overlay's own Web published. The player Web has
   * its OWN controller (MeowVideoPlayer.playerController), so this polls
   * through that controller — the tab's `controller` points at the page web.
   */
  private pollPlayerMediaState() {
    if (!this.playerMediaController || !this.videoPlayerUrl) return;
    this.playerMediaController.runJavaScript('window.__meowMediaState || "";').then((raw: string) => {
      if (!raw) return;
      try {
        const s = JSON.parse(raw) as PlayerMediaState;
        this.playerDuration = s.d || 0;
        this.playerPaused = !!s.p;
        if (s.r && s.r > 0) this.playerRate = s.r;
        // Do not overwrite the position while the user is dragging the slider.
        if (!this.playerSeeking) this.playerTime = s.t || 0;
      } catch (e) {
        meow(`player media state parse failed: ${e} (raw=${raw})`, 'meowTabInfo][player', meowLevel.WARN);
      }
    }).catch((e: Error) => {
      meow(`pollPlayerMediaState failed: ${e?.message || e}`, 'meowTabInfo][player', meowLevel.WARN);
    });
  }

  /**
   * Seek the player overlay's video to `seconds`.
   */
  seekPlayerVideo(seconds: number) {
    if (!this.playerMediaController) return;
    this.playerTime = seconds;
    this.playerMediaController.runJavaScript(
      `(window.__meowMediaSeek ? window.__meowMediaSeek(${seconds}) : false);`
    ).catch((e: Error) => {
      meow(`seekPlayerVideo failed: ${e?.message || e}`, 'meowTabInfo][player', meowLevel.WARN);
    });
  }

  /**
   * Toggle play / pause of the player overlay's video.
   */
  togglePlayerVideo() {
    if (!this.playerMediaController) return;
    this.playerMediaController.runJavaScript(
      '(window.__meowMediaToggle ? window.__meowMediaToggle() : false);'
    ).catch((e: Error) => {
      meow(`togglePlayerVideo failed: ${e?.message || e}`, 'meowTabInfo][player', meowLevel.WARN);
    });
  }

  /**
   * Set the player volume (0..1) and mirror it into the <video> element via
   * the media bridge. Called from MeowVideoPlayer's right-half pan gesture.
   */
  setPlayerVolume(v: number) {
    this.playerVolume = Math.min(1, Math.max(0, v));
    if (!this.playerMediaController) return;
    this.playerMediaController.runJavaScript(
      `(window.__meowMediaVolume ? window.__meowMediaVolume(${this.playerVolume}) : false);`
    ).catch((e: Error) => {
      meow(`setPlayerVolume failed: ${e?.message || e}`, 'meowTabInfo][player', meowLevel.WARN);
    });
  }

  /**
   * Set the player playback rate and mirror it into the <video> element via
   * the media bridge. Called from MeowVideoPlayer's transport speed button.
   */
  setPlayerRate(r: number) {
    this.playerRate = Math.min(16, Math.max(0.0625, r));
    if (!this.playerMediaController) return;
    this.playerMediaController.runJavaScript(
      `(window.__meowMediaRate ? window.__meowMediaRate(${this.playerRate}) : false);`
    ).catch((e: Error) => {
      meow(`setPlayerRate failed: ${e?.message || e}`, 'meowTabInfo][player', meowLevel.WARN);
    });
  }

  /**
   * Grab a preview frame at `seconds` from the player's media bridge and hand
   * the resulting dataURL to `onFrame`. Used by the progress-bar long-press
   * preview. The JS side calls back via a registered global function.
   */
  grabPlayerFrame(seconds: number, onFrame: (dataUrl: string) => void) {
    const ctrl = this.playerMediaController;
    if (!ctrl) return;
    // Kick the grab; the JS side stores the resulting dataURL in
    // window.__meowFrameResult. ArkWeb's runJavaScript promise does not
    // reliably carry the resolved value back, so read the global instead.
    ctrl.runJavaScript(
      `(window.__meowMediaFrame ? window.__meowMediaFrame(${seconds}) : Promise.resolve(null));`
    ).catch(() => {});
    setTimeout(() => {
      ctrl.runJavaScript('window.__meowFrameB64 || ""').then((b64: string) => {
        if (b64 && b64.length > 100) onFrame(b64);
      }).catch((e: Error) => {
        meow(`grabPlayerFrame failed: ${e?.message || e}`, 'meowTabInfo][player', meowLevel.WARN);
      });
    }, 1500);
  }

  /**
   * Set the player brightness (0..1) and apply it to the window. Called from
   * MeowVideoPlayer's left-half pan gesture.
   */
  setPlayerBrightness(b: number) {
    this.playerBrightness = Math.min(1, Math.max(0, b));
    const apply = (w: window.Window): void => {
      try {
        w.setWindowBrightness(this.playerBrightness);
      } catch (e) {
        meow(`setPlayerBrightness failed: ${e}`, 'meowTabInfo][player', meowLevel.WARN);
      }
    };
    if (this.cachedBrightnessWindow) {
      apply(this.cachedBrightnessWindow);
      return;
    }
    try {
      window.getLastWindow(getContext(this)).then((w) => {
        this.cachedBrightnessWindow = w;
        apply(w);
      }).catch((e: Error) => {
        meow(`setPlayerBrightness failed: ${e?.message || e}`, 'meowTabInfo][player', meowLevel.WARN);
      });
    } catch (e) {
      meow(`setPlayerBrightness failed: ${e}`, 'meowTabInfo][player', meowLevel.WARN);
    }
  }

  /**
   * Reset all sniffer states. Called when navigating to a new page.
   */
  resetVideoSniffer() {
    this.sniffedVideos = [];
    this.sniffSeenUrls = new Set<string>();
    this.sniffPromptDismissed = false;
    this.sniffPanelOpen = false;
    this.showVideoSniffPrompt = false;
    this.videoPlayerUrl = '';
    this.videoPlayerTitle = '';
    this.playerTime = 0;
    this.playerDuration = 0;
    this.playerPaused = true;
    this.playerSeeking = false;
  }

  // Reader mode

  /**
   * Toggle the reader overlay for the current page.
   * Opens (extracting the article) when closed, closes when open.
   */
  toggleReader() {
    if (this.readerOpen) {
      this.closeReader();
      return;
    }
    this.openReader();
  }

  /**
   * Extract the article of the current page and open the reader overlay.
   * Paged articles (`?page=2` style) are pre-fetched and concatenated;
   * the overlay then shows page navigation.
   */
  openReader() {
    const ctrl = this.controller;
    if (!ctrl || !this.url || !readerEligible(this.url)) {
      meow(`openReader: not eligible (${this.url})`, 'meowTabInfo][reader', meowLevel.WARN);
      return;
    }
    this.readerLoading = true;
    meow(`openReader: extracting ${this.url}`, 'meowTabInfo][reader', meowLevel.INFO);
    ctrl.runJavaScript(readerPagedJs(8)).then((raw: string) => {
      this.readerLoading = false;
      if (!raw) {
        meow('openReader: empty extraction result', 'meowTabInfo][reader', meowLevel.WARN);
        return;
      }
      try {
        const out = JSON.parse(raw) as ReaderPagedResult;
        if (!out || !out.ok || out.parts.length === 0) {
          meow('openReader: extraction found no article', 'meowTabInfo][reader', meowLevel.WARN);
          return;
        }
        this.readerParts = out.parts;
        this.readerIndex = 0;
        this.readerTitle = this.title || out.parts[0].title || this.domain || '';
        animateToImmediately(defaultAnimation(), () => {
          this.readerOpen = true;
        });
        meow(`openReader: ${out.parts.length} page(s), title = [${this.readerTitle}]`, 'meowTabInfo][reader', meowLevel.INFO);
      } catch (e) {
        meow(`openReader: JSON.parse failed: ${e}`, 'meowTabInfo][reader', meowLevel.WARN);
      }
    }).catch((e: Error) => {
      this.readerLoading = false;
      meow(`openReader failed: ${e?.message || e}`, 'meowTabInfo][reader', meowLevel.WARN);
    });
  }

  /**
   * Close the reader overlay.
   */
  closeReader() {
    animateToImmediately(defaultAnimation(), () => {
      this.readerOpen = false;
    });
    this.readerParts = [];
    this.readerIndex = 0;
    this.readerTitle = '';
  }

  /**
   * Summarise the reader article with the configured LLM (#99-#101).
   * No-ops (leaves the summary empty) when the LLM is not configured.
   * The raw text of ALL parts is concatenated and truncated by llmSummarize.
   */
  readerSummarize() {
    if (this.readerSummaryLoading || this.readerParts.length === 0) {
      return;
    }
    if (!llmConfigured()) {
      meow('readerSummarize: LLM not configured (endpoint / model)', 'meowTabInfo][reader', meowLevel.WARN);
      return;
    }
    // Strip the article HTML into plain text for the prompt.
    let raw = '';
    for (const part of this.readerParts) {
      raw += (part.title ? part.title + '\n' : '') + part.html + '\n';
    }
    const text = raw.replace(/<[^>]+>/g, ' ').replace(/&nbsp;/g, ' ').replace(/\s+/g, ' ').trim();
    this.readerSummaryLoading = true;
    this.readerSummary = '';
    meow(`readerSummarize: sending ${text.length} chars to LLM`, 'meowTabInfo][reader', meowLevel.INFO);
    llmSummarize(this.readerTitle, text).then((summary) => {
      this.readerSummaryLoading = false;
      animateToImmediately(defaultAnimation(), () => {
        this.readerSummary = summary;
      });
      meow(`readerSummarize: done (${summary.length} chars)`, 'meowTabInfo][reader', meowLevel.INFO);
    }).catch((e: Error) => {
      this.readerSummaryLoading = false;
      meow(`readerSummarize failed: ${e?.message || e}`, 'meowTabInfo][reader', meowLevel.WARN);
    });
  }

  /**
   * Jump to a page of the paged article (clamped to bounds).
   */
  readerGoToPage(index: number) {
    if (this.readerParts.length === 0) return;
    this.readerIndex = Math.min(Math.max(index, 0), this.readerParts.length - 1);
  }

  readerNextPage() {
    this.readerGoToPage(this.readerIndex + 1);
  }

  readerPrevPage() {
    this.readerGoToPage(this.readerIndex - 1);
  }

  /**
   * Reset the reader for a new page navigation.
   */
  resetReader() {
    if (this.readerOpen) {
      this.closeReader();
    }
    this.readerLoading = false;
  }

  /**
   * Called when a link inside the reader overlay is clicked.
   * Closes the overlay and loads the target URL in this tab, so the reader
   * behaves like the page itself (click → navigate), instead of the link
   * dying inside the overlay Web that has no navigation of its own.
   */
  readerNavigate(url: string) {
    if (!url) {
      return;
    }
    meow(`readerNavigate: [${url}]`, 'meowTabInfo][reader', meowLevel.INFO);
    this.closeReader();
    this.myUi.myTabs.loadOnCurrentTab(url);
  }

  /**
   * Run JS on this tab's web with the two crash modes of ArkWeb handled.
   *
   * 1. The tab may already be destroyed (sleep() sets `controller` to
   *    undefined) while a queued setTimeout / setInterval callback still fires.
   * 2. `runJavaScript` REJECTS with 17100001 ("The WebviewController must be
   *    associated with a Web component") instead of throwing synchronously, so
   *    a plain try/catch does not help. An unhandled rejection kills the app,
   *    which is what made the browser crash right after closing a tab.
   *
   * Returns undefined when the call could not be made or failed.
   */
  safeRunJs(script: string, tag: string): Promise<string | undefined> {
    const ctrl = this.controller;
    if (!ctrl) return Promise.resolve(undefined);
    let p: Promise<string>;
    try {
      p = ctrl.runJavaScript(script);
    } catch (e) {
      meow(`runJs threw (${tag}): ${e}`, `meowTabInfo][${tag}`, meowLevel.WARN);
      return Promise.resolve(undefined);
    }
    return p.then((raw: string) => raw).catch((e: Error) => {
      meow(`runJs rejected (${tag}): ${e?.message || e}`, `meowTabInfo][${tag}`, meowLevel.WARN);
      return undefined;
    });
  }

  /**
   * Collect sniffed video URLs from the page via runJavaScript.
   * Called after page load completes. The injected page script
   * (videoSnifferScript) pushes results to `window.__meowVideoSnifferResults`;
   * this method reads and clears that array.
   *
   * This approach works across page navigations, unlike registerJavaScriptProxy
   * which loses its binding after navigation.
   */
  collectSniffedVideos() {
    if (!this.controller) return;
    meow('Collecting sniffed videos via runJavaScript.', 'meowTabInfo][collectSniffedVideos', meowLevel.INFO);
    // NOTE: a single expression on purpose. runJavaScript returns the
    // completion value of the LAST statement, so `JSON.stringify(...); arr = []`
    // would yield the reassigned (empty) array, not the JSON string.
    // Return the OBJECT (not JSON.stringify) — ArkWeb serializes objects
    // natively; returning a pre-stringified string gets double-quoted.
    this.safeRunJs(
      '(function(){ var r = window.__meowVideoSnifferResults || []; window.__meowVideoSnifferResults = []; return r; })();',
      'collectSniffedVideos'
    ).then((raw: string | undefined) => {
      if (!raw) return;
      try {
        const results = JSON.parse(raw) as SniffResult[];
        meow(`Got ${results.length} sniffed video(s).`, 'meowTabInfo][collectSniffedVideos', meowLevel.INFO);
        for (const r of results) {
          this.addSniffedVideo(r.url, r.kind || 'video', '');
        }
      } catch (e) {
        meow(`JSON.parse failed: ${e}`, 'meowTabInfo][collectSniffedVideos', meowLevel.WARN);
      }
    }).catch((e: Error) => {
      meow(`runJavaScript error: ${e?.message || e}`, 'meowTabInfo][collectSniffedVideos', meowLevel.WARN);
    });
  }

  /**
   * Debug: read the page's video-playback probe (written by videoSnifferScript)
   * and log it, so a stuck video is easy to diagnose from hilog.
   */
  logVideoProbe() {
    if (!this.controller) return;
    this.safeRunJs(
      'window.__meowVideoProbe || ""',
      'probe'
    ).then((raw: string | undefined) => {
      if (raw) meow(`PROBE video: ${raw}`, 'meowTabInfo][probe', meowLevel.INFO);
    });
  }

  /**
   * Uses a JavaScript run to get the REAL navigator.userAgent from the tab.
   * @returns The UA string.
   */
  async myUa() {
    let ua = '';
    try {
      const raw = await this.safeRunJs('navigator.userAgent', 'myUa');
      // raw 形如:  "Mozilla/5.0 ..."
      ua = JSON.parse(raw || ''); // Parse and get real string.
    } catch (e) {
      meow(`runJavaScript failed: ${e}`, 'meowTabInfo][myUa', meowLevel.ERROR);
      ua = '';
    }
    meow(`User agent is [${ua}]!`, 'meowTabInfo][myUa', meowLevel.WARN);
    return ua;
  }

  /**
   * Resolve a shortcut icon file path for this tab, with layered fallback.
   *
   * Layer 1 — the page's declared favicon (via getFavicon()).
   * Layer 2 — the well-known /favicon.ico at the page's origin.
   * Layer 3 — the App's own startIcon as last-resort fallback.
   *
   * @param context The UIAbilityContext for temp-file writes.
   * @returns The file-system path to a usable icon, or undefined if all layers fail.
   */
  async pathOfShortcutIcon(context: Context): Promise<string | undefined> {
    this.fetchingShortcutIcon = true;
    const tempDir = context.tempDir;
    const targetPath = `${tempDir}/shortcut_${util.generateRandomUUID()}.png`;

    // ── Layer 1: declared favicon ──
    let imgPixelMap: image.PixelMap | undefined;
    try {
      imgPixelMap = this.controller?.getFavicon();
    } catch (e) {
      meow(`favPm = this.controller?.getFavicon(); failed: ${e}`, 'resolveShortcutIcon', meowLevel.WARN);
    }
    if (imgPixelMap) {
      const p = await packToFileFromPixelMap(imgPixelMap, targetPath);
      if (p) {
        meow(`Shortcut icon resolved via getFavicon() → ${p}`, 'resolveShortcutIcon');
        this.fetchingShortcutIcon = false;
        return p;
      }
    }

    // ── Layer 2: /favicon.ico ──
    if (this.domain) {
      const icoUrl = `https://${this.domain}/favicon.ico`;
      const buf = await downloadFileHttp(icoUrl);
      if (buf && buf.byteLength > 0) {
        imgPixelMap = await icoArrayBufferToPixelMap(buf);
        if (imgPixelMap) {
          const p = await packToFileFromPixelMap(imgPixelMap, targetPath);
          imgPixelMap.release();
          if (p) {
            meow(`Shortcut icon resolved via const buf = await downloadFileHttp(icoUrl); → ${p}`, 'resolveShortcutIcon');
            this.fetchingShortcutIcon = false;
            return p;
          }
        }
      }
    }

    // ── Layer 3: App's own startIcon ──
    let drawableDesc: DrawableDescriptor | undefined;
    try {
      drawableDesc = (context as common.UIAbilityContext).resourceManager.getDrawableDescriptor($r('app.media.startIcon').id);
    } catch (e) {
      meow(`Layer-3 startIcon fallback failed: ${e}`, 'resolveShortcutIcon', meowLevel.ERROR);
    }
    if (drawableDesc) {
      try {
        imgPixelMap = drawableDesc.getPixelMap();
        const p = await packToFileFromPixelMap(imgPixelMap, targetPath);
        imgPixelMap.release();
        if (p) {
          meow(`Shortcut icon resolved via ctx.resourceManager.getDrawableDescriptor($r('app.media.startIcon').id); → ${p}`, 'resolveShortcutIcon');
          this.fetchingShortcutIcon = false;
          return p;
        }
      } catch (e) {
        meow(`Layer-3 startIcon fallback failed @ getPixelMap: ${e}`, 'resolveShortcutIcon', meowLevel.ERROR);
      }
    }

    // Give up.
    this.fetchingShortcutIcon = false;
    return undefined;
  }

  // LIFE CYCLES

  /**
   * Called when the tab is being closed.
   */
  /**
   * In-page search: run the query currently in the search box.
   * Results arrive asynchronously through onSearchResultReceive (WebNode).
   */
  searchInPage() {
    try {
      this.controller?.searchAllAsync(this.searchInputKey);
      this.isSearching = true;
      this.searchedSearchKey = this.searchInputKey || '';
      meow(`Submit in-page search for [${this.searchInputKey}]!`, 'meowTabInfo][searchInPage', meowLevel.INFO);
    } catch (e) {
      meow(`Failed to submit in-page search for [${this.searchInputKey}]: ${e}`, 'meowTabInfo][searchInPage', meowLevel.ERROR);
    }
  }

  /**
   * Jump to the previous match.
   */
  searchLast() {
    try {
      this.controller?.searchNext(false);
    } catch (e) {
      meow(`Failed to search last for [${this.searchedSearchKey}]: ${e}`, 'meowTabInfo][searchLast', meowLevel.ERROR);
    }
  }

  /**
   * Jump to the next match.
   */
  searchNext() {
    try {
      this.controller?.searchNext(true);
    } catch (e) {
      meow(`Failed to search next for [${this.searchedSearchKey}]: ${e}`, 'meowTabInfo][searchNext', meowLevel.ERROR);
    }
  }

  /**
   * Cancel the search and clear the highlights.
   */
  searchCancel() {
    try {
      this.controller?.clearMatches();
    } catch (e) {
      meow(`Failed to clear matches for [${this.searchedSearchKey}]: ${e}`, 'meowTabInfo][searchCancel', meowLevel.ERROR);
    }
    this.resetSearch();
  }

  /**
   * Feed a search result event (from onSearchResultReceive) into the state.
   * @param activeMatchOrdinal 0-based ordinal of the active match.
   * @param numberOfMatches Total matches found.
   * @param done True when the search operation finished.
   */
  onSearchResultReceive(activeMatchOrdinal: number, numberOfMatches: number, done: boolean) {
    this.searchResultIdx = activeMatchOrdinal;
    this.searchResultCount = numberOfMatches;
    if (done) {
      this.isSearching = false;
    }
  }

  /**
   * Drop all search state (tab close / new search).
   */
  resetSearch() {
    this.searchInputKey = '';
    this.searchedSearchKey = '';
    this.isSearching = false;
    this.searchResultIdx = -1;
    this.searchResultCount = 0;
  }

  onClose(preserveWebState: boolean = false) {
    clearTimeout(this.saveHistoryTimeoutId);
    clearTimeout(this.wsBackupReqTmId);
    redirectGuardClear(this);
    this.resetSearch(); // Drop any active in-page search with the tab.
    // Always purge the on-disk state files: an incognito tab may have written
    // some before being flagged, and normal tabs must leave no trace either.
    // Exception: a closed tab kept on the recently-closed stack preserves its
    // web state so that "reopen last closed tab" can restore it.
    if (!preserveWebState) {
      this.deleteWebState();
    }

    // Destroy the web node.
    if (this.isActive) {
      this.requestDestroyNode();
    }
  }

  /**
   * Request the web to destroy itself (Majorly its nodes).
   */
  requestDestroyNode() {
    this.node?.detachWeb();
    this.node?.dispose();
  }

  /**
   * Called be the receipient window's meowTabsBunch.
   * Includes some final stage preparations, before this.myUi is changed.
   */
  aboutToBeReceived() {
    clearTimeout(this.saveHistoryTimeoutId);
    clearTimeout(this.wsBackupReqTmId);
    this.deleteWebState();

    // ↓ Modified from closeTab() in meowTabsBunch.

    if (this.isActive) {
      this.node?.detachWeb();
      this.node?.rebuild();
    }

    if (this == this.myUi.myTabs.currentTab) {
      this.myUi.myTabs.currentTab = undefined;
    }

    // Now only one tab (The tab about to be dragged away)
    // So when it is dragged away, there won't be any left.
    // So clear the url field.
    if (this.myUi.myTabs.tabs.length == 1 && !this.myUi.addressBarFocused) {
      this.myUi.setAddressBarContent('', true, true);
    }
  }

  /**
   * Request this tab to sleep.
   */
  async requestSleep() {
    if (this.restoringWebState) {
      return;
    }
    if (!this.isActive) {
      return;
    }

    // Save current webstate
    await this.saveWebState('sleep');

    clearTimeout(this.saveHistoryTimeoutId);
    clearTimeout(this.wsBackupReqTmId);
    // The player poller runs on its own controller and would otherwise keep
    // firing at a web that no longer exists.
    this.stopPlayerMediaPolling();
    this.playerMediaController = undefined;
    if (this.probeTimerId != undefined) {
      clearInterval(this.probeTimerId);
      this.probeTimerId = undefined;
    }
    this.dismissJumpHint();
    this.requestDestroyNode();

    // setTimeout(() => {
    // animateToImmediately(defaultAnimation(), () => {
    this.saveHistoryTimeoutId = undefined;
    this.wsBackupReqTmId = undefined;

    // Clear objects.
    this.popupController = undefined;
    this.showingPopup = false;
    this.node = undefined;
    this.controller = undefined;

    // Mark
    this.restoringWebState = true;
    // });
    // }); // Use timeout to protect animation.
    // Give up animation in trade of safety.
  }

  // WEB STATES

  /**
   * Updates and also returns the new webstate id built based on current time.
   * @returns The ID.
   */
  refreshWebStateId() {
    this.webStateId = 'meow_' + Date.now().toString(16).padStart(16, '0');
    return this.webStateId;
  }

  /**
   * Tries to restore web state. Does nothing if no available state files exist.
   * @returns True if succeeded, false if failed.
   */
  async restoreWebState() {
    if (!this.restoringWebState) {
      return;
    }
    const statePath = `${this.myUi.myTabs.workingDir}/${this.webStateId}`;

    // Web state read fail, or too large. Load the URL (Give up history stack).
    const uaPath = `${this.myUi.myTabs.workingDir}/${this.webStateId}_ua`;
    const uaBuffer = await readArrayBuffer(uaPath);
    let ua: string | undefined;
    if (uaBuffer) {
      try {
        ua = fastbuffer.from(uaBuffer).toString(); // Set UA override
        this.overrideTabUA(ua);
      } catch (e) {
        meow(`Set initial UA failed: ${e}.`, 'meowTabInfo][restoreWebState', meowLevel.ERROR);
      }
    }

    // Read and restore web state.
    const arrayBuffer = await readArrayBuffer(statePath);
    if (arrayBuffer && arrayBuffer.byteLength < 512000) {
      const state = new Uint8Array(arrayBuffer);
      try {
        this.controller?.restoreWebState(state);
        meow(`this.controller?.restoreWebState(state) succeeded (${addUnitsToSize(arrayBuffer.byteLength)}).`, 'meowTabInfo][restoreWebState', meowLevel.WARN);
        return true;
      } catch (e) {
        meow(`this.controller?.restoreWebState(state) failed: ${e}.`, 'meowTabInfo][restoreWebState', meowLevel.ERROR);
      }
    }

    // Web state read fail, or too large. Load the URL (Give up history stack).
    const urlPath = `${this.myUi.myTabs.workingDir}/${this.webStateId}_url`;
    const urlBuffer = await readArrayBuffer(urlPath);
    if (urlBuffer) {
      try {
        this.url = fastbuffer.from(urlBuffer).toString();
        this.domain = domainOf(this.url);
        this.controller?.loadUrl(this.url);
        return true;
      } catch (e) {
        meow(`this.url = fastbuffer.from(urlBuffer).toString(); failed: ${e}.`, 'meowTabInfo][restoreWebState', meowLevel.ERROR);
      }
    }

    return false;
  }

  /**
   * Updates web state and save them to disk.
   * @returns True if succeeded, false if failed.
   */
  async saveWebState(sourceInfo: string = 'x') {
    if (!this.isActive) return false;
    if (this.restoringWebState) return false;
    if (this.isIncognito) return false; // Never persist web states of incognito tabs.

    const startTime = Date.now();

    let state: Uint8Array = new Uint8Array();
    const label = this.title || '';
    const url = this.url || '';
    if (this.controller && (url != '' || this.canBack || this.canForw)) {
      try {
        state = this.controller.serializeWebState();
      } catch (e) {
        meow(`this.controller?.serializeWebState() failed: ${e}. Put a new Uint8Array().`, `meowTabInfo][saveWebState][${sourceInfo}`, meowLevel.ERROR);
      }
    }

    const wDir = this.myUi.myTabs.workingDir;
    const statePath = `${wDir}/${this.webStateId}`;
    const labelPath = `${wDir}/${this.webStateId}_label`;
    const urlPath = `${wDir}/${this.webStateId}_url`;
    const uaPath = `${wDir}/${this.webStateId}_ua`;

    // NOTE: Notice that labelPath and urlPath both ends with letter 'l'!

    // The label file now carries the tab's grouping / pinning too, encoded as
    // `title|group|pinned`. Older files hold a bare title, which the reader
    // (loadAllStatesFromDir) still accepts — a title simply never contains '|'.
    const labelBlob = `${label}|${this.group}|${this.pinned ? '1' : '0'}`;

    let tasks = [
      saveHybridSafe(statePath, state.buffer, true),
      saveHybridSafe(labelPath, labelBlob, true),
      saveHybridSafe(urlPath, url, true),
    ];
    if (this.lockedOverrideUA == undefined) {
      // Remove UA from disk (if exist)
      tasks.push(unlinkFile(uaPath));
    } else {
      // Override UA set
      tasks.push(saveHybridSafe(uaPath, this.lockedOverrideUA, true));
    }
    await Promise.all(tasks);

    meow(`Saved webstate to disk:       [${label}](${url}) (${Date.now() - startTime} ms)`, `meowTabInfo][saveWebState][${sourceInfo}`, meowLevel.WARN);
    return true;
  }

  /**
   * Deletes web state and related files.
   * @returns True if succeeded, false if failed.
   */
  async deleteWebState() {
    const wDir = this.myUi.myTabs.workingDir;
    const statePath = `${wDir}/${this.webStateId}`;
    const labelPath = `${wDir}/${this.webStateId}_label`;
    const urlPath = `${wDir}/${this.webStateId}_url`;
    const uaPath = `${wDir}/${this.webStateId}_ua`;

    await Promise.all([
      unlinkFile(statePath),
      unlinkFile(labelPath),
      unlinkFile(urlPath),
      unlinkFile(uaPath)
    ]);
    return true;
  }

  // Events

  /**
   * BackupReq refers to the request to save webstates for a new loading page.
   * This is like a backup strategy, as in extreme cases, the web may fail to load and fail to trigger any onProgressChange events.
   */
  putBackupReq() {
    clearTimeout(this.wsBackupReqTmId);
    this.wsBackupReqTmId = setTimeout(() => {
      this.saveWebState('B').then(() => {
        this.wsBackupReqTmId = undefined;
      });
    }, 1500);
    const logTag = `meowTabInfo][putBackupReq][${this.wsBackupReqTmId}`;
    meow('WebState >', logTag, meowLevel.WARN);
    meow(`Request for backup WebState saving in ${1500} ms.`, logTag, meowLevel.WARN);
  }

  clearBackupReq(sourceInfo: string) {
    if (this.wsBackupReqTmId) {
      meow(`Cleared save webstate req.`, `meowTabInfo][clearBackupReq][${sourceInfo}][${this.wsBackupReqTmId}`);
      clearTimeout(this.wsBackupReqTmId);
      this.wsBackupReqTmId = undefined;
    }
  }

  /**
   * Updates the slim state and use the slim UA if possible.
   */
  updateSlimOrHostUA() {
    // Do nothing if the tab is already set an override UA.
    if (this.lockedOverrideUA != undefined) {
      this.inSlimUA = false;
      return;
    }

    // Set rule based UA if domain is in the specific rules.
    const rules = userAgentRuleList(); // [[domain, ua], [domain, ua], ...]
    let matchedRuleUA: string | undefined = undefined;
    for (const r of rules) {
      if (r[0] == this.domain) {
        matchedRuleUA = r[1];
        this.deSlim(matchedRuleUA);
        this.inHostUA = true;
        return;
      }
    }
    this.inHostUA = false;

    // Feature not enabled.
    if (!userAgent4SlimEnabled()) {
      this.deSlim();
      return;
    }

    // Change UA according to slim UA.
    if (this.myUi.myLayout.wideMode) {
      this.deSlim();
    } else {
      this.enSlim();
    }
  }

  /**
   * Exit SLIM mode and use the default UA.
   */
  private deSlim(targetUA?: string) {
    const ua = targetUA !== undefined ? targetUA : getCurrentAppUserAgent();
    this.inSlimUA = false;
    meow(`deSLIM! set UA to [${ua}]`, 'updateSlimUA', meowLevel.WARN);
    try {
      this.controller?.setCustomUserAgent(ua);
      this.uaInTheory = ua;
    } catch (e) {
      meow(`deSLIM Failed: ${e}`, 'updateSlimUA', meowLevel.ERROR);
    }
  }

  /**
   * Enter SLIM mode and use the specific UA.
   */
  private enSlim() {
    const ua4s = userAgent4Slim();
    this.inSlimUA = true;
    meow(`enSLIM! set UA to [${ua4s}]`, 'updateSlimUA', meowLevel.WARN);
    try {
      this.controller?.setCustomUserAgent(ua4s);
      this.uaInTheory = ua4s;
    } catch (e) {
      meow(`enSLIM Error setting slim UA: ${e}`, 'updateSlimUA', meowLevel.ERROR);
    }
  }

  getUrlTitleFromController() {
    try {
      const title = this.controller?.getTitle() || '';
      const url = this.controller?.getUrl() || '';
      const urlOld = this.url;
      // Filter blank page.
      if (url.startsWith('resource://')) {
        this.url = '';
        this.title = '';
      } else {
        this.url = url;
        this.title = title;
      }
      if (this.url != urlOld) {
        this.domain = domainOf(this.url);
      }
    } catch (e) {
      meow(`this.controller?.getTitle() failed: ${e}`, `meowTabInfo][getUrlTitleFromController`, meowLevel.ERROR);
    }
  }

  onPageBegin() {
    // Do things.

    // this.webScale = 100;
    this.progress = 0;
    this.pageEndWorkDone = false;
    this.endOfLoadTimestamp = Number.MAX_VALUE; // then later truely set by onPageEndLoadFinished

    // Apply this site's remembered zoom (per-site zoom memory).
    this.applyZoomMemory();

    // Reset the video sniffer for the new page.
    this.resetVideoSniffer();
    // Fresh script-declaration table: last page's DOMContentLoaded report
    // must not make this page's static scripts look like injections.
    resetOwnScripts();

    // Reset the reader overlay for the new page (its content is stale).
    this.resetReader();

    // NOTE: the redirect guard chain is intentionally NOT cleared here. A new
    // page usually means the previous redirect was followed, so clearing on
    // every onPageBegin would reset the chain and the loop/chain detection
    // (which counts navigations across pages) would never fire. The chain
    // expires by itself after CHAIN_WINDOW_MS; it is explicitly cleared when
    // the user starts a brand new navigation (meowTabsBunch.loadOnCurrentTab)
    // or closes the tab (onClose).
    this.redirectChainLength = redirectChainOf(this).urls().length;

    // If the browser is navigating directly to a video URL (e.g. .mp4),
    // ArkWeb renders it natively and the injected JS script does NOT run.
    // Detect this case from the URL pattern and add the video immediately.
    const newUrl = this.url || '';
    if (isDirectVideoUrl(newUrl)) {
      this.addSniffedVideo(newUrl, 'video', '');
    }

    // Update addressbar overlay
    this.myUi.requestShowAddressBarOverlay();

    // Web states.
    // This request here is more of a fallback / backup,
    // as some reaaally slow sites may not cause enough onProgress very quickly.
    // And in normal cases, this exact request is going to be cleared
    // by following requests triggered by onProgress and / or onPageEnd.
    if (!this.restoringWebState) {
      this.putBackupReq();
    }

    // Initial settings
    this.getUrlTitleFromController();

    // Update UA & settings
    this.updateSlimOrHostUA();
    this.updateWebSettings();
  }

  /**
   * Called on both onPageEnd and onLoadFinished.
   */
  onPageEndLoadFinished() {
    this.endOfLoadTimestamp = Date.now() + 5000; // Extend a few seconds.

    // Set the fake last saved history, so that won't punch duplicated histories.
    if (this.restoringWebState) {
      this.lastSavedHistoryEntries = [new meowHistoryEntry(this.title || '', this.url || '', Date.now())];
    }

    // Final update settings
    this.getUrlTitleFromController();
    this.updateWebSettings();
    this.reloadPermissionSettings(this.domain, this.url);

    // Second call for the same page (onLoadFinished after onPageEnd): the
    // deferred work below is already scheduled, so do not re-arm it.
    if (this.pageEndWorkDone) {
      setTimeout(() => {
        this.restoringWebState = false;
      });
      return;
    }
    this.pageEndWorkDone = true;

    // Collect sniffed videos from the page (after a short delay to let
    // the injected script's MutationObserver and periodic scan run).
    setTimeout(() => {
      this.collectSniffedVideos();
    }, 1000);

    // Password autofill: collect a submitted credential (if the page's submit
    // handler published one) and offer to save it; then run the restore pass
    // so a saved credential fills the password field.
    setTimeout(() => {
      this.checkPasswordSubmit();
      this.restorePassword();
    }, 800);

    // The page has reported its own script list by now: log it, so a player
    // that stays silent is easy to spot.
    logOwnScripts();

    // Ad cosmetic fallback: document-start injection did not take effect
    // on this site (flag never set), so inject once more at page end.
    setTimeout(() => {
      this.safeRunJs(adCosmeticDocumentStartScript(), 'adCosmetic');
    }, 800);

    // TEMP PROBE: dump what the player area actually contains.
    setTimeout(() => {
      this.safeRunJs(
        'JSON.stringify({ali: typeof window.Aliplayer, def: typeof window.define, ' +
        'defAmd: (window.define && window.define.amd) || null, ' +
        'aliKeys: (window.Aliplayer ? Object.keys(window.Aliplayer).slice(0,8) : null), ' +
        'prism: document.querySelectorAll("[class*=prism],[id*=prism]").length, ' +
        'vids: document.querySelectorAll("video").length, ' +
        'aliTags: document.querySelectorAll(\'script[src*="aliplayer"]\').length, ' +
        'aliPerfAll: (function(){var a=performance.getEntriesByName("https://g.alicdn.com/apsara-media-box/imp-web-player/2.20.1/aliplayer-min.js");var r=[];for(var i=0;i<a.length;i++){r.push({decoded:a[i].decodedBodySize,transfer:a[i].transferSize,initiator:a[i].initiatorType,status:a[i].responseStatus,dur:Math.round(a[i].duration)});}return r;})(), ' +
        'pageErrors: (window.__meowErrors || []).slice(0, 12), ' +
        'aliState: window.__meowAliState || null, ' +
        'fnTest: (function(){ try { return new Function("return this===window")(); } catch(e) { return "threw:" + e.message; } })(), ' +
        'evalTest: (function(){ try { return eval("1+1"); } catch(e) { return "threw:" + e.message; } })()})',
        'probe'
      ).then((raw: string | undefined) => {
        if (raw) meow(`PROBE player: ${raw}`, 'meowTabInfo][probe', meowLevel.INFO);
      });
    }, 3000);

    // Video playback probe: repeatedly log the page's video state so a stuck
    // video (MSE / Hls / error) is visible in hilog.
    if (this.probeTimerId != undefined) clearInterval(this.probeTimerId);
    let probeCount = 0;
    this.probeTimerId = setInterval(() => {
      probeCount++;
      this.logVideoProbe();
      if (probeCount >= 5) {
        clearInterval(this.probeTimerId);
        this.probeTimerId = undefined;
      }
    }, 2500);

    // Save history & web state
    this.tryPunchHistoryWebState(500, 'theEnd?');

    // This method would be called twice on both onPageEnd and onLoadFinished.
    // So we need a minimal timeout to delay the setting of this.restoringWebState,
    // So that both of the calls to punch history and webstate would be rejected.
    setTimeout(() => {
      this.restoringWebState = false;
    });
  }

  onTitle() {
    try {
      this.getUrlTitleFromController();
      this.syncUrlUI();

      // Save history & web state, majorly to update the title in history and the label of webstate.
      if (Date.now() < this.endOfLoadTimestamp) {
        this.tryPunchHistoryWebState(500, 'onTitle');
      }
    } catch (e) {
      meow(`this.controller?.getTitle() failed: ${e}`, `meowTabInfo][onTitle`, meowLevel.ERROR);
    }
  }

  /**
   * Fetches url and title from controller and syncs it to the UI.
   * Also calls to save web state and history.
   */
  onProgressChange() {
    try {
      const urlOld = this.url;
      const urlNew = this.controller?.getUrl();

      // No change.
      if (urlNew == urlOld) {
        return;
      }

      // Update allowed permissions.
      // Clear & reload the list if origin is new.
      const domainOld = this.domain;
      this.getUrlTitleFromController(); // Update class attributes.
      const domainNew = this.domain;
      if (domainOld != domainNew) {
        this.reloadPermissionSettings(domainNew, urlNew);
      }

      // Update Settings
      this.updateWebSettings();
      this.updateSlimOrHostUA();

      // Update info & UI
      this.syncUrlUI();

      meow(`onProgressChange: [${this.title}](${this.url})`, `meowTabInfo][onProgressChange`);
    } catch (e) {
      meow(`this.url = this.controller?.getUrl(); failed: ${e}`, `meowTabInfo][onProgressChange`, meowLevel.ERROR);
    }
  }

  /**
   * Reloads permission policies from settings.
   * @param domainNew The current latest domain.
   * @param urlNew The current latest url.
   */
  reloadPermissionSettings(domainNew: string | undefined, urlNew: string | undefined) {
    meow(`Reload Permissions for [${domainNew}]...`, 'meowTabInfo][onProgressChange', meowLevel.WARN);
    // Reset permissions
    this.allowedWebPermissions = [];
    this.autoDenyWebPermissions = [];
    this.sslPolicy = WebPermissionOption.ASK_EACH_TIME;
    this.geolocationPolicy = WebPermissionOption.ASK_EACH_TIME;
    this.screenCapturePolicy = WebPermissionOption.ASK_EACH_TIME;

    // Read site rules
    for (const sitePermissionOption of getMySettings().settingsData[89].value as [string, string][]) {
      if (belongsToDomain(urlNew || '', sitePermissionOption[0])) {
        // Domain match!
        // Auto Permits
        const permits = findAllIndices(sitePermissionOption[1], WebPermissionOption.AUTO_PERMIT);
        for (const entry of permits) {
          if (webPermissionProtectedResources.has(entry)) {
            // is one of Protected Resources
            const prt = webPermissionProtectedResources.get(entry);
            if (prt && !this.allowedWebPermissions.includes(prt)) {
              this.allowedWebPermissions.push(prt); // Mark Allowed.
            }
          } else if (entry == WebPermissionEntry.SSL_ERROR) {
            this.sslPolicy = WebPermissionOption.AUTO_PERMIT;
          } else if (entry == WebPermissionEntry.GEOLOCATION) {
            this.geolocationPolicy = WebPermissionOption.AUTO_PERMIT;
          } else if (entry == WebPermissionEntry.SCREEN_CAPTURE) {
            this.screenCapturePolicy = WebPermissionOption.AUTO_PERMIT;
          }
        }
        // Auto Denies
        const denies = findAllIndices(sitePermissionOption[1], WebPermissionOption.AUTO_DENY);
        for (const entry of denies) {
          if (webPermissionProtectedResources.has(entry)) {
            // is one of Protected Resources
            const prt = webPermissionProtectedResources.get(entry);
            if (prt && !this.autoDenyWebPermissions.includes(prt)) {
              this.autoDenyWebPermissions.push(prt);
            }
          } else if (entry == WebPermissionEntry.SSL_ERROR) {
            this.sslPolicy = WebPermissionOption.AUTO_DENY;
          } else if (entry == WebPermissionEntry.GEOLOCATION) {
            this.geolocationPolicy = WebPermissionOption.AUTO_DENY;
          } else if (entry == WebPermissionEntry.SCREEN_CAPTURE) {
            this.screenCapturePolicy = WebPermissionOption.AUTO_DENY;
          }
        }
      }
    }
  }

  /**
   * Try to punch a hole in the history tape!
   * Requests the meowHistorian to save a new history after a certain period of time.
   * Also requests a saving of web state!
   * @param timeout The timeout.
   */
  tryPunchHistoryWebState(timeout: number, sourceInfo: string) {
    if (this.restoringWebState) {
      meow(`Restoring web state, skipping history & webstate punch.`, 'meowTabInfo][tryPunchHistoryWebState');
      return;
    }
    if (this.isIncognito) {
      meow(`Incognito tab, skipping history & webstate punch.`, 'meowTabInfo][tryPunchHistoryWebState');
      return;
    }

    this.clearBackupReq(sourceInfo);

    // Clear timeouts.
    if (this.saveHistoryTimeoutId) {
      clearTimeout(this.saveHistoryTimeoutId);
      this.saveHistoryTimeoutId = undefined;
    }

    // Punch history.
    this.saveHistoryTimeoutId = setTimeout(() => {
      const logTag = `meowTabInfo][tryPunchHistoryWebState][${this.saveHistoryTimeoutId}`;
      let newEntry = new meowHistoryEntry(this.title || '', this.url || '', Date.now());
      const myHistory = AppStorageV2.connect(meowHistorian)!;

      // Find if duplicate
      // Traverse lastSavedHistoryEntries and see if there is duplicate urls
      const duplicateUrlEntries: meowHistoryEntry[] = []; // Duplicate URL, different TITLEs.
      let exactDuplicateTimestamp: number | undefined = undefined;
      for (const entry of this.lastSavedHistoryEntries) {
        if (entry.url == newEntry.url) {
          if (entry.title == newEntry.title) {
            exactDuplicateTimestamp = entry.time;
          } else {
            duplicateUrlEntries.push(entry);
          }
        }
      }

      // If no EXACT DUPLICATE entries, and ok to record history.
      if (exactDuplicateTimestamp == undefined && this.url && recordNewHistoryFromSettings()) {
        myHistory.pushHistory(newEntry).then(async () => {
          if (duplicateUrlEntries.length == 0) {
            // Completely NO DUPLICATE.
            // Is a completely NEW History.
            meow(`Punched History!   [${newEntry.title}](${newEntry.url})`, logTag, meowLevel.WARN);
          } else {
            // There exist some entries with duplicate URLs but different titles.
            // Retitle them IN PLACE (keeps timestamps & order) instead of
            // delete-then-readd, which used to lose the old positions.
            const titleByTime = new Map<number, string>();
            for (const entry of duplicateUrlEntries) {
              titleByTime.set(entry.time, newEntry.title);
            }
            await myHistory.retitleHistory(titleByTime);
            meow(`Update title:      [${duplicateUrlEntries}] => [${newEntry.title}]`, logTag, meowLevel.WARN);
          }
          // Record in last saves.
          this.lastSavedHistoryEntries.push(newEntry);
          if (this.lastSavedHistoryEntries.length > 10) {
            this.lastSavedHistoryEntries.shift();
          }
          // Broadcast sync UI.
          globalMessage(meowAppMessageType.HISTORY_ADDED);
        });
      } else {
        if (this.url && recordNewHistoryFromSettings()) {
          meow(`Rejected Duplicate.`, logTag);
        } else {
          meow(`Rejected empty URL or settings OFF.`, logTag);
        }
      }

      // WebState
      this.saveWebState(`${this.saveHistoryTimeoutId}`);
      this.saveHistoryTimeoutId = undefined;
    }, timeout);

    meow(`Punching: [${this.title}](${this.url}) in ${timeout} ms!`, `meowTabInfo][tryPunchHistoryWebState][${this.saveHistoryTimeoutId}][${sourceInfo}`);
  }

  /**
   * Sync the url of this tab to the address bar.
   * Also analyzes the new url and tries to shift to search keywords view (address bar) if possible.
   */
  syncUrlUI() {
    if (this.myUi.myTabs.currentTab != this) {
      return; // Not current tab.
    }

    // ENTER ME!

    // Update address bar
    if (!this.myUi.addressBarFocused) {
      const newUrl = this.url || '';
      if (this.myUi.addressBarContentMajor != newUrl) {
        this.myUi.setAddressBarContent(newUrl, true, true);
        this.myUi.tryAutoShift();
      }
    }

    // Update forward / backward
    try {
      this.canBack = this.controller?.accessBackward() || false;
      this.canForw = this.controller?.accessForward() || false;
    } catch (e) {
      meow(`this.controller?.accessBackward() / accessForward() failed: ${e}`, 'meowTabInfo][syncUrlUI', meowLevel.ERROR);
    }
  }

  /**
   * Updates the UI settings for the web.
   */
  updateWebSettings() {
    const oldForceDark = this.forceDark;
    const newForceDark = forceDark(this.url);
    if (oldForceDark != newForceDark) {
      this.forceDark = newForceDark;
      meow(`forceDark changed from [${oldForceDark}] to [${newForceDark}] for [${this.url}]!`, 'meowTabInfo][updateWebSettings');
    }

    const oldDisImage = this.xImage;
    const newDisImage = disableImages(this.url);
    if (oldDisImage != newDisImage) {
      this.xImage = newDisImage;
      meow(`xImage changed from [${oldDisImage}] to [${newDisImage}] for [${this.url}]!`, 'meowTabInfo][updateWebSettings');
    }

    const oldDisJS = this.xJS;
    const newDisJS = disableJS(this.url);
    if (oldDisJS != newDisJS) {
      this.xJS = newDisJS;
      meow(`xJS changed from [${oldDisJS}] to [${newDisJS}] for [${this.url}]!`, 'meowTabInfo][updateWebSettings');
    }

    this.updateWebZoomLevel();
  }

  /**
   * Remember the current zoom level for the current site (per-site memory).
   * Called after the zoom is applied, and when a page finishes loading —
   * by then the user may have used pinch-zoom, which never passes through
   * the zoom buttons.
   */
  rememberZoom() {
    const d = domainOf(this.url);
    if (d) {
      meowTabInfo.zoomMemory.set(d, this.zoomLevel);
    }
  }

  /**
   * Apply the remembered zoom of the current site (if any) and push it to the
   * web. Called from onPageBegin; the controller may not exist yet (first
   * navigation), in which case updateWebSettings -> updateWebZoomLevel runs
   * on the next begin and picks the memory up from there.
   */
  applyZoomMemory() {
    const d = domainOf(this.url);
    if (!d) return;
    const remembered = meowTabInfo.zoomMemory.get(d);
    if (remembered === undefined) return;
    if (remembered === this.zoomLevel) {
      // The record matches — still push it so a fresh web applies it.
      this.applyZoomLevel();
      return;
    }
    this.zoomLevel = remembered;
    meow(`applyZoomMemory: [${d}] remembered zoom ${remembered}`, 'meowTabInfo][applyZoomMemory');
    this.applyZoomLevel();
  }

  /**
   * Push this.zoomLevel to the web via AIPageCommand and remember it.
   */
  applyZoomLevel() {
    try {
      const command = `{ "method": "setZoomLevel", "params": { "zoomLevel": ${this.zoomLevel / 100} } }`;
      this.controller?.executeAIPageCommand(command).then((result) => {
        meow(`applyZoomLevel(${this.zoomLevel}) result = ${result}`, 'meowTabInfo][applyZoomLevel');
      }).catch((e: BusinessError) => {
        meow(`applyZoomLevel failed, error = ${e}`, 'meowTabInfo][applyZoomLevel', meowLevel.ERROR);
      });
    } catch (e) {
      meow(`applyZoomLevel execution failed, error = ${e}`, 'meowTabInfo][applyZoomLevel', meowLevel.ERROR);
    }
    this.rememberZoom();
  }

  /**
   * Updates the current web page zoom level using AIPageCommand, to this.zoomLevel.
   */
  async updateWebZoomLevel() {
    if (!this.controller) {
      return;
    }
    // Get current zoom level.
    try {
      await this.controller.executeAIPageCommand('{ "method": "getZoomLevel" }')
        .then((result) => {
          meow(`getZoomLevel result = ${result}`, 'meowTabInfo][updateWebZoomLevel');
          if (result) {
            const r: getZoomLevelResult = JSON.parse(result);
            if (r && typeof r.zoomLevel === 'number' && !Number.isNaN(r.zoomLevel)) {
              this.zoomLevel = Math.round(r.zoomLevel * 10) * 10;
              // Sync the per-site memory whenever the web reports its zoom
              // (covers pinch-zoom, which never goes through the buttons).
              this.rememberZoom();
            }
          }
        })
        .catch((e: BusinessError) => {
          meow(`getZoomLevel failed, error = ${e}`, 'meowTabInfo][updateWebZoomLevel', meowLevel.ERROR);
        });
    } catch (e) {
      meow(`executeAIPageCommand execution failed, error = ${e}`, 'meowTabInfo][updateWebZoomLevel', meowLevel.ERROR);
    }
  }

  // Operations

  refresh() {
    try {
      this.controller?.refresh();
    } catch (e) {
      meow(`this.controller?.refresh(); failed: ${e}`, 'meowTabInfo][refresh', meowLevel.ERROR);
    }
  }

  stop() {
    try {
      this.controller?.stop();
    } catch (e) {
      meow(`this.controller?.stop(); failed: ${e}`, 'meowTabInfo][stop', meowLevel.ERROR);
    }
  }

  /**
   * Go back.
   * @returns True if successful.
   */
  goBack() {
    try {
      if (this.controller?.accessBackward()) {
        this.controller?.backward();
        return true;
      }
    } catch (e) {
      meow(`this.controller?.back(); failed: ${e}`, 'meowTabInfo][goBack', meowLevel.ERROR);
    }
    return false;
  }

  goForward() {
    try {
      if (this.controller?.accessForward()) {
        this.controller?.forward();
        return true;
      }
    } catch (e) {
      meow(`this.controller?.forward(); failed: ${e}`, 'meowTabInfo][goForward', meowLevel.ERROR);
    }
    return false;
  }

  goHome() {
    try {
      if (userHomeUrl()) {
        this.controller?.loadUrl(userHomeUrl());
      } else {
        this.controller?.loadUrl('resource://rawfile/Meow.html');
      }
    } catch (e) {
      meow(`this.controller?.loadUrl(userHomeUrl()); failed: ${e}`, 'meowTabInfo][goHome', meowLevel.ERROR);
    }
  }

  // Web settings

  /**
   * Override tab user agent. If param is omitted, this would use the system default UA.
   * @param newUA The new user agent.
   */
  overrideTabUA(newUA: string = webview.WebviewController.getDefaultUserAgent()) {
    this.lockedOverrideUA = newUA;
    try {
      this.controller?.setCustomUserAgent(newUA);
      this.uaInTheory = newUA;
      this.saveWebState('WoofQuickUA');
      meow(`Override tab user agent to: ${newUA}`, 'meowTabInfo][overrideTabUA');
    } catch (e) {
      meow(`Failed: ${e}`, 'meowTabInfo][overrideTabUA', meowLevel.ERROR);
    }
  }

  // Requests

  onControllerAttached() {
    // Slim UA
    this.updateSlimOrHostUA();

    // Anti-hijack bridge: the page reports its own <script src> list.
    installAntiHijackBridge(this.controller!);

    // Ad blocker
    if (useAdBlock()) {
      try {
        this.controller!.enableAdsBlock(true);
      } catch (e) {
        meow(`enableAdsBlock failed: ${e}`, 'meowTabInfo][onControllerAttached', meowLevel.ERROR);
      }
    }

    // Set Default error page
    try {
      this.controller!.setErrorPageEnabled(true);
    } catch (e) {
      meow(`setErrorPageEnabled failed: ${e}`, 'meowTabInfo][onControllerAttached', meowLevel.ERROR);
    }

    // Set intelligent tracking prevention
    try {
      let itp = intelligentTrackingPrevention();
      this.controller!.enableIntelligentTrackingPrevention(itp);
      // meow(`ArkWeb Intelligent Tracking Prevention [${itp}]!`, 'meowTabInfo][onControllerAttached');
    } catch (e) {
      meow(`enableIntelligentTrackingPrevention error: ${e}`, 'meowTabInfo][onControllerAttached', meowLevel.ERROR);
    }

    // Set download delegate
    try {
      const delegate = getMyDawn().delegate;
      this.controller?.setDownloadDelegate(delegate);
      meow(`setDownloadDelegate for the new tab!`, 'meowTabInfo][onControllerAttached');
    } catch (e) {
      meow(`setDownloadDelegate error: ${e}`, 'meowTabInfo][onControllerAttached', meowLevel.ERROR);
    }

    // Anti-redirect / anti-hijack guard (blocks script-injected redirect hijackers)
    injectAntiHijackScript(this.controller!);

    // Restore if possible.
    // No effect for new tabs. Trust me :P
    this.restoreWebState().then(() => {
      if (!this.restoringWebState) {
        return; // Nothing to maintain in this case.
      }
      if (this.url == '' && !this.canBack && !this.canForw) {
        // Is Meow blank
        this.restoringWebState = false;
        meow(`Set this.restoringWebState = false; for a blank page!`, 'meowTabInfo][onControllerAttached');
      }
    });

    // First-attach repaint. A Web built via BuilderNode loads its `src`
    // while still detached (OnPause/hidden), so the first paint lands on a
    // hidden surface and the compositor presents only one stale frame after
    // the node is attached. A delayed re-navigation forces a fresh paint
    // once the node is visible. `loadUrl` is used instead of `refresh()`:
    // refresh() revalidates (304) but does not invalidate the presented
    // frame, leaving the tab black; a real navigation repaints. Only the
    // first attach is affected; switching between already-built tabs
    // repaints through OnContinue alone.
    if (!this.firstAttachRefreshed) {
      this.firstAttachRefreshed = true;
      if (this.url) {
        setTimeout(() => {
          // The re-navigation targets the URL the initial `src` load is
          // already on, so drop the guard chain first — otherwise the retry
          // is flagged as a `repeat` and left waiting on a jump hint.
          redirectGuardClear(this);
          this.controller?.loadUrl(this.url);
        }, 600);
      }
    }
  }

  requestLoad(event: OnLoadInterceptEvent) {
    // Intercept jumps
    let intercept = false;
    const url: string = event.data.getRequestUrl();
    const scheme = url.split(':')[0];
    if (!viewableSchemes.includes(scheme)) {
      intercept = true;
      // Ask for decision from the user to jump or not. Confirm → replay this
      // URL inside the tab; the tab is passed as the third param.
      meow(`Jump to [${url}]?`, 'meowTabInfo][requestload');
      this.showJumpHint(url);
    } else if (isFullPageUrl(url)) {
      // Dynamic VPN speed test: a fresh http(s) host that is not yet decided
      // gets a direct-vs-node timing race in the background, so a domain that
      // is faster locally stops riding the tunnel without needing a whitelist
      // entry.
      if (scheme === 'http' || scheme === 'https') {
        const host = domainOf(url);
        if (host) {
          getMyVpn().probeDomainSpeed(host);
        }
      }
      // Abnormal-redirect guard: detect loops (the same page requested again
      // within a short window) and endless chains (too many navigations in a
      // row). A blocked URL is remembered and replayed when the user lets the
      // page pass (see onRedirectPassed).
      const verdict = redirectGuardVerdict(this, url);
      if (verdict !== 'none') {
        const chain = redirectChainOf(this);
        intercept = true;
        this.pendingRedirectUrl = url;
        this.redirectChainLength = chain.urls().length;
        meow(`Blocked redirect [${verdict}] → [${url}] (${describeRedirectChain(chain)})`, 'meowTabInfo][requestload');
        // Small corner hint instead of the old full-screen dialog.
        this.showJumpHint(url);
      } else {
        this.redirectChainLength = redirectChainOf(this).urls().length;
      }
    }
    return intercept;
  }

  /**
   * Show the small top-right hint for a navigation the guard blocked.
   * Auto-hides after `ms`; calling again restarts the timer.
   */
  showJumpHint(url: string, ms: number = 6000) {
    // The same target is often requested over and over (a page retrying a
    // magnet / tel link, a redirect loop). Re-showing it would restart the
    // timer forever and read as a duplicated hint, so keep the current one.
    if (this.jumpHintUrl.toLowerCase() === url.toLowerCase()) {
      return;
    }
    this.jumpHintUrl = url;
    if (this.jumpHintTimerId != undefined) clearTimeout(this.jumpHintTimerId);
    this.jumpHintTimerId = setTimeout(() => {
      this.jumpHintUrl = '';
      this.jumpHintTimerId = undefined;
    }, ms);
  }

  /**
   * The hint's "let it through" action. A blocked in-page navigation is replayed
   * in this tab; a non-http scheme (magnet / tel / …) has no in-page meaning, so
   * it is handed to the system instead.
   */
  acceptJumpHint() {
    const url = this.jumpHintUrl;
    this.dismissJumpHint();
    if (!url) {
      return;
    }
    if (viewableSchemes.includes(url.split(':')[0])) {
      this.pendingRedirectUrl = url;
      this.onRedirectPassed();
    } else {
      jumpExternalUri(url, getContext(this) as common.UIAbilityContext);
    }
  }

  dismissJumpHint() {
    if (this.jumpHintTimerId != undefined) {
      clearTimeout(this.jumpHintTimerId);
      this.jumpHintTimerId = undefined;
    }
    this.jumpHintUrl = '';
  }

  onRedirectPassed() {
    const pending = this.pendingRedirectUrl;
    this.pendingRedirectUrl = '';
    if (!pending) {
      return;
    }
    try {
      this.controller?.loadUrl(pending);
    } catch (e) {
      meow(`Replay blocked redirect [${pending}] failed: ${e}`, 'meowTabInfo][onRedirectPassed', meowLevel.ERROR);
    }
  }

  requestActivateContent() {
    this.myUi.myTabs.switchTo(this);
    meow(`Activate! ${this.url}`, 'WebNode][onActivateContent');
  }

  requestExit() {
    const myTabs = this.myUi.myTabs;
    myTabs.closeTab(myTabs.tabs.indexOf(this));
    this.popupController = undefined;
    meow(`Exit! ${this.url}`, 'WebNode][onWindowExit');
  }

  requestNewTab(url: string, controller: WebviewController, delaySwitch: boolean = false) {
    animateToImmediately(defaultAnimation(), () => {
      // A window opened from a private tab is private too, otherwise the
      // popup would silently start recording history and web states.
      const incognito = this.isIncognito;
      this.myUi.myTabs.newTabBare(url, controller, delaySwitch, incognito);
      if (incognito) {
        enterIncognitoCookies();
      }
    });
  }

  requestNewPopup(event: OnWindowNewEvent) {
    // Show dialog.
    if (!this.popupController) {
      this.popupController = new webview.WebviewController();
    }

    animateToImmediately(defaultAnimation(), () => {
      this.showingPopup = true;
      event.handler.setWebController(this.popupController);
    });
  }

  requestFullScreen(event: FullScreenEnterEvent) {
    this.myUi.webFullscreenHandler?.exitFullScreen(); // Exit current handler.
    this.myUi.webFullscreenHandler = event.handler;
    if (this.myUi.fullscreenStatus == meowUiFullscreenStatus.NONE) {
      this.myUi.fullscreenFull();
    }
  }

  requestFullScreenExit() {
    this.myUi.webFullscreenHandler?.exitFullScreen();
    this.myUi.webFullscreenHandler = undefined;
    this.myUi.fullscreenExit();
  }

  requestAlert(event: OnAlertEvent) {
    requestDialog(this.myUi.myDialog, openDialogRequestType.ALERT, event, true);
    return true;
  }

  requestConfirm(event: OnConfirmEvent) {
    requestDialog(this.myUi.myDialog, openDialogRequestType.CONFIRM, event, true);
    return true;
  }

  requestPrompt(event: OnPromptEvent) {
    requestDialog(this.myUi.myDialog, openDialogRequestType.PROMPT, event, true);
    return true;
  }

  requestSslError(event: SslErrorEvent) {
    if (event) {
      if (this.sslPolicy == WebPermissionOption.AUTO_PERMIT) {
        event.handler.handleConfirm();
      } else if (this.sslPolicy == WebPermissionOption.AUTO_DENY) {
        event.handler.handleCancel();
      } else {
        // Ask each time
        requestDialog(this.myUi.myDialog, openDialogRequestType.SSL_ERROR, event, true);
      }
    }
  }

  async requestWebPermissions(event: OnPermissionRequestEvent, context: common.UIAbilityContext) {
    // Privacy #114: when per-site memory is on, a prior grant for this origin
    // auto-allows the same resources without re-asking.
    const rememberSites = getMySettings().settingsData[114].value as boolean;
    const origin = domainOf(this.url || '');
    const siteMem = rememberSites && origin ? sitePermissionMemory.get(origin) : undefined;
    // Check if some permissions are already allowed / auto denied
    let needFurtherAsk = false;
    const allowBasket: string[] = [];
    for (const prt of event.request.getAccessibleResource()) { // prt for 'Protected Resource Type'
      if (this.allowedWebPermissions.includes(prt) || (siteMem && siteMem.includes(prt))) {
        // Auto allow
        allowBasket.push(prt);
      } else if (this.autoDenyWebPermissions.includes(prt)) {
        // Auto deny, do nothing
      } else {
        needFurtherAsk = true;
      }
    }
    if (!needFurtherAsk) {
      await requestUserPermissionFromProtectedResourceTypes(context, allowBasket);
      event.request.grant(allowBasket);
      meow(`Directly granted: [${allowBasket.join(', ')}]`, 'meowTabInfo][requestWebPermissions', meowLevel.WARN);
      return;
    }
    // Need further ask (new, not formerly allowed permissions), request a dialog.
    requestDialog(this.myUi.myDialog, openDialogRequestType.WEB_PERMISSIONS, [event, this, rememberSites, origin], true);
  }

  requestScreenCapture(event: OnScreenCaptureRequestEvent) {
    if (this.screenCapturePolicy == WebPermissionOption.AUTO_PERMIT) {
      event.handler.grant({ captureMode: WebCaptureMode.HOME_SCREEN });
    } else if (this.screenCapturePolicy == WebPermissionOption.AUTO_DENY) {
      event.handler.deny();
    } else {
      // Ask each time
      requestDialog(this.myUi.myDialog, openDialogRequestType.SCREEN_CAPTURE, event, true);
    }
  }

  async requestGeolocation(event: OnGeolocationShowEvent, context: common.UIAbilityContext) {
    if (this.geolocationPolicy == WebPermissionOption.AUTO_PERMIT) {
      await requestUserPermission(context, ['ohos.permission.LOCATION', 'ohos.permission.APPROXIMATELY_LOCATION']);
      event.geolocation.invoke(event.origin, true, false);
    } else if (this.geolocationPolicy == WebPermissionOption.AUTO_DENY) {
      event.geolocation.invoke(event.origin, false, false);
    } else {
      // Ask each time
      requestDialog(this.myUi.myDialog, openDialogRequestType.WEB_GEOLOCATION, event, true);
    }
  }

  /**
   * Request client (SSL) authentication.
   * Adapted from https://developer.huawei.com/consumer/cn/doc/harmonyos-references/arkts-basic-components-web-events#onverifypin22
   *
   * @param event The OnClientAuthenticationEvent.
   */
  requestClientAuthentication(event: OnClientAuthenticationEvent) {
    // 收到客户端证书请求事件
    meow(`onClientAuthenticationRequest!`, 'requestClientAuthentication');
    let certTypes: Array<certificateManagerDialog.CertificateType> = [
      certificateManagerDialog.CertificateType.CREDENTIAL_UKEY,
      certificateManagerDialog.CertificateType.CREDENTIAL_USER,
      certificateManagerDialog.CertificateType.CREDENTIAL_APP,
    ];
    let certPurpose: certificateManager.CertificatePurpose = certificateManager.CertificatePurpose.PURPOSE_ALL;
    // 调用证书管理，打开证书选择框
    certificateManagerDialog.openAuthorizeDialog(UIContext.getCallingScopeUIContext()?.getHostContext(), { certTypes: certTypes, certPurpose: certPurpose })
      .then((data: certificateManagerDialog.CertReference) => {
        meow(`openAuthorizeDialog request cred auth success`, 'requestClientAuthentication');
        // This is bad. HarmonyOS has multiple sets of enums to represent credential / certificate types...
        const typeMap = new Map<certificateManagerDialog.CertificateType, CredentialType>([
          [certificateManagerDialog.CertificateType.CREDENTIAL_UKEY, CredentialType.CREDENTIAL_UKEY],
          [certificateManagerDialog.CertificateType.CREDENTIAL_USER, CredentialType.CREDENTIAL_USER],
          [certificateManagerDialog.CertificateType.CREDENTIAL_APP, CredentialType.CREDENTIAL_APP],
        ]);
        const type = typeMap.get(data.certType) ?? CredentialType.CREDENTIAL_UKEY;
        try {
          event.handler.confirm(data.keyUri, type);
        } catch (e) {
          meow(`event.handler.confirm(data.keyUri, ${type}); failed, err: ${JSON.stringify(e)}`, 'requestClientAuthentication', meowLevel.ERROR);
        }
      }).catch((err: BusinessError) => {
        // Note that if no certificate is available on the device, this would throw ↓ and this is normal. Just install a certificate and the dialog would show.
        // 29700001: Internal error. Possible causes: 1. IPC communication failed; 2. Memory operation error; 3. File operation error.
        meow(`openAuthorizeDialog request cred auth failed, err: ${JSON.stringify(err)}`, 'requestClientAuthentication', meowLevel.ERROR);
        try {
          event.handler.cancel();
        } catch (_) {
          /* best effort */
        }
      });
  }

  /**
   * Request PIN verification.
   * Adapted from https://developer.huawei.com/consumer/cn/doc/harmonyos-references/arkts-basic-components-web-events#onverifypin22
   *
   * @param event The VerifyPinEvent.
   */
  requestVerifyPin(event: VerifyPinEvent) {
    // 收到PIN码认证请求事件
    meow(`onVerifyPin`, 'requestVerifyPin');
    // 调用证书管理，打开PIN码输入框
    certificateManagerDialog.openUkeyAuthDialog(UIContext.getCallingScopeUIContext()?.getHostContext(), { keyUri: event.identity })
      .then(() => {
        // 通知webPIN码认证成功
        meow(`onVerifyPin success`, 'requestVerifyPin');
        event.handler.confirm(PinVerifyResult.PIN_VERIFICATION_SUCCESS);
      }).catch((err: BusinessError) => {
        // 通知webPIN码认证失败
        meow(`onVerifyPin fail ${err}`, 'requestVerifyPin', meowLevel.ERROR);
        event.handler.confirm(PinVerifyResult.PIN_VERIFICATION_FAILED);
      });
  }

  requestHttpAuth(event: OnHttpAuthRequestEvent) {
    if (event.handler.isHttpAuthInfoSaved()) {
      meow(`HttpAuthInfo saved, skip`, 'requestHttpAuth', meowLevel.WARN);
      return;
    }

    requestDialog(this.myUi.myDialog, openDialogRequestType.HTTP_AUTH, event, true);
  }

  // ---- Password autofill ----

  /**
   * Reads `window.__meowPasswordSubmit` (published by passwordAutofill.ets on
   * form submit). When a credential was typed, offers to save it in the
   * password vault unless the vault already holds this domain.
   */
  checkPasswordSubmit() {
    this.safeRunJs(
      '(function(){ var s = window.__meowPasswordSubmit; var inst = !!window.__meowPasswordAutofillInstalled; var bridge = !!window.__meowPasswordBridge; var dbg = window.__meowPasswordSubmitDebug || 0; var clk = window.__meowPasswordClickDebug || 0; var fd = window.__meowPasswordFormDebug || 0; var ran = window.__meowPasswordScriptRan || 0; var mark = window.__meowPasswordPageMark || String(); var probe = 0; var lm = String(); var perr = String(); try { probe = parseInt(localStorage.getItem("__meowProbe") || "0", 10); lm = localStorage.getItem("__meowLoadMark") || "null"; } catch (e) { lm = "throw"; } try { perr = window.__meowProbeErr || "none"; } catch (e) { perr = "throw"; } var ttl = String(); var hasBody = 0; var sync = String(); var dsm = String(); var pm2 = String(); try { ttl = document.title; hasBody = document.body ? 1 : 0; sync = localStorage.getItem("__meowProbeSync") || "null"; dsm = localStorage.getItem("__meowDsMark") || "null"; pm2 = window.__meowPageMark2 || "none"; } catch (e) { ttl = "throw"; sync = "throw"; dsm = "throw"; pm2 = "throw"; } var dspm = String(); var dsf = String(); try { dspm = window.__meowDsSeesPageMark || "none"; dsf = window.__meowDsSeesForm || "none"; } catch (e) { dspm = "throw"; dsf = "throw"; } var dsm2 = String(); var ps = String(); try { dsm2 = window.__meowDsSeesPageMark2 || "none"; ps = localStorage.getItem("__meowPageSync") || "null"; } catch (e) { dsm2 = "throw"; ps = "throw"; } var plm = String(); var psn = String(); var dsplm = String(); try { plm = localStorage.getItem("__meowPageLoadMark") || "null"; psn = localStorage.getItem("__meowPageSyncNow") || "null"; dsplm = window.__meowDsSeesPageLoadMark || "none"; } catch (e) { plm = "throw"; psn = "throw"; dsplm = "throw"; } return JSON.stringify({inst: inst, bridge: bridge, s: s ? 1 : 0, dbg: dbg, clk: clk, fd: fd, ran: ran, mark: mark, probe: probe, lm: lm, perr: perr, ttl: ttl, body: hasBody, sync: sync, dsm: dsm, pm2: pm2, dspm: dspm, dsf: dsf, dsm2: dsm2, ps: ps, plm: plm, psn: psn, dsplm: dsplm}); })();',
      'passwordProbe'
    ).then((raw: string | undefined) => {
      meow(`passwordProbe raw=${raw}`, 'meowTabInfo][checkPasswordSubmit', meowLevel.INFO);
    });
    this.safeRunJs(
      '(function(){ var s = window.__meowPasswordSubmit; window.__meowPasswordSubmit = null; return s ? JSON.stringify(s) : ""; })();',
      'passwordSubmit'
    ).then((raw: string | undefined) => {
      meow(`passwordSubmit raw=${raw}`, 'meowTabInfo][checkPasswordSubmit', meowLevel.INFO);
      if (!raw) return;
      try {
        const cred = JSON.parse(raw) as PasswordCred;
        if (!cred.pass) return;
        const domain = this.domain || '';
        if (!domain) return;
        const vault = AppStorageV2.connect(meowPasswordVault);
        if (vault && vault.findForDomain(domain)) {
          return; // Already saved for this domain: no offer.
        }
        this.passwordOfferUser = cred.user || '';
        this.passwordOfferPass = cred.pass;
        this.passwordOfferDomain = domain;
        meow(`Password offer ready for ${domain}.`, 'meowTabInfo][checkPasswordSubmit', meowLevel.INFO);
      } catch (e) {
        meow(`checkPasswordSubmit parse failed: ${e}`, 'meowTabInfo][checkPasswordSubmit', meowLevel.WARN);
      }
    });
  }

  /**
   * Fills the password field of the page's sign-in form with the vault
   * credential of the current domain, if any.
   */
  restorePassword() {
    const vault = AppStorageV2.connect(meowPasswordVault);
    if (!vault) return;
    const domain = this.domain || '';
    const entry = vault.findForDomain(domain);
    if (!entry || !entry.pass) return;
    const pass = entry.pass.replace(/\\/g, '\\\\').replace(/'/g, "\\'");
    this.safeRunJs(
      `(function(){ var b = window.__meowPasswordBridge; if (b && typeof b.fill === 'function') { b.fill('${domain}', '${pass}'); return 'ok'; } return ''; })();`,
      'passwordRestore'
    );
  }

  /**
   * Saves the pending offer into the vault and clears it.
   */
  acceptPasswordOffer() {
    const vault = AppStorageV2.connect(meowPasswordVault);
    if (vault && this.passwordOfferPass) {
      vault.save(this.passwordOfferDomain, this.passwordOfferUser, this.passwordOfferPass);
    }
    this.passwordOfferUser = '';
    this.passwordOfferPass = '';
    this.passwordOfferDomain = '';
  }

  /**
   * Dismisses the pending offer without saving.
   */
  dismissPasswordOffer() {
    this.passwordOfferUser = '';
    this.passwordOfferPass = '';
    this.passwordOfferDomain = '';
  }

  // Whole-page screenshot
  private capturingWholePage: boolean = false;

  /**
   * Captures the whole page as a screenshot and saves it to the album.
   *
   * Uses ArkWeb's whole-page drawing snapshot (`webPageSnapshot`), which
   * renders the full page height instead of only the visible viewport. The
   * image is packed to a temp PNG, handed to the album save dialog, then the
   * temp file is cleaned up.
   */
  async captureWholePage(): Promise<void> {
    const ctrl = this.controller;
    if (!ctrl) {
      meow('Rejected: controller is undefined', 'meowTabInfo][captureWholePage', meowLevel.WARN);
      return;
    }
    if (this.capturingWholePage) {
      return; // Already capturing.
    }
    const context = UIContext.getLastFocusedUIContext()?.getHostContext() as common.UIAbilityContext | undefined;
    if (!context) {
      meow('Rejected: host context is undefined', 'meowTabInfo][captureWholePage', meowLevel.WARN);
      return;
    }
    this.capturingWholePage = true;
    // Enable whole-page rendering so the snapshot covers the full page height.
    try {
      webview.WebviewController.enableWholeWebPageDrawing();
    } catch (e) {
      meow(`enableWholeWebPageDrawing failed: ${e}`, 'meowTabInfo][captureWholePage', meowLevel.WARN);
    }
    const fileName = snapshotFileName(this.title, this.url);
    const tempPath = `${context.tempDir}/${fileName}`;
    let pixelMap: image.PixelMap | undefined;
    try {
      const result: webview.SnapshotResult = await new Promise((resolve, reject) => {
        ctrl.webPageSnapshot({ id: `meow_${Date.now()}` }, (err, res) => {
          if (err) {
            reject(err);
          } else {
            resolve(res);
          }
        });
      });
      if (!result || !result.status || !result.imagePixelMap) {
        meow(`Snapshot failed or empty: ${JSON.stringify(result)}`, 'meowTabInfo][captureWholePage', meowLevel.ERROR);
        toast('截图失败', UIContext.getLastFocusedUIContext());
        return;
      }
      pixelMap = result.imagePixelMap;
      const packed = await packToFileFromPixelMap(pixelMap, tempPath);
      if (!packed) {
        meow(`Failed to pack snapshot to ${tempPath}`, 'meowTabInfo][captureWholePage', meowLevel.ERROR);
        toast('截图失败', UIContext.getLastFocusedUIContext());
        return;
      }
      const ok = await saveImageToAlbum(tempPath, context);
      if (ok) {
        meow(`Whole-page snapshot saved: ${tempPath}`, 'meowTabInfo][captureWholePage', meowLevel.INFO);
        toast('整页截图已保存', UIContext.getLastFocusedUIContext());
      } else {
        meow(`Album save cancelled or failed: ${tempPath}`, 'meowTabInfo][captureWholePage', meowLevel.WARN);
      }
    } catch (e) {
      meow(`captureWholePage failed: ${e}`, 'meowTabInfo][captureWholePage', meowLevel.ERROR);
      toast('截图失败', UIContext.getLastFocusedUIContext());
    } finally {
      pixelMap?.release();
      await unlinkFile(tempPath);
      this.capturingWholePage = false;
    }
  }
}
