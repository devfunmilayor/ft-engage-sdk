# Changelog

## Unreleased

- Messages set to match your app are now drawn that way: the window's tint and system colours, light or dark, Dynamic Type, `EngageDesign`, alignment, columns, the window size, right to left, reduced motion and increased contrast. Messages saved without this setting look as they did.
- Slots: `EngageSlot(engage, id: "home_top")` for SwiftUI and `EngageSlotView` for UIKit put a banner or carousel from the console inside your screen. Slot messages never appear over the app, and the slots you show are reported so the console can offer them.
- The app's brand colours, font names and shapes are reported for console previews. New `EngageConfig.shareDesign = false` turns the upload off.
