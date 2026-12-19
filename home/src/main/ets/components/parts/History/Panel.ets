import { AppStorageV2 } from "@kit.ArkUI";
import { meow, meowLevel } from "../../../catstypicalframework/utils/catsLogger";
import { resource2String } from "../../../catstypicalframework/utils/resource";
import { isBlank } from "../../../catstypicalframework/utils/strings";
import { defaultInnerRadius, defaultItemRadius } from "../../../catstypicalframework/utils/ui";
import { meowAppHost } from "../../../hosts/system/windows/classes/meowAppHost";
import { meowUiHost } from "../../../hosts/system/windows/classes/meowUiHost";
import { getCreateMyApp } from "../../../hosts/system/windows/scripts/helpers";
import { globalMessage, meowAppMessageType } from "../../../hosts/system/windows/scripts/messaging";
import { meowHistorian } from "../../../hosts/userdata/history/classes/meowHistorian";
import { meowHistoryChunk } from "../../../hosts/userdata/history/classes/meowHistoryChunk";
import { meowHistoryEntry } from "../../../hosts/userdata/history/classes/meowHistoryEntry";
import { MooCapsuleButton } from "../../common/MooCapsuleButton";
import { MooSymbolButton } from "../../common/MooSymbolButton";
import { MooTextInputV2 } from "../../common/MooTextInputV2";
import { MooTextModifier } from "../../common/MooTextModifier";
import { fontSizeSymbol, meowThemeColorType, mooTextType, standardSpacing } from "../../constants";
import { defaultAnimation, getColor, isPreferRightHand, useEffects } from "../../settings";
import { HistoryEntry } from "./parts/HistoryEntry";
import { defaultMonthButtonHeight, MonthButton } from "./parts/MonthButton";

/**
 * The history browser.
 *
 * Layout, top to bottom:
 *   1. the entries list, grouped under sticky date headers
 *      ("Today" / "Yesterday" / "Mon 14:02" / "Mar 3");
 *   2. the month switcher (All time | 2026-12 | 2026-11 | ...);
 *   3. the action row: search, quick/full search, edit mode, clear all.
 *
 * Two variants of this panel exist:
 *   - the dialog (allowEdit = true) — the full browser;
 *   - the sidebar (allowEdit = false, lite = true) — a compact list of plain
 *     titles, kept as it was so the narrow sidebar keeps working.
 */
@ComponentV2
struct HistoryPanel {
  // Config
  @Param @Once autoFocus: boolean = true;
  @Param @Once allowEdit: boolean = true;
  @Param @Once lite: boolean = false;
  @Param @Once needPadding: boolean = true;
  // Host
  @Param @Require myUi: meowUiHost;
  @Local myMeowHistorian: meowHistorian = AppStorageV2.connect<meowHistorian>(meowHistorian)!;
  @Local myApp: meowAppHost = getCreateMyApp();
  // Display
  @Local myHistoryChunk: meowHistoryChunk | undefined;
  @Local myEntries: meowHistoryEntry[] = [];
  @Local isSelecting: boolean = false;
  @Local showClearHint: boolean = false;
  // Search
  @Local searchKey: string = ''; // The key to search in current month's index.
  @Local isSearching: boolean = false;
  @Local useFastSearch: boolean = true;
  searchInputId: string = `WoofHistory_search_${Date.now().toString(16)}`;
  // Select
  @Local selectedTimeStamps: Set<number> = new Set();
  // Events
  @Event requestVisit: (url: string) => void;
  @Event requestRefreshTitle: (text: string) => void;
  @Event onDropMe: () => void;
  // Obj
  scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    // Load latest month
    const startTime = Date.now();
    this.myHistoryChunk = this.myMeowHistorian.getChunk(0);
    this.search().then(() => {
      setTimeout(() => {
        const duration = Date.now() - startTime;
        this.refreshInfo(duration);
      }, 1);
    });
  }

  build() {
    Column({ space: defaultInnerRadius }) {
      // Entries
      List({ scroller: this.scroller, space: standardSpacing * 0.25 }) {
        // Day headers + entries. The header is rendered as part of the same
        // ListItem-group as its entries so it scrolls with them and stays
        // readable — the old version right-aligned a bare number, which gave no
        // clue what it was counting.
        Repeat(this.myEntries)
          .each((obj: RepeatItem<meowHistoryEntry>) => {
            // In lite (sidebar) mode the day headers are suppressed: the strip is
            // only a couple of hundred vp wide, and "Today" plus its count badge
            // would eat two lines per day and push the actual titles below the
            // fold. The sidebar is meant to be a quick jump list, so the grouping
            // there stays implicit.
            if (!this.lite && this.startsDayGroup(obj)) {
              Column({ space: standardSpacing * 0.25 }) {
                this.dayHeader(obj.item);
                this.entry(obj);
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%');
            } else {
              this.entry(obj);
            }
          })
          .virtualScroll();

        // Placeholder for empty result
        if (this.myEntries.length == 0 || !this.myMeowHistorian.initialized) {
          ListItem() {
            Column({ space: standardSpacing * 0.5 }) {
              Text(this.isSearching ? $r('app.string.General_wait') : $r('app.string.General_empty'))
                .attributeModifier(new MooTextModifier())
                .opacity(0.7)
                .padding(standardSpacing * 0.75)
                .borderRadius(defaultItemRadius)
                .hoverEffect(HoverEffect.Highlight);
              // Offer the escape hatch right where the user is looking.
              if (!this.isSearching && this.allowEdit) {
                Text($r('app.string.History_clearAll_hint'))
                  .attributeModifier(new MooTextModifier())
                  .fontSize(13)
                  .opacity(0.45)
                  .maxLines(2);
              }
            }
          };
        }
      }
      .borderRadius(defaultInnerRadius)
      .height('auto')
      .layoutWeight(1)
      .width('100%');

      // Months
      if (!this.isSelecting) {
        List({ space: standardSpacing * 0.75 }) {
          ListItem() {
            MonthButton({
              desc: '󰀩',
              tip: $r('app.string.History_allMonths'),
              isSelected: this.myHistoryChunk === undefined,
              clickAction: () => {
                this.myHistoryChunk = undefined;
                this.search();
              }
            });
          };
          Repeat(this.myMeowHistorian.getChunks())
            .each((obj: RepeatItem<meowHistoryChunk>) => {
              ListItem() {
                MonthButton({
                  year: obj.item.year,
                  month: obj.item.month,
                  isSelected: this.myHistoryChunk?.year == obj.item.year && this.myHistoryChunk?.month == obj.item.month,
                  clickAction: () => {
                    this.myHistoryChunk = this.myMeowHistorian.getChunk(obj.index);
                    this.search();
                  }
                });
              };
            })
            .virtualScroll();
        }
        .alignListItem(ListItemAlign.Center)
        .backgroundColor(useEffects() ? getColor(meowThemeColorType.PRIMARY) : getColor(meowThemeColorType.SECONDARY))
        .border({ radius: defaultInnerRadius, width: useEffects() ? 1 : 0, color: $r('sys.color.icon_fourth') })
        .direction(isPreferRightHand() ? Direction.Rtl : Direction.Ltr)
        .listDirection(Axis.Horizontal)
        .padding(standardSpacing * 0.75)
        .height(defaultMonthButtonHeight + standardSpacing * 0.75 * 2)
        .width('auto');
      }

      // Bottom
      Row({ space: standardSpacing }) {
        // Search
        MooTextInputV2({
          icon: $r('sys.symbol.magnifyingglass'),
          placeholder: '',
          myId: this.searchInputId,
          onChange: (value) => {
            this.searchKey = value;
            this.search();
          },
          onSubmit: () => {
            this.search();
          },
          onDropMe: () => {
            this.onDropMe();
          }
        })
          .onAppear(() => {
            try {
              if (this.myApp.freeWindow && this.autoFocus) {
                this.getUIContext().getFocusController().requestFocus(this.searchInputId);
              }
            } catch (e) {
              meow(`this.getUIContext().getFocusController().requestFocus("${this.searchInputId}"); failed: ${e}`, 'WoofHistory][Panel', meowLevel.ERROR);
            }
          })
          .layoutWeight(1);

        // Switch mode
        if (this.allowEdit) {
          MooCapsuleButton({
            text: this.useFastSearch ? $r('app.string.History_search_fast') : $r('app.string.History_search_full'),
            clickAction: () => {
              this.useFastSearch = !this.useFastSearch;
              this.search();
            }
          });
        }

        // Clear everything in one tap. Sits next to the edit-mode toggle so the
        // two "bulk" actions are together instead of buried in a menu.
        if (this.allowEdit) {
          MooCapsuleButton({
            text: $r('app.string.History_clearAll'),
            isEnabled: this.myEntries.length > 0,
            needDoubleConfirm: true,
            clickAction: () => {
              this.clearEverything();
            }
          });
        }

        // Edit button
        if (this.allowEdit) {
          MooSymbolButton({
            icon: this.isSelecting ? $r('sys.symbol.square_and_pencil_fill') : $r('sys.symbol.square_and_pencil'),
            onHold: this.isSelecting,
            clickAction: () => {
              animateToImmediately(defaultAnimation(), () => {
                this.deselectAll();
                this.isSelecting = !this.isSelecting;
              });
            }
          });
        }

        if (this.isSelecting && this.myUi.myLayout.wideMode) {
          this.editBar();
        }
      }
      .direction(isPreferRightHand() ? Direction.Ltr : Direction.Rtl);

      if (this.isSelecting && !this.myUi.myLayout.wideMode) {
        this.editBar();
      }
    }
    .alignItems(isPreferRightHand() ? HorizontalAlign.End : HorizontalAlign.Start)
    .padding(this.needPadding ? standardSpacing : 0);
  }

  /**
   * Whether this entry is the first one of a new calendar day.
   */
  startsDayGroup(obj: RepeatItem<meowHistoryEntry>): boolean {
    return obj.index == 0 || obj.item.dateKey != this.myEntries[obj.index - 1]?.dateKey;
  }

  /**
   * The sticky header above a day group: "Today" / "Yesterday" / "Mon 3".
   */
  @Builder
  dayHeader(item: meowHistoryEntry) {
    Row({ space: standardSpacing * 0.5 }) {
      Text(this.dayLabel(item))
        .attributeModifier(new MooTextModifier(mooTextType.TITLE))
        .fontSize(fontSizeSymbol * 0.75)
        .opacity(0.8);
      // How many entries this day holds. Answers "is this everything?" without
      // scrolling.
      Text(`${this.countOfDay(item)}`)
        .attributeModifier(new MooTextModifier())
        .fontSize(13)
        .opacity(0.4)
        .padding({ left: standardSpacing * 0.4, right: standardSpacing * 0.4 })
        .borderRadius(defaultItemRadius)
        .backgroundColor($r('app.color.nya_button_hover'));
    }
    .padding({ top: standardSpacing * 0.75, bottom: standardSpacing * 0.25 })
    .width('100%');
  }

  @Builder
  entry(obj: RepeatItem<meowHistoryEntry>) {
    if (this.lite) {
      // Lite (sidebar), only title.
      Text(!isBlank(obj.item.title) ? obj.item.title : obj.item.url)
        .attributeModifier(new MooTextModifier())
        .wordBreak(WordBreak.BREAK_ALL)
        .width('100%')
        .opacity(0.75)
        .maxLines(1)
        .onClick(() => {
          this.selectDeselectItem(obj.item);
        })
        .padding(standardSpacing * 0.75)
        .borderRadius(defaultItemRadius)
        .hoverEffect(HoverEffect.Highlight);
    } else {
      HistoryEntry({
        isSelected: this.selectedTimeStamps.has(obj.item.time),
        isSelecting: this.isSelecting,
        item: obj.item,
        clickAction: () => {
          this.selectDeselectItem(obj.item);
        }
      });
    }
  }

  @Builder
  editBar() {
    Row({ space: standardSpacing }) {
      Text(this.selectedTimeStamps.size.toString()).attributeModifier(new MooTextModifier()).padding({ left: standardSpacing * 0.5, right: standardSpacing * 0.5 });

      MooCapsuleButton({
        text: (this.myEntries.length == this.selectedTimeStamps.size) ? $r('app.string.General_unselect') : $r('app.string.General_selectall'),
        clickAction: () => {
          if (this.myEntries.length == this.selectedTimeStamps.size) {
            this.deselectAll();
          } else {
            this.selectAll();
          }
        }
      });
      MooCapsuleButton({
        text: $r('app.string.General_delete'),
        isEnabled: this.selectedTimeStamps.size > 0,
        needDoubleConfirm: true,
        clickAction: () => {
          const startTime = Date.now();

          // Optimistic update.
          animateToImmediately(defaultAnimation(), () => {
            this.myEntries = this.myEntries.filter((entry) => !this.selectedTimeStamps.has(entry.time));
          });
          globalMessage(meowAppMessageType.HISTORY_DELETED, this.selectedTimeStamps);

          // Real job.
          this.myMeowHistorian.deleteHistory(this.selectedTimeStamps).then(() => {
            // Report
            const duration = Date.now() - startTime;
            this.refreshInfo(duration);
          });
          this.selectedTimeStamps = new Set();
        }
      });
    }
    .direction(isPreferRightHand() ? Direction.Ltr : Direction.Rtl);
  }

  @Monitor('myApp.crossAppMessageTunnel')
  receiveMessage() {
    const msg = this.myApp.crossAppMessageTunnel!;
    if (msg.type == meowAppMessageType.HISTORY_DELETED) {
      if (this.isSelecting) {
        return; // Do nothing.
      }
      meow(`About to sync.`, 'Panel][WoofHistory', meowLevel.INFO);
      const startTime = Date.now(); // Sync.

      // Optimistic update.
      animateToImmediately(defaultAnimation(), () => {
        this.myEntries = this.myEntries.filter((entry) => !(msg.payload as Set<number>).has(entry.time));
      });

      // Report
      const duration = Date.now() - startTime;
      this.refreshInfo(duration);

    } else if (msg.type == meowAppMessageType.HISTORY_ADDED) {
      if (this.isSelecting) {
        return; // Do nothing.
      }
      if (this.myHistoryChunk != undefined && this.myHistoryChunk != this.myMeowHistorian.getChunk(0)) {
        return; // Not this month, not grand view, then no update.
      }
      meow(`About to sync for refresh.`, 'Panel][WoofHistory', meowLevel.INFO);
      this.search();
    }
  }

  /**
   * Submit search search. Only rely on this.myHistoryChunk.
   */
  async search() {
    const startTime = Date.now();
    const global = this.myHistoryChunk == undefined;
    this.isSearching = true;

    // Search
    let res: meowHistoryEntry[];
    if (this.useFastSearch) {
      // Use index
      if (global) {
        res = await this.myMeowHistorian.lookUpHistoryEntries(this.searchKey, Number.MAX_VALUE, false) ?? [];
      } else {
        res = await this.myMeowHistorian.lookUpHistoryEntriesFromChunk(this.myHistoryChunk!, this.searchKey, Number.MAX_VALUE, false) ?? [];
      }
    } else {
      // Use brute force
      if (global) {
        res = await this.myMeowHistorian.lookUpHistoryEntries(this.searchKey, Number.MAX_VALUE, true, 0.8) ?? [];
      } else {
        res = await this.myMeowHistorian.lookUpHistoryEntriesFromChunk(this.myHistoryChunk!, this.searchKey, Number.MAX_VALUE, true, 0.8) ?? [];
      }
    }

    meow(`Looked up history: ["${this.searchKey}", ${Number.MAX_VALUE}], result length ${res.length} (${Date.now() - startTime} ms)`, 'WoofHistory][Panel', meowLevel.WARN);

    // this.myEntries = await this.myMeowHistorian.lookUpHistoryEntries(this.searchKey, Number.MAX_VALUE) ?? [];
    this.myEntries = res;
    this.isSearching = false;
    const duration = Date.now() - startTime;
    this.refreshInfo(duration);
  }

  selectDeselectItem(item: meowHistoryEntry) {
    if (this.isSelecting) {
      if (this.selectedTimeStamps.has(item.time)) {
        this.selectedTimeStamps.delete(item.time);
      } else {
        this.selectedTimeStamps.add(item.time);
      }
    } else {
      this.requestVisit(item.url);
    }
  }

  deselectAll() {
    this.selectedTimeStamps.clear();
  }

  selectAll() {
    this.selectedTimeStamps = new Set(this.myEntries.map((entry) => entry.time));
  }

  /**
   * Empties the entire history — every month, not just the one on screen.
   * Called from the "Clear all" button (already double-confirmed by it).
   */
  clearEverything() {
    const startTime = Date.now();

    // Optimistic update.
    animateToImmediately(defaultAnimation(), () => {
      this.myEntries = [];
    });
    this.selectedTimeStamps = new Set();
    this.deselectAll();

    // Real job: wipe the chunk files and their indexes.
    this.myMeowHistorian.clearAll().then((ok) => {
      if (!ok) {
        // The Historian was busy; re-read from disk rather than showing a list
        // the storage does not agree with.
        this.myHistoryChunk = this.myMeowHistorian.getChunk(0);
        this.search();
        return;
      }
      // No chunk survives, so the month switcher has nothing left to offer.
      this.myHistoryChunk = undefined;
      globalMessage(meowAppMessageType.HISTORY_DELETED, new Set<number>([]));
      const duration = Date.now() - startTime;
      this.refreshInfo(duration);
      meow(`Cleared all history from the panel (${duration} ms)`, 'WoofHistory][Panel', meowLevel.WARN);
    });
  }

  /**
   * "Today" / "Yesterday" / "Mon" / "3/12" for a day group header.
   */
  dayLabel(item: meowHistoryEntry): string {
    const d = new Date(item.time);
    const now = new Date();
    const dayStart = (x: Date): number => {
      const c = new Date(x);
      c.setHours(0, 0, 0, 0);
      return c.getTime();
    };
    const days = Math.round((dayStart(now) - dayStart(d)) / 86_400_000);
    const ctx = this.getUIContext().getHostContext();
    if (days <= 0) return this.str($r('app.string.History_today'), ctx);
    if (days == 1) return this.str($r('app.string.History_yesterday'), ctx);
    if (days < 7) return this.weekday(d.getDay(), ctx);
    return `${d.getMonth() + 1}/${d.getDate()}`;
  }

  /** Resolves a string resource, falling back to a blank rather than the raw id. */
  private str(res: Resource, ctx: Context | undefined): string {
    if (!ctx) return '';
    return resource2String(res, ctx);
  }

  private weekday(day: number, ctx: Context | undefined): string {
    const table: Record<string, Resource> = {
      '0': $r('app.string.History_weekday_0'),
      '1': $r('app.string.History_weekday_1'),
      '2': $r('app.string.History_weekday_2'),
      '3': $r('app.string.History_weekday_3'),
      '4': $r('app.string.History_weekday_4'),
      '5': $r('app.string.History_weekday_5'),
      '6': $r('app.string.History_weekday_6'),
    };
    return this.str(table[day] ?? table['0'], ctx);
  }

  /**
   * How many of the loaded entries belong to this day. Used for the count chip
   * on the day header.
   */
  countOfDay(item: meowHistoryEntry): number {
    let n = 0;
    for (const e of this.myEntries) {
      if (e.dateKey == item.dateKey) n++;
    }
    return n;
  }

  /**
   * Refresh info of this month / current display information.
   * @param duration The duration of the last search process.
   * @returns A string.
   */
  refreshInfo(duration: number) {
    if (this.myHistoryChunk == undefined) {
      const info = `󰀩 (${this.myEntries.length}) (${duration} ms)`;
      this.requestRefreshTitle(info);
      return info;
    } else {
      const info = `${this.myHistoryChunk?.year}-${this.myHistoryChunk?.month} (${this.myEntries.length}/${this.myHistoryChunk?.getSize()}) (${duration} ms)`;
      this.requestRefreshTitle(info);
      return info;
    }
  }
}

export { HistoryPanel };