import { createElement } from 'react';
import { View } from 'react-native';

/** Keeps everything inside it out of replay frames: the area is painted over on the device. */
export const EngageSensitive = (props: Record<string, unknown> & { children?: unknown }) =>
  createElement(View, { ...props, nativeID: 'ft-engage-sensitive' }, props.children);
