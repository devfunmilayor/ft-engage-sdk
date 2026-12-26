# Changelog

## Unreleased

- Messages set to match your app are now drawn that way: the activity theme's colours and font, light or dark, the text size, `EngageDesign`, alignment, columns, the window size, right to left, reduced motion and high contrast. Messages saved without this setting look as they did.
- Slots: `EngageSlotView(context, engage, "home_top")` puts a banner or carousel from the console inside your screen, in Views or through `AndroidView` in Compose. Slot messages never appear over the app, and the slots you show are reported so the console can offer them.
- The app's brand colours, font names and shapes are reported for console previews. New `EngageConfig(shareDesign = false)` turns the upload off.
