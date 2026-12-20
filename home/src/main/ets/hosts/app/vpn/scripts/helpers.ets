import { AppStorageV2 } from "@kit.ArkUI";
import { meowVpnHost } from "../classes/meowVpnHost";

let myVpn: meowVpnHost | undefined = undefined;

/**
 * Guarantee the existence of the meowVpnHost instance and return it.
 * @returns The meowVpnHost object!
 */
export function getMyVpn(): meowVpnHost {
  if (!myVpn) {
    myVpn = AppStorageV2.connect(meowVpnHost, () => new meowVpnHost())!;
  }
  return myVpn;
}