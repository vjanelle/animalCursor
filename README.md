# Animal Cursor

A Scottish Fold, a Shorthair, or Fiona the dog follows your pointer on macOS. Your pet reaches for clicks, hangs on during drags, and curls up when you stop moving the pointer.

![A Scottish Fold pounces on the pointer](Docs/pounce.gif)

Mouse clicks pass through your pet to the app underneath. Animal Cursor never moves the pointer, sends clicks, reads keystrokes, or captures the screen.

## Install

Animal Cursor requires **macOS 14 or later**. The DMG supports Apple silicon and Intel Macs.

1. Download **AnimalCursor.dmg** from [Releases](https://github.com/vjanelle/animalCursor/releases).
2. Open the disk image.
3. Drag **AnimalCursor.app** to **Applications**.
4. Open the app and click the paw in the menu bar.

Apple notarizes the app inside each release DMG. The disk image has a separate SHA-256 checksum. Before the first release, [build from source](#build-from-source).

## Choose a companion

Use **Breed** to select a Scottish Fold (the default), a Shorthair, or Fiona, a Chihuahua and Rat Terrier mix. The **Coat** menu appears for cats. The app remembers your cat’s coat when you switch to Fiona.

![Fiona standing, walking and asleep](Docs/fiona.png)

Use **Size** to change the scale. **Pause Animal Cursor** hides your pet and stops mouse monitoring. The app saves your preferences between launches. It does not install a login item.

## Play

| Action | Response |
| --- | --- |
| Move the pointer slowly or flick it | Your pet walks or runs. [Watch Fiona turn](Docs/fiona.gif). |
| Click nearby or on your pet | Your pet swats with the front paw that faces you. |
| Click farther away | Your pet [pounces from the same side of the pointer](Docs/approach.gif). |
| Double-click | Your pet pounces with both paws. |
| Middle-click or drag | Your pet reaches with both paws. |
| Move the pointer back and forth in front of Fiona | She bows, catches the pointer, and [plays tug](Docs/play.gif). Click or move away to stop. |
| Scroll or change direction rapidly | Scrolling makes your pet roll. Quick turns make cats dizzy. |
| Leave the pointer still for seven seconds | Your pet [walks in a circle and goes to sleep](Docs/sleep.mp4). |

Clear **Roll on Scroll and React to Shaking** to disable rolls, dizziness, and Fiona’s tug game. Select **Show Skeleton** to see how the joints move.

## Build from source

Use Xcode with Swift 6. The project has no third-party dependencies.

```sh
git clone https://github.com/vjanelle/animalCursor.git
cd animalCursor
swift test
./build.sh
open AnimalCursor.app
```

The default build targets your Mac. It creates the app in the project folder and writes the icon and pose previews to `.build/`.

You can also open `AnimalCursor.xcodeproj` and select the shared **AnimalCursor** scheme. To build a universal DMG for local testing, run `./scripts/dmg.sh`. It creates `.build/AnimalCursor.dmg` with an ad hoc signature on the app.

After you change the project structure, update [project.yml](project.yml) and run `xcodegen generate`. Commit the generated project and the shared scheme. Keep the Xcode Cloud manifest in the project.

## Release a version

Set `CFBundleShortVersionString` in [Info.plist](Resources/Info.plist) to the version you plan to release. Commit the change to `main`. Run the tests before you tag the commit.

For example, these commands build a candidate for version 0.3.0.

```sh
git fetch origin main
git tag -a v0.3.0-rc.2 origin/main -m "Animal Cursor 0.3.0 candidate 2"
git push origin refs/tags/v0.3.0-rc.2
```

Xcode Cloud archives the tagged commit and requests notarization. The [DMG workflow](.github/workflows/release.yml) checks that the commit belongs to `main`. It verifies the Apple build, tag, Developer ID signature, app version, and stapled ticket before it packages the app.

- **Candidate tags** such as `v0.3.0-rc.2` produce a [GitHub Actions artifact](https://github.com/vjanelle/animalCursor/actions/workflows/release.yml) for seven days.
- **Stable tags** such as `v0.3.0` publish the DMG and checksum to [Releases](https://github.com/vjanelle/animalCursor/releases). Only users with repository access can download them.

After you verify the candidate, tag the same commit for release.

```sh
git tag -a v0.3.0 'v0.3.0-rc.2^{commit}' -m "Animal Cursor 0.3.0"
git push origin refs/tags/v0.3.0
```

The `release` environment permits only `main`. It stores the App Store Connect Developer key in `ASC_PRIVATE_KEY` and its identifiers in `ASC_ISSUER_ID` and `ASC_KEY_ID`.

## How the animation works

- [Motion](Sources/AnimalKit/Motion.swift) uses a damped spring to follow the pointer. A pounce takes 155–340 ms. A quick click preserves the landing point. A drag moves it.
- [Skeleton](Sources/AnimalKit/Skeleton.swift) positions the spine, head, ears, legs, and nine tail segments. The tail bends around the skull.
- [Mesh](Sources/AnimalKit/Mesh.swift) generates one mesh per breed. [Skin](Sources/AnimalKit/Skin.swift) blends bone transforms at each vertex.
- [MetalRenderer](Sources/AnimalKit/Metal/MetalRenderer.swift) keeps the meshes on the GPU. The [shaders](Sources/AnimalKit/Metal/CatShaders.swift) draw the coat, face, outline, and effects.
- [MeshRenderer](Sources/AnimalKit/MeshRenderer.swift) supplies the software renderer for previews, tests, and Macs where Metal cannot start. Hover over the menu bar paw to see the active renderer.
- [Companion](Sources/AnimalCursor/Companion.swift) manages the transparent window and mouse monitor. It targets 60 frames per second.

![Shorthair and Scottish Fold turning](Docs/turn.gif)

![Both cat breeds at double size and cursor size](Docs/faces.png)

To regenerate the preview frames, run this command.

```sh
swift run -c release ArtPreview .build/preview --turn --pounce --approach --sleep --paws --play
```
