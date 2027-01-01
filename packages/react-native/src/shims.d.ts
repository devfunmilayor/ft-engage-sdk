declare module 'react-native' {
  export const Platform: { OS: string; Version: string | number };
  export const AppState: { addEventListener(type: 'change', fn: (state: string) => void): { remove(): void } };
  export const Linking: { getInitialURL(): Promise<string | null>; addEventListener(type: 'url', fn: (e: { url: string }) => void): { remove(): void }; openURL(url: string): Promise<void> };
  export const Alert: { alert: (title: string, message?: string, ...rest: unknown[]) => void };
  export const NativeModules: Record<string, any>;
  export const View: unknown;
  export const ScrollView: unknown;
  export const FlatList: unknown;
  export const KeyboardAvoidingView: unknown;
  export const BackHandler: { addEventListener(type: 'hardwareBackPress', fn: () => boolean): { remove(): void } };
  export const I18nManager: { isRTL: boolean };
  export function useWindowDimensions(): { width: number; height: number; fontScale: number };
  export const Text: unknown;
  export const Image: unknown;
  export const Pressable: unknown;
  export const TextInput: unknown;
  export const Modal: unknown;
  export const StyleSheet: { absoluteFillObject: Record<string, unknown> };
  export const Animated: {
    Value: new (initial: number) => { interpolate(config: Record<string, unknown>): unknown };
    View: unknown;
    timing(value: unknown, config: Record<string, unknown>): { start(): void };
  };
  export const AccessibilityInfo: { isReduceMotionEnabled(): Promise<boolean> };
  export const PermissionsAndroid: { request(permission: string): Promise<string> };
  export function useColorScheme(): 'light' | 'dark' | null | undefined;
}
declare module 'react' {
  export function createElement(type: unknown, props?: Record<string, unknown> | null, ...children: unknown[]): unknown;
  export function useState<T>(initial: T | (() => T)): [T, (next: T | ((previous: T) => T)) => void];
  export function useCallback<T>(callback: T, deps: unknown[]): T;
  export function useEffect(effect: () => void | (() => void), deps?: unknown[]): void;
  export function useMemo<T>(factory: () => T, deps: unknown[]): T;
  export function useRef<T>(initial: T): { current: T };
}
declare module '@react-native-async-storage/async-storage' {
  const AsyncStorage: { getItem(k: string): Promise<string | null>; setItem(k: string, v: string): Promise<void>; removeItem(k: string): Promise<void> };
  export default AsyncStorage;
}
