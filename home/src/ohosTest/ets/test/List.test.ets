import abilityTest from './Ability.test'
import vpnDomainsTest from './VpnDomains.test'
import vpnSubscriptionsTest from './VpnSubscriptions.test'
import settingsEntryTest from './SettingsEntry.test'
import appFlowTest from './AppFlow.test'

export default function testsuite() {
  abilityTest()
  vpnDomainsTest()
  vpnSubscriptionsTest()
  settingsEntryTest()
  appFlowTest()
}