import { resource2String } from '../../../../catstypicalframework/utils/resource';
import { defaultItemRadius } from '../../../../catstypicalframework/utils/ui';
import { domainOf } from '../../../../catstypicalframework/utils/url';
import { meowHistoryEntry } from '../../../../hosts/userdata/history/classes/meowHistoryEntry';
import { MooTextModifier } from '../../../common/MooTextModifier';
import { fontSizeSmall, meowThemeColorType, standardSpacing } from '../../../constants';
import { getColor } from '../../../settings';

/**
 * One row in the history list.
 *
 * Redesign rationale — the previous version printed the raw URL as the primary
 * text and the clock time as an afterthought, so a list of ten entries read as
 * a wall of `https://...` with no way to tell them apart. This version puts the
 * human-readable part first:
 *
 *   ┌──────────────────────────────────────────────┐
 *   │ [site badge]  Page title              14:02 │
 *   │               example.com/some/path    Mar 3│
 *   └──────────────────────────────────────────────┘
 *
 * - the badge is a short, stable site label (the domain) instead of a favicon
 *   fetch, so the list never flickers while scrolling;
 * - the title carries the weight, the URL is demoted to a dim second line;
 * - the time is relative ("3 min ago", "Yesterday 14:02") so recency is
 *   readable at a glance; the exact clock time only shows for today.
 */
@ComponentV2
struct HistoryEntry {
  // Params
  @Param @Require item: meowHistoryEntry;
  // Environments
  @Param @Require isSelected: boolean;
  @Param @Require isSelecting: boolean;
  // Events
  @Event clickAction: () => void;

  build() {
    Row({ space: standardSpacing * 0.75 }) {
      // Selection tick. Reserved a fixed slot so rows do not shift when the
      // edit mode is toggled.
      if (this.isSelecting) {
        SymbolGlyph(this.isSelected ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
          .fontSize(fontSizeSmall + 6)
          .fontColor([this.isSelected ? $r('app.color.nya_brand') : getColor(meowThemeColorType.FONT)])
          .opacity(this.isSelected ? 1 : 0.35);
      }

      // Site badge — the domain, short and recognisable.
      Text(this.siteLabel)
        .fontColor($r('app.color.nya_brand'))
        .backgroundColor($r('app.color.nya_button_active_bg'))
        .fontSize(fontSizeSmall - 2)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: standardSpacing * 0.5, right: standardSpacing * 0.5, top: 2, bottom: 2 })
        .borderRadius(defaultItemRadius)
        .constraintSize({ maxWidth: 110 });

      // Title + URL.
      Column({ space: 2 }) {
        Text(this.displayTitle)
          .attributeModifier(new MooTextModifier())
          .fontWeight(FontWeight.Medium)
          .maxLines(1);
        if (this.showsUrlLine) {
          Text(this.displayUrl)
            .attributeModifier(new MooTextModifier())
            .fontSize(fontSizeSmall - 2)
            .maxLines(1)
            .opacity(0.55);
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1);

      // Relative time.
      Text(this.relativeTime)
        .attributeModifier(new MooTextModifier())
        .fontSize(fontSizeSmall - 2)
        .maxLines(1)
        .opacity(0.5);
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.clickAction();
    })
    .padding(standardSpacing * 0.75)
    .borderRadius(defaultItemRadius)
    .backgroundColor(this.isSelected && this.isSelecting ? $r('app.color.nya_button_hover') : Color.Transparent)
    .hoverEffect(HoverEffect.Highlight);
  }

  /**
   * The badge text: the domain, or the whole URL when it cannot be parsed.
   */
  get siteLabel(): string {
    const d = domainOf(this.item.url);
    if (d) return d;
    // Fall back to the scheme-stripped head so the badge is never empty.
    const stripped = this.item.url.replace(/^[a-z]+:\/\/(www\.)?/i, '');
    return stripped.split('/')[0] || this.item.url;
  }

  /**
   * Title when there is one, otherwise the URL. Most local / file:// pages have
   * no <title>, so this is a common case rather than an edge case.
   */
  get displayTitle(): string {
    return this.item.title && this.item.title.trim().length > 0 ? this.item.title : this.shortUrl;
  }

  get showsUrlLine(): boolean {
    // Only worth a second line when the title is NOT already the URL.
    return !!(this.item.title && this.item.title.trim().length > 0 && this.item.title !== this.item.url);
  }

  get displayUrl(): string {
    return this.shortUrl;
  }

  /**
   * A URL trimmed for display: no scheme, no trailing slash.
   */
  get shortUrl(): string {
    let u = this.item.url;
    u = u.replace(/^[a-z]+:\/\/(www\.)?/i, '');
    if (u.endsWith('/')) u = u.slice(0, -1);
    return u;
  }

  /**
   * "14:02" for today, "Yesterday 14:02" for yesterday, "Mar 3 14:02" before
   * that. Relative-and-compact: the goal is to answer "how recent is this"
   * without a full date stamp on every row.
   */
  get relativeTime(): string {
    const d = new Date(this.item.time);
    const now = new Date();
    const hh = String(d.getHours()).padStart(2, '0');
    const mm = String(d.getMinutes()).padStart(2, '0');
    const clock = `${hh}:${mm}`;

    // Compare calendar days, not 24h windows — otherwise "yesterday" would flip
    // over depending on when in the day the page was opened.
    const dayStart = (x: Date): number => {
      const c = new Date(x);
      c.setHours(0, 0, 0, 0);
      return c.getTime();
    };
    const days = Math.round((dayStart(now) - dayStart(d)) / 86_400_000);

    const ctx = this.getUIContext().getHostContext();

    if (days <= 0) {
      const mins = Math.floor((now.getTime() - d.getTime()) / 60_000);
      if (mins < 1) return this.str($r('app.string.History_justNow'), ctx);
      if (mins < 60) return this.str($r('app.string.History_minAgo'), ctx, mins);
      return clock;
    }
    if (days == 1) return `${this.str($r('app.string.History_yesterday'), ctx)} ${clock}`;
    if (days < 7) return `${this.weekday(d.getDay(), ctx)} ${clock}`;
    return `${d.getMonth() + 1}/${d.getDate()} ${clock}`;
  }

  /** Resolves a string resource, falling back to a blank rather than the raw id. */
  private str(res: Resource, ctx: Context | undefined, ...args: number[]): string {
    if (!ctx) return '';
    const raw = resource2String(res, ctx);
    return args.length > 0 ? raw.replace(/%d/, String(args[0])) : raw;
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
}

export { HistoryEntry };