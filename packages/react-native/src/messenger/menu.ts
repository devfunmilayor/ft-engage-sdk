import { createElement as h } from 'react';
import { Pressable, View } from 'react-native';
import { tap, txt } from './parts.ts';
import type { Colors, Node } from './parts.ts';

/** A small sheet of actions over the screen; tapping outside it closes it. */
export const Menu = ({ c, items, close, top }: { c: Colors; items: ReadonlyArray<readonly [string, () => void]>; close: () => void; top?: Node }) =>
  h(
    Pressable,
    { accessibilityLabel: 'Close menu', onPress: close, style: { position: 'absolute', top: 0, left: 0, right: 0, bottom: 0, justifyContent: 'flex-end', backgroundColor: '#00000066' } },
    h(
      View,
      { accessibilityViewIsModal: true, style: { backgroundColor: c.bg, borderTopLeftRadius: 20, borderTopRightRadius: 20, paddingVertical: 8 } },
      top ?? null,
      ...items.map(([label, run]) =>
        h(
          View,
          { key: label },
          tap(label, () => {
            close();
            run();
          }, { minHeight: 48, paddingHorizontal: 20, justifyContent: 'center' }, txt(label, { color: c.ink, fontSize: 16 })),
        ),
      ),
    ),
  );
