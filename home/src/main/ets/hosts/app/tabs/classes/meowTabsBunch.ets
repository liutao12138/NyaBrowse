import lazy { unifiedDataChannel } from "@kit.ArkData";
import lazy { fastbuffer } from "@kit.ArkTS";
import lazy { AppStorageV2, UIContext } from "@kit.ArkUI";
import lazy { webview } from "@kit.ArkWeb";
import lazy { meow, meowLevel } from "../../../../catstypicalframework/utils/catsLogger";
import lazy { listFilesUnderDir, readArrayBuffer, saveHybridSafe } from "../../../../catstypicalframework/utils/storage";
import lazy { domainOf } from "../../../../catstypicalframework/utils/url";
import lazy { archiveWeb, printWeb } from "../../../../catstypicalframework/utils/web";
import { maximumWebScaleLevel, minimumWebScaleLevel } from "../../../../components/constants";
import lazy { defaultAnimation } from "../../../../components/settings";
import { meowUiHost } from "../../../system/windows/classes/meowUiHost";
import lazy { getCreateMyApp } from "../../../system/windows/scripts/helpers";
import lazy { getAllWindowIds } from "../../../system/windows/scripts/multiwindows";
import { applyAdBlockerExceptions, applyEasyListFromDisk } from "../scripts/adBlocker";
import { loadElementGuard } from "../scripts/elementGuard";
import { useAdBlock } from "../settings";
import { applyThirdPartyCookies } from "../scripts/cookies";
import { countIncognitoTabs, enterIncognitoCookies, scrubIncognitoTraces } from "../scripts/incognito";
import lazy { redirectGuardClear } from "../scripts/redirectGuard";
import lazy { applyUserAgentFromSettings } from "../scripts/userAgents";
import { meowTabInfo } from "./meowTabInfo";
import lazy { TabNodeController } from "./WebNode";

/**
 * The Unified Type name of meowTabInfo items.
 * This is used to verify the dropped items to the window.
 */
export const meowTabInfoUnifiedType = 'ApplicationDefined.meowTabInfo.flag';

@ObservedV2
export class meowTabsBunch {
  uiContext: UIContext;
  myUi: meowUiHost;
  static initialized: boolean = false;
  @Trace tabs: meowTabInfo[] = [];
  @Trace currentTab: meowTabInfo | undefined = undefined;
  /**
   * Whether the most recently closed / active tab was a private one.
   * Lets a new tab keep the user's browsing mode after they closed their last
   * private tab and then typed a URL. Reset as soon as a normal tab is created.
   */
  lastSeenIncognito: boolean = false;
  /**
   * Stack of recently closed tabs (most recent last), used by "reopen last closed tab".
   * A closed tab keeps its web-state files on disk (its node is disposed, the
   * state is NOT deleted), so reopening is just: new tab with the same
   * webStateId, marked as restoring.
   */
  @Trace recentlyClosed: meowTabInfo[] = [];
  static readonly MAX_RECENTLY_CLOSED: number = 10;
  // Promise lock
  private static initPromise: Promise<void> | undefined = undefined;

  constructor(uiContext: UIContext, myUi: meowUiHost) {
    this.uiContext = uiContext;
    this.myUi = myUi;
  }

  static async init() {
    if (meowTabsBunch.initialized) return;
    if (meowTabsBunch.initPromise) return meowTabsBunch.initPromise;

    meowTabsBunch.initPromise = (async () => {
      const startTime = Date.now();
      // User agent
      applyUserAgentFromSettings();
      // Cookies
      applyThirdPartyCookies();
      // Ad blocks: rules first, exceptions after — setAdsBlockRules may
      // reset the disallowed list, so g.alicdn.com must be excepted last.
      if (useAdBlock()) {
        await applyEasyListFromDisk();
      }
      applyAdBlockerExceptions();
      // Long-press element guard (enhanced ad defense)
      const guardCtx = UIContext.getLastFocusedUIContext()?.getHostContext();
      if (guardCtx) {
        await loadElementGuard(guardCtx.filesDir);
      }
      "设置的自定义规则文件在应用进程内对所有的Web组件生效，是一个应用级全局配置文件，并将持久化，应用重启后可继续工作。";
      // Finish
      meowTabsBunch.initialized = true;
      meow(`Initialized in ${Date.now() - startTime} ms`, 'meowTabsBunch][init', meowLevel.WARN);
    })();
    return meowTabsBunch.initPromise;
  }

  /**
   * Called to destroy this tabsBunch. Usually used when the window is closed.
   * Calls the tabs in this bunch to destroy themselves.
   */
  requestDestroy() {
    for (const element of this.tabs) {
      element.requestDestroyNode();
    }
    try {
      webview.WebviewController.trimMemoryByPressureLevel(webview.PressureLevel.MEMORY_PRESSURE_LEVEL_CRITICAL);
    } catch (e) {
      meow(`webview.WebviewController.trimMemoryByPressureLevel(webview.PressureLevel.MEMORY_PRESSURE_LEVEL_CRITICAL); failed: ${e}`, 'meowTabsBunch][requestDestroy', meowLevel.ERROR);
    }
  }

  // WEBSTATES

  get workingDir() {
    return this.myUi.workingDir;
  }

  async loadAllStatesFromDir(dir: string) {
    const startTime = Date.now();
    if (!meowTabsBunch.initialized) {
      await meowTabsBunch.init();
    }
    meow(`About to load all webstates from [${dir}] to [${this.myUi.windowId}]! (${Date.now() - startTime} ms)`, 'meowTabsBunch][loadAllStatesFromDir', meowLevel.WARN);

    // Read tabs
    const tabs2bAdded: meowTabInfo[] = [];
    const files = await listFilesUnderDir(dir) || [];
    const baseFiles = files.filter(name => (!name.endsWith('l') && !name.endsWith('ua') && name != 'stat')); // Filter out 'url' and 'label', which both end with 'l', and filter out ua
    baseFiles.sort((a, b) => a.localeCompare(b));

    // Use parallel promises to accelerate.
    const readPromises = baseFiles.map(async (stateName) => {
      const newTab = new meowTabInfo(this.myUi);
      newTab.restoringWebState = true; // Mark the tab to be restored / restorable?
      newTab.webStateId = stateName;
      const labelPath = `${this.workingDir}/${stateName}_label`;

      try {
        const label = fastbuffer.from(await readArrayBuffer(labelPath)).toString();
        // Label file format: `title|group|pinned` (new) or a bare title (old).
        const parts = label.split('|');
        if (parts.length >= 3) {
          newTab.title = parts[0];
          newTab.group = parts[1];
          newTab.pinned = parts[2] == '1';
        } else {
          newTab.title = label;
        }
        meow(`Read label: [${label}] from [${labelPath}]`, 'meowTabsBunch][loadAllStatesFromDir');
      } catch (e) {
        meow(`Read label failed: ${e}`, 'meowTabsBunch][loadAllStatesFromDir', meowLevel.ERROR);
      }
      return newTab;
    });
    tabs2bAdded.push(...await Promise.all(readPromises));

    // Read stat
    const statPath = `${this.workingDir}/stat`;
    let switchTargetIdx = 0;
    try {
      const stat = fastbuffer.from(await readArrayBuffer(statPath)).toString();
      if (stat) {
        const statParts = stat.split(' ');
        if (statParts.length > 0) {
          switchTargetIdx = Number.parseInt(statParts[0]);
          if (isNaN(switchTargetIdx)) switchTargetIdx = 0; // If the file is broken?
          meow(`Switching to tab ${switchTargetIdx} based on stat file`, 'meowTabsBunch][loadAllStatesFromDir', meowLevel.WARN);
        }
      }
    } catch (e) {
      meow(`Read stat failed: ${e}`, 'meowTabsBunch][loadAllStatesFromDir', meowLevel.ERROR);
    }

    if (baseFiles.length <= 0) {
      // Nothing works
      return;
    }

    // Push and switch
    // We need a setTimeout to make animation work.
    await new Promise<void>((resolve) => {
      setTimeout(() => {
        animateToImmediately(defaultAnimation(), () => {
          this.tabs.push(...tabs2bAdded);
          this.switchTo(switchTargetIdx);
        });
        meow(`Loaded all webstates in ${Date.now() - startTime} ms`, 'meowTabsBunch][loadAllStatesFromDir', meowLevel.WARN);
        resolve();
      });
    });
  }

  /**
   * Saves the stat of this bunch to the disk.
   * Works together with the web state system.
   */
  async updateSaveStat() {
    let stat = '0';
    if (!this.currentTab) {
      meow(`No current tab`, 'meowTabsBunch][updateStat', meowLevel.WARN);
    } else {
      stat = `${this.tabs.indexOf(this.currentTab)}`;
    }
    const statPath = `${this.workingDir}/stat`;
    await saveHybridSafe(statPath, stat, true);
  }

  /**
   * Requests a tab to sleep.
   * @param index The index of the tab to sleep.
   */
  async requestSleep(index: number) {
    if (index < 0 || index >= this.tabs.length) {
      meow(`Index ${index} out of bounds!`, 'meowTabsBunch][requestSleep', meowLevel.ERROR);
      return;
    }
    await this.tabs[index].requestSleep();
    // Set UI correctly if closing the current-viewing tab.
    if (this.tabs[index] == this.currentTab) {
      setTimeout(() => {
        animateToImmediately(defaultAnimation(), () => {
          this.switchTo(undefined);
        });
      }); // Use timeout to protect animation.
    }
  }

  // DRAG & DROP

  /**
   * Drops a tab into the dedicated MyApp tunnel
   * And packs a unifiedData.
   *
   * @param tab The meowTabInfo.
   * @returns unifiedData with applicationDefinedType of meowTabInfoUnifiedType.
   */
  dropTabIntoMyAppTunnel(tab: meowTabInfo) {
    getCreateMyApp().dataTunnelForTabs = tab;

    // Fill data :P
    let unifiedData = new unifiedDataChannel.UnifiedData();

    // Application defined item record
    let r = new unifiedDataChannel.ApplicationDefinedRecord();
    r.applicationDefinedType = meowTabInfoUnifiedType;
    unifiedData.addRecord(r);

    return unifiedData;
  }

  /**
   * Receives a tabInfo from the dedicated MyApp tunnel
   * and moves it from its original window to here.
   */
  receiveTabFromMyAppTunnel() {
    const tabInfo = getCreateMyApp().dataTunnelForTabs;
    if (!tabInfo) {
      meow(`No tab info`, 'meowTabsBunch][receiveTabFromMyAppTunnel', meowLevel.WARN);
      return;
    }

    meow(`Received tab info from MyApp tunnel`, 'meowTabsBunch][receiveTabFromMyAppTunnel', meowLevel.WARN);

    // Process
    const sourceTabs = tabInfo.myUi.myTabs;

    // Off-duty handover
    tabInfo.aboutToBeReceived();
    tabInfo.myUi = this.myUi;
    tabInfo.refreshWebStateId();

    sourceTabs.tabs.splice(sourceTabs.tabs.indexOf(tabInfo), 1);
    this.tabs.push(tabInfo);

    this.switchTo(tabInfo);
    tabInfo.saveWebState('move');
    tabInfo.wsBackupReqTmId = undefined;

    // UI
    animateToImmediately(defaultAnimation(), () => {
      this.myUi.dropHover = false;
    });
  }

  /**
   * Called when the tab is dropped to elsewhere.
   * In the .onDropEnd() events from Tabs panels from where tabs are dragged away.
   */
  sendFinish() {
    // Clear tunnel.
    getCreateMyApp().dataTunnelForTabs = undefined;
    meow(`getCreateMyApp().dataTunnelForTabs = undefined`, 'meowTabsBunch][sendFinish', meowLevel.WARN);
    // Clear hover state of all app windows.
    for (const wId of getAllWindowIds()) {
      const thatUi = AppStorageV2.connect(meowUiHost, `meowUiHost_${wId}`);
      if (thatUi) {
        thatUi.dropHover = false;
      }
    }
    // If I sent the tab currently viewing, then switch to another tab.
    if (this.currentTab == undefined) {
      if (this.tabs.length == 0) {
        this.switchTo(undefined);
      } else {
        this.switchTo(0);
      }
    }
    this.updateSaveStat();
  }

  // GROUPING / PINNING / SEARCH

  /**
   * Pins or unpins a tab. Pinned tabs float to the top of every tab view.
   * @param tab The tab to toggle.
   */
  togglePin(tab: meowTabInfo) {
    tab.pinned = !tab.pinned;
    this.saveTabMeta(tab);
  }

  /**
   * Assigns a tab to a named group. An empty group means "ungrouped".
   * @param tab The tab.
   * @param group The group name ('' to ungroup).
   */
  setGroup(tab: meowTabInfo, group: string) {
    tab.group = group;
    this.saveTabMeta(tab);
  }

  /**
   * Persists a tab's grouping / pinning. Reuses the web-state save when the tab
   * is active (the label file is written there); otherwise writes the label file
   * directly so a background tab still keeps its meta across restarts.
   */
  saveTabMeta(tab: meowTabInfo) {
    if (tab.isIncognito) return; // Incognito tabs are never persisted.
    if (tab.isActive && !tab.restoringWebState) {
      tab.saveWebState('meta');
      return;
    }
    const labelBlob = `${tab.title || ''}|${tab.group}|${tab.pinned ? '1' : '0'}`;
    saveHybridSafe(`${this.workingDir}/${tab.webStateId}_label`, labelBlob, true).then(() => {
      // fire and forget
    });
  }

  /**
   * The distinct group names currently in use, in first-seen order.
   */
  get groups(): string[] {
    const out: string[] = [];
    for (const t of this.tabs) {
      if (t.group && !out.includes(t.group)) out.push(t.group);
    }
    return out;
  }

  /**
   * The tabs to display, in display order: pinned first, then by insertion.
   * When a search key is given, only tabs whose title / url / group match are
   * kept (case-insensitive substring).
   * @param key An optional filter key ('' = no filter).
   */
  displayTabs(key: string = ''): meowTabInfo[] {
    return meowTabsBunch.computeDisplayTabs(this.tabs, key);
  }

  /**
   * Pure display-order / filter computation, extracted so it can be unit-tested
   * without a UIContext. Pinned tabs float to the top; within each tier the
   * original order is kept. A non-empty key keeps only tabs whose title / url /
   * group contains the key (case-insensitive).
   */
  static computeDisplayTabs(tabs: meowTabInfo[], key: string = ''): meowTabInfo[] {
    const k = key.trim().toLowerCase();
    let list = tabs;
    if (k) {
      list = tabs.filter((t) =>
        (t.title || '').toLowerCase().includes(k) ||
        (t.url || '').toLowerCase().includes(k) ||
        (t.group || '').toLowerCase().includes(k));
    }
    // Stable sort: pinned first, keep relative order within each tier.
    return list.slice().sort((a, b) => (b.pinned ? 1 : 0) - (a.pinned ? 1 : 0));
  }

  // ACTIONS

  /**
   * Ensures there is at least one tab.
   * @returns True if a new tab was created, false if nothing done.
   */
  private async ensureTheresOneTab(overwriteUrl?: string) {
    if (this.tabs.length == 0) {
      // The last tab was private, so the user is still browsing privately:
      // typing a URL must not silently resurrect a normal, recording tab.
      if (this.lastSeenIncognito) {
        await this.newIncognitoTabWrapped(overwriteUrl);
      } else {
        await this.newTabWrapped(overwriteUrl);
      }
      this.switchTo(0);
      return true;
    }
    return false;
  }

  /**
   * Loads an url on current tab.
   * @param url
   */
  async loadOnCurrentTab(url: string) {
    const hasCreated = await this.ensureTheresOneTab(url);
    if (hasCreated) {
      // Do nothing
    } else {
      try {
        if (this.currentTab?.controller) {
          this.currentTab.restoringWebState = false;
          // A user-driven navigation is a fresh start for the redirect guard:
          // drop the old chain so a later A → B → A loop is not counted
          // against the previous page's navigations.
          redirectGuardClear(this.currentTab);
          this.currentTab.redirectChainLength = 0;
          this.currentTab.controller.loadUrl(url);
        }
      } catch (e) {
        meow(`failed: ${e}`, 'meowTabsBunch][loadOnCurrentTab', meowLevel.ERROR);
      }
    }
  }

  /**
   * Create a new tab, do the initialization if found not init.
   * @param overwriteUrl A specific url to use?
   * @returns The new meowTabInfo.
   */
  async newTabWrapped(overwriteUrl?: string): Promise<meowTabInfo> {
    if (!meowTabsBunch.initialized) {
      await meowTabsBunch.init();
    }
    return this.newTabBare(overwriteUrl);
  }

  /**
   * Create a NEW INCOGNITO (private) tab: history and web states are not recorded / persisted.
   * @param overwriteUrl A specific url to use?
   * @returns The new meowTabInfo (marked as incognito).
   */
  async newIncognitoTabWrapped(overwriteUrl?: string): Promise<meowTabInfo> {
    if (!meowTabsBunch.initialized) {
      await meowTabsBunch.init();
    }
    const newTab = this.newTabBare(overwriteUrl, undefined, false, true);
    enterIncognitoCookies();
    return newTab;
  }

  /**
   * Create a new tab, doesn't check initialization.
   * @param overwriteUrl A specific url to use?
   * @param controller A pre-created controller to use?
   * @param delaySwitch Should the switch to the new tab be delayed?
   * @param incognito Create the tab as an incognito (private) tab?
   * @returns The new meowTabInfo.
   */
  newTabBare(overwriteUrl?: string, controller?: WebviewController, delaySwitch: boolean = false, incognito: boolean = false) {
    const newTab = new meowTabInfo(this.myUi, undefined, incognito);
    this.lastSeenIncognito = incognito; // Whatever mode we just settled on.
    newTab.controller = controller || new webview.WebviewController();
    if (overwriteUrl) {
      newTab.url = overwriteUrl;
      newTab.domain = domainOf(overwriteUrl);
    }
    const newNode = new TabNodeController(this.uiContext, newTab);
    newTab.node = newNode;
    this.tabs.push(newTab);
    if (newTab.url == '') {
      // meow(`New tab created with empty url. Calling requestWebStateUpdate!`, 'meowTabsBunch][newTabBare', meowLevel.WARN);
      newTab.saveWebState('newEmptyTab');
    }

    // Show
    if (delaySwitch) {
      setTimeout(() => {
        this.switchTo(this.tabs.length - 1);
      }, 200); // Deliberate: give the previous web's onActive/onInactive handlers a beat to finish before the new tab takes focus. 200ms is empirically safe; no event bus exists to await on.
    } else {
      this.switchTo(this.tabs.length - 1);
    }

    // Return the meowTabInfo.
    return newTab;
  }

  /**
   * Create a new tab WITHOUT switching to it (stays in the background).
   * Used by the long-press context menu's "open in new tab" so the current
   * page keeps the focus while the link is collected in the background.
   * @param url The URL to load.
   * @returns The new meowTabInfo.
   */
  async newTabBackground(url?: string): Promise<meowTabInfo> {
    if (!meowTabsBunch.initialized) {
      await meowTabsBunch.init();
    }
    return this.newTabBare(url, undefined, true);
  }

  /**
   * Close a tab.
   * @param idx The tab index.
   */
  closeTab(idx: number) {
    if (idx < 0 || idx >= this.tabs.length) {
      meow(`Index ${idx} out of bounds!`, 'meowTabsBunch][closeTab', meowLevel.ERROR);
      return;
    }

    const closedTab = this.tabs[idx];
    if (!closedTab?.node) {
      meow(`closedTab?.node is undefined`, 'meowTabsBunch][closeTab', meowLevel.WARN);
    }

    this.tabs.splice(idx, 1);

    // Push to the recently-closed stack so the user can reopen it.
    // Incognito tabs leave nothing worth reopening (their states are never
    // persisted), so they are not stacked.
    const keepForReopen = closedTab != undefined && !closedTab.isIncognito;
    if (keepForReopen) {
      this.recentlyClosed.push(closedTab!);
      while (this.recentlyClosed.length > meowTabsBunch.MAX_RECENTLY_CLOSED) {
        const dropped = this.recentlyClosed.shift();
        dropped?.deleteWebState(); // Free the on-disk state of the evicted tab.
      }
    }

    // Remember the mode of the tab the user just left, so a later "new tab"
    // keeps browsing privately instead of silently recording history again.
    //
    // Only while private tabs still exist: `lastSeenIncognito` is consulted by
    // ensureTheresOneTab() when the tab list is EMPTY, so leaving it true after
    // the last private tab was closed would silently resurrect a private tab on
    // the next "new tab" - the user exits incognito and lands right back in it.
    this.lastSeenIncognito = closedTab?.isIncognito == true && countIncognitoTabs() > 0;

    // If no incognito tab is left ANYWHERE in the app, wipe the session traces
    // (session cookies + HTML5 storage) and restore the cookie policy.
    // Note: this used to only look at `this.tabs`, so a private tab in another
    // window would have made the last one "not the last one" and the traces
    // leaked. Counting app-wide fixes that.
    if (closedTab?.isIncognito && countIncognitoTabs() == 0) {
      scrubIncognitoTraces();
    }

    // Delete web state (unless the tab is kept for "reopen last closed tab")
    closedTab.onClose(keepForReopen);

    if (closedTab == this.currentTab) {
      if (this.tabs.length == 0) {
        this.switchTo(undefined);
      } else {
        this.switchTo(this.tabs.length - 1);
      }
    } else {
      this.updateSaveStat();
    }

    // Request trim memory.
    try {
      webview.WebviewController.trimMemoryByPressureLevel(webview.PressureLevel.MEMORY_PRESSURE_LEVEL_CRITICAL);
    } catch (e) {
      meow(`webview.WebviewController.trimMemoryByPressureLevel(webview.PressureLevel.MEMORY_PRESSURE_LEVEL_CRITICAL); failed: ${e}`, 'meowTabsBunch][requestDestroy', meowLevel.ERROR);
    }
  }

  closeCurrent() {
    if (this.currentTab) {
      this.closeTab(this.tabs.indexOf(this.currentTab));
    }
  }

  /**
   * Reopens the most recently closed tab (undo-close), like Ctrl+Shift+T.
   * The closed tab kept its web-state files on disk, so the reopen restores
   * its browsing state instead of just loading the URL again.
   * @returns True if a tab was reopened.
   */
  reopenLastClosedTab(): boolean {
    const closedTab = this.recentlyClosed.pop();
    if (!closedTab) {
      meow(`reopenLastClosedTab: nothing to reopen`, 'meowTabsBunch][reopenLastClosedTab', meowLevel.WARN);
      return false;
    }
    // Re-attach it to this bunch: same object, same webStateId, restorable.
    closedTab.restoringWebState = true;
    this.tabs.push(closedTab);
    this.switchTo(this.tabs.length - 1);
    this.updateSaveStat();
    meow(`Reopened tab [${closedTab.url}] from recently-closed stack`, 'meowTabsBunch][reopenLastClosedTab', meowLevel.WARN);
    return true;
  }

  /**
   * Switch to a tab. Auto calls the tab to restore web state if it is not active.
   * @param target The tab index or the meowTabInfo itself.
   */
  switchTo(target: number | meowTabInfo | undefined) {
    if (this.currentNode) {
      this.currentNode.detachWeb();
      this.currentNode.rebuild();
    }

    // Switch to nothing...
    if (target === undefined || this.tabs.length == 0) {
      this.currentTab = undefined;
      if (!this.myUi.addressBarFocused) {
        this.myUi.setAddressBarContent('', true, true);
      }
      return;
    }

    if (typeof target == 'number') {
      this.currentTab = this.tabs[Math.min(target, this.tabs.length - 1)];
    } else {
      this.currentTab = target;
    }

    // Keep the "browsing mode" flag in step with the tab the user is actually
    // looking at, so ensureTheresOneTab() does not resurrect a private tab
    // after the user switched back to a normal one.
    this.lastSeenIncognito = this.currentTab?.isIncognito == true;

    if (!this.currentTab.controller) {
      this.currentTab.controller = new webview.WebviewController();
    }
    // Auto create web node
    if (!this.currentTab.node) {
      const newNode = new TabNodeController(this.myUi.myTabs.uiContext, this.currentTab);
      this.currentTab.node = newNode;
    }

    // Update UA
    this.currentTab.updateSlimOrHostUA();

    // Update Zoom Level
    this.currentTab.updateWebZoomLevel(); // Just for robustness

    // Check and attach
    if (this.currentNode) {
      this.currentNode.attachWeb();
      this.currentNode.rebuild();
      // Update addressbar overlay
      this.myUi.requestShowAddressBarOverlay();
      this.updateSaveStat();
      this.currentTab.syncUrlUI();
      return;
    }

    // Save stat
    this.updateSaveStat();
  }

  /**
   * Refresh the current tab.
   */
  refreshCurrent() {
    if (this.currentTab && !this.currentTab.isLoading) {
      this.currentTab.refresh();
    }
  }

  /**
   * Stop the current tab.
   */
  stopCurrent() {
    if (this.currentTab && this.currentTab.isLoading) {
      this.currentTab.stop();
    }
  }

  /**
   * Refresh or stop the current tab.
   */
  refreshStopCurrent() {
    if (this.currentTab == undefined) {
      meow(`refreshStopCurrent: currentTab is undefined`, 'meowTabsBunch][refreshStopCurrent', meowLevel.ERROR);
      return;
    }
    if (this.currentTab.isLoading) {
      this.currentTab.stop();
    } else {
      this.currentTab.refresh();
    }
  }

  goBackCurrent(): boolean {
    if (this.currentTab) {
      return this.currentTab.goBack();
    }
    return false;
  }

  goForwardCurrent(): boolean {
    if (this.currentTab) {
      return this.currentTab.goForward();
    }
    return false;
  }

  goHomeCurrent() {
    if (this.currentTab) {
      this.currentTab.goHome();
    }
  }

  printCurrent() {
    printWeb(this.currentTab?.controller);
  }

  // --- In-page search (Ctrl+F) ---

  /**
   * Sets the current tab's search box text.
   */
  currentTabSearchSetKey(searchKey: string) {
    if (this.currentTab) {
      this.currentTab.searchInputKey = searchKey;
    }
  }

  /**
   * Runs the current search box query on the current tab.
   */
  currentTabSearchSubmit() {
    this.currentTab?.searchInPage();
  }

  /**
   * Jumps to the previous match on the current tab.
   */
  currentTabSearchLast() {
    this.currentTab?.searchLast();
  }

  /**
   * Jumps to the next match on the current tab.
   */
  currentTabSearchNext() {
    this.currentTab?.searchNext();
  }

  /**
   * Cancels the search on the current tab.
   */
  currentTabSearchCancel() {
    this.currentTab?.searchCancel();
  }

  /**
   * The current tab's search box text.
   */
  get currentTabSearchInputKey() {
    return this.currentTab?.searchInputKey;
  }

  /**
   * The query the current tab last searched for.
   */
  get currentTabSearchSearchedKey() {
    return this.currentTab?.searchedSearchKey;
  }

  /**
   * Whether the current tab has an active search.
   */
  get currentTabSearchIsSearching() {
    return this.currentTab?.isSearching;
  }

  /**
   * The active match ordinal on the current tab (0-based, -1 = none).
   */
  get currentTabSearchIdx() {
    return this.currentTab?.searchResultIdx;
  }

  /**
   * The total match count on the current tab.
   */
  get currentTabSearchResultCount() {
    return this.currentTab?.searchResultCount;
  }

  saveCurrent() {
    archiveWeb(this.currentTab?.controller);
  }

  currentTabControllerPresent() {
    return this.currentTab && this.currentTab.controller;
  }

  async zoomInCurrent() {
    if (!this.currentTabControllerPresent()) {
      return;
    }
    if (this.currentTab) {
      await this.currentTab.updateWebZoomLevel();
      this.currentTab.zoomLevel = Math.min(maximumWebScaleLevel, this.currentTab.zoomLevel + 10);
      await this.currentTab.applyZoomLevel(); // applies + remembers per site
    }
  }

  async zoomOutCurrent() {
    if (!this.currentTabControllerPresent()) {
      return;
    }
    if (this.currentTab) {
      await this.currentTab.updateWebZoomLevel();
      this.currentTab.zoomLevel = Math.max(minimumWebScaleLevel, this.currentTab.zoomLevel - 10);
      await this.currentTab.applyZoomLevel(); // applies + remembers per site
    }
  }

  /**
   * Use AIPageCommand to zoom current tab to this.currentTab.webScale / 100.
   * Also remembers the level for the current site (per-site zoom memory).
   * NOTE: kept for external callers; the zoom buttons use
   * meowTabInfo.applyZoomLevel() directly so the logic lives next to the
   * per-site zoom memory (meowTabInfo.zoomMemory).
   */
  async zoomCurrent() {
    if (!this.currentTabControllerPresent()) {
      return;
    }
    await this.currentTab!.applyZoomLevel();
  }

  // GETTERS

  /**
   * Gets if any of the tabs are doing a webstate saving or history punching.
   */
  get isBusy() {
    let busy = false;
    for (const tab of this.tabs) {
      if (tab.wsBackupReqTmId != undefined || tab.saveHistoryTimeoutId != undefined) {
        busy = true;
        break;
      }
    }
    return busy;
  }

  get currentNode() {
    if (this.currentTab) {
      return this.currentTab.node;
    } else {
      return undefined;
    }
  }

  get currentTabCanBack() {
    return this.currentTab?.canBack;
  }

  get currentTabCanForw() {
    return this.currentTab?.canForw;
  }

}
