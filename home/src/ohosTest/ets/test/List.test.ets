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
import playerSeekTest from './PlayerSeek.test'
import pageVideoPauseTest from './PageVideoPause.test'
import vpnWsTest from './VpnWs.test'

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
  playerSeekTest()
  pageVideoPauseTest()
  vpnWsTest()
}