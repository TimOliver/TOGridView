#import <XCTest/XCTest.h>
#import "TOGridView.h"

@interface GridAPITestProvider : NSObject <TOGridViewDataSource, TOGridViewDelegate>
@end

@implementation GridAPITestProvider
- (NSUInteger)numberOfCellsInGridView:(TOGridView *)gridView { return 40; }
- (TOGridViewCell *)gridView:(TOGridView *)gridView cellForIndex:(NSInteger)index { return [gridView dequeueReusableCell]; }
- (CGSize)sizeOfCellsForGridView:(TOGridView *)gridView { return CGSizeMake(160, 80); }
- (NSUInteger)numberOfCellsPerRowForGridView:(TOGridView *)gridView { return 2; }
@end

@interface GridAPITestInsetProvider : GridAPITestProvider
@end

@implementation GridAPITestInsetProvider
- (UIEdgeInsets)boundaryInsetsForGridView:(TOGridView *)gridView { return UIEdgeInsetsMake(10, 10, 10, 10); }
- (NSUInteger)verticalOffsetOfCellsInRowsInGridView:(TOGridView *)gridView { return 20; }
@end

@interface TOGridView (RowTesting)
- (NSInteger)indexOfCellAtPoint:(CGPoint)point;
@end

@interface GridRowProvider : GridAPITestProvider
@property (nonatomic, copy) NSArray<NSNumber *> *heights;
@property (nonatomic, strong) NSMutableArray<NSValue *> *requests;
@property (nonatomic) CGSize firstSizeWhileMeasuring;
@end

@implementation GridRowProvider
- (NSUInteger)numberOfCellsInGridView:(TOGridView *)gridView { return self.heights.count; }
- (NSUInteger)numberOfCellsPerRowForGridView:(TOGridView *)gridView { return gridView.bounds.size.width >= 480 ? 3 : 2; }
- (NSUInteger)heightOfRowsInGridView:(TOGridView *)gridView { return 90; }
- (NSUInteger)verticalOffsetOfCellsInRowsInGridView:(TOGridView *)gridView { return 4; }
- (UIEdgeInsets)boundaryInsetsForGridView:(TOGridView *)gridView { return UIEdgeInsetsMake(10, 0, 10, 0); }
- (CGFloat)gridView:(TOGridView *)gridView heightForRowWithCellRange:(NSRange)range
{
    [self.requests addObject:[NSValue valueWithRange:range]];
    if (range.location == 0)
        self.firstSizeWhileMeasuring = [gridView sizeOfCellAtIndex:0];
    return [[[self.heights subarrayWithRange:range] valueForKeyPath:@"@max.self"] doubleValue];
}
@end

@interface GridAPITestLegacyGrid : TOGridView
@property (nonatomic) NSUInteger dequeueCount;
@end

@implementation GridAPITestLegacyGrid
- (TOGridViewCell *)dequeReusableCell
{
    self.dequeueCount++;
    return [super dequeReusableCell];
}
@end

@interface GridAPITests : XCTestCase
@end

@implementation GridAPITests

- (void)testRowRangesAndGeometryIncludeSpacingAndPartialLastRow
{
    GridRowProvider *provider = [GridRowProvider new];
    provider.requests = [NSMutableArray array];
    provider.heights = @[@20, @30.5, @110, @60, @45, @40, @50];
    TOGridView *grid = [[TOGridView alloc] initWithFrame:CGRectMake(0, 0, 320, 100)];
    grid.headerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 30)];
    grid.footerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 20)];
    grid.dataSource = provider;
    grid.delegate = provider;
    [grid reloadGrid];
    XCTAssertEqual(grid.cellSize.height, 80);
    XCTAssertTrue(CGRectEqualToRect([grid cellForIndex:0].frame, CGRectMake(0, 44, 160, 30.5)));
    XCTAssertTrue(CGRectEqualToRect([grid cellForIndex:1].frame, CGRectMake(160, 44, 160, 30.5)));
    XCTAssertEqual([grid originOfCellAtIndex:2].y, 84.5);
    XCTAssertEqual([grid originOfCellAtIndex:6].y, 259.5);
    XCTAssertEqual(grid.footerView.frame.origin.y, 325.5);
    XCTAssertEqual(grid.contentSize.height, 345.5);
    XCTAssertEqual([grid indexOfCellAtPoint:CGPointMake(200, 80)], 1);
    XCTAssertEqual([grid indexOfCellAtPoint:CGPointMake(200, 80.5)], 3);
    XCTAssertEqual([grid indexOfCellAtPoint:CGPointMake(200, 300)], 6);
    grid.contentOffset = CGPointMake(0, 80.5);
    XCTAssertTrue(NSEqualRanges(grid.visibleCellRange, NSMakeRange(2, 2)));
    [grid scrollToCellAtIndex:4 toPosition:TOGridViewScrollPositionMiddle animated:NO completed:nil];
    XCTAssertEqual(grid.contentOffset.y, 177);
    XCTAssertTrue(NSEqualRanges(grid.visibleCellRange, NSMakeRange(2, 5)));
    // Scrolling and geometry queries must use cached measurements.
    XCTAssertEqualObjects(provider.requests, (@[[NSValue valueWithRange:NSMakeRange(0, 2)],
                                              [NSValue valueWithRange:NSMakeRange(2, 2)],
                                              [NSValue valueWithRange:NSMakeRange(4, 2)],
                                              [NSValue valueWithRange:NSMakeRange(6, 1)]]));
    grid.frame = CGRectMake(0, 0, 480, 100);
    // During measurement the old two-column layout is no longer valid.
    XCTAssertTrue(CGSizeEqualToSize(provider.firstSizeWhileMeasuring, CGSizeMake(160, 80)));
    XCTAssertEqual([grid sizeOfCellAtIndex:0].height, 110);
    XCTAssertEqual([grid originOfCellAtIndex:3].y, 164);
    XCTAssertEqual(grid.contentSize.height, 320);
    GridAPITestProvider *fixed = [GridAPITestProvider new];
    grid.delegate = fixed;
    [grid reloadGrid];
    XCTAssertEqual([grid originOfCellAtIndex:2].y, 110);
    XCTAssertEqual([grid sizeOfCellAtIndex:0].height, 80);
}

- (void)testReloadRemeasuresOffscreenAndVisibleRowsAndRepositionsTheirNeighbours
{
    GridRowProvider *provider = [GridRowProvider new];
    provider.heights = @[@50, @30, @40, @60, @100, @90, @120, @120];
    TOGridView *grid = [[TOGridView alloc] initWithFrame:CGRectMake(0, 0, 320, 140)];
    grid.dataSource = provider;
    grid.delegate = provider;
    [grid reloadGrid];
    [grid scrollToCellAtIndex:2 toPosition:TOGridViewScrollPositionTop animated:NO completed:nil];
    XCTAssertNil([grid cellForIndex:0]);
    provider.heights = @[@70, @30, @40, @80, @100, @90, @120, @120];
    [grid reloadCellsAtIndices:@[@0, @3]];
    XCTAssertEqual([grid cellForIndex:2].frame.size.height, 80);
    XCTAssertEqual([grid cellForIndex:3].frame.origin.y, 94);
    XCTAssertEqual([grid cellForIndex:4].frame.origin.y, 184);
    XCTAssertEqual(grid.contentSize.height, 430);
    XCTAssertEqual(grid.contentOffset.y, 94);
}

- (void)testHeightOnlyResizeRemeasuresVariableRowsAndUpdatesShortContent
{
    GridRowProvider *provider = [GridRowProvider new];
    provider.heights = @[@40, @40, @60, @60];
    GridAPITestLegacyGrid *grid = [[GridAPITestLegacyGrid alloc] initWithFrame:CGRectMake(0, 0, 320, 300)];
    grid.headerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 30)];
    grid.footerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 20)];
    grid.dataSource = provider;
    grid.delegate = provider;
    [grid reloadGrid];
    grid.dequeueCount = 0;
    grid.frame = CGRectMake(0, 0, 320, 360);
    [grid layoutSubviews];
    XCTAssertEqual(grid.dequeueCount, 0);
    XCTAssertEqual(grid.contentSize.height, 390);
    XCTAssertEqual(grid.footerView.frame.origin.y, 170);

    // Changing the distribution can move cells even when the total stays the same.
    provider.heights = @[@80, @80, @20, @20];
    grid.frame = CGRectMake(0, 0, 320, 300);
    [grid layoutSubviews];
    XCTAssertEqual([grid cellForIndex:0].frame.size.height, 80);
    XCTAssertEqual([grid cellForIndex:2].frame.origin.y, 134);
    XCTAssertEqual([grid cellForIndex:2].frame.size.height, 20);
    XCTAssertEqual(grid.contentSize.height, 330);
}

- (void)testShorteningTheTopRowKeepsItsItemsVisibleOnReloadAndResize
{
    GridRowProvider *provider = [GridRowProvider new];
    provider.heights = @[@40, @40, @40, @200, @40, @40, @100, @100, @100];
    TOGridView *grid = [[TOGridView alloc] initWithFrame:CGRectMake(0, 0, 320, 100)];
    grid.dataSource = provider;
    grid.delegate = provider;
    [grid reloadGrid];
    // Start 100 points into the tall second row. A third column moves item 2
    // into the short first row, leaving the tall item behind.
    grid.contentOffset = CGPointMake(0, 160);
    XCTAssertEqual(grid.visibleCellRange.location, 2);
    grid.frame = CGRectMake(0, 0, 480, 100);
    XCTAssertTrue(NSLocationInRange(2, grid.visibleCellRange));

    grid.contentOffset = CGPointMake(0, 160);
    provider.heights = @[@40, @40, @40, @40, @40, @40, @100, @100, @100];
    [grid reloadCellAtIndex:3];
    XCTAssertTrue(NSLocationInRange(3, grid.visibleCellRange));
    XCTAssertEqual([grid cellForIndex:3].frame.size.height, 40);
}

- (void)testInvalidRowHeightUsesDefaultAndEmptyGridAsksForNoRows
{
    GridRowProvider *provider = [GridRowProvider new];
    provider.requests = [NSMutableArray array];
    TOGridView *grid = [[TOGridView alloc] initWithFrame:CGRectMake(0, 0, 320, 100)];
    grid.dataSource = provider;
    grid.delegate = provider;
    [grid reloadGrid];
    XCTAssertEqual(provider.requests.count, 0);
    provider.heights = @[@0, @0, @(INFINITY), @(INFINITY), @30];
    [grid insertCellsAtIndices:@[@0, @1, @2, @3, @4] animated:NO];
    XCTAssertEqual([grid sizeOfCellAtIndex:0].height, 80);
    XCTAssertEqual([grid sizeOfCellAtIndex:2].height, 80);
    XCTAssertEqual([grid sizeOfCellAtIndex:4].height, 30);
    XCTAssertEqual(grid.contentSize.height, 240);
    provider.heights = @[];
    [grid deleteCellsAtIndices:@[@0, @1, @2, @3, @4] animated:NO];
    XCTAssertEqual(grid.visibleCellViews.count, 0);
    XCTAssertEqual(grid.contentSize.height, 100);
}

- (void)testDefaultCellAndLegacyDequeueOverride
{
    GridAPITestLegacyGrid *grid = [[GridAPITestLegacyGrid alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    XCTAssertNotNil([grid dequeueReusableCell]);
    XCTAssertEqual(grid.dequeueCount, 1);
    XCTAssertNotNil([grid dequeReusableCell]);
    XCTAssertEqual(grid.dequeueCount, 2);
    [grid registerCellClass:nil];
    XCTAssertEqual([grid dequeueReusableCell].class, TOGridViewCell.class);
    XCTAssertThrowsSpecificNamed([grid registerCellClass:UIView.class], NSException, NSInvalidArgumentException);
}

- (void)testCollectionsAreEmptyInsteadOfNilBeforeLoading
{
    TOGridView *grid = [[TOGridView alloc] initWithFrame:CGRectZero];
    XCTAssertEqualObjects(grid.visibleCellViews, @[]);
    XCTAssertEqualObjects(grid.indicesOfSelectedCells, @[]);
    XCTAssertNil([grid cellForIndex:0]);
    XCTAssertNil([grid dequeueReusableDecorationView]);
    XCTAssertNotNil([TOGridViewCell new].contentView);
}

- (void)testDataSourceAndDelegateAreZeroingWeak
{
    TOGridView *grid = [[TOGridView alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    @autoreleasepool {
        GridAPITestProvider *provider = [GridAPITestProvider new];
        grid.dataSource = provider;
        grid.delegate = provider;
        [grid reloadGrid];
        XCTAssertGreaterThan(grid.visibleCellViews.count, 0);
    }
    XCTAssertNil(grid.dataSource);
    XCTAssertNil(grid.delegate);
    // Scrolling after the owner is released must not ask a stale source for cells.
    grid.contentOffset = CGPointMake(0, 160);
    [grid layoutIfNeeded];
    XCTAssertNoThrow([grid reloadGrid]);
    XCTAssertEqual(grid.numberOfCells, 0);
    XCTAssertEqualObjects(grid.visibleCellViews, @[]);
    XCTAssertTrue(isfinite(grid.contentSize.height));
}

- (void)testClearingDataSourceAndReplacingDelegateResetsMetrics
{
    TOGridView *grid = [[TOGridView alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    GridAPITestInsetProvider *insetProvider = [GridAPITestInsetProvider new];
    GridAPITestProvider *plainProvider = [GridAPITestProvider new];
    grid.dataSource = insetProvider;
    grid.delegate = insetProvider;
    [grid reloadGrid];
    XCTAssertTrue(CGPointEqualToPoint([grid originOfCellAtIndex:0], CGPointMake(10, 30)));
    grid.delegate = plainProvider;
    [grid reloadGrid];
    XCTAssertTrue(CGPointEqualToPoint([grid originOfCellAtIndex:0], CGPointZero));
    grid.dataSource = nil;
    [grid reloadGrid];
    XCTAssertEqual(grid.numberOfCells, 0);
    XCTAssertEqualObjects(grid.visibleCellViews, @[]);
}

- (void)testOptionalGridViewsCanBeRemoved
{
    TOGridView *grid = [[TOGridView alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 40)];
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 40)];
    UIView *background = [UIView new];
    grid.headerView = header;
    grid.footerView = footer;
    grid.backgroundView = background;
    XCTAssertNoThrow(grid.headerView = nil);
    XCTAssertNoThrow(grid.footerView = nil);
    XCTAssertNoThrow(grid.backgroundView = nil);
    XCTAssertNil(header.superview);
    XCTAssertNil(footer.superview);
    XCTAssertNil(background.superview);
}

- (void)testOptionalCellBackgroundsCanBeRemoved
{
    TOGridViewCell *cell = [[TOGridViewCell alloc] initWithFrame:CGRectMake(0, 0, 160, 80)];
    UIView *background = [UIView new];
    UIView *highlight = [UIView new];
    UIView *selection = [UIView new];
    cell.backgroundView = background;
    cell.highlightedBackgroundView = highlight;
    cell.selectedBackgroundView = selection;
    XCTAssertNoThrow(cell.backgroundView = nil);
    XCTAssertNoThrow(cell.highlightedBackgroundView = nil);
    XCTAssertNoThrow(cell.selectedBackgroundView = nil);
    XCTAssertNil(background.superview);
    XCTAssertNil(highlight.superview);
    XCTAssertNil(selection.superview);
    [cell setHighlighted:YES animated:YES];
    [cell setSelected:YES animated:YES];
    XCTAssertTrue(cell.highlighted);
    XCTAssertTrue(cell.selected);
}

@end
