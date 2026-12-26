# Paint for MacOS

<img src="Assets/icon.png" width="128" alt="Paint icon">

**A simple, free, classic-style drawing app for Mac.** No account, no subscription: just open it and draw.

## Features
- Pencil, brush and eraser, with sizes from 1 to 96 px
- Fill and color picker
- Line, rectangle and ellipse (hold Shift for 45° lines, squares and circles)
- Two colors (left and right click), color palette and custom colors
- Undo and redo
- Zoom from 25% to 800%, with cursor coordinates
- Open and save PNG, JPEG and BMP images

## Requirements
- macOS 12 or later
- Apple Silicon or Intel Mac

## Installation
1. Download `Paint-1.0.pkg` from the **Releases** page.
2. Open it. The package is not notarized by Apple: if macOS blocks it, go to **System Settings > Privacy & Security** and click **Open Anyway**.
3. In the customization step, choose your language.
4. Finish the installation. You will find Paint in your **Applications** folder.

To change the language, run the installer again.

## Verify your download
SHA-256 of `Paint-1.0.pkg`:
```
a49698904a781123695f1eb2866ff987cb96d06f926004d8ac6a56f4bb93607e
```
To check it, open Terminal and run:
```bash
shasum -a 256 ~/Downloads/Paint-1.0.pkg
```

## Languages
English (US, UK, Canada, Australia, India) · Italiano (Italia, Svizzera) · Français (France, Canada, Belgique, Suisse) · Deutsch (Deutschland, Österreich, Schweiz) · Español (España, México, Argentina) · Português (Portugal, Brasil) · Català · Nederlands (Nederland, België) · Dansk · Svenska · Norsk bokmål · Suomi · Polski · Čeština · Slovenčina · Slovenščina · Hrvatski · Српски · Magyar · Română · Български · Ελληνικά · Русский · Українська · Türkçe · العربية · עברית · فارسی · हिन्दी · বাংলা · ไทย · Tiếng Việt · Bahasa Indonesia · Bahasa Melayu · 日本語 · 한국어 · 简体中文 · 繁體中文（台灣） · 繁體中文（香港）

Found a translation mistake? Please open an **Issue**.

## Build from source
```bash
xcode-select --install   # first time only
bash build.sh
```
The package is created on your Desktop, in the `Paint finale` folder.

## License
All rights reserved. © Builder29

This is an independent project, not affiliated with Microsoft.
