# CHANGELOG
All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](http://keepachangelog.com/en/1.0.0/)
and this project adheres to [Semantic Versioning](http://semver.org/spec/v2.0.0.html).

## 1.1.0 - 2026-12-22

### Added
- Set a shared height for each row with the optional `gridView:heightForRowWithCellRange:` delegate method. Column widths stay the same. Try it with the **Variable row heights** switch in the example app.
- Use `keepsPrefetchedCellsAttached` to control whether prepared cells stay in the view hierarchy.

### Changed
- Cell preparation remains off by default. If you enable `cellPrefetchingEnabled`, the grid now attaches prepared cells while hidden to spread view insertion across display refreshes. `didMoveToWindow` can run before display. Set `gridView.keepsPrefetchedCellsAttached = NO` to keep the detached behaviour from 1.0.0.
- When the grid's height changes without animation, it can reuse visible cells and attached prefetched cells if their layout and traits still match. Reload affected items if their content depends on the grid's height.

### Fixed
- Reordering preserves automatic safe-area insets. Drag scrolling, rotation and deletion now account for adjusted content insets.
- Header and footer controls respond to touches again after a cell drag ends or is cancelled.

## 1.0.0 - 2026-12-20

### Added
- Swift Package Manager support. Categories load without `-ObjC`.

### Changed
- Deleting cells now validates its indices and the data source's count, and raises the same exceptions as insertion.
- An empty deletion now calls its completion handler.
- `gridView:didMoveCellAtIndex:toIndex:` is now sent after the drop has been applied, so reloading inside it is safe.
- Inserting, deleting or reloading during a drag now ends the drag.
- Setting `editing` directly now behaves like `setEditing:animated:NO`.

### Fixed
- Deleting cells shifting or losing the selection, which could make a later deletion remove the wrong items.
- Reordering cells not moving the selection with them, and cancelling a drag losing the dragged cell's selection.
- Cells revealed by an animated deletion skipping `willDisplayCell:`, `canEditCellAtIndex:` and state resets.
- Interrupting an animated deletion (eg, with a reload) leaving cells showing the wrong items.
- `scrollToCellAtIndex:` placing cells too low (middle) or offscreen (bottom), ignoring insets, and showing blank space while animating.
- The footer being placed over the cells when set, or left behind after a header change or deletion.
- Selection not being recorded when `allowsSelectionDuringEditing` was enabled during editing.
- A zero row height loading every cell at once.
- A dropped cell being re-added after it had been recycled.
- Drag targeting being offset by the cell padding.
- Dragged-past cells being configured with another item's permissions.
- The bottom content inset being ignored when settling after rotation.
- Cell content staying transparent after an animated unhighlight or deselect.
