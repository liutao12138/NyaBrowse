import { meowUiHost } from '../../../hosts/system/windows/classes/meowUiHost';
import { standardSpacing } from '../../constants';
import { meowButtonsOfSlot } from '../../settings';
import { MeowButton } from './MeowButton';

@Builder
export function MeowButtonsSlot(myUi: meowUiHost, buttonsSlotId: number, buttonsOverride?: string[]) {
  Scroll() {
    Row({ space: standardSpacing * 0.125 }) {
      Repeat(buttonsOverride ?? meowButtonsOfSlot(buttonsSlotId))
        .each((item: RepeatItem<string>) => {
          MeowButton({ myUi: myUi, type: item.item });
        });
    };
  }
  .clip(false)
  .scrollBar(BarState.Off);
}
