# Press Any Agent Guide

This repository is the implementation of the Press Any iPhone-first GB/GBC emulator.
Read this file before making architectural changes.

## Cloud Model Preflight

When working in `/workspace/press-any`, read `/workspace/AGENTS.md` at session
start and apply its Model Preflight instructions before starting each new task
or question. The policy lives in the plugin source referenced there. If a
preflight hook block is already present in the turn, follow that block.

## Source of truth

`docs/product.md` says what Press Any is and how it behaves, and `docs/backlog.md` tracks what's
built and what's left. When a decision changes behavior, update the section of `docs/product.md`
it touches, and the backlog row, in the same change. Describe the app as it is; don't add dated
decision entries, plans or history, which git already keeps.

Keep status out of the docs. A build number, the build a draft has selected, a review or submission
state, a CI run ID, the commit a screenshot was captured at, and wording such as "pending" or
"waiting for" go stale, and they repeat what App Store Connect, the git tags (`testflight/<build>`
and the stable `v<version>`), the GitHub releases and the device checklist already hold. Only two files
track state: the status column in `docs/backlog.md` and the checkboxes in
`docs/mvp-verification.md`. A sentence anywhere else saying a check is pending or a build is under
review is a second copy of what those say. A build number used as a worked example, as in
`docs/testflight.md`, is not status.

`docs/acceptance-matrix.md` defines the L1-L4 evidence levels that CI and the device checks use,
and `docs/mvp-verification.md` is the device checklist.

If implementation and `docs/product.md` disagree, do not silently redesign the product. Raise the
conflict and resolve it explicitly.

## Naming

The product is Press Any; `docs/NAMING.md` is the reference.

- The user-facing name comes only from `INFOPLIST_KEY_CFBundleDisplayName` in `project.yml`. Swift code uses `AppBrand.displayName`, never a string literal.
- `PressAny` is the technical name for the Xcode project, target, scheme and product. Package and module names stay brand-free.
- Never put the product name in persistent or compared values: platform IDs, storage paths, database identifiers, file formats, content hashes, or runtime labels.

## Non-negotiable architecture

- Minimum deployment target: iOS 17.4.
- iPhone-first. iPad-specific UX is later work.
- GB/GBC core: SameBoy 1.0.5, the release tag THIRD_PARTY_NOTICES.md records. GBA is a later mGBA adapter, not a SameBoy replacement.
- Library identity is `Game -> Builds -> Save Profiles`; a ROM file is not a Game identity.
- Build ROM identity is immutable. Editing a patch stack produces a new Build/result.
- Battery saves belong to Save Profiles. Save states are scoped to exact Build + Save Profile + core serialization context.
- Quick Play is isolated from permanent library saves until explicit promotion.
- Source ROMs and source patches are preserved. Generated patched ROMs are rebuildable cache.
- Settings inherit App -> System -> Game -> Build, with only narrow Save Profile overrides.
- Persistence metadata uses GRDB/SQLite. Large binary assets stay on the managed filesystem.
- Domain/application packages must not depend on SwiftUI, UIKit, Metal, AVFoundation, GameController, GRDB, or SameBoy internals.
- Emulator-specific features belong behind core capability protocols; do not leak SameBoy types across the adapter boundary.

## Dependency policy

Do not permanently vendor third-party source snapshots into normal Git history.

- GRDB must be an SPM dependency pinned to the approved release.
- SameBoy is a Git submodule at `Packages/EmulatorKit/Dependencies/SameBoy`, pinned to the commit `THIRD_PARTY_NOTICES.md` records. Press Any compiles only its `Core/`, never SameBoy's iOS frontend. Changing the pin is an explicit core update; see "Updating a dependency" in `THIRD_PARTY_NOTICES.md`.
- Preserve upstream licenses and update `THIRD_PARTY_NOTICES.md` when dependencies change.
- Credit the author of every shader, skin, artwork or other third-party asset that ships in the app. The change that adds it also names the author, source and license in `THIRD_PARTY_NOTICES.md` and in Settings > Acknowledgements (`App/Settings/AcknowledgementsView.swift`), and bundles the license text. Credit is given even when the license asks for none.

## Reuse existing functionality

Before adding functionality, search the repository for an existing implementation and read its
callers and tests. State what can be reused before proposing a separate implementation. When a
second feature needs the same processing, share that processing and keep feature-specific
settings and storage with their callers. During review, compare similar paths for duplication.

## Testing rules

- Do not commit copyrighted commercial ROMs or saves as fixtures. The original test ROMs in `TestROMs/` are the exception: built from the source beside them, each listed in `TestROMs/manifest.json`, which `Scripts/verify-repo-hygiene.sh` checks. Add a ROM there with its source, license and manifest entry, not anywhere else.
- Prefer generated/synthetic ROMs and generated IPS/BPS patches for automated tests.
- New domain/application behavior needs a test before or with implementation.
- Run `make test-core` after platform-independent changes.
- Run `make test-sameboy-bridge` after SameBoy bridge changes.
- On macOS, run the Xcode/device gates in `docs/mvp-verification.md` before broadening v1 scope.

## MVP gate

The owner accepted the working MVP on 2026-10-06, so v1 work may proceed. Keep the architecture proof and device regression checks covering:

- one Game surviving multiple ROM Builds;
- safe Save Profile sharing/forking;
- Build-specific state isolation;
- deterministic IPS/BPS derived-Build rebuilds;
- Quick Play isolation and promotion;
- Build promotion/merge preserving lineage and data.

## App Store submissions

For each App Store submission, attach Justin Beeson's PictoCode demo to the App Review
Information in App Store Connect. Justin owns PictoCode and authorizes sharing the demo
with Apple for review. In the review notes, explain how to import and play the attached
demo in Press Any. Verify the attachment and notes before submitting. Use only the demo,
never the full game.

Before the first beta of a new minor or major version and before an App Store submission, raise
the checklist in `docs/release.md` ("Before a minor or major release") with the owner, including
the No-Intro zips only they can download. Submission to App Store review isn't tagged. Create the stable release only after the owner
confirms App Store publication, at the published build's commit (its `testflight/<build>` tag)
even when `main` has advanced. Use the published build as the backlog's release boundary.

## Product UX principle

Press Any has a high customization ceiling but must remain simple by default. Use progressive disclosure: presets first, then Customize/overflow/Advanced/Developer Mode. Do not expose a setting simply because an implementation knob exists.
