# Animal Cursor

A macOS menu bar companion. Your pet follows the pointer, reaches for clicks and holds on while you drag. The overlay passes mouse events through. It never moves the pointer, posts clicks, reads keystrokes or captures the screen.

## Run

Open **AnimalCursor.app** in the project folder. Click the paw in the menu bar.

- Choose **Breed → Fiona** for a Chihuahua and Rat Terrier mix. Fiona has a tan coat, a gray muzzle and a blue collar.
- Choose **Breed → Scottish Fold** (the default) or **Breed → Shorthair** for a cat. The **Coat** menu appears for cats. The app keeps your cat’s coat selection when you switch to Fiona.

The app saves your breed, coat, size and play preferences between launches. The menu also controls pause, the live skeleton view and quit. Pausing hides the window and stops monitoring mouse events. The app does not install a login item.

![Fiona standing, walking and asleep](Docs/fiona.png)

[Watch Fiona walk and turn](Docs/fiona.gif)

## Controls

- Move slowly to walk or flick the pointer to run. Turn in a circle to see your pet from different angles.
- Single clicks use the front paw facing the viewer. If both paws are equally visible, the mouse button breaks the tie. A nearby click or a click on your pet gets an in-place swat. For a distant click your pet pounces from its current side of the pointer. Middle clicks and drags use both paws. Double-clicking always triggers a two-paw pounce.
- Wiggle the pointer back and forth in front of Fiona without clicking. She bows, catches the pointer in her mouth, tugs, then lets go. Click or move the pointer away to stop the game. [Watch Fiona play](Docs/play.gif).
- Scroll to roll. Rapid changes of direction make the cats dizzy. To disable these reactions and Fiona’s game, clear **Roll on Scroll and React to Shaking**.
- When your pet stops walking, it keeps its heading. After seven quiet seconds it walks a small circle, then curls up. Moving the pointer or clicking interrupts the circle.

## Build

Use macOS 14 or later and a Swift 6 toolchain. No third-party packages are required.

```sh
swift test
./build.sh
open AnimalCursor.app
```

The script builds for the current Mac, renders the icon and a pose sheet and face previews in `.build`, and signs the app ad hoc for local development. This is not a notarized distribution build.

## Animation

- `Motion.swift` follows the pointer with a damped spring. At mouse-down it checks which paws can reach and chooses a landing that keeps the paw clear of the head. A pounce takes 155–340 ms, depending on distance. A quick mouse-up keeps the original target through landing. Dragging retargets the approach.
- `Skeleton.swift` poses the spine, head and ears, solves four fixed-length two-link legs and chains nine tail segments. The tail bends around the skull and lowers when it passes behind the ears. The orthographic camera looks slightly down.
- `Mesh.swift` generates the bind mesh once per breed. The body, tail, legs and paws form one continuous surface. The sculpted head and ears are separate closed surfaces. `Skin.swift` blends bone transforms at each vertex.
- `MetalRenderer.swift` keeps all three meshes and the render targets on the GPU. The CPU sends bone matrices and animation parameters. `CatShaders.swift` skins the vertices, depth-tests the coat and facial markings, shades the outline, and composites the transparent overlay and effects. The app presents directly to MetalKit.
- `MeshRenderer.swift` and `Face.swift` provide the software reference for previews, tests, and Macs where Metal cannot initialize. Hover over the menu bar paw to see the renderer selected at startup. Mouse-down hit testing uses the projected mesh directly.
- `Artwork.swift` adds the shadow, effects and optional **Show Skeleton** overlay. `Companion.swift` manages the nonactivating panel and mouse monitor. The timer targets 60 frames per second throughout walking, resting and sleeping.

At the edges of a display, your pet can extend offscreen to reach a click. The window stays click-through.

To regenerate the preview frames, run `swift run -c release ArtPreview .build/preview --turn --pounce --approach --sleep --paws --play`.

![Shorthair and Scottish Fold turning](Docs/turn.gif)

![A Scottish Fold pouncing on a distant click. The dot marks the pointer.](Docs/pounce.gif)

![An upward pounce that stays on the same side of the pointer](Docs/approach.gif)

[Walking a circle before sleep (60 fps)](Docs/sleep.mp4)

![Both cat breeds at double size and cursor size](Docs/faces.png)
