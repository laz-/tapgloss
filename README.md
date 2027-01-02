<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="OnscreenTranslator/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-dark.png">
    <img src="OnscreenTranslator/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-light.png" width="112" alt="TapGloss icon">
  </picture>
  <h1>TapGloss: iOS Screen Translator</h1>
  <p><strong>Translate screens in place.</strong></p>
</div>

TapGloss translates whatever you see on your iPhone screen. It's quick and easy:
press the Action Button, and a translated screenshot opens in Apple's Quick Look
over the app you're in. It's private too, with translation done locally on your
device.

No ads. No subscriptions. No funny business. The code is open source here on
GitHub.

<table>
  <tr>
    <th>Quick Look</th><th>Swipe to see original</th><th>Quick Look</th><th>Swipe to see original</th>
  </tr>
  <tr>
    <td><img width="190" src="docs/screenshots/trail-translated.png" alt="A trail guide translated into English, open in Quick Look"></td>
    <td><img width="190" src="docs/screenshots/trail-original.png" alt="The original trail guide in Spanish, after swiping in Quick Look"></td>
    <td><img width="190" src="docs/screenshots/menu-translated.png" alt="A café menu translated into English, open in Quick Look"></td>
    <td><img width="190" src="docs/screenshots/menu-original.png" alt="The original café menu in Japanese, after swiping in Quick Look"></td>
  </tr>
</table>

<sub>Made-up pages, translated on an iPhone. Tap a picture to enlarge it.</sub>

- **Everything stays in place.** Each translation sits where the original text
  was.
- **Several languages at once.** Pick the ones you run into. If a screen is in
  one you missed, TapGloss offers to turn it on.
- **History, if you want it.** Search past screens, tap one to flip between the
  translation and the original, or copy the text.

## Get it

You need an iPhone with iOS 26 or later. TapGloss isn't on the App Store yet,
so for now you can:

- **Sideload it.** Sign in to GitHub, open the
  [latest successful build of main](https://github.com/laz-/tapgloss/actions/workflows/build.yml?query=branch%3Amain+is%3Asuccess),
  open the run and download the **ipa** artifact. Extract the ZIP to get
  `TapGloss.ipa`. It's unsigned, so install it with a tool that signs apps,
  such as SideStore.
- **Build it.** See [Development](#development).

## Set it up

The app walks you through choosing and downloading languages, then making this
Shortcut:

1. **Take Screenshot**
2. **Translate Current Screenshot**. Search for "TapGloss" to find it. Added
   right after **Take Screenshot**, it uses that picture by itself.
3. **Quick Look**

If Shortcuts asks you to describe a shortcut, tap **Edit** to get to the list
of actions.

Optional, to see app names in History: add **Get Current App** and drag it above
**Take Screenshot**. Then tap the arrow on the translate action, tap **Source
App** and choose **Current App**.

To run it, choose the Shortcut in **Settings → Action Button**. No Action
Button? Use **Settings → Accessibility → Touch → Back Tap**.

Already have pictures? Select one or several in Photos and share them to TapGloss.
You can also choose or paste a picture in the app.

## Good to know

- It translates a picture of the screen, not the live app, so you can't scroll
  or tap through the translation.
- Tiny, stylized or low-contrast text can be missed.

Something not working? See [Support](SUPPORT.md). For what the app stores, see
the [privacy policy](PRIVACY.md).

## Development

You need Xcode 26 or later and
[XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
git clone https://github.com/laz-/tapgloss
cd tapgloss
xcodegen generate
open OnscreenTranslator.xcodeproj
```

Choose your team and a unique bundle identifier under **Signing &
Capabilities**, then run it on an iPhone. Apple's translation doesn't work in
the simulator.

The app is SwiftUI, with Apple's Vision for reading text, Translation for
translating it, and App Intents for the Shortcut. Issues and pull requests are
welcome. Remove anything private from screenshots before you post them.

### Versions

A version such as `270115 (97)` is a date and a build number, worked out by the
workflows. [Versions and releases](docs/RELEASING.md) explains both, and how to
make a TestFlight or App Store release.

### Menu languages

TapGloss's own menus are in English, Korean, Japanese, Chinese (simplified and
traditional), Spanish, French, German, Portuguese (Brazil) and Vietnamese. If
something reads oddly, please [report it](SUPPORT.md) or fix it:
[Translating the menus](docs/TRANSLATING.md) explains how.

### Test translations

Apple's translation doesn't work in the simulator, so the tests replay
translations that it gave earlier, from
[SavedTranslations.json](OnscreenTranslator/Tests/SavedTranslations.json). A
text with no saved translation (`null`) gets one from
[Argos Translate](https://github.com/argosopentech/argos-translate), an open
source stand-in that only runs in tests. Each build's summary lists which was
used for what.

To save Apple's translations, for example after adding a test screen, start
**Run workflow** on the
[sync-translations](https://github.com/laz-/tapgloss/actions/workflows/sync-translations.yml)
page. It translates on GitHub's Mac and commits the result. Or run
`scripts/sync-translations` on your own Mac with macOS 26 or later.

## Credits and license

TapGloss is derived from
[OnscreenTranslator](https://github.com/yeshengliu/OnscreenTranslator) by
Yesheng Liu. Both are under the [MIT License](LICENSE).
