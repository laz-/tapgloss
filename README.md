<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/icon/icon-dark.svg">
    <img src="docs/icon/icon-light.svg" width="112" alt="Unforeign icon">
  </picture>
  <h1>Unforeign: Screen Translator</h1>
  <p><strong>Press the Action Button. Read the screen in your language.</strong></p>
</div>

Unforeign translates whatever is on your iPhone screen and opens the result in
Quick Look, right over the app you're using. Each translation sits where the
original text was. Swipe to see the original.

- **Free and open source.** No account, ads or subscription.
- **On your iPhone.** Your screen is read and translated on the phone, and the
  app doesn't send it anywhere.
- **Several languages at once.** Pick the ones you run into.
- **History, if you want it.** Tap a saved screen to flip between the
  translation and the original, or copy the text.

## Get it

You need an iPhone with iOS 26 or later. Unforeign isn't on the App Store yet,
so for now you can:

- **Sideload it.** Sign in to GitHub, open the latest passing
  [build of main](https://github.com/laz-/unforeign/actions/workflows/build.yml?query=branch%3Amain+is%3Asuccess),
  and download **ipa**. It's unsigned, so install it with a tool that signs
  apps, such as SideStore.
- **Build it.** See [Development](#development).

## Set it up

The app walks you through choosing and downloading languages, then making this
Shortcut:

1. **Get Current App**
2. **Take Screenshot**
3. **Translate Current Screenshot**, with **Screenshot** set to the screenshot
   and **Source App** set to the current app
4. **Show in Quick Look**

To run it, choose the Shortcut in **Settings → Action Button**. No Action
Button? Use **Settings → Accessibility → Touch → Back Tap**.

You can also translate a saved screenshot from inside the app.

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
git clone https://github.com/laz-/unforeign
cd unforeign
xcodegen generate
open OnscreenTranslator.xcodeproj
```

Choose your team and a unique bundle identifier under **Signing &
Capabilities**, then run it on an iPhone. Apple's translation doesn't work in
the simulator.

The app is SwiftUI, with Apple's Vision for reading text, Translation for
translating it, and App Intents for the Shortcut. Issues and pull requests are
welcome. Remove anything private from screenshots before you post them.

## Credits and license

Unforeign is derived from
[OnscreenTranslator](https://github.com/yeshengliu/OnscreenTranslator) by
Yesheng Liu. Both are under the [MIT License](LICENSE).
