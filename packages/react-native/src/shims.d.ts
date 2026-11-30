declare module 'react-native' {
  export const Platform: { OS: string };
  export const AppState: { addEventListener(type: 'change', fn: (state: string) => void): { remove(): void } };
  export const Linking: { getInitialURL(): Promise<string | null>; addEventListener(type: 'url', fn: (e: { url: string }) => void): { remove(): void } };
}
declare module '@react-native-async-storage/async-storage' {
  const AsyncStorage: { getItem(k: string): Promise<string | null>; setItem(k: string, v: string): Promise<void>; removeItem(k: string): Promise<void> };
  export default AsyncStorage;
}
