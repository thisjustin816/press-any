# Release

TestFlight builds come from the `TestFlight` workflow
(`.github/workflows/testflight.yml`), which uploads each commit on `main` once its
checks pass and any branch when started by hand. GitHub's macOS runner builds a
Release archive, signs it with an Apple Distribution certificate and App Store
provisioning profile, checks its privacy manifest, uploads it with an App Store
Connect team API key and fills in What to Test from the commits since the previous
upload. No Mac or local Xcode is needed.

Follow [TestFlight and App Store screenshots](testflight.md) for the app record,
certificate request, provisioning profile, all six repository secrets, build
upload, tester invitations and screenshot artifacts. The workflow uses an App
Manager API key; it does not create certificates or profiles through the API.

The iOS build workflow also verifies an unsigned Release archive on pull requests.
After installing the beta, work through `docs/mvp-verification.md` and record its
build number. A successful upload does not prove the physical-device checks.

Publishing a GitHub pre-release sends its build to the public TestFlight group through Beta App
Review; see "Release a beta" in [TestFlight](testflight.md). An App Store release also needs the
store listing, screenshots, age rating, App Privacy answers for the shipped app, and the rights
and disclosures in `docs/acceptance-matrix.md` under Release. Its What's New text is a file in this
repository; see "App Store What's New" in [TestFlight](testflight.md).

## Before a minor or major release

Before the first beta of a new minor or major version, and again before submitting it to the App
Store, bring every pinned dependency up to date. A patch release skips this. Dependabot opens pull
requests for the GitHub Actions and Swift packages each week; the rest is checked by hand.

- **Xcode and iOS SDK.** The iOS build and TestFlight workflows name their runner image and select
  their Xcode with `DEVELOPER_DIR`. Move both to the newest released Xcode on a current
  image, never a beta or release candidate, and keep them the same. Check that the simulator the
  Makefile, `Scripts/verify-privacy-manifest.sh` and `Scripts/test-share-ui.sh` name exists there,
  and update the Xcode named in `docs/ci.md`, `docs/testflight.md` and `docs/device-build.md`. App
  Store Connect warns about an older SDK with ITMS-90725 before it starts refusing uploads. The
  manual Screenshots workflow keeps the image whose simulators match App Store Connect's slots.
  Review `deploymentTarget` and `SWIFT_VERSION` in `project.yml` at the same time.
- **SameBoy.** Compare the `Packages/EmulatorKit/Dependencies/SameBoy` submodule with SameBoy's
  latest release. A new release changes the submodule and the version in `THIRD_PARTY_NOTICES.md`
  and `AGENTS.md`, and needs the save state compatibility checks in `docs/mvp-verification.md`.
- **mGBA.** Compare the `Packages/EmulatorKit/Dependencies/mGBA` submodule with mGBA's latest release
  tag. A new release changes the submodule, the version and commit in `THIRD_PARTY_NOTICES.md`, the
  source link in `App/Settings/AcknowledgementsView.swift`, the version in `MGBAAdapter.swift` and
  `AGENTS.md`. Check the licenses of the files `Package.swift` lists again, and that states, link
  play and rewind from the previous version still work. If its state format changed,
  `stateSerializationVersion` changes too.
- **No-Intro data.** Refresh `KnownDumps.json` with the steps below. For an App Store release,
  refresh it whatever its age. Ask the maintainer for the two DAT-o-MATIC zips before tagging.
- **Swift packages.** Merge Dependabot's pull requests. A version bump also changes the pinned
  version in `THIRD_PARTY_NOTICES.md`, which the hygiene job checks.
- **GitHub Actions.** Merge Dependabot's pull requests, reading the release notes of a major
  version for changes to the inputs the workflows use.
- **Build tools.** XcodeGen and RGBDS come unpinned from Homebrew, so each run uses the newest.
  Nothing to update, but a failing bootstrap after a Homebrew release starts here.

## Refreshing the No-Intro data

The app carries No-Intro's list of known Game Boy, Game Boy Color and Game Boy Advance dumps in
`Packages/EmulatorKit/Sources/GameIdentity/Resources/KnownDumps.json`. Refresh it every three
months or so, and before an App Store release. No-Intro edits these DATs continually; mirrors that
refresh by hand have picked up changes every two to four months. CI's hygiene job warns when any
system's data is more than 90 days old or the file is still empty.

1. On DAT-o-MATIC (datomatic.no-intro.org), open Download. In the No-Intro list, select the DB
   icon, the third, on the "Nintendo - Game Boy" row, then on the "Nintendo - Game Boy Color" and
   "Nintendo - Game Boy Advance" rows.
   Use a browser: DAT-o-MATIC bans clients it takes for bots, and it has no API.
2. Run `make known-dumps GB=<Game Boy .zip> GBC=<Game Boy Color .zip> GBA=<Game Boy Advance .zip>`.
   The script reads the zips as downloaded, and a system left out keeps its records. For Game Boy
   Advance the standard DAT works too, without scene releases.
3. Open a pull request with the updated file. Its description is the summary the script printed:
   the games added, removed and renamed, any it left out for having no game file, and clones
   whose parent the data doesn't include.

The data reaches testers with the next TestFlight upload from `main`.
