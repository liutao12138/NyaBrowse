import lazy { common } from "@kit.AbilityKit";
import lazy { AppStorageV2, UIContext } from "@kit.ArkUI";
import lazy { webview } from "@kit.ArkWeb";
import lazy { fastbuffer } from "@kit.ArkTS";
import { fileIo as fs } from "@kit.CoreFileKit";
import { http } from "@kit.NetworkKit";
import { cryptoFramework } from "@kit.CryptoArchitectureKit";
import { isBackgroundDataTransferRunning, publishDownloadNotice, requestBackgroundDataTransfer, stopBackgroundDataTransfer, updateBackgroundDataTransferProcess } from "../../../../catstypicalframework/utils/background";
import lazy { meow, meowLevel } from "../../../../catstypicalframework/utils/catsLogger";
import { readArrayBuffer, saveHybridSafe, addUnitsToSize, makeFilenameLegal, retrieveDownloadDirectory, showInFiles, uri_2_path } from "../../../../catstypicalframework/utils/storage";
import { resource2String } from "../../../../catstypicalframework/utils/resource";
import lazy { defaultAnimation } from "../../../../components/settings";
import lazy { getMySettings } from "../../../../components/settings";
import lazy { openDialogRequestType } from "../../../system/dialogs/classes/meowDialogManager";
import lazy { requestDialogOnMostRecent } from "../../../system/dialogs/scripts/dialog";
import { getAllWindowIds, getLastWindowId } from "../../../system/windows/scripts/multiwindows";
import { meowTabsBunch } from "../../tabs/classes/meowTabsBunch";
import lazy { isDownloadAutoView } from "../settings";
import lazy { meowDawnloadaItem, meowDawnloadaItemPersisted } from "./meowDawnloadaItem";

/** The download limit the concurrency queue keeps at most. */
const downloadQueueMax: number = 20;

@ObservedV2
export class meowDawnloada {
  delegate: webview.WebDownloadDelegate = new webview.WebDownloadDelegate();
  @Trace items: meowDawnloadaItem[] = [];
  // Status
  @Trace totalSize: number = 0;
  @Trace currentSize: number = 0;
  @Trace progress: number = 0;
  @Trace currentSpeed: number = 0;
  // Persistence
  private savePath: string = '';
  private timeoutIdSaveToDisk: number | undefined = undefined;
  // Queue: meowDawnloadaItems waiting for a concurrency slot (PENDING state).
  private queuedItems: meowDawnloadaItem[] = [];
  private savingQueued: boolean = false;
  // Type filter: '' = all, otherwise a category key (see downloadFilterCategories).
  @Trace filter: string = '';

  constructor(savePath: string = '') {
    this.savePath = savePath;
    this.delegate.onBeforeDownload((item) => {
      meow(`onBeforeDownload: [${item.getGuid()}][${item.getUrl()}]`, 'meowDawnloada', meowLevel.WARN);
      // Request the dialog to ask if want download.
      requestDialogOnMostRecent(openDialogRequestType.DOWNLOAD_ASK, item, true);
    });
    this.delegate.onDownloadUpdated((item) => {
      meow(`onDownloadUpdated: [${item.getGuid()}][${item.getUrl()}]`, 'meowDawnloada', meowLevel.WARN);
      const meowItem = this.meowItemOf(item);
      if (!meowItem) {
        return;
      }
      meowItem.fetchUpdate(item);
      this.statusUpdate();
      this.saveToDiskDebounced();
    });
    this.delegate.onDownloadFailed((item) => {
      meow(`onDownloadFailed: [${item.getGuid()}][${item.getUrl()}]`, 'meowDawnloada', meowLevel.ERROR);
      const meowItem = this.meowItemOf(item);
      if (!meowItem) {
        return;
      }
      meowItem.fetchUpdate(item);
      this.statusUpdate();
      this.saveToDiskDebounced();
      // Notify the user: a finished-looking progress bar can hide a failure.
      const failedCtx = UIContext.getLastFocusedUIContext()?.getHostContext() as common.UIAbilityContext;
      publishDownloadNotice(meowItem.fileName, resource2String($r('app.string.Notify_download_failed_title'), failedCtx), failedCtx);
      // A failure frees a slot; pull the next queued download in.
      this.pumpQueue();
    });
    this.delegate.onDownloadFinish((item) => {
      meow(`onDownloadFinish: [${item.getGuid()}][${item.getUrl()}]`, 'meowDawnloada', meowLevel.WARN);
      const meowItem = this.meowItemOf(item);
      if (!meowItem) {
        return;
      }
      meowItem.fetchUpdate(item);
      this.statusUpdate();
      this.saveToDiskDebounced();
      // Compute the file's MD5 for integrity checking (best effort).
      const donePath = item.getFullPath() || meowItem.targetPath;
      if (donePath) {
        this.computeMd5(donePath).then((hex) => {
          if (hex) {
            meowItem.md5 = hex;
            this.saveToDiskDebounced();
          }
        }).catch((e: Error) => {
          meow(`md5 failed for [${donePath}]: ${e}`, 'meowDawnloada][onDownloadFinish', meowLevel.WARN);
        });
      }
      // Notify the user that the download is complete (tap opens Downloads).
      const finishedCtx = UIContext.getLastFocusedUIContext()?.getHostContext() as common.UIAbilityContext;
      publishDownloadNotice(meowItem.fileName, resource2String($r('app.string.Notify_download_finished_title'), finishedCtx), finishedCtx);
      if (isDownloadAutoView()) {
        const context = UIContext.getLastFocusedUIContext()?.getHostContext() as common.UIAbilityContext;
        if (context) {
          showInFiles(item.getFullPath(), context);
        } else {
          meow(`Fetch UIContext failed for auto view!`, 'meowDawnloada][confirmDownload', meowLevel.ERROR);
        }
      }
      // A finish frees a slot; pull the next queued download in.
      this.pumpQueue();
    });
  }

  /**
   * Confirm the download of a webview.WebDownloadItem, and "start" the download.
   * @param item The webview.WebDownloadItem.
   */
  confirmDownload(item: webview.WebDownloadItem, filename: string = item.getSuggestedFileName()) {
    // Get download directory.
    const context = UIContext.getCallingScopeUIContext()?.getHostContext();
    if (!context) {
      meow(`Fetch UIContext failed for download item: [${item.getGuid()}][${item.getUrl()}]`, 'meowDawnloada][confirmDownload', meowLevel.ERROR);
      item.cancel();
      return; // Context not found, stop the script. This is not likely to happen...
    }
    return retrieveDownloadDirectory(context!).then(async (dlDir) => {
      // Construct a meowDawnloadaItem and push it to the class-managed list.
      const meowItem = new meowDawnloadaItem(item);
      filename = makeFilenameLegal(filename); // Eliminate illegal chars, e.g. "/" or "?" input by the user.
      meowItem.fileName = filename;
      // Optionally sort into a per-category subfolder (image / video / ...).
      let dir = dlDir;
      if (this.sortByType()) {
        const cat = meowDawnloada.categoryOf(item.getMimeType());
        dir = `${dlDir}/${cat}`;
        try {
          fs.mkdirSync(dir);
        } catch (e) {
          // Already exists: fine.
        }
      }
      const targetPath = uri_2_path(`${dir}/${filename}`);

      // Here's the thing:
      // When download is finished, the web download delegate would directly MOVE the downloaded file
      // from the dedicated cache directory to the destination position (e.g. the user's downloads directory).
      // Therefore, the final move is atomic.
      // And we don't need to worry about mutually overwriting downloaded files.
      // The last download ALWAYS overwrites.

      // LINKSTART
      meowItem.targetPath = targetPath; // Remember for "retry".
      // Register in the list immediately so the user sees it, then honour the
      // concurrency limit: if we already have enough downloads in flight, the
      // item is queued (shown as PENDING) and starts when a slot frees up.
      this.pushItem(meowItem);
      if (this.activeDownloadCount() >= this.concurrencyLimit()) {
        meow(`confirmDownload queued: [${item.getGuid()}][${item.getUrl()}] (limit ${this.concurrencyLimit()} reached)`, 'meowDawnloada][confirmDownload', meowLevel.WARN);
        this.queuedItems.push(meowItem);
        this.saveToDiskDebounced();
      } else {
        item.start(targetPath);
        meow(`confirmDownload: [${item.getGuid()}][${item.getUrl()}] → [${targetPath}]`, 'meowDawnloada][confirmDownload', meowLevel.WARN);
        this.saveToDiskDebounced();
      }

      // Call background task.
      if (!isBackgroundDataTransferRunning()) {
        requestBackgroundDataTransfer();
      }
    });
  }

  /**
   * Deny the download of a webview.WebDownloadItem, and cancel the download.
   * @param item The webview.WebDownloadItem.
   */
  denyDownload(item: webview.WebDownloadItem) {
    item.cancel();
    meow(`denyDownload: [${item.getGuid()}][${item.getUrl()}]`, 'meowDawnloada][denyDownload', meowLevel.WARN);
  }

  /**
   * Cancel the download of a meowDawnloadaItem, and cancel the download.
   * @param meowItem The meowDawnloadaItem.
   */
  cancelDownload(meowItem: meowDawnloadaItem) {
    meowItem.item?.cancel();
    meow(`cancelDownload: [${meowItem.item?.getGuid()}][${meowItem.url}]`, 'meowDawnloada][cancelDownload', meowLevel.WARN);
  }

  /**
   * Retry a failed / interrupted / canceled download.
   * The web download item may lose its full path after an interruption, so the
   * target path is remembered on the meowDawnloadaItem and used here; if it is
   * somehow gone too, fall back to a fresh path derived from the URL.
   * Restored (display-only) items are re-queued through `startDownload` so the
   * Web component takes over the actual transfer.
   * @param meowItem The meowDawnloadaItem.
   */
  retryDownload(meowItem: meowDawnloadaItem) {
    // Restored record (no WebDownloadItem): re-download via the current Web tab.
    if (!meowItem.item) {
      meow(`retryDownload (restored): re-download [${meowItem.fileName}] via startDownload`, 'meowDawnloada][retryDownload', meowLevel.WARN);
      this.startDownload(meowItem.url);
      return;
    }
    const item = meowItem.item;
    try {
      let targetPath = item.getFullPath() || meowItem.targetPath;
      if (!targetPath) {
        // Last resort: derive a path from the URL (same scheme as confirmDownload).
        const name = item.getSuggestedFileName() || meowItem.fileName || 'download';
        targetPath = uri_2_path(name);
      }
      meowItem.targetPath = targetPath;
      // Resume from the bytes already on disk when the server supports Range;
      // a plain start() would overwrite the partial file from zero.
      this.downloadResumable(item.getUrl(), targetPath, meowItem.fileName);
      meow(`retryDownload: [${item.getGuid()}][${item.getUrl()}] → [${targetPath}]`, 'meowDawnloada][retryDownload', meowLevel.WARN);
      if (!isBackgroundDataTransferRunning()) {
        requestBackgroundDataTransfer();
      }
      this.saveToDiskDebounced();
    } catch (e) {
      meow(`retryDownload failed: ${e}`, 'meowDawnloada][retryDownload', meowLevel.ERROR);
    }
  }

  /**
   * Delete the download of a meowDawnloadaItem, and delete the download from the list.
   * @param meowItem The meowDawnloadaItem.
   */
  deleteDownload(meowItem: meowDawnloadaItem) {
    try {
      meowItem.item?.cancel();
    } catch (e) {
      meow(`deleteDownload cancel [${meowItem.item?.getGuid()}][${meowItem.url}] failed: ${e}`, 'meowDawnloada][deleteDownload', meowLevel.ERROR);
    }
    animateToImmediately(defaultAnimation(), () => {
      const idx = this.items.indexOf(meowItem);
      if (idx >= 0) {
        this.items.splice(idx, 1);
      }
    });
    const qIdx = this.queuedItems.indexOf(meowItem);
    if (qIdx >= 0) {
      this.queuedItems.splice(qIdx, 1);
    }
    this.saveToDiskDebounced();
  }

  /**
   * Updates the overall download statuses by examining all the download items in list.
   */
  statusUpdate() {
    let noWorking = true; // No active download task in the list.
    let fileNameRepresentative: string = '';

    // Stats
    this.totalSize = 0;
    this.currentSize = 0;
    this.currentSpeed = 0;
    for (const meowItem of this.items) {
      if (meowItem.state != webview.WebDownloadState.IN_PROGRESS && meowItem.state != webview.WebDownloadState.PAUSED && meowItem.state != webview.WebDownloadState.COMPLETED) {
        continue; // Skip invalid tasks.
      }
      if (meowItem.state == webview.WebDownloadState.IN_PROGRESS || meowItem.state == webview.WebDownloadState.PAUSED) {
        fileNameRepresentative = meowItem.fileName;
        noWorking = false; // There is a task working... Aha!
      }
      const total = meowItem.item ? meowItem.item.getTotalBytes() : meowItem.totalSize;
      if (total > 0) {
        this.totalSize += total;
      } else {
        this.totalSize += meowItem.item ? meowItem.item.getReceivedBytes() : meowItem.currentSize; // For cases in which the server doesn't report Content-Length, getTotalBytes() = -1. We put the receivedBytes instead here.
      }
      this.currentSize += meowItem.item ? meowItem.item.getReceivedBytes() : meowItem.currentSize;
      this.currentSpeed += meowItem.item ? meowItem.item.getCurrentSpeed() : meowItem.currentSpeed;
    }

    // Progress
    if (this.totalSize === 0) {
      this.progress = 100;
    } else {
      this.progress = Math.round(this.currentSize / this.totalSize * 100);
    }

    // Update background task.
    updateBackgroundDataTransferProcess(`󰏯 ${this.progress}% (${addUnitsToSize(this.currentSpeed)}/s)`, `${fileNameRepresentative} ...`, 'meow', this.progress);
    // Stop background task.
    if (noWorking) {
      stopBackgroundDataTransfer();
    }
  }

  /**
   * Start a download task.
   * @param url The url.
   */
  async startDownload(url: string) {
    meow(`startDownload: [${url}]`, 'meowDawnloada][startDownload', meowLevel.WARN);

    const wIds = getAllWindowIds();
    for (const wId of wIds) {
      const theTabs = AppStorageV2.connect(meowTabsBunch, `meowTabsBunch_${wId}`);
      if (theTabs?.currentTab?.controller) {
        try {
          theTabs.currentTab.controller.startDownload(url);
          return;
        } catch (e) {
          meow(`startDownload failed: ${e}`, 'meowDawnloada][startDownload', meowLevel.ERROR);
          return;
        }
      }
    }

    // Fallback. This is not elegant... :O
    const randomTabs = AppStorageV2.connect(meowTabsBunch, `meowTabsBunch_${getLastWindowId()}`);
    if (randomTabs) {
      const t = await randomTabs.newTabWrapped();
      setTimeout(() => {
        try {
          t.controller?.startDownload(url);
        } catch (e) {
          meow(`startDownload failed: ${e}`, 'meowDawnloada][startDownload', meowLevel.ERROR);
        }
      }, 100);
    }
  }

  /**
   * Download a url with HTTP Range resume support.
   *
   * The webview download path cannot resume a broken transfer, so this manual
   * path exists for retry: it probes the server for Range support, then appends
   * to the existing file from the byte we already have. Falls back to a plain
   * GET when the server ignores Range (no 206).
   * @param url The url to download.
   * @param targetPath The absolute destination path (existing bytes are kept).
   * @param fileName The file name for the record.
   */
  async downloadResumable(url: string, targetPath: string, fileName: string) {
    meow(`downloadResumable: [${url}] → [${targetPath}]`, 'meowDawnloada][downloadResumable', meowLevel.WARN);
    const context = UIContext.getLastFocusedUIContext()?.getHostContext() as common.UIAbilityContext;
    if (!context) {
      meow(`downloadResumable: no context`, 'meowDawnloada][downloadResumable', meowLevel.ERROR);
      return;
    }
    // Existing bytes on disk = the resume offset.
    let start = 0;
    try {
      const file = fs.openSync(targetPath, fs.OpenMode.READ_ONLY);
      const stat = fs.statSync(targetPath);
      start = stat.size;
      fs.closeSync(file);
    } catch (e) {
      start = 0; // No file yet: fresh download.
    }
    // Probe + fetch with Range when possible.
    const headers: Record<string, string> = {};
    if (start > 0) {
      headers['Range'] = `bytes=${start}-`;
    }
    const request = http.createHttp();
    request.request(url, {
      method: http.RequestMethod.GET,
      header: headers,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      connectTimeout: 15000,
      readTimeout: 60000
    }, (err, resp) => {
      try { request.destroy(); } catch (e) { /* ignore */ }
      if (err) {
        meow(`downloadResumable failed: ${err.message}`, 'meowDawnloada][downloadResumable', meowLevel.ERROR);
        return;
      }
      const code = resp?.responseCode ?? 0;
      if (code === 416) {
        // Already have everything (or the server says the range is unsatisfiable).
        meow(`downloadResumable: 416 for [${url}], nothing to do`, 'meowDawnloada][downloadResumable', meowLevel.WARN);
        return;
      }
      if (code !== 200 && code !== 206) {
        meow(`downloadResumable: HTTP ${code} for [${url}]`, 'meowDawnloada][downloadResumable', meowLevel.ERROR);
        return;
      }
      const data = resp?.result as ArrayBuffer;
      if (!data) {
        meow(`downloadResumable: empty body for [${url}]`, 'meowDawnloada][downloadResumable', meowLevel.ERROR);
        return;
      }
      if (code === 206 && start > 0) {
        // Append to the existing file.
        const file = fs.openSync(targetPath, fs.OpenMode.READ_WRITE);
        fs.writeSync(file.fd, data, { offset: start });
        fs.closeSync(file);
      } else {
        // 200 (fresh) or a server that ignored Range: write from scratch.
        const file = fs.openSync(targetPath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
        fs.writeSync(file.fd, data);
        fs.closeSync(file);
      }
      meow(`downloadResumable done: [${url}] ${start}+${data.byteLength} bytes`, 'meowDawnloada][downloadResumable', meowLevel.WARN);
    });
  }

  /**
   * Computes the MD5 of a file on disk, as a hex string. Best effort: returns
   * '' when the file cannot be read or hashed.
   * @param path The absolute file path.
   */
  private async computeMd5(path: string): Promise<string> {
    try {
      const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
      const stat = fs.statSync(path);
      const buf = new ArrayBuffer(stat.size);
      fs.readSync(file.fd, buf);
      fs.closeSync(file);
      const md = cryptoFramework.createMd('MD5');
      const digest = await md.update({ data: new Uint8Array(buf) }).then(() => md.digest());
      const bytes = new Uint8Array(digest.data);
      let hex = '';
      for (let i = 0; i < bytes.length; i++) {
        hex += bytes[i].toString(16).padStart(2, '0');
      }
      return hex;
    } catch (e) {
      return '';
    }
  }

  /**
   * Get the meowDawnloadaItem of a webview.WebDownloadItem.
   * @param webDlItem The webview.WebDownloadItem.
   * @returns The meowDawnloadaItem or undefined if not found (Which indicates a bug).
   */
  private meowItemOf(webDlItem: webview.WebDownloadItem): meowDawnloadaItem | undefined {
    for (const meowItem of this.items) {
      if (meowItem.item && meowItem.item.getGuid() === webDlItem.getGuid()) {
        return meowItem;
      }
    }
    return undefined;
  }

  // --- Concurrency queue ---

  /**
   * Whether downloads are sorted into per-category subfolders (settings #110).
   */
  private sortByType(): boolean {
    try {
      return getMySettings().settingsData[110].value as boolean;
    } catch (e) {
      return false;
    }
  }

  /**
   * The concurrency limit from settings (#97). Clamped to a sane range.
   */
  private concurrencyLimit(): number {
    try {
      const v = getMySettings().settingsData[97].value as number;
      return v >= 1 && v <= downloadQueueMax ? v : downloadQueueMax;
    } catch (e) {
      return downloadQueueMax;
    }
  }

  /**
   * How many downloads are currently in flight (started, not finished).
   */
  private activeDownloadCount(): number {
    let n = 0;
    for (const meowItem of this.items) {
      if (meowItem.state == webview.WebDownloadState.IN_PROGRESS || meowItem.state == webview.WebDownloadState.PAUSED) {
        n++;
      }
    }
    return n;
  }

  /**
   * Pushes a new item into the list with animation. Shared by confirmDownload.
   */
  private pushItem(meowItem: meowDawnloadaItem) {
    setTimeout(() => {
      animateToImmediately(defaultAnimation(), () => {
        this.items.push(meowItem);
      });
    });
  }

  /**
   * Pulls queued downloads into flight while there is a free slot.
   * Called after each finish / failure, and after restoring items from disk.
   */
  private pumpQueue() {
    if (this.savingQueued) {
      return;
    }
    this.savingQueued = true;
    while (this.queuedItems.length > 0 && this.activeDownloadCount() < this.concurrencyLimit()) {
      const next = this.queuedItems.shift()!;
      const item = next.item;
      if (item) {
        try {
          item.start(next.targetPath);
          meow(`pumpQueue started: [${item.getGuid()}][${item.getUrl()}]`, 'meowDawnloada][pumpQueue', meowLevel.WARN);
        } catch (e) {
          meow(`pumpQueue start failed: ${e}`, 'meowDawnloada][pumpQueue', meowLevel.ERROR);
        }
      } else {
        // Restored (no WebDownloadItem): hand it to the Web component.
        this.startDownload(next.url);
      }
      next.state = webview.WebDownloadState.IN_PROGRESS;
    }
    this.savingQueued = false;
  }

  // --- Type filter ---

  /**
   * The category a download belongs to, derived from its MIME type.
   * @param mimeType The item's MIME type.
   * @returns A category key: 'image' | 'video' | 'audio' | 'archive' | 'doc' | 'other'.
   */
  static categoryOf(mimeType: string): string {
    const t = (mimeType || '').toLowerCase();
    if (t.startsWith('image/')) {
      return 'image';
    }
    if (t.startsWith('video/')) {
      return 'video';
    }
    if (t.startsWith('audio/')) {
      return 'audio';
    }
    if (t.includes('zip') || t.includes('rar') || t.includes('7z') || t.includes('tar') || t.includes('gzip') || t.includes('x-bzip') || t.includes('x-xz')) {
      return 'archive';
    }
    if (t.includes('pdf') || t.includes('document') || t.includes('word') || t.includes('excel') || t.includes('powerpoint') || t.includes('text')) {
      return 'doc';
    }
    return 'other';
  }

  /**
   * The filtered list shown in the panel.
   */
  get filteredItems(): meowDawnloadaItem[] {
    if (!this.filter) {
      return this.items;
    }
    return this.items.filter((item) => meowDawnloada.categoryOf(item.mimeType) === this.filter);
  }

  // --- Persistence ---

  /**
   * Loads the download list from disk. Call once after the settings host is
   * initialized. Records without a WebDownloadItem are restored as display-only
   * entries (state / progress kept, retry available).
   */
  loadFromDisk() {
    if (!this.savePath) {
      return;
    }
    readArrayBuffer(this.savePath).then((buffer) => {
      try {
        const text = fastbuffer.from(buffer).toString();
        if (!text) {
          return;
        }
        const parsed: meowDawnloadaItemPersisted[] = JSON.parse(text) as meowDawnloadaItemPersisted[];
        if (!Array.isArray(parsed)) {
          return;
        }
        const restored: meowDawnloadaItem[] = [];
        for (const p of parsed) {
          if (!p.fileName) {
            continue;
          }
          restored.push(meowDawnloadaItem.fromPersisted(p));
        }
        animateToImmediately(defaultAnimation(), () => {
          this.items = restored;
        });
        meow(`loadFromDisk: restored ${restored.length} download records`, 'meowDawnloada][loadFromDisk', meowLevel.WARN);
        // Re-arm any still-running downloads that got interrupted by the restart.
        this.pumpQueue();
      } catch (e) {
        meow(`loadFromDisk failed: ${e}`, 'meowDawnloada][loadFromDisk', meowLevel.ERROR);
      }
    }).catch((e: BusinessError) => {
      meow(`loadFromDisk read failed: ${e}`, 'meowDawnloada][loadFromDisk', meowLevel.ERROR);
    });
  }

  /**
   * Debounced save: collapses rapid progress updates into one write.
   */
  private saveToDiskDebounced(timeout: number = 2000) {
    if (!this.savePath) {
      return;
    }
    clearTimeout(this.timeoutIdSaveToDisk);
    this.timeoutIdSaveToDisk = setTimeout(() => {
      this.timeoutIdSaveToDisk = undefined;
      this.saveToDisk();
    }, timeout);
  }

  /**
   * Saves the current download list to disk.
   */
  private async saveToDisk() {
    if (!this.savePath) {
      return;
    }
    const records: meowDawnloadaItemPersisted[] = [];
    for (const meowItem of this.items) {
      records.push(meowItem.toPersisted());
    }
    await saveHybridSafe(this.savePath, JSON.stringify(records), true);
  }
}
