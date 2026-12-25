import { SegmentButtonV2Items, UIContext } from "@kit.ArkUI";
import { resource2String } from "../../../catstypicalframework/utils/resource";
import { defaultRoundedRadius } from "../../../catstypicalframework/utils/ui";
import { MooCapsuleButton } from "../../../components/common/MooCapsuleButton";
import { MooStringArrayList } from "../../../components/common/MooStringArrayList";
import { MooSwitch } from "../../../components/common/MooSwitch";
import { MooTabSegmentV2 } from "../../../components/common/MooTabSegmentV2";
import { MooTextModifier } from "../../../components/common/MooTextModifier";
import { UniContentCard } from "../../../components/common/UniContentCard";
import { UniRowOfCapsuleButtons } from "../../../components/common/UniRowOfCapsuleButtons";
import { meowThemeColorType, mooTextType, standardSpacing } from "../../../components/constants";
import { getMySettings, getColor, isPreferRightHand, useEffects } from "../../../components/settings";
import { getMyVpn } from "../../../hosts/app/vpn/scripts/helpers";
import { meowVpnHost } from "../../../hosts/app/vpn/classes/meowVpnHost";
import { meowVpnNode } from "../../../hosts/app/vpn/classes/meowVpnNode";
import {
  meowVpnRouting,
  meowVpnSourceInfo,
  meowVpnSources,
  routingOf,
  routingSegmentIndex,
} from "../../../hosts/app/vpn/scripts/subscriptions";
import { meowUiHost } from "../../../hosts/system/windows/classes/meowUiHost";
import { WoofUniFrame } from "../../WoofUniFrame";

@ComponentV2
struct VpnPanel {
  // Hosts
  @Param @Require myUi: meowUiHost;
  // This panel's data
  @Local myVpn: meowVpnHost = getMyVpn();

  aboutToAppear(): void {
    // Make sure the host has nodes to show even before the user touches it.
    if (this.myVpn.nodes.length === 0) {
      this.myVpn.switchSource(this.myVpn.recommendedSourceId());
    }
  }

  build() {
    Scroll() {
      Column({ space: standardSpacing }) {
        // --- Source picker ---
        UniContentCard({ title: $r('app.string.Vpn_sources'), icon: $r('sys.symbol.globe_badge_message'), expanded: true, shiftBackgroundColor: !useEffects() }) {
          Column({ space: standardSpacing }) {
            Repeat(meowVpnSources)
              .each((item) => {
                this.sourceRow(item.item);
              });
          }
          .width('100%');
        };

        // --- The VPN itself ---
        UniContentCard({ title: $r('app.string.Vpn'), icon: $r('sys.symbol.lock_shield'), expanded: true, shiftBackgroundColor: !useEffects() }) {
          Column({ space: standardSpacing }) {
            MooSwitch({
              text: $r('app.string.Vpn_enable'),
              isOn: this.myVpn.enabled,
              onChange: (value: boolean) => {
                if (value) {
                  this.myVpn.enable();
                } else {
                  this.myVpn.disable();
                }
              },
            });

            // Status line: the active node, or a hint when off.
            Row({ space: standardSpacing }) {
              SymbolGlyph(this.myVpn.enabled ? $r('sys.symbol.lock_shield_fill') : $r('sys.symbol.lock_shield'))
                .fontSize(20)
                .fontColor([this.myVpn.enabled ? $r('app.color.nya_brand') : getColor(meowThemeColorType.FONT)]);
              Text(this.statusLine())
                .attributeModifier(new MooTextModifier())
                .layoutWeight(1)
                .fontSize(14);
            }
            .width('100%');

            if (this.myVpn.busy) {
              Row({ space: standardSpacing }) {
                LoadingProgress().width(16).height(16).color($r('app.color.nya_brand'));
                Text($r('app.string.Vpn_probing')).fontSize(13).fontColor(getColor(meowThemeColorType.FONT)).opacity(0.7);
              }
              .width('100%');
            }

            if (this.myVpn.error) {
              Text(this.myVpn.error).fontSize(13).fontColor('#E1574A').width('100%');
            }

            MooSwitch({
              text: $r('app.string.Vpn_auto_update'),
              isOn: this.autoUpdateOn(),
              onChange: (value: boolean) => {
                getMySettings().settingsData[109].value = value;
                getMySettings().requestSaveToDisk();
                if (value) {
                  this.myVpn.scheduleAutoUpdate();
                } else {
                  this.myVpn.stopAutoUpdate();
                }
              },
            });

            UniRowOfCapsuleButtons() {
              MooCapsuleButton({
                text: $r('app.string.Vpn_test'),
                clickAction: () => {
                  this.myVpn.probeAll();
                },
              });
            }
          }
          .width('100%');
        };

        // --- Split tunneling ---
        UniContentCard({ title: $r('app.string.Vpn_routing'), icon: $r('sys.symbol.shuffle'), expanded: true, shiftBackgroundColor: !useEffects() }) {
          Column({ space: standardSpacing }) {
            Text($r('app.string.Vpn_routing_tutorial'))
              .attributeModifier(new MooTextModifier())
              .fontSize(12)
              .opacity(0.55)
              .width('100%');

            MooTabSegmentV2({
              initSelected: routingSegmentIndex(routingOf(this.routingSetting())),
              items: new SegmentButtonV2Items([
                { text: $r('app.string.Vpn_routing_split') },
                { text: $r('app.string.Vpn_routing_all') },
                { text: $r('app.string.Vpn_routing_none') },
              ]),
              onSelected: (index: number) => {
                this.myVpn.setRoutingBySegment(index);
              },
            });

            // Only the split mode actually uses the domain list.
            Column({ space: standardSpacing }) {
              Text($r('app.string.Vpn_routing_direct'))
                .attributeModifier(new MooTextModifier(mooTextType.TITLE))
                .fontSize(14)
                .width('100%');
              MooStringArrayList({
                list: this.directDomainList(),
                onEdited: (index: number, newValue: string) => {
                  this.directDomainList()[index] = newValue;
                  getMySettings().requestSaveToDisk();
                  this.myVpn.reapplyIfLive();
                },
                onDelete: (index: number) => {
                  this.directDomainList().splice(index, 1);
                  getMySettings().requestSaveToDisk();
                  this.myVpn.reapplyIfLive();
                },
                onNew: () => {
                  this.directDomainList().push('example.com');
                  getMySettings().requestSaveToDisk();
                  this.myVpn.reapplyIfLive();
                },
              });
              if (this.myVpn.enabled && this.myVpn.bypassCount > 0) {
                Text(resource2String($r('app.string.Vpn_routing_bypassed'), this.getUIContext().getHostContext()!) + ` ${this.myVpn.bypassCount}`)
                  .fontSize(12)
                  .fontColor(getColor(meowThemeColorType.FONT))
                  .opacity(0.6)
                  .width('100%');
              }
            }
            .width('100%')
            .opacity(this.isSplit() ? 1 : 0.45)
            .enabled(this.isSplit());
          }
          .width('100%');
        };

        // --- Node list ---
        UniContentCard({ title: $r('app.string.Vpn_nodes'), icon: $r('sys.symbol.network_acceleration'), expanded: true, shiftBackgroundColor: !useEffects() }) {
          if (this.myVpn.nodes.length > 0) {
            Column({ space: standardSpacing }) {
              Repeat(this.myVpn.nodes)
                .each((item) => {
                  this.nodeRow(item.item);
                });
            }
            .width('100%');
          } else {
            Text($r('app.string.Vpn_no_nodes')).fontSize(14).fontColor(getColor(meowThemeColorType.FONT)).opacity(0.7);
          }
        };

        // --- About ---
        UniContentCard({ title: $r('app.string.Vpn_about'), icon: $r('sys.symbol.info_circle'), expanded: false, shiftBackgroundColor: !useEffects() }) {
          Text($r('app.string.Vpn_about_body'))
            .fontSize(14)
            .fontColor(getColor(meowThemeColorType.FONT))
            .opacity(0.85)
            .lineHeight(22)
            .width('100%');
        };
      }
      .width('100%')
      .padding({ left: standardSpacing, right: standardSpacing, bottom: standardSpacing * 2 });
    }
    .scrollBar(BarState.Off)
    .width('100%')
    .height('100%');
  }

  // --- Builders ---

  /**
   * One subscription source row: name, description, recommended badge.
   */
  @Builder
  sourceRow(source: meowVpnSourceInfo) {
    Row({ space: standardSpacing }) {
      // Selection ring, tinted when this source is the active one.
      Stack() {
        Circle()
          .width(20).height(20)
          .fill(source.id === this.myVpn.activeSourceId ? $r('app.color.nya_brand') : Color.Transparent)
          .stroke(getColor(meowThemeColorType.FONT))
          .strokeWidth(1.5)
          .opacity(source.id === this.myVpn.activeSourceId ? 1 : 0.5);
        if (source.id === this.myVpn.activeSourceId) {
          Circle().width(8).height(8).fill(Color.White);
        }
      }
      .width(20).height(20);
      Column() {
        Row({ space: standardSpacing * 0.5 }) {
          Text(source.label).attributeModifier(new MooTextModifier(mooTextType.TITLE)).fontSize(16);
          if (source.recommended) {
            Text($r('app.string.Vpn_recommended'))
              .fontSize(11)
              .fontColor(Color.White)
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .backgroundColor($r('app.color.nya_brand'))
              .borderRadius(8);
          }
        }
        Text(source.desc).fontSize(12).fontColor(getColor(meowThemeColorType.FONT)).opacity(0.6);
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1);
      if (source.refreshable) {
        SymbolGlyph($r('sys.symbol.arrow_down_to_line'))
          .fontSize(18)
          .fontColor([$r('app.color.nya_brand')])
          .opacity(this.myVpn.busy ? 0.4 : 1)
          .onClick(() => {
            const hostCtx: Context | undefined = UIContext.getLastFocusedUIContext()?.getHostContext();
            if (hostCtx) {
              this.myVpn.refreshSource(source.id, hostCtx.filesDir);
            }
          });
      }
    }
    .width('100%')
    .padding(standardSpacing * 0.75)
    .borderRadius(defaultRoundedRadius)
    .backgroundColor(source.id === this.myVpn.activeSourceId ? $r('app.color.nya_button_active_bg') : Color.Transparent)
    .onClick(() => {
      this.myVpn.switchSource(source.id);
    });
  }

  /**
   * One node row: name, protocol detail, latency badge, active highlight.
   */
  @Builder
  nodeRow(node: meowVpnNode) {
    Row({ space: standardSpacing }) {
      Stack() {
        Circle()
          .width(20).height(20)
          .fill(this.isActive(node) ? $r('app.color.nya_brand') : Color.Transparent)
          .stroke(getColor(meowThemeColorType.FONT))
          .strokeWidth(1.5)
          .opacity(this.isActive(node) ? 1 : 0.5);
        if (this.isActive(node)) {
          Circle().width(8).height(8).fill(Color.White);
        }
      }
      .width(20).height(20);
      Column() {
        Row({ space: standardSpacing * 0.5 }) {
          Text(node.name).attributeModifier(new MooTextModifier(mooTextType.TITLE)).fontSize(15);
          if (this.isActive(node)) {
            Text($r('app.string.Vpn_active'))
              .fontSize(11)
              .fontColor(Color.White)
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .backgroundColor($r('app.color.nya_brand'))
              .borderRadius(8);
          }
        }
        Text(node.detail).fontSize(12).fontColor(getColor(meowThemeColorType.FONT)).opacity(0.6);
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1);

      // Latency badge
      Text(node.latencyLabel)
        .fontSize(13)
        .fontColor(this.latencyColor(node))
        .padding({ left: 8, right: 8, top: 2, bottom: 2 })
        .borderRadius(8)
        .backgroundColor(node.latency > 0 && node.latency < 300 ? $r('app.color.nya_button_active_bg') : Color.Transparent);
    }
    .width('100%')
    .padding(standardSpacing * 0.75)
    .borderRadius(defaultRoundedRadius)
    .backgroundColor(this.isActive(node) ? $r('app.color.nya_button_active_bg') : Color.Transparent)
    .onClick(() => {
      this.myVpn.pickNode(this.myVpn.nodeKey(node));
      if (!this.myVpn.enabled) {
        this.myVpn.enable();
      }
    });
  }

  // --- Getters ---

  /**
   * Whether a node is the active one. Reads the @Trace activeNodeKey instead
   * of the plain (non-reactive) node.active field, so the radio lights up
   * the moment pickNode lands.
   */
  isActive(node: meowVpnNode): boolean {
    return this.myVpn.activeNodeKey === this.myVpn.nodeKey(node);
  }

  /**
   * The stored routing mode (#103) as a raw string.
   */
  routingSetting(): string {
    return `${getMySettings().settingsData[103].value ?? ''}`;
  }

  /**
   * The user's own direct-domain array (#104), passed by reference so the
   * list component's in-place edits land on the stored value.
   */
  directDomainList(): string[] {
    const v = getMySettings().settingsData[104].value;
    return Array.isArray(v) ? v as string[] : [];
  }

  /**
   * Whether the split mode is selected, i.e. whether the domain list below
   * the segment control is the one in effect.
   */
  isSplit(): boolean {
    return routingOf(this.routingSetting()) === meowVpnRouting.SPLIT;
  }

  /**
   * The #109 auto-update switch value.
   */
  autoUpdateOn(): boolean {
    return getMySettings().settingsData[109].value as boolean;
  }

  /**
   * The status line: the active node name, or a hint when off.
   */
  statusLine(): string {
    if (!this.myVpn.enabled) {
      return '';
    }
    const active = this.myVpn.nodes.find((n: meowVpnNode) => this.isActive(n));
    if (active) {
      return `${active.name} · ${active.latencyLabel}`;
    }
    return '';
  }

  /**
   * Colour of a latency badge: green (<150), amber (<400), red otherwise.
   */
  latencyColor(node: meowVpnNode): ResourceColor {
    if (node.probing) {
      return getColor(meowThemeColorType.FONT);
    }
    if (node.latency < 0) {
      return getColor(meowThemeColorType.FONT);
    }
    if (node.latency < 150) {
      return '#3BA55D';
    }
    if (node.latency < 400) {
      return '#D9A521';
    }
    return '#E1574A';
  }
}

@CustomDialog
struct WoofVpnDialog {
  controller: CustomDialogController;
  @Require myUi: meowUiHost;

  build() {
    WoofUniFrame({ controller: this.controller, title: $r('app.string.Vpn'), shiftBackgroundColor: true, myUi: this.myUi }) {
      VpnPanel({ myUi: this.myUi });
    };
  }
}

export { WoofVpnDialog };