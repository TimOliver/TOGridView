# TOGridView 
A small, customizable grid view for iOS 15 and later.

![TOGridView on iPad in Portrait](Screenshots/iPad_Portrait_t.jpg)

[Portrait Screenshot](Screenshots/iPad_Portrait.jpg) 
| 
[Landscape Screenshot](Screenshots/iPad_Landscape.jpg)

## Installation

### Swift Package Manager

In Xcode, choose **File > Add Package Dependencies…** and enter:

```
https://github.com/TimOliver/TOGridView.git
```

Or add it to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/TimOliver/TOGridView.git", from: "1.0.0")
]
```

Then import it with `@import TOGridView;` in Objective-C, or `import TOGridView` in Swift.

### Manual installation

Copy the `TOGridView` folder into your project and compile all of its `.m` files (see [Implementation layout and integration](#implementation-layout-and-integration)).

## Running the example

Open `TOGridViewExample.xcodeproj` and choose the shared **TOGridViewExample** scheme. Select your development team under Signing & Capabilities when running on a device; no personal signing profile is stored in the project.

The sample uses scene-based windows, a launch-screen configuration, safe-area layout, and columns derived from the available window width. It supports iPhone, iPad, rotation, resizable windows, Dynamic Type, and light/dark appearance. Cell separators are one-pixel views using `UIColor.separatorColor`; the editing controls use SF Symbols. No PNG assets or device-size categories are required.

- Tap **Add** to insert a uniquely numbered cell.
- Turn on **Variable row heights** in the header to see each row fit its tallest item. Turn it off to restore the default height.
- Tap **Edit**, then select cells and tap **Delete**.
- In edit mode, touch and hold a cell to drag it to another position.

The scheme includes layout tests for phone and iPad widths and large text, plus UI tests for adding, selecting, deleting, reordering, and rotation. Run them with **Product → Test** or:

```sh
xcodebuild -project TOGridViewExample.xcodeproj -scheme TOGridViewExample \
  -destination 'platform=iOS Simulator,name=iPhone Air' test
```

Choose an available simulator name on your Mac. The screenshot above and the background below describe the original release.

### Device scrolling benchmarks

Run the opt-in scrolling suite on an unlocked, connected device using a Release build:

```sh
xcrun xctrace list devices
python3 Scripts/benchmark-ipad.py --device DEVICE_UDID --team DEVELOPMENT_TEAM \
  --output Benchmarks/device-run --include-behavior-tests
```

Use a new output directory for each run. The script signs the sample and test runner, then runs each UI case separately and exports its metrics beside the `.xcresult` bundle. Cases cover cell preparation on/off, landscape, editing, and 10,000 items. Each measures five repetitions of four fast swipes after warming the grid, collecting scrolling/deceleration hitch metrics, app CPU time, and physical memory. These are lightweight sample cells; the results do not represent image decoding or expensive client callbacks. CPU time includes the entire measured gesture sequence and automation waits, not just grid layout.

Ordinary test runs skip these benchmarks. The script enables them with `TOGRID_RUN_BENCHMARKS=1` in the test runner. The sample accepts `TOGRID_BENCHMARK_COUNT` (up to 100,000) and `TOGRID_BENCHMARK_PREPARATION=0` in its launch environment; its default behavior is unchanged. To repeat one case, pass `--test TOGridViewExampleUITests/GridScrollBenchmarks/testPortraitPreparationOn`.

For library overhead with cheap cells, pass `--test TOGridViewExampleTests/GridOverheadBenchmarks`. This test uses a display link to exercise 82- and 820-cell viewports, row crossings, reversals, distant jumps, and idle periods. Its `grid-overhead.json` attachment contains reconciliation/preparation timings and cell allocation/layout counts. These are programmatic offset changes and method timings, not rendered FPS. See [the iPad overhead investigation](Documentation/Library-Overhead-2017-iPad-Pro.md) for results and measurement boundaries.

## Objective-C and Swift API

The public headers declare nullability, typed collections, and a typed scroll-position enum. Swift receives optional offscreen cells and auxiliary views, `[TOGridViewCell]` for visible cells, and `[NSNumber]` for index arrays. Collection getters return empty arrays when there are no entries. The grid and its data-source/delegate callbacks belong on the main thread; the protocols also declare this requirement to Swift's concurrency checker.

Keep your data source and delegate alive elsewhere: both references are zeroing-weak. `dequeueReusableCell` creates a default `TOGridViewCell` when no subclass has been registered. The original `dequeReusableCell` spelling remains supported, including subclass overrides. Header, footer, and background views can be removed by assigning `nil`. Overrides of annotated editing, selection, and highlighting methods must call `super`.

For Swift, the custom initializer is `TOGridView(frame:cellClass:)` and scroll positions are `.top`, `.middle`, and `.bottom`. Existing Swift callers may need to adopt these imported names. Objective-C selectors remain available. The obsolete `nonRetinaRenderContexts` property is deprecated; UIKit controls snapshot resolution.

The unit-test target includes a Swift 6 client that checks these imports and implements the callbacks with main-actor state.

During scrolling, the grid skips cell reconciliation while the visible range and layout state are unchanged. The scroll container still updates normally. The reuse pool removes cells from its end, and reuse order is unspecified. Public geometry methods remain overridable.

When only the viewport height changes without animation, the grid remeasures the layout and can keep visible cells whose frames are unchanged. Cells entering or leaving the viewport follow the usual display callbacks. If your cell content depends on viewport height, explicitly reload the affected cells when that content changes.

When a reliable previous range overlaps the new viewport, incoming-cell lookup skips the unchanged overlap. Recycling still checks the visible cell dictionary, and invalidated layout or active updates use the full lookup path. Cell preparation rebuilds candidates once per successful preparation tick and stops immediately after the last candidate.

## Variable row heights

Implement the optional `TOGridViewDelegate` method below to give all cells in a row the same custom height. The grid passes the actual range of items in that row, including a partial last row. Column widths and horizontal spacing stay the same.

```objc
// Each cover ratio is its height divided by its width.
- (CGFloat)gridView:(TOGridView *)gridView heightForRowWithCellRange:(NSRange)range
{
    CGFloat tallest = 0;
    for (NSUInteger i = range.location; i < NSMaxRange(range); i++) {
        CGFloat height = gridView.cellSize.width * self.coverRatios[i].doubleValue;
        tallest = MAX(tallest, height);
    }
    return ceil(tallest) + 40; // Allow for the title and padding.
}
```

In Swift the delegate method is `gridView(_:heightForRowWithCellRange:)`. Keep providing the default size through `sizeOfCellsForGridView:`. A nonpositive or nonfinite result uses the default cell height. If you use `heightOfRowsInGridView:` for extra spacing, the grid keeps that spacing and the existing vertical offset. Use `sizeOfCellAtIndex:` for a particular cell's resolved size.

The grid measures rows synchronously and caches their positions. Use dimensions from your model so layout can measure offscreen rows without creating cells or loading images. Call `reloadCellAtIndex:` when an item's dimensions change. Resizing, inserting, deleting and reordering can regroup items. During a drag, heights stay fixed until the delegate updates its model in `gridView:didMoveCellAtIndex:toIndex:`.

## Cell reuse and data prefetching

Override `prepareForReuse` in your cell subclass to cancel cell-owned work and clear temporary state. Call `super`. The grid calls this hook once immediately before returning a recycled cell from either dequeue spelling; newly allocated cells do not receive it. The base implementation does nothing, preserving existing subclasses. Configure every cell's content in `gridView:cellForIndex:`. For asynchronous images, check the cell's current item identity before applying a result, even after cancelling an older request.

Data prefetching is optional. Adopt `TOGridViewDataSourcePrefetching` and assign a retained provider to the grid's weak `prefetchDataSource` property:

```objc
gridView.prefetchDataSource = self;
gridView.prefetchRowCount = 2; // Default: two offscreen rows on each side.

- (void)gridView:(TOGridView *)gridView prefetchCellsAtIndices:(NSArray<NSNumber *> *)indices
{
    // Start asynchronous data/image preparation. Save the original item IDs and
    // task handles for these indices; do not create cells or block the main thread.
}

- (void)gridView:(TOGridView *)gridView cancelPrefetchingForCellsAtIndices:(NSArray<NSNumber *> *)indices
{
    // Optional: release each saved prefetch request. Cancel shared work only when
    // no visible cell or other consumer still needs it.
}
```

Callbacks run on the main thread after the current layout/update call stack. Requests contain unique indices in ascending order. Overlapping requests stay active as the viewport moves; obsolete offscreen requests are cancelled. When `cellForIndex:` needs a prefetched item, its request is handed over without cancellation. Loading must also work when no prefetch request was made, or when its result is not ready yet. Swift imports the callbacks as `gridView(_:prefetchCellsAt:)` and `gridView(_:cancelPrefetchingForCellsAt:)`.

Reloads and index-changing edits cancel outstanding requests before issuing fresh ones. Cancellation indices identify the original requests: after changing your model, use saved item IDs/task handles rather than looking up those indices again. This also applies to single-cell reloads, which conservatively invalidate all pending prefetch requests. Call `reloadGrid` after replacing the cell data source so the grid has current counts and metrics.

Data prefetching pauses during animated edits and cell dragging, and while the grid is detached from a window. Set `prefetchRowCount` to zero or clear `prefetchDataSource` to disable it. Cancellation is deferred and advisory; no callbacks are sent from deallocation, so the provider remains responsible for its own task/cache lifetime. These callbacks prepare application data; cell preparation is a separate option below.

## Preparing cells across frames

Enable early cell configuration independently of data prefetching:

```objc
gridView.cellPrefetchingEnabled = YES; // Defaults to NO. The example app enables it.
```

The grid uses a display link to request and lay out at most one offscreen cell per display refresh, on the main thread. It keeps up to one row on each side of the visible range ready, prioritizing the scroll direction. A prepared cell is displayed without calling `gridView:cellForIndex:` again. State, permissions and geometry are rechecked at display time, but unchanged values avoid redundant cell setters. Cells that just left the viewport can also stay ready for a reversal. The display link stops when the cache is ready or preparation is suspended.

The grid can call `gridView:cellForIndex:` early for an item that never appears onscreen. Prepared cells are excluded from `cellForIndex:` and `visibleCellViews`. Preparation uses the grid's traits as the current trait collection. Use `gridView.traitCollection` for explicit environment queries. A data-prefetch request is handed over when cell configuration begins. The grid still calls `prepareForReuse` when it dequeues a recycled cell for new content.

With cell preparation enabled, the grid attaches prepared cells by default and keeps them hidden until display. This spreads the cost of inserting views across display refreshes. `didMoveToWindow` can run early and a cell can stay attached after leaving the viewport. Use the display delegate callbacks to start and stop work tied to visibility. Set `gridView.keepsPrefetchedCellsAttached = NO` to keep prepared cells detached and discard them on resize.

Attached cells can survive an unanimated height-only resize when the grid's traits, column and item counts, and visible and prepared frames still match. If content depends on viewport height, explicitly reload affected items. Other geometry changes, trait changes, edits and reloads invalidate prepared content. Preparation pauses while dragging cells or animating edits, and stops on detachment or disablement. Memory warnings release spare cells and suspend preparation until a later layout or visible-range change.

Already-visible cells are always supplied immediately, including the initial load and fast jumps that outrun preparation. The scheduler compares its measured cell preparation cost with the [next display deadline](https://developer.apple.com/documentation/quartzcore/cadisplaylink/targettimestamp) and leaves time for other frame work. After three consecutive budget misses, it stops the display link and keeps any ready cells. A visible-range change or preparation invalidation permits a fresh attempt with a reset cost estimate; queued updates alone cannot restart it. This is a best-effort check, not a hard time limit: it cannot interrupt an expensive synchronous data-source callback or split one cell's configuration across frames. Image I/O and decoding should still happen asynchronously in the app.

## Implementation layout and integration

The public API remains in `TOGridView.h` and `TOGridViewCell.h`. The grid's implementation is organized into private categories:

| File | Responsibility |
| --- | --- |
| `TOGridView.m` | Lifecycle, public entry points, accessors, and UIKit overrides |
| `TOGridView+Layout.m` | Metrics, visible-cell reconciliation, recycling, and rotation |
| `TOGridView+Updates.m` | Insertion, deletion, reloading, selection, and shared spring animation |
| `TOGridView+Dragging.m` | Touch handling, reordering, and drag autoscrolling |
| `TOGridView+Prefetching.m` | Data requests, cell preparation, caching, and scheduling |
| `TOGridView+Private.h` | Internal instance storage, properties, and category declarations |

When copying the library into an app, compile **all `.m` files in the `TOGridView` directory** and keep the private header alongside them. Client code only needs to import the public headers; do not publish `TOGridView+Private.h` as a framework's public header. Swift Package Manager links the library as a single object file, so its categories are always loaded and no extra flags are needed. If distributing the sources as a static library yourself, add `-ObjC` to the consuming target's **Other Linker Flags** so the linker loads the category implementations. The example compiles the sources directly and does not need this flag.

The categories share the grid's existing state. Public selectors and overridable geometry/reuse methods remain in the primary implementation. UIKit overrides delegate to private helpers where needed; callers and subclasses continue to use the same API.

With a simulator booted, maintainers can verify static-library category loading using `python3 Scripts/check-static-library.py --simulator booted`. This builds the library as an archive and runs a consumer linked with `-ObjC` and dead stripping enabled.

## What exactly is this thing?

TOGridView is a class I'm developing for implementation into my commercial iOS app [iComics](http://icomics.co/). Given the relatively
large size and complexity of this class, coupled with its flexibility for potential reuse in future projects, I'm making it a completely separate project,
and open-sourcing it on GitHub.

## Given UICollectionView, what was the point of building this?

When looking at potential 'grid view' libraries for iComics, I did a thorough review of not just UICollectionView, but also a lot of the third party
grid view libraries that existed before it. As it turned out, I wasn't completely happy with any of the other options for various reasons.

Several of the major reasons for writing my own included:

  * UICollectionView is iOS 6 exclusive. Since I want iComics to support the first generation iPad (Which only goes up to iOS 5.1.1), UICollectionView is, depressingly, not an option. 
  * All of the other collection view classes are designed to be as flexible as possible, which also means they're very complex, with huge learning curves. I'm creating this class only with iComics' design requirements in mind, with the idea that it can be streamlined and optimised much more easily than those larger classes. 
  * Additionally, a lot of the third party library classes have really 'boilerplate' animations when it comes to adding/moving/deleting cells. Writing my own let me add my own flair to the built-in animations of the view.
  * I have not seen a SINGLE class (UICollectionView included) that elegantly animates interface orientation changes at 60FPS on all iOS devices. I want TOGridView to be the first. :D

## Features

  * Items are contained in cells and displayed vertically
  * Cells are arranged in horizontal rows, with the number and size customisable at different orientations.
  * Cells will crossfade upon orientation change. (Using a technique that was covered at WWDC 2012)
  * Cells can be inserted/deleted on the fly without forcing a complete reload.
  * In edit mode, cells can be deleted or re-ordered (ala the iOS Home Screen)
  * (STILL TODO) Each row can have a decoraton view placed in the background (eg a shelf graphic)

## License

TOGridView is licensed under the MIT License. Feel free to use it in any of your projects. Attribution would be appreciated, but is not required.
