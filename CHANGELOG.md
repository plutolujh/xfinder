# Changelog

## 0.3.2 - 2026-12-22

### Fixes
- Debounce workspace layout saves so adjusting column widths or the icon size slider no longer writes to disk on every change.
- Keep the loading state accurate while a directory reload is still pending.
- Report clearer messages when a transfer skips same-named items or moves files into the folder they are already in.
- Re-encode edited Finder tag names so raw colour suffixes no longer accumulate across repeated edits.
- Only fall back to scanning common folders for tags when Spotlight fails or returns no results, and skip noisy directories such as `.git` and `node_modules`.
- Fix the test suite crashing on teardown when a test creates an `NSWindow`.

### Tests
- Add coverage for file transfer outcomes, sidebar behaviour and layout-save debouncing.

## 0.3.1 - 2026-12-21

### Fixes
- Set the default sidebar width to 256 points to match Finder.
- Keep the PathBar height stable when selection or path editing changes.

### Documentation
- Publish a Swift learning book and 100 daily exercises.

## 0.3.0 - 2026-12-19

### Features
- Add GitHub release checks and a project link in the About panel.
- Show color indicators alongside Finder tag colors.

### Fixes
- Avoid reporting same-directory moves as successful.
- Cancel rename editing when the selection is cleared or editing ends.

### Documentation
- Add multilingual feature screenshots and Finder reverse-engineering notes.

## 0.2.0 - 2026-12-19

### Features
- Add a native macOS file workspace with multi-pane browsing and file-management actions.
- Support directory comparison and Finder tag browsing.
- Preview files with Quick Look using the Space key.

### Performance
- Make file selection immediate and improve filtering responsiveness in large directories.

### Documentation
- Update the About panel with app features, the macOS requirement, build number, and MIT license.
