import { webview } from "@kit.ArkWeb";
import { defaultAnimation } from "../../../../components/settings";

/**
 * The persisted shape of a download item. Written to / read from
 * `downloads.json` so the download list survives app restarts.
 * `item` is deliberately NOT persisted: a restored record is display-only
 * (state / progress / path) and can be re-downloaded via retry.
 */
export interface meowDawnloadaItemPersisted {
  fileName: string;
  url: string;
  mimeType: string;
  targetPath: string;
  progress: number;
  state: number; // webview.WebDownloadState numeric value.
  currentSize: number;
  totalSize: number;
  currentSpeed: number;
  md5?: string;
}

@ObservedV2
export class meowDawnloadaItem {
  // Fixed
  item: webview.WebDownloadItem | undefined; // undefined for restored records (display only)
  @Trace fileName: string;
  @Trace totalSize: number;
  @Trace url: string;
  @Trace mimeType: string;
  @Trace targetPath: string = ''; // Remembered so that "retry" can restart the download at the same path.
  // Dynamic
  @Trace progress: number;
  @Trace state: webview.WebDownloadState;
  @Trace currentSize: number;
  @Trace currentSpeed: number = 0;
  @Trace md5: string = ''; // MD5 of the finished file, for integrity checks.

  constructor(item: webview.WebDownloadItem | undefined) {
    this.item = item;
    if (item) {
      this.fileName = item.getSuggestedFileName();
      this.totalSize = item.getTotalBytes();
      this.url = item.getUrl();
      this.mimeType = item.getMimeType();
      this.progress = item.getPercentComplete();
      this.state = item.getState();
      this.currentSize = item.getReceivedBytes();
      this.currentSpeed = item.getCurrentSpeed();
    } else {
      this.fileName = '';
      this.totalSize = 0;
      this.url = '';
      this.mimeType = '';
      this.progress = 0;
      this.state = webview.WebDownloadState.UNKNOWN;
      this.currentSize = 0;
      this.currentSpeed = 0;
    }
  }

  /**
   * Rebuilds a display-only record from persisted data (app restart restore).
   * @param p The persisted record.
   */
  static fromPersisted(p: meowDawnloadaItemPersisted) {
    const meowItem = new meowDawnloadaItem(undefined);
    meowItem.fileName = p.fileName;
    meowItem.url = p.url;
    meowItem.mimeType = p.mimeType;
    meowItem.targetPath = p.targetPath;
    meowItem.progress = p.progress;
    meowItem.state = p.state as webview.WebDownloadState;
    meowItem.currentSize = p.currentSize;
    meowItem.totalSize = p.totalSize;
    meowItem.currentSpeed = p.currentSpeed;
    meowItem.md5 = p.md5 || '';
    return meowItem;
  }

  /**
   * Serializes this item into the persisted shape.
   */
  toPersisted(): meowDawnloadaItemPersisted {
    return {
      fileName: this.fileName,
      url: this.url,
      mimeType: this.mimeType,
      targetPath: this.targetPath,
      progress: this.progress,
      state: this.state,
      currentSize: this.currentSize,
      totalSize: this.totalSize,
      currentSpeed: this.currentSpeed,
      md5: this.md5,
    };
  }

  /**
   * Fetch update from the webview.WebDownloadItem.
   */
  fetchUpdate(item: webview.WebDownloadItem) {
    this.item = item;
    animateToImmediately(defaultAnimation(), () => {
      this.progress = item.getPercentComplete();
      this.state = item.getState();
      this.currentSize = item.getReceivedBytes();
      this.currentSpeed = item.getCurrentSpeed();
    });
    // meow(`DownloadItem: ${this.fileName} - ${this.progress}% (${this.currentSize}/${this.totalSize})`, 'meowDawnloadaItem');
  }

  /**
   * Whether this item is in a retryable state: failed / interrupted / canceled.
   */
  get retryable() {
    return this.state == webview.WebDownloadState.INTERRUPTED || this.state == webview.WebDownloadState.CANCELED;
  }
}