import abilityTest from './Ability.test'
import vpnDomainsTest from './VpnDomains.test'
import vpnSubscriptionsTest from './VpnSubscriptions.test'
import settingsEntryTest from './SettingsEntry.test'
import appFlowTest from './AppFlow.test'
import passwordVaultTest from './PasswordVault.test'
import videoSnifferTest from './VideoSniffer.test'
import tabsDisplayTest from './TabsDisplay.test'
import pageSnapshotTest from './PageSnapshot.test'
import antiHijackTest from './AntiHijack.test'
import adCosmeticTest from './AdCosmetic.test'
import playerSeekTest from './PlayerSeek.test'
import pageVideoPauseTest from './PageVideoPause.test'
import vpnWsTest from './VpnWs.test'
import vpnNodeTest from './VpnNode.test'
import swipeNavigateTest from './SwipeNavigate.test'

export default function testsuite() {
  abilityTest()
  vpnDomainsTest()
  vpnSubscriptionsTest()
  settingsEntryTest()
  appFlowTest()
  passwordVaultTest()
  videoSnifferTest()
  tabsDisplayTest()
  pageSnapshotTest()
  antiHijackTest()
  adCosmeticTest()
  playerSeekTest()
  pageVideoPauseTest()
  vpnWsTest()
  vpnNodeTest()
  swipeNavigateTest()
}