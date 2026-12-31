// The parts of `react-native` the in-app views use, as plain host names a test can read.
export const device = { dark: false, width: 360, height: 780, fontScale: 1, rtl: false, reduceMotion: false, os: 'android' };

export const View = 'View';
export const Text = 'Text';
export const Image = 'Image';
export const Pressable = 'Pressable';
export const Modal = 'Modal';
export const ScrollView = 'ScrollView';
export const StyleSheet = { absoluteFillObject: { position: 'absolute', top: 0, left: 0, right: 0, bottom: 0 } };
export const Platform = {
  get OS() {
    return device.os;
  },
  Version: 34,
};
export const Animated = {
  Value: class {
    interpolate(config: Record<string, unknown>) {
      return `anim:${JSON.stringify(config.outputRange)}`;
    }
  },
  View: 'Animated.View',
  timing: () => ({ start: () => undefined }),
};
export const AccessibilityInfo = { isReduceMotionEnabled: async () => device.reduceMotion };
export const PermissionsAndroid = { request: async () => 'granted' };
export const Linking = { openURL: async () => undefined };
export const PixelRatio = { getFontScale: () => device.fontScale };
export const I18nManager = {
  get isRTL() {
    return device.rtl;
  },
};
export const useColorScheme = () => (device.dark ? 'dark' : 'light');
export const useWindowDimensions = () => ({ width: device.width, height: device.height, fontScale: device.fontScale });
export const TextInput = 'TextInput';
export const Alert = { alert: () => undefined };
export const AppState = { addEventListener: () => ({ remove: () => undefined }) };
