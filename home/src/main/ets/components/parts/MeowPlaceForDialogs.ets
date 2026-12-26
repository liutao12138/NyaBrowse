import { defaultRoundedRadius } from '../../catstypicalframework/utils/ui';
import lazy { WoofBookmarksDialog } from '../../dialogs/parts/WoofBookmarks/WoofBookmarks';
import lazy { WoofBookmarkAddDialog } from '../../dialogs/public/WoofBookmarkAdd/WoofBookmarkAdd';
import lazy { WoofCatsDevDialog } from '../../dialogs/parts/WoofCatsDev/WoofCatsDevCards';
import lazy { WoofCreditsDialog } from '../../dialogs/parts/WoofCredits/WoofCredits';
import lazy { WoofDownloadsDialog } from '../../dialogs/parts/WoofDownloads/WoofDownloads';
import lazy { WoofHistoryDialog } from '../../dialogs/parts/WoofHistory/WoofHistory';
import lazy { WoofScratchingBoardDialog } from '../../dialogs/parts/WoofScratchingBoard/WoofScratchingBoard';
import lazy { WoofSettingsDialog } from '../../dialogs/parts/WoofSettings/WoofSettings';
import lazy { WoofUpdatesDialog } from '../../dialogs/parts/WoofUpdates/WoofUpdates';
import lazy { WoofErrorPromptDialog } from '../../dialogs/public/WoofErrorPrompt/WoofErrorPrompt';
import lazy { WoofKeyShortcutPickerDialog } from '../../dialogs/public/WoofKeyShortcutPicker/WoofKeyShortcutPicker';
import lazy { WoofQRDialog } from '../../dialogs/public/WoofQR/WoofQR';
import lazy { WoofCustomScanDialog } from '../../dialogs/public/WoofScan/WoofCustomScan';
import lazy { WoofAdBlockerDialog } from '../../dialogs/settings/WoofAdBlocker/WoofAdBlocker';
import lazy { WoofCookiesDialog } from '../../dialogs/settings/WoofCookies/WoofCookies';
import lazy { WoofPasswordsDialog } from '../../dialogs/settings/WoofPasswords/WoofPasswords';
import lazy { WoofDarkDialog } from '../../dialogs/settings/WoofDark/WoofDark';
import lazy { WoofJavaScriptsDialog } from '../../dialogs/settings/WoofJavaScripts/WoofJavaScripts';
import lazy { WoofKeyShortcutsDialog } from '../../dialogs/settings/WoofKeyShortcuts/WoofKeyShortcuts';
import lazy { WoofPermissionSettingsDialog } from '../../dialogs/settings/WoofPermissionSettings/WoofPermissionSettings';
import lazy { WoofVpnDialog } from '../../dialogs/settings/WoofVpn/WoofVpn';
import lazy { WoofWebImagesDialog } from '../../dialogs/settings/WoofWebImages/WoofWebImages';
import lazy { WoofWebStorageDialog } from '../../dialogs/settings/WoofWebStorage/WoofWebStorage';
import lazy { WoofDownloadAskDialog } from '../../dialogs/web/misc/WoofDownloadAsk';
import lazy { WoofHttpAuthDialog } from '../../dialogs/web/misc/WoofHttpAuth';
import lazy { WoofJumpDialog } from '../../dialogs/web/misc/WoofJump';
import lazy { WoofPinShortcutDialog } from '../../dialogs/web/misc/WoofPinShortcut';
import lazy { WoofSslErrorDialog } from '../../dialogs/web/misc/WoofSslError';
import lazy { WoofWebGeolocationDialog } from '../../dialogs/web/permissions/WoofLocation';
import lazy { WoofPermissionsDialog } from '../../dialogs/web/permissions/WoofPermissions';
import lazy { WoofRequestScreenCaptureDialog } from '../../dialogs/web/permissions/WoofRequestScreenCapture';
import lazy { WoofQuickSEDialog } from '../../dialogs/web/settings/WoofQuickSE';
import lazy { WoofQuickUADialog } from '../../dialogs/web/settings/WoofQuickUA';
import lazy { WoofAlertDialog } from '../../dialogs/web/window/WoofAlert';
import lazy { WoofConfirmDialog } from '../../dialogs/web/window/WoofConfirm';
import lazy { WoofPromptDialog } from '../../dialogs/web/window/WoofPrompt';
import { openDialogRequest, openDialogRequestType } from '../../hosts/system/dialogs/classes/meowDialogManager';
import { meowUiHost } from '../../hosts/system/windows/classes/meowUiHost';
import lazy { localMessage, meowAppMessageType } from '../../hosts/system/windows/scripts/messaging';

/**
 * A place for dialogs.
 * Cooperates with meowDialogManager class.
 */
@ComponentV2
struct MeowPlaceForDialogs {
  @Param @Require myUi: meowUiHost;

  woofErrorPromptDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofErrorPromptDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofCatsDevDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofCatsDevDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofSettingsDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofSettingsDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofBookmarksDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofBookmarksDialog({ myUi: this.myUi, selectMode: false }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofBookmarksPickerDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofBookmarksDialog({
      myUi: this.myUi, selectMode: true,
      onSelect: (folder, path) => {
        if (folder) localMessage(this.myUi, meowAppMessageType.BOOKMARKS_PICKED, path);
      }
    }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofAdBlockerDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofAdBlockerDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofWebImagesDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofWebImagesDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofJavaScriptsDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofJavaScriptsDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofDarkDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofDarkDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofKeyShortcutsDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofKeyShortcutsDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofKeyShortcutsPickerDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofKeyShortcutPickerDialog({
      myUi: this.myUi, onConfirm: (bind) => {
        localMessage(this.myUi, meowAppMessageType.KEY_SHORTCUTS_PICKED, bind);
      }
    }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofHistoryDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofHistoryDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofCookiesDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofCookiesDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofPasswordsDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofPasswordsDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofUpdatesDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofUpdatesDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofQRDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofQRDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofQuickUADialogController: CustomDialogController = new CustomDialogController({
    builder: WoofQuickUADialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofQuickSEDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofQuickSEDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofCreditsDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofCreditsDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofScratchingBoardDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofScratchingBoardDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofDownloadsDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofDownloadsDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofJumpDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofJumpDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofAlertDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofAlertDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofConfirmDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofConfirmDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofPromptDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofPromptDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofSslErrorDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofSslErrorDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofPermissionsDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofPermissionsDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofRequestScreenCaptureDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofRequestScreenCaptureDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofWebGeolocationDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofWebGeolocationDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofHttpAuthDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofHttpAuthDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofDownloadAskDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofDownloadAskDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofPinShortcutDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofPinShortcutDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofWebStorageDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofWebStorageDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    height: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofCustomScanDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofCustomScanDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    // width: '95%',
    // height: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofPermissionSettingsDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofPermissionSettingsDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofVpnDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofVpnDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    width: '95%',
    cornerRadius: defaultRoundedRadius + 4,
  });
  woofBookmarkAddDialogController: CustomDialogController = new CustomDialogController({
    builder: WoofBookmarkAddDialog({ myUi: this.myUi }),
    alignment: DialogAlignment.Center,
    cornerRadius: defaultRoundedRadius + 4,
  });

  // The request object each dialog was last opened for. Used to skip a stale
  // re-trigger: `lastRequest` lives on the per-window meowDialogManager (it
  // survives tab changes and component re-creation), so a re-mounted or
  // re-observed MeowPlaceForDialogs would otherwise re-open the dialog of an
  // old request. Same request reference => nothing new to show.
  private openedFor: Map<CustomDialogController, openDialogRequest> = new Map();

  build() {
    // Nothing
  }

  @Monitor('myUi.myDialog.lastRequest')
  openRequestedDialog() {
    const lastRequest = this.myUi.myDialog.lastRequest;
    if (!lastRequest) {
      return;
    }
    switch (lastRequest.target) {
      case openDialogRequestType.ERROR_PROMPT:
        this.openDialog(this.woofErrorPromptDialogController, lastRequest);
        break;
      case openDialogRequestType.DEV:
        this.openDialog(this.woofCatsDevDialogController, lastRequest);
        break;
      case openDialogRequestType.SETTINGS:
        this.openDialog(this.woofSettingsDialogController, lastRequest);
        break;
      case openDialogRequestType.BOOKMARKS:
        this.openDialog(this.woofBookmarksDialogController, lastRequest);
        break;
      case openDialogRequestType.BOOKMARKS_PICKER:
        this.openDialog(this.woofBookmarksPickerDialogController, lastRequest);
        break;
      case openDialogRequestType.ADBLOCKER:
        this.openDialog(this.woofAdBlockerDialogController, lastRequest);
        break;
      case openDialogRequestType.WEB_IMAGES:
        this.openDialog(this.woofWebImagesDialogController, lastRequest);
        break;
      case openDialogRequestType.WEB_JAVASCRIPTS:
        this.openDialog(this.woofJavaScriptsDialogController, lastRequest);
        break;
      case openDialogRequestType.DARK:
        this.openDialog(this.woofDarkDialogController, lastRequest);
        break;
      case openDialogRequestType.KEY_SHORTCUTS:
        this.openDialog(this.woofKeyShortcutsDialogController, lastRequest);
        break;
      case openDialogRequestType.KEY_SHORTCUTS_PICKER:
        this.openDialog(this.woofKeyShortcutsPickerDialogController, lastRequest);
        break;
      case openDialogRequestType.HISTORY:
        this.openDialog(this.woofHistoryDialogController, lastRequest);
        break;
      case openDialogRequestType.COOKIES:
        this.openDialog(this.woofCookiesDialogController, lastRequest);
        break;
      case openDialogRequestType.PASSWORDS:
        this.openDialog(this.woofPasswordsDialogController, lastRequest);
        break;
      case openDialogRequestType.UPDATES:
        this.openDialog(this.woofUpdatesDialogController, lastRequest);
        break;
      case openDialogRequestType.QR:
        this.openDialog(this.woofQRDialogController, lastRequest);
        break;
      case openDialogRequestType.QUICK_UA:
        this.openDialog(this.woofQuickUADialogController, lastRequest);
        break;
      case openDialogRequestType.QUICK_SE:
        this.openDialog(this.woofQuickSEDialogController, lastRequest);
        break;
      case openDialogRequestType.CREDITS:
        this.openDialog(this.woofCreditsDialogController, lastRequest);
        break;
      case openDialogRequestType.SCRATCHING_BOARD:
        this.openDialog(this.woofScratchingBoardDialogController, lastRequest);
        break;
      case openDialogRequestType.DOWNLOADS:
        this.openDialog(this.woofDownloadsDialogController, lastRequest);
        break;
      case openDialogRequestType.DOWNLOAD_ASK:
        this.openDialog(this.woofDownloadAskDialogController, lastRequest);
        break;
      case openDialogRequestType.JUMP:
        this.openDialog(this.woofJumpDialogController, lastRequest);
        break;
      case openDialogRequestType.ALERT:
        this.openDialog(this.woofAlertDialogController, lastRequest);
        break;
      case openDialogRequestType.CONFIRM:
        this.openDialog(this.woofConfirmDialogController, lastRequest);
        break;
      case openDialogRequestType.PROMPT:
        this.openDialog(this.woofPromptDialogController, lastRequest);
        break;
      case openDialogRequestType.SSL_ERROR:
        this.openDialog(this.woofSslErrorDialogController, lastRequest);
        break;
      case openDialogRequestType.WEB_PERMISSIONS:
        this.openDialog(this.woofPermissionsDialogController, lastRequest);
        break;
      case openDialogRequestType.SCREEN_CAPTURE:
        this.openDialog(this.woofRequestScreenCaptureDialogController, lastRequest);
        break;
      case openDialogRequestType.WEB_GEOLOCATION:
        this.openDialog(this.woofWebGeolocationDialogController, lastRequest);
        break;
      case openDialogRequestType.HTTP_AUTH:
        this.openDialog(this.woofHttpAuthDialogController, lastRequest);
        break;
      case openDialogRequestType.PIN_SHORTCUT:
        this.openDialog(this.woofPinShortcutDialogController, lastRequest);
        break;
      case openDialogRequestType.WEB_STORAGE:
        this.openDialog(this.woofWebStorageDialogController, lastRequest);
        break;
      case openDialogRequestType.SCAN:
        this.openDialog(this.woofCustomScanDialogController, lastRequest);
        break;
      case openDialogRequestType.PERMISSIONS_MANAGE:
        this.openDialog(this.woofPermissionSettingsDialogController, lastRequest);
        break;
      case openDialogRequestType.VPN:
        this.openDialog(this.woofVpnDialogController, lastRequest);
        break;
      case openDialogRequestType.BOOKMARK_ADD:
        this.openDialog(this.woofBookmarkAddDialogController, lastRequest);
        break;
      default:
        break;
    }
  }

  /**
   * Opens a dialog for a request, unless this very controller was already
   * opened for that same request object. A re-trigger carrying the same
   * request reference (stale `lastRequest` re-observed after a tab change or
   * component re-creation) is ignored, so an old dialog is never re-shown on
   * its own. A genuinely new request is a different object and always opens.
   */
  private openDialog(controller: CustomDialogController, request: openDialogRequest) {
    if (this.openedFor.get(controller) === request) {
      return;
    }
    this.openedFor.set(controller, request);
    controller.open();
  }
}

export { MeowPlaceForDialogs };
