import { SegmentButtonV2Items } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { MooStringArrayList } from '../../../components/common/MooStringArrayList';
import { MooTabSegmentV2, MooTabSegmentV2Height } from '../../../components/common/MooTabSegmentV2';
import { MooTextInputV2 } from '../../../components/common/MooTextInputV2';
import { MooTextButton } from '../../../components/common/MooTextButton';
import { MooTextModifier } from '../../../components/common/MooTextModifier';
import { standardSpacing } from '../../../components/constants';
import { defaultAnimation, getMySettings } from '../../../components/settings';
import { meow, meowLevel } from '../../../catstypicalframework/utils/catsLogger';
import { UIContext } from '@kit.ArkUI';
import lazy { applyAdBlockerExceptions, applyEasyListFromDisk } from '../../../hosts/app/tabs/scripts/adBlocker';
import {
  addAdBlockSubscription, adBlockSubscriptions, meowAdBlockSources,
  pruneAdBlockSubscriptionFiles, refreshAdBlockSubscriptions, removeAdBlockSubscription
} from '../../../hosts/app/tabs/scripts/adBlockSubs';
import { adBlockExceptions, useAdBlock } from '../../../hosts/app/tabs/settings';
import { meowUiHost } from '../../../hosts/system/windows/classes/meowUiHost';
import { WoofUniFrame } from '../../WoofUniFrame';

/**
 * The subscriptions panel: a list of rule URLs, a new-URL input, and a
 * refresh button. Lives inside the dialog (a @CustomDialog struct cannot
 * carry @Local state, same pattern as VpnPanel in WoofVpn).
 */
@ComponentV2
struct AdBlockSubsPanel {
  @Local newSubUrl: string = '';
  @Local refreshing: boolean = false;

  /**
   * Refreshes every subscribed rule list, prunes stale files, then re-applies
   * the merged rule set. Called by the refresh button and after adding a URL.
   */
  async refreshNow(): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    try {
      const context = UIContext.getLastFocusedUIContext()?.getHostContext();
      if (!context) {
        return;
      }
      await refreshAdBlockSubscriptions(context.filesDir);
      await pruneAdBlockSubscriptionFiles(context.filesDir);
      await applyEasyListFromDisk();
      getMySettings().requestSaveToDisk();
    } catch (e) {
      meow(`AdBlockSubsPanel refreshNow failed: ${e}`, 'AdBlockSubsPanel', meowLevel.ERROR);
    }
    this.refreshing = false;
  }

  build() {
    Column({ space: standardSpacing }) {
      // --- Rule subscriptions ---
      Text($r('app.string.AdBlocker_subs_title')).attributeModifier(new MooTextModifier()).opacity(0.8);
      MooStringArrayList({
        list: adBlockSubscriptions(),
        onEdited: (index: number, newValue: string) => {
          adBlockSubscriptions()[index] = newValue.trim();
          getMySettings().requestSaveToDisk();
        },
        onDelete: (index: number) => {
          removeAdBlockSubscription(adBlockSubscriptions()[index]);
          getMySettings().requestSaveToDisk();
        },
        onNew: () => {
          this.newSubUrl = meowAdBlockSources[0].url;
        }
      })
        .opacity(useAdBlock() ? 1 : 0.5)
        .animation(defaultAnimation())
        .layoutWeight(1);

      // New subscription input + add button
      Row({ space: standardSpacing * 0.75 }) {
        MooTextInputV2({
          text: this.newSubUrl,
          onChange: (c) => {
            this.newSubUrl = c;
          }
        }).layoutWeight(1);
        MooTextButton({
          text: $r('app.string.AdBlocker_subs_add'),
          clickAction: () => {
            if (addAdBlockSubscription(this.newSubUrl)) {
              getMySettings().requestSaveToDisk();
              this.newSubUrl = '';
              this.refreshNow();
            }
          }
        });
      };

      // Refresh button
      MooTextButton({
        text: this.refreshing ? $r('app.string.AdBlocker_subs_refreshing') : $r('app.string.AdBlocker_subs_refresh'),
        clickAction: () => {
          this.refreshNow();
        }
      }).margin({ bottom: MooTabSegmentV2Height + standardSpacing });
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%');
  }
}

@CustomDialog
export struct WoofAdBlockerDialog {
  controller: CustomDialogController;
  @Require myUi: meowUiHost;
  domain: string = 'meow.net';

  aboutToAppear(): void {
    // If with params (Opened this when browsing something)
    if (this.myUi.myDialog.lastRequest && this.myUi.myDialog.lastRequest.param) {
      this.domain = this.myUi.myDialog.lastRequest.param as string;
    }
  }

  build() {
    WoofUniFrame({
      controller: this.controller, myUi: this.myUi, shiftBackgroundColor: true,
      title: $r('app.string.AdBlocker'),
      tutorial: $r('app.string.AdBlocker_tutorial'),
    }) {
      Stack() {
        AdBlockSubsPanel();

        // Bottom bar: exception list toggle (existing behaviour)
        MooTabSegmentV2({
          initSelected: useAdBlock() ? 1 : 0,
          items: new SegmentButtonV2Items([{ text: $r('app.string.General_disabled') }, { text: $r('app.string.General_pardonListed') }]),
          onSelected: (index) => {
            // 'top' | 'bottom'
            switch (index) {
              case 0:
                getMySettings().setByIndex(52, false);
                webview.AdsBlockManager.setAdsBlockRules('', true); // no rules: block nothing
                break;
              case 1:
                getMySettings().setByIndex(52, true);
                applyEasyListFromDisk(); // re-apply the rule set immediately
                break;
              default:
                break;
            }
          }
        });
      }
      .padding(standardSpacing)
      .alignContent(Alignment.Bottom);
    };
  }
}