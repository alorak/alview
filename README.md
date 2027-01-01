<p align="center">
  <img src="Resources/icon.svg" width="96" alt="alview icon">
</p>

<h1 align="center">alview</h1>

<p align="center"><b>English</b> · <a href="README.tr.md">Türkçe</a></p>

<p align="center">
  A fast, simple picture viewer for macOS, with stars and coloured labels.<br>
  Your pictures never leave your computer.
</p>

<p align="center">
  <img src="docs/images/viewer-en.png" width="860" alt="A picture open in alview; the sidebar shows the pictures with the label Holiday">
</p>

## Features

- Opens JPEG, PNG, GIF (animated), WebP, HEIC, AVIF, TIFF, BMP, ICO, SVG and the other picture types macOS knows; no videos
- Previews of all pictures in the same folder in the sidebar, with a button to switch to another folder
- **Stars** and **coloured labels** that collect pictures from different folders
- A label opens like a folder: all its pictures side by side, and inside one the arrow keys stay in that label
- Sort the grid by name, date, date taken or file size; the arrow keys follow the same order
- Select several pictures in the grid with ⌘-click, ⇧-click, ⇧ and the arrows or ⌘A, and star, label, turn, copy or move them to the Trash together
- Right-click menu: rename, move to Trash, copy, copy path, star, label, rotate and Get Info
- Rotating only changes how alview shows a picture; the file stays as it is
- Get Info shows the dimensions, file size, dates, camera, lens, exposure and location
- Light and dark theme, English and Turkish, following your system

<p align="center">
  <img src="docs/images/label-en.png" width="860" alt="All pictures with the label Holiday, side by side">
</p>

## Installation

Download the `.dmg` from the [latest release](https://github.com/alorak/alview/releases/latest), open it and drag alview to Applications. Needs macOS 14 or later and Apple Silicon.

The app is not notarized. If macOS blocks the first launch: **System Settings → Privacy & Security → Open Anyway**.

## Keys

| Action | Key |
| --- | --- |
| Previous / next picture | <kbd>←</kbd> / <kbd>→</kbd>, or a sideways swipe |
| All pictures of the list / back | <kbd>Esc</kbd> or <kbd>⌘G</kbd> |
| Star | <kbd>S</kbd> |
| Labels | <kbd>L</kbd>, or <kbd>1</kbd>–<kbd>9</kbd> for the first nine |
| Rename | <kbd>R</kbd> |
| Select in the grid | ⌘-click, ⇧-click, <kbd>⇧</kbd> and the arrows, <kbd>⌘A</kbd> |
| Move to Trash | <kbd>⌘⌫</kbd> |
| Rotate right / left | <kbd>⌘R</kbd> / <kbd>⇧⌘R</kbd> |
| Get Info (any key but ⌘C closes it) / at the side | <kbd>⌘I</kbd> / <kbd>⌥⌘I</kbd> |
| Show in Finder | <kbd>⌥⌘R</kbd> |
| Undo renaming or moving to Trash | <kbd>⌘Z</kbd> |
| Copy / copy path | <kbd>⌘C</kbd> / <kbd>⌥⌘C</kbd> |
| Zoom | <kbd>⌘+</kbd> or <kbd>⌘=</kbd> / <kbd>⌘-</kbd>, pinch or double-click |
| Thumbnail size in the grid | <kbd>⌘+</kbd> / <kbd>⌘-</kbd>, <kbd>⌘0</kbd> for the usual size |
| Fit to window / actual size | <kbd>⌘0</kbd> / <kbd>⌘1</kbd> |
| Sidebar | <kbd>B</kbd> |
| Full screen | <kbd>⌃⌘F</kbd> |

## Where stars, labels and turns are kept

In `~/Library/Application Support/alview/library.json`, with how far each picture is turned. The pictures themselves are not changed. A picture that you move or rename in Finder keeps its star, labels and turn.

## Folder permissions

macOS asks once before alview may read folders such as Desktop, Documents and Downloads. Without permission alview shows only the picture you opened. You can change your answer in **Help → Folder Permissions…**. As the app has no Developer ID signature yet, macOS asks again after an update.

## Building

Needs macOS 14 or later, Apple Silicon and Xcode.

```bash
./scripts/build.sh          # out/alview.app
./scripts/build.sh --dmg    # also a .dmg
swift test
```

## License

[MIT](LICENSE) © 2026 Ali Orhun Akkirman
