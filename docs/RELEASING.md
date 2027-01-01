# Versions and releases

TapGloss has no major, minor or fix versions. A version looks like
`270115 (97)`, and the workflows work it out. Nobody types it in.

| Part | Meaning |
| --- | --- |
| `270115` | The date of the newest change, as YYMMDD in UTC |
| `.1` | Only for changes made later on the day of a release: `270115.1`, then `.2` |
| `97` | The build: how many commits `main` has up to that change |

The iPhone file and TestFlight count together, so a build number always means
the same code. An iPhone file made from another branch has the run number
behind it, such as `97.120`. Settings → About shows the whole version, and
[scripts/app-version](../scripts/app-version) makes it.

Keep to dates: the App Store doesn't accept a lower version than the one it
has, so there's no way back to `1.0`.

## Make a release candidate

A release candidate is a build that someone is going to install: an iPhone file
that gets handed over, or anything sent to TestFlight. Every one comes with
screenshots of the app's screens, in light and dark.

- **iPhone file:** start **Run workflow** on the
  [build](https://github.com/laz-/tapgloss/actions/workflows/build.yml) page, on
  `main`. Share that run, not the one a push started, which has no screenshots.
- **TestFlight:** the steps below take them too.

Under Artifacts on the run's page, `all-screens.png` opens in the browser and
shows everything at once. `screenshots` has the full-size pictures. Look through
them before sharing the build. They come from a simulator, where languages
can't be downloaded, and the translations shown are saved ones of made-up
screens.

[ScreenshotTests.swift](../OnscreenTranslator/Screenshots/ScreenshotTests.swift)
lists the screens. Add new ones there.

## Share a build on TestFlight

1. Wait until the [build](https://github.com/laz-/tapgloss/actions/workflows/build.yml)
   of `main` passes.
2. Start **Run workflow** on the
   [testflight](https://github.com/laz-/tapgloss/actions/workflows/testflight.yml)
   page, on `main`, and approve it when GitHub asks. The run's summary shows the
   version.
3. When Apple has processed it, the build appears in TestFlight. Testers outside
   the team may have to wait for Apple's review, which the first build of every
   version needs.

Apple takes each build number once. To upload again, change something first.

## Release on the App Store

1. Share the build on TestFlight and try it on an iPhone.
2. In [App Store Connect](https://appstoreconnect.apple.com), add a version with
   the same number as the build, such as `270115`. Choose the build, fill in
   **What's New** and submit it for review.
3. When it's in the App Store, start **Run workflow** on the
   [release](https://github.com/laz-/tapgloss/actions/workflows/release.yml)
   page with the build number and the What's New text. It tags the commit, for
   example `v270115`, and publishes the notes on GitHub.
