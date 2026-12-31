<div align="center">
  <img src="OnscreenTranslator/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-180.png" width="112" alt="Unforeign app icon">
  <h1>Unforeign</h1>
  <p><strong>Translate what is on your iPhone screen with a Shortcut.</strong></p>
  <p>
    <img alt="Platform: iOS 26+" src="https://img.shields.io/badge/iOS-26%2B-000000?logo=apple">
    <img alt="Swift 5" src="https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white">
    <img alt="Built with SwiftUI" src="https://img.shields.io/badge/UI-SwiftUI-0D96F6">
    <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-green.svg"></a>
  </p>
</div>

Unforeign is a free, open source screen translator. It turns a screenshot into a translated image while preserving
the original layout. Trigger it from any app with the Action Button or Back Tap,
or choose an image manually inside the app.

Unforeign is derived from
[OnscreenTranslator](https://github.com/yeshengliu/OnscreenTranslator) by
Yesheng Liu.

It combines Apple Vision OCR, Apple Translation, App Intents, and a lightweight
renderer that replaces recognized text in place. No screen recording, jailbreak,
or private iOS APIs are required.

## See it in action

<table>
  <tr>
    <th width="50%">Before — Thai</th>
    <th width="50%">After — Simplified Chinese</th>
  </tr>
  <tr>
    <td><img src="docs/screenshots/weather-before.png" alt="Thai weather warning before translation"></td>
    <td><img src="docs/screenshots/weather-after.png" alt="Weather warning translated into Simplified Chinese"></td>
  </tr>
</table>

<p align="center">
  <img src="docs/screenshots/cosme-after.png" width="31%" alt="Japanese cosmetics post translated into Simplified Chinese">
  &nbsp;
  <img src="docs/screenshots/skin-analyzer-after.png" width="31%" alt="Japanese skin analyzer translated into Simplified Chinese">
</p>

The examples above are real renderer output. Results vary with text size,
contrast, typography, and the language pair.

## Highlights

- **One press from any app** with the Action Button or Back Tap.
- **Stays where you are.** The translation opens in Quick Look over the app
  you're reading. Swipe to see the original.
- **Keeps the screen layout** by drawing each translation where the original
  text was.
- **Private.** Reading and translating both happen on the iPhone. There is no
  account, API key, or server.
- **Any mix of languages.** Pick the ones you see, and each piece of text is
  translated from its own language.
- **Optional history.** Tap a saved image to flip between the translation and
  the original, or copy the text.

## Requirements

- iPhone running iOS 26 or later
- Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) for
  development

## Quick start

1. Clone the repository and run `xcodegen generate`.
2. Open `OnscreenTranslator.xcodeproj` and select the **OnscreenTranslator**
   target.
3. Under **Signing & Capabilities**, choose your Development Team and set a
   unique bundle identifier.
4. Build and run on an iPhone.

To sideload instead, download the unsigned `ipa` artifact from the latest
GitHub Actions run on `main` and sign it with a tool such as SideStore. After
updating, force-quit the app once.

The first launch walks through choosing languages, downloading them, adding the
Shortcut and deciding whether to keep a history.

## Create the Shortcut

Create a Shortcut with these actions, in order:

1. **Get Current App**
2. **Take Screenshot**
3. **Translate Current Screenshot**, with **Screenshot** set to the screenshot
   and **Source App** set to the current app
4. **Show in Quick Look**

Then choose how to run it:

- **Action Button:** Settings → Action Button → Shortcut
- **Back Tap:** Settings → Accessibility → Touch → Back Tap

> [!NOTE]
> iOS does not allow regular App Store apps to read or draw over another app's
> live interface. This project uses the screenshot-and-Quick-Look flow as the
> closest public-API alternative.

## How it works

```text
Screenshot
    ↓
Apple Vision OCR
    ↓
Language filtering and paragraph grouping
    ↓
Apple Translation, on the iPhone
    ↓
Background-aware text replacement
    ↓
Translated PNG
```

The OCR pass scans the entire screenshot, including text inside photos, banners,
and promotional cards. Stylized or low-contrast text is naturally harder than
native UI text.

## Build from the command line

```sh
xcodegen generate
xcodebuild \
  -project OnscreenTranslator.xcodeproj \
  -scheme OnscreenTranslator \
  -destination 'generic/platform=iOS' \
  -derivedDataPath ./DerivedData \
  build CODE_SIGNING_ALLOWED=NO
```

## Project structure

```text
OnscreenTranslator/
├── Sources/       SwiftUI app, OCR, translation, and rendering
├── Resources/     Info.plist and app icon
└── Tests/         Unit tests and image fixtures
project.yml        Xcode project definition (XcodeGen)
```

## Privacy and support

Read the [privacy policy](PRIVACY.md) or [get help](SUPPORT.md).

## Contributing

Issues and focused pull requests are welcome. When reporting OCR or rendering
problems, include the source screenshot, target language, and a description of
the expected result. Remove personal or sensitive information before uploading
screenshots.

## License

Unforeign is available under the [MIT License](LICENSE). The original
[OnscreenTranslator](https://github.com/yeshengliu/OnscreenTranslator) is
copyright Yesheng Liu, under the same license.
