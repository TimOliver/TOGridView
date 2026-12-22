#import <XCTest/XCTest.h>
#import <QuartzCore/QuartzCore.h>
#import "TOGridView.h"

@interface TOGridView (ScrollingTests)
- (void)layoutCells;
@end

@interface LookupCountingGrid : TOGridView
@property (nonatomic) NSUInteger lookups;
@end
@implementation LookupCountingGrid
- (TOGridViewCell *)cellForIndex:(NSInteger)index
{
    self.lookups++;
    return [super cellForIndex:index];
}
@end

@interface GeometryOverrideGrid : TOGridView
@end

@implementation GeometryOverrideGrid
- (CGPoint)originOfCellAtIndex:(NSInteger)index
{
    CGPoint origin = [super originOfCellAtIndex:index];
    return CGPointMake(origin.x + 3, origin.y + 4);
}
- (CGSize)sizeOfCellAtIndex:(NSInteger)index
{
    CGSize size = [super sizeOfCellAtIndex:index];
    return CGSizeMake(size.width - 2, size.height - (self.bounds.size.height > 300 ? 10 : 1));
}
@end

// Count actual dictionary scans, without inspecting the grid's cache flags.
@interface ScanningCellDictionary : NSMutableDictionary
@property (nonatomic, strong) NSMutableDictionary *storage;
@property (nonatomic) NSUInteger scans;
@end

@implementation ScanningCellDictionary
- (instancetype)init { if ((self = [super init])) _storage = [NSMutableDictionary new]; return self; }
- (NSUInteger)count { return self.storage.count; }
- (NSEnumerator *)keyEnumerator { return self.storage.keyEnumerator; }
- (id)objectForKey:(id)key { return self.storage[key]; }
- (void)setObject:(id)object forKey:(id<NSCopying>)key { self.storage[key] = object; }
- (void)removeObjectForKey:(id)key { [self.storage removeObjectForKey:key]; }
- (NSSet *)keysOfEntriesWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, id, BOOL *))predicate
{
    self.scans++;
    return [self.storage keysOfEntriesWithOptions:options passingTest:predicate];
}
@end

@interface GridScrollingTests : XCTestCase <TOGridViewDataSource, TOGridViewDelegate>
@property (nonatomic, strong) TOGridView *grid;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *items;
@property (nonatomic) NSUInteger configurations;
@property (nonatomic) NSUInteger endedDisplays;
@end

@implementation GridScrollingTests
- (void)setUp
{
    [super setUp];
    self.items = [NSMutableArray new];
    for (NSUInteger i = 0; i < 200; i++) [self.items addObject:@(i)];
    self.grid = [[TOGridView alloc] initWithFrame:CGRectMake(0, 0, 300, 300)];
    self.grid.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.grid.dataSource = self;
    self.grid.delegate = self;
    [self.grid reloadGrid];
}
- (void)tearDown
{
    self.grid = nil;
    [super tearDown];
}
- (NSUInteger)numberOfCellsInGridView:(TOGridView *)gridView { return self.items.count; }
- (NSUInteger)numberOfCellsPerRowForGridView:(TOGridView *)gridView { return 3; }
- (CGSize)sizeOfCellsForGridView:(TOGridView *)gridView { return CGSizeMake(100, 80); }
- (TOGridViewCell *)gridView:(TOGridView *)gridView cellForIndex:(NSInteger)index
{
    self.configurations++;
    TOGridViewCell *cell = [gridView dequeueReusableCell];
    cell.accessibilityValue = self.items[index].stringValue;
    return cell;
}
- (void)gridView:(TOGridView *)gridView didEndDisplayingCell:(TOGridViewCell *)cell atIndex:(NSInteger)index
{
    self.endedDisplays++;
}
- (void)assertVisibleContent
{
    NSRange range = self.grid.visibleCellRange;
    XCTAssertEqual(self.grid.visibleCellViews.count, range.length);
    for (NSUInteger index = range.location; index < NSMaxRange(range); index++) {
        TOGridViewCell *cell = [self.grid cellForIndex:index];
        XCTAssertEqualObjects(cell.accessibilityValue, self.items[index].stringValue);
        XCTAssertTrue(CGRectEqualToRect(cell.frame, [self.grid rectOfCellAtIndex:index]));
    }
}
- (void)testSameRangeSkipsScanningButRowCrossingsReconcile
{
    ScanningCellDictionary *cells = [ScanningCellDictionary new];
    [cells addEntriesFromDictionary:[self.grid valueForKey:@"visibleCells"]];
    [self.grid setValue:cells forKey:@"visibleCells"];
    [self.grid layoutCells];
    cells.scans = 0;
    self.configurations = self.endedDisplays = 0;
    TOGridViewCell *first = [self.grid cellForIndex:0];
    for (NSUInteger offset = 1; offset <= 10; offset++) {
        self.grid.contentOffset = CGPointMake(0, offset);
        [self.grid layoutSubviews];
    }
    XCTAssertEqual(cells.scans, 0);
    XCTAssertEqual(self.configurations, 0);
    XCTAssertEqual(self.endedDisplays, 0);
    XCTAssertEqual([self.grid cellForIndex:0], first);
    UIView *container = [self.grid valueForKey:@"cellContainerView"];
    XCTAssertTrue(CGRectEqualToRect(container.frame, self.grid.bounds));
    XCTAssertTrue(CGRectEqualToRect(container.bounds, self.grid.bounds));
    self.grid.contentOffset = CGPointMake(0, 90);
    [self.grid layoutSubviews];
    XCTAssertGreaterThan(cells.scans, 0);
    XCTAssertEqual(self.configurations, 3);
    XCTAssertEqual(self.endedDisplays, 3);
    [self assertVisibleContent];
}
- (void)testHeightOnlyResizeReusesOverlapAndDisplaysOnlyNewRows
{
    TOGridViewCell *first = [self.grid cellForIndex:0];
    self.configurations = self.endedDisplays = 0;
    // Several frame assignments can arrive before UIKit lays out the grid.
    self.grid.frame = CGRectMake(0, 0, 300, 305);
    self.grid.frame = CGRectMake(0, 0, 300, 310);
    [self.grid layoutSubviews];
    [self assertVisibleContent];
    XCTAssertEqual(self.configurations, 0);

    self.grid.frame = CGRectMake(0, 0, 300, 340);
    [self.grid layoutSubviews];
    [self assertVisibleContent];
    XCTAssertEqual(self.configurations, 3);
    XCTAssertEqual(self.endedDisplays, 0);

    self.grid.frame = CGRectMake(0, 0, 300, 300);
    [self.grid layoutSubviews];
    [self assertVisibleContent];
    XCTAssertEqual(self.configurations, 3);
    XCTAssertEqual(self.endedDisplays, 3);
    XCTAssertEqual([self.grid cellForIndex:0], first);
}
- (void)testHeightOnlyResizeRefreshesCellsWhenTheItemCountChanges
{
    [self.items removeObjectAtIndex:0];
    self.grid.frame = CGRectMake(0, 0, 300, 310);
    [self.grid layoutSubviews];
    [self assertVisibleContent];
    [self.items removeAllObjects];
    self.grid.frame = CGRectMake(0, 0, 300, 300);
    [self.grid layoutSubviews];
    XCTAssertEqual(self.grid.visibleCellViews.count, 0);
}
- (void)testSameCountReloadAndSingleCellReloadRefreshContent
{
    self.items[0] = @999;
    [self.grid reloadCellsAtIndices:@[@0]];
    [self.grid layoutCells];
    [self assertVisibleContent];
    self.items[1] = @888;
    [self.grid reloadGrid];
    [self.grid layoutCells];
    [self assertVisibleContent];
}
- (void)testRowCrossingsOnlyLookUpEnteringCells
{
    LookupCountingGrid *grid = [[LookupCountingGrid alloc] initWithFrame:CGRectMake(0, 0, 300, 300)];
    self.grid = grid;
    grid.dataSource = self;
    grid.delegate = self;
    [grid reloadGrid];
    for (NSNumber *offset in @[@90, @0, @90, @0]) {
        grid.lookups = 0;
        self.configurations = self.endedDisplays = 0;
        grid.contentOffset = CGPointMake(0, offset.doubleValue);
        [grid layoutSubviews];
        XCTAssertLessThanOrEqual(grid.lookups, 3);
        XCTAssertEqual(self.configurations, 3);
        XCTAssertEqual(self.endedDisplays, 3);
        [self assertVisibleContent];
    }
}
- (void)testInsertionAndDeletionWithinSameVisibleRange
{
    [self.items insertObject:@999 atIndex:0];
    [self.grid insertCellAtIndex:0 animated:NO];
    [self.grid layoutCells];
    [self assertVisibleContent];
    [self.items removeObjectAtIndex:1];
    [self.grid deleteCellAtIndex:1 animated:NO];
    [self.grid layoutCells];
    [self assertVisibleContent];
}
- (void)testHeaderResizeEmptyGridAndRefillInvalidateTheRange
{
    self.grid.headerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 30)];
    [self.grid layoutCells];
    [self assertVisibleContent];
    self.grid.frame = CGRectMake(0, 0, 360, 320);
    [self.grid layoutCells];
    [self assertVisibleContent];
    [self.items removeAllObjects];
    [self.grid reloadGrid];
    XCTAssertEqual(self.grid.visibleCellViews.count, 0);
    [self.items addObjectsFromArray:@[@1, @2, @3]];
    [self.grid reloadGrid];
    [self assertVisibleContent];
}
- (void)testRecycledCellsAreReusedWithoutAllocatingOrDuplicating
{
    NSSet *original = [NSSet setWithArray:self.grid.visibleCellViews];
    self.grid.contentOffset = CGPointMake(0, 800);
    [self.grid layoutCells];
    XCTAssertEqualObjects([NSSet setWithArray:self.grid.visibleCellViews], original);
    [self assertVisibleContent];
}
- (void)testVisibleRangeAtRowBoundariesAndOutsideContent
{
    NSArray<NSNumber *> *offsets = @[@0, @79, @80, @160, @(-400), @5360];
    NSArray<NSValue *> *ranges = @[
        [NSValue valueWithRange:NSMakeRange(0, 12)],
        [NSValue valueWithRange:NSMakeRange(0, 15)],
        [NSValue valueWithRange:NSMakeRange(3, 12)],
        [NSValue valueWithRange:NSMakeRange(6, 12)],
        [NSValue valueWithRange:NSMakeRange(NSUIntegerMax, 0)],
        [NSValue valueWithRange:NSMakeRange(NSUIntegerMax, 0)]
    ];
    for (NSUInteger i = 0; i < offsets.count; i++) {
        self.grid.contentOffset = CGPointMake(0, offsets[i].doubleValue);
        XCTAssertTrue(NSEqualRanges(self.grid.visibleCellRange, ranges[i].rangeValue));
        [self.grid layoutCells];
        [self assertVisibleContent];
    }
}
- (void)testGeometryOverridesStillControlCellPlacement
{
    self.grid = [[GeometryOverrideGrid alloc] initWithFrame:CGRectMake(0, 0, 300, 300)];
    self.grid.dataSource = self;
    self.grid.delegate = self;
    [self.grid reloadGrid];
    XCTAssertTrue(CGRectEqualToRect([self.grid rectOfCellAtIndex:0], CGRectMake(3, 4, 98, 79)));
    XCTAssertTrue(CGRectEqualToRect([self.grid cellForIndex:0].frame, CGRectMake(3, 4, 98, 79)));
    self.grid.frame = CGRectMake(0, 0, 300, 310);
    [self.grid layoutSubviews];
    XCTAssertTrue(CGRectEqualToRect([self.grid cellForIndex:0].frame, CGRectMake(3, 4, 98, 70)));
    [self assertVisibleContent];
}
@end

// Window-hosted regression tests for edits, selection and dragging.
@interface TOGridView (UpdateRegressionTesting)
- (void)layoutCells;
- (void)layoutGridSubviews;
- (void)prepareCellBeforeDeadline:(CFTimeInterval)deadline;
- (NSInteger)indexOfCellAtPoint:(CGPoint)point;
- (void)fireLongPressTimer:(NSTimer *)timer;
- (void)fireDragTimer:(id)timer;
@end

@interface GridFakeTouch : UITouch
@property (nonatomic, strong) UIView *touchedView;
@property (nonatomic, weak) UIView *grid;
@property (nonatomic) CGPoint point; // In grid coordinates.
@end
@implementation GridFakeTouch
- (UIView *)view { return self.touchedView; }
- (UIWindow *)window { return self.grid.window; }
- (CGPoint)locationInView:(UIView *)view { return view ? [self.grid convertPoint:self.point toView:view] : self.point; }
- (CGPoint)previousLocationInView:(UIView *)view { return [self locationInView:view]; }
@end

@interface DeceleratingGrid : TOGridView
@end
@implementation DeceleratingGrid
- (BOOL)isDecelerating { return YES; }
@end

@interface GridVariableRowDelegate : NSObject <TOGridViewDelegate>
@property (nonatomic, strong) NSMutableArray<NSNumber *> *items;
@end
@implementation GridVariableRowDelegate
- (NSUInteger)numberOfCellsPerRowForGridView:(TOGridView *)gridView { return 3; }
- (CGSize)sizeOfCellsForGridView:(TOGridView *)gridView { return CGSizeMake(100, 80); }
- (CGFloat)gridView:(TOGridView *)gridView heightForRowWithCellRange:(NSRange)range
{
    // Items 0 and 2 are tall covers. Splitting them across rows makes both rows tall.
    NSArray *row = [self.items subarrayWithRange:range];
    return [row containsObject:@0] || [row containsObject:@2] ? 120 : 70;
}
- (void)gridView:(TOGridView *)gridView didMoveCellAtIndex:(NSInteger)fromIndex toIndex:(NSInteger)toIndex
{
    NSNumber *item = self.items[fromIndex];
    [self.items removeObjectAtIndex:fromIndex];
    [self.items insertObject:item atIndex:toIndex];
}
@end

@interface GridUpdateRegressionTests : XCTestCase <TOGridViewDataSource, TOGridViewDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) TOGridView *grid;
@property (nonatomic, strong) GridVariableRowDelegate *variableRowDelegate;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *items;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *displayed;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *ended;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *uneditableItems;
@property (nonatomic, copy) void (^onMove)(NSInteger from, NSInteger to);
@property (nonatomic) CGSize cellSize;
@property (nonatomic) UIEdgeInsets insets;
@property (nonatomic) BOOL allocatesCells;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *scrollOffsets;
@end

@implementation GridUpdateRegressionTests
- (void)setUp
{
    [super setUp];
    self.items = [NSMutableArray new];
    for (NSUInteger i = 0; i < 60; i++) [self.items addObject:@(i)];
    self.displayed = [NSMutableArray new]; self.ended = [NSMutableArray new];
    self.uneditableItems = [NSMutableSet new];
    self.cellSize = CGSizeMake(100, 80);
    self.insets = UIEdgeInsetsZero;
    self.allocatesCells = NO;
    self.scrollOffsets = [NSMutableArray new];
    UIWindowScene *scene = (UIWindowScene *)UIApplication.sharedApplication.connectedScenes.anyObject;
    self.window = [[UIWindow alloc] initWithWindowScene:scene];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    self.grid = [[TOGridView alloc] initWithFrame:CGRectMake(0, 0, 300, 300)];
    self.grid.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.grid.dataSource = self; self.grid.delegate = self;
    [self.window.rootViewController.view addSubview:self.grid];
    [self.grid layoutIfNeeded];
    [self.displayed removeAllObjects];
}
- (void)tearDown
{
    self.onMove = nil;
    [self.grid removeFromSuperview];
    self.grid = nil;
    self.window.hidden = YES; self.window = nil;
    [super tearDown];
}
- (NSUInteger)numberOfCellsInGridView:(TOGridView *)gridView { return self.items.count; }
- (NSUInteger)numberOfCellsPerRowForGridView:(TOGridView *)gridView { return 3; }
- (CGSize)sizeOfCellsForGridView:(TOGridView *)gridView { return self.cellSize; }
- (UIEdgeInsets)boundaryInsetsForGridView:(TOGridView *)gridView { return self.insets; }
- (void)scrollViewDidScroll:(UIScrollView *)scrollView { [self.scrollOffsets addObject:@(scrollView.contentOffset.y)]; }
- (BOOL)gridView:(TOGridView *)gridView canMoveCellAtIndex:(NSInteger)index { return YES; }
- (BOOL)gridView:(TOGridView *)gridView canEditCellAtIndex:(NSInteger)index { return ![self.uneditableItems containsObject:self.items[index]]; }
- (TOGridViewCell *)gridView:(TOGridView *)gridView cellForIndex:(NSInteger)index
{
    TOGridViewCell *cell = self.allocatesCells ? [[TOGridViewCell alloc] initWithFrame:CGRectZero] : [gridView dequeueReusableCell];
    cell.accessibilityValue = self.items[index].stringValue;
    return cell;
}
- (void)gridView:(TOGridView *)gridView willDisplayCell:(TOGridViewCell *)cell atIndex:(NSInteger)index { [self.displayed addObject:@(index)]; }
- (void)gridView:(TOGridView *)gridView didEndDisplayingCell:(TOGridViewCell *)cell atIndex:(NSInteger)index { [self.ended addObject:@(index)]; }
- (void)gridView:(TOGridView *)gridView didMoveCellAtIndex:(NSInteger)prevIndex toIndex:(NSInteger)newIndex
{
    NSNumber *item = self.items[prevIndex];
    [self.items removeObjectAtIndex:prevIndex];
    [self.items insertObject:item atIndex:newIndex];
    if (self.onMove) self.onMove(prevIndex, newIndex);
}

- (void)assertVisibleContent
{
    NSRange range = self.grid.visibleCellRange;
    XCTAssertEqual(self.grid.visibleCellViews.count, range.length);
    for (NSUInteger index = range.location; index < NSMaxRange(range); index++) {
        TOGridViewCell *cell = [self.grid cellForIndex:index];
        XCTAssertEqualObjects(cell.accessibilityValue, self.items[index].stringValue, @"index %lu", (unsigned long)index);
        XCTAssertTrue(CGRectEqualToRect(cell.frame, [self.grid rectOfCellAtIndex:index]), @"index %lu", (unsigned long)index);
    }
    // Every cell view in the container is tracked; nothing is left behind.
    UIView *container = [self.grid valueForKey:@"cellContainerView"];
    XCTAssertEqualObjects([NSSet setWithArray:container.subviews], [NSSet setWithArray:self.grid.visibleCellViews]);
}
- (NSArray<NSNumber *> *)selectedItems
{
    NSMutableArray *items = [NSMutableArray array];
    for (NSNumber *index in self.grid.indicesOfSelectedCells) [items addObject:self.items[index.integerValue]];
    return items;
}
- (void)assertVisibleSelectionMatchesModel
{
    NSSet *selected = [NSSet setWithArray:self.grid.indicesOfSelectedCells];
    NSRange range = self.grid.visibleCellRange;
    for (NSUInteger index = range.location; index < NSMaxRange(range); index++)
        XCTAssertEqual([self.grid cellForIndex:index].selected, [selected containsObject:@(index)], @"index %lu", (unsigned long)index);
}
- (void)deleteItemsAtIndices:(NSArray<NSNumber *> *)indices animated:(BOOL)animated
{
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    for (NSNumber *index in indices) [set addIndex:index.unsignedIntegerValue];
    [self.items removeObjectsAtIndexes:set];
    XCTestExpectation *done = [self expectationWithDescription:@"deleted"];
    [self.grid deleteCellsAtIndices:indices animated:animated completionHandler:^{ [done fulfill]; }];
    [self waitForExpectations:@[done] timeout:5];
}
- (void)beginSelecting
{
    self.grid.allowsSelectionDuringEditing = YES;
    [self.grid setEditing:YES animated:NO];
}

- (void)waitForSeconds:(NSTimeInterval)seconds
{
    XCTestExpectation *never = [self expectationWithDescription:@"settle"];
    never.inverted = YES;
    [self waitForExpectations:@[never] timeout:seconds];
}
- (CGPoint)centerOfCellAtIndex:(NSInteger)index
{
    CGRect rect = [self.grid rectOfCellAtIndex:index];
    return CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
}
- (GridFakeTouch *)beginDraggingCellAtIndex:(NSInteger)index
{
    TOGridViewCell *cell = [self.grid cellForIndex:index];
    GridFakeTouch *touch = [GridFakeTouch new];
    touch.grid = self.grid; touch.touchedView = cell; touch.point = cell.center;
    NSTimer *timer = [NSTimer timerWithTimeInterval:60 target:self selector:@selector(description) userInfo:touch repeats:NO];
    [self.grid fireLongPressTimer:timer];
    [timer invalidate];
    XCTAssertEqualObjects([self.grid valueForKey:@"draggingCell"], cell);
    return touch;
}
- (void)moveTouch:(GridFakeTouch *)touch toIndex:(NSInteger)index
{
    touch.point = [self centerOfCellAtIndex:index];
    [self.grid touchesMoved:[NSSet setWithObject:touch] withEvent:nil];
}
- (void)endTouch:(GridFakeTouch *)touch
{
    [self.grid touchesEnded:[NSSet setWithObject:touch] withEvent:nil];
}

#pragma mark - Variable row heights

- (void)useVariableRowHeights
{
    [self.items removeObjectsInRange:NSMakeRange(12, self.items.count - 12)];
    self.variableRowDelegate = [GridVariableRowDelegate new];
    self.variableRowDelegate.items = self.items;
    self.grid.delegate = self.variableRowDelegate;
    [self.grid reloadGrid];
}
- (TOGridViewCell *)prepareLastVariableRow
{
    [self useVariableRowHeights];
    self.grid.frame = CGRectMake(0, 0, 300, 240);
    [self.grid layoutIfNeeded];
    self.allocatesCells = YES; // A fresh data-source request must yield a different cell.
    self.grid.cellPrefetchingEnabled = YES;
    for (NSUInteger i = 0; i < 3; i++)
        [self.grid prepareCellBeforeDeadline:CACurrentMediaTime() + 1];
    NSDictionary *prepared = [self.grid valueForKey:@"preparedCells"];
    XCTAssertEqual(prepared.count, 3);
    XCTAssertNotNil(prepared[@9]);
    return prepared[@9];
}
- (void)testRepeatedHeightOnlyResizesKeepPreparedVariableRows
{
    TOGridViewCell *prepared = [self prepareLastVariableRow];
    self.grid.frame = CGRectMake(0, 0, 300, 245);
    self.grid.frame = CGRectMake(0, 0, 300, 270);
    [self.grid layoutIfNeeded];
    XCTAssertEqual([self.grid cellForIndex:9], prepared);
    [self assertVisibleContent];
}
- (void)testHeightOnlyResizeDropsPreparedRowIfOnlyItsGeometryChanged
{
    TOGridViewCell *prepared = [self prepareLastVariableRow];
    TOGridViewCell *first = [self.grid cellForIndex:0];
    XCTAssertEqual(prepared.frame.size.height, 70);
    self.items[9] = @2; // The last row now contains a tall cover.
    self.grid.frame = CGRectMake(0, 0, 300, 270);
    [self.grid layoutIfNeeded];
    XCTAssertEqual([self.grid cellForIndex:0], first);
    XCTAssertNotEqual([self.grid cellForIndex:9], prepared);
    XCTAssertEqual([self.grid cellForIndex:9].frame.size.height, 120);
    [self assertVisibleContent];
}
- (void)testAnimatedInsertionAndDeletionRegroupVariableHeightRows
{
    [self useVariableRowHeights];
    [self.items insertObject:@99 atIndex:0];
    XCTestExpectation *done = [self expectationWithDescription:@"inserted"];
    [self.grid insertCellAtIndex:0 animated:YES completionHandler:^{ [done fulfill]; }];
    [self waitForExpectations:@[done] timeout:5];
    XCTAssertEqual(self.grid.contentSize.height, 2 * 120 + 3 * 70);
    XCTAssertEqual(CGRectGetMinY([self.grid cellForIndex:6].frame), 240);
    XCTAssertEqual(self.grid.visibleCellRange.length, 9);
    [self assertVisibleContent];

    [self deleteItemsAtIndices:@[@0] animated:YES];
    XCTAssertEqual(self.grid.contentSize.height, 120 + 3 * 70);
    XCTAssertEqual(CGRectGetMinY([self.grid cellForIndex:6].frame), 190);
    XCTAssertEqual(self.grid.visibleCellRange.length, 12);
    [self assertVisibleContent];
}
- (void)testDragKeepsRowHeightsStableUntilTheModelMoves
{
    [self useVariableRowHeights];
    [self beginSelecting];
    GridFakeTouch *touch = [self beginDraggingCellAtIndex:0];
    [self moveTouch:touch toIndex:5];
    XCTAssertEqualObjects([self.grid cellForIndex:5], touch.touchedView);
    XCTAssertEqual(CGRectGetHeight([self.grid rectOfCellAtIndex:5]), 70);
    XCTAssertEqual(CGRectGetMinY([self.grid cellForIndex:6].frame), 190);

    [self endTouch:touch];
    XCTAssertEqualObjects(self.items[5], @0);
    XCTAssertEqual(CGRectGetHeight([self.grid cellForIndex:5].frame), 120);
    XCTAssertEqual(CGRectGetMinY([self.grid cellForIndex:6].frame), 240);
    XCTAssertEqual(self.grid.contentSize.height, 2 * 120 + 2 * 70);
    XCTAssertEqual(self.grid.visibleCellRange.length, 9);
    [self assertVisibleContent];
}

#pragma mark - Deletion

- (void)testDeletionRemapsEverySelectedIndexOnce
{
    for (NSNumber *animated in @[@NO, @YES]) {
        [self setUp];
        [self beginSelecting];
        [self.grid selectCellsAtIndices:@[@5, @6, @40] animated:NO];
        [self deleteItemsAtIndices:@[@0] animated:animated.boolValue];
        XCTAssertEqualObjects(self.grid.indicesOfSelectedCells, (@[@4, @5, @39]));
        XCTAssertEqualObjects(self.selectedItems, (@[@5, @6, @40]));
        [self assertVisibleSelectionMatchesModel];
        [self tearDown];
    }
}
- (void)testDeletingSelectedAndUnselectedCellsKeepsTheRemainingSelection
{
    [self beginSelecting];
    [self.grid selectCellsAtIndices:@[@1, @2, @7] animated:NO];
    [self deleteItemsAtIndices:@[@2, @4] animated:YES];
    XCTAssertEqualObjects(self.grid.indicesOfSelectedCells, (@[@1, @5]));
    XCTAssertEqualObjects(self.selectedItems, (@[@1, @7]));
    [self assertVisibleSelectionMatchesModel];
    [self assertVisibleContent];
}
- (void)testDeletionRejectsInconsistentDataSourcesAndIndices
{
    [self.items removeObjectsInRange:NSMakeRange(0, 2)];
    XCTAssertThrows([self.grid deleteCellAtIndex:0 animated:NO]);
    [self setUp];
    [self.items removeObjectAtIndex:1];
    XCTAssertThrows(([self.grid deleteCellsAtIndices:@[@1, @1] animated:NO]));
    [self setUp];
    [self.items removeObjectAtIndex:1];
    XCTAssertThrows(([self.grid deleteCellsAtIndices:@[@100] animated:NO]));
    [self setUp];
    [self.items removeObjectAtIndex:1];
    XCTAssertThrows(([self.grid deleteCellsAtIndices:@[@(-1)] animated:NO]));
}
- (void)testEmptyDeletionCallsItsCompletionHandler
{
    __block NSUInteger calls = 0;
    XCTAssertTrue([self.grid deleteCellsAtIndices:@[] animated:YES completionHandler:^{ calls++; }]);
    XCTAssertEqual(calls, 1);
}
- (void)testAnimatedDeletionDisplaysIncomingCellsThroughTheNormalLifecycle
{
    [self.grid setEditing:YES animated:NO];
    [self.uneditableItems addObject:@13];
    XCTAssertEqual(self.grid.visibleCellRange.length, 12);
    [self.displayed removeAllObjects];
    [self deleteItemsAtIndices:@[@0, @1, @2] animated:YES];
    for (NSNumber *index in @[@9, @10, @11])
        XCTAssertTrue([self.displayed containsObject:index], @"index %@", index);
    XCTAssertTrue([self.grid cellForIndex:9].editing);
    XCTAssertFalse([self.grid cellForIndex:10].editing);
    XCTAssertTrue([self.grid cellForIndex:11].editing);
    [self assertVisibleContent];
}
- (void)testInterruptedAnimatedDeletionFinishesOnceAndKeepsCellsConsistent
{
    NSArray<void (^)(GridUpdateRegressionTests *)> *interruptions = @[
        ^(GridUpdateRegressionTests *test) { [test.grid reloadGrid]; },
        ^(GridUpdateRegressionTests *test) {
            [test.items insertObject:@1000 atIndex:0];
            [test.grid insertCellAtIndex:0 animated:NO];
        },
        ^(GridUpdateRegressionTests *test) {
            [test.items removeObjectAtIndex:0];
            [test.grid deleteCellAtIndex:0 animated:NO];
        },
        ^(GridUpdateRegressionTests *test) { test.grid.frame = CGRectMake(0, 0, 300, 400); },
    ];
    for (void (^interrupt)(GridUpdateRegressionTests *) in interruptions) {
        [self setUp];
        __block NSUInteger calls = 0;
        XCTestExpectation *done = [self expectationWithDescription:@"deleted"];
        [self.items removeObjectAtIndex:1];
        [self.grid deleteCellAtIndex:1 animated:YES completionHandler:^{ calls++; [done fulfill]; }];
        interrupt(self);
        [self waitForExpectations:@[done] timeout:5];
        [self waitForSeconds:1.0];
        [self.grid layoutIfNeeded];
        XCTAssertEqual(calls, 1);
        XCTAssertTrue(self.grid.userInteractionEnabled);
        [self assertVisibleContent];
        for (TOGridViewCell *cell in self.grid.visibleCellViews) {
            XCTAssertEqual(cell.alpha, 1.0);
            XCTAssertTrue(CGAffineTransformIsIdentity(cell.transform));
        }
        [self tearDown];
    }
}

#pragma mark - Header and footer

- (CGFloat)expectedFooterOrigin
{
    CGFloat header = CGRectGetHeight(self.grid.headerView.frame);
    return header + ceil(self.items.count / 3.0) * self.cellSize.height;
}
- (void)testFooterFollowsTheContentAfterEveryChange
{
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 50, 40)];
    self.grid.footerView = footer;
    XCTAssertEqual(CGRectGetMinY(footer.frame), self.expectedFooterOrigin);
    XCTAssertEqual(CGRectGetWidth(footer.frame), 300);
    XCTAssertEqual(CGRectGetMaxY(footer.frame), self.grid.contentSize.height);

    self.grid.headerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 100)];
    XCTAssertEqual(CGRectGetMinY(footer.frame), self.expectedFooterOrigin);
    XCTAssertEqual(CGRectGetMaxY(footer.frame), self.grid.contentSize.height);

    [self deleteItemsAtIndices:@[@0, @1, @2] animated:NO];
    XCTAssertEqual(CGRectGetMinY(footer.frame), self.expectedFooterOrigin);
    XCTAssertEqual(CGRectGetMaxY(footer.frame), self.grid.contentSize.height);
}

#pragma mark - Scrolling to cells

- (void)testDeletingAtTheBottomKeepsTheLastRowAboveTheSafeArea
{
    UIViewController *controller = self.window.rootViewController;
    controller.additionalSafeAreaInsets = UIEdgeInsetsMake(0, 0, 30, 0);
    self.grid.frame = CGRectMake(0, CGRectGetHeight(controller.view.bounds) - 300, 300, 300);
    self.grid.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAutomatic;
    [self.window layoutIfNeeded];
    CGFloat bottom = self.grid.adjustedContentInset.bottom;
    XCTAssertGreaterThanOrEqual(bottom, 30);
    [self.grid scrollToCellAtIndex:59 toPosition:TOGridViewScrollPositionBottom animated:NO completed:nil];
    [self.grid layoutIfNeeded];
    XCTAssertEqualWithAccuracy(CGRectGetMaxY(self.grid.bounds) - bottom, 1600, 0.5);

    // Removing the last cell leaves the other two cells in its row.
    [self deleteItemsAtIndices:@[@59] animated:YES];
    CGFloat visibleBottom = CGRectGetMaxY(self.grid.bounds) - bottom;
    XCTAssertEqualWithAccuracy(CGRectGetMaxY([self.grid rectOfCellAtIndex:58]), visibleBottom, 0.5);
}

- (void)testScrollPositionsPlaceTheCellInsideTheInsetViewport
{
    self.grid.contentInset = UIEdgeInsetsMake(20, 0, 30, 0);
    [self.grid reloadGrid];
    CGFloat maximum = self.grid.contentSize.height + 30 - 300;
    NSArray<NSArray<NSNumber *> *> *cases = @[
        @[@30, @(TOGridViewScrollPositionTop), @780],
        @[@30, @(TOGridViewScrollPositionMiddle), @695],
        @[@30, @(TOGridViewScrollPositionBottom), @610],
        @[@59, @(TOGridViewScrollPositionTop), @(maximum)],
        @[@0, @(TOGridViewScrollPositionBottom), @(-20)],
    ];
    for (NSArray<NSNumber *> *c in cases) {
        __block BOOL completed = NO;
        [self.grid scrollToCellAtIndex:c[0].integerValue toPosition:c[1].integerValue animated:NO completed:^{ completed = YES; }];
        XCTAssertTrue(completed);
        XCTAssertEqualWithAccuracy(self.grid.contentOffset.y, c[2].doubleValue, 0.5, @"case %@", c);
        [self assertVisibleContent];
    }
}
- (void)testAnimatedScrollToCellLaysOutCellsAlongTheWay
{
    XCTestExpectation *done = [self expectationWithDescription:@"scrolled"];
    [self.scrollOffsets removeAllObjects];
    [self.grid scrollToCellAtIndex:30 toPosition:TOGridViewScrollPositionTop animated:YES completed:^{ [done fulfill]; }];
    // The model offset must move with the animation, so layout sees the intermediate viewports.
    XCTAssertEqual(self.grid.contentOffset.y, 0);
    [self waitForExpectations:@[done] timeout:5];
    XCTAssertEqual(self.grid.contentOffset.y, 800);
    XCTAssertGreaterThanOrEqual([NSSet setWithArray:self.scrollOffsets].count, 3);
    [self.grid layoutIfNeeded];
    [self assertVisibleContent];
}

#pragma mark - Selection setup

- (void)testHeightOnlyResizeKeepsEditingCellsAndSelection
{
    [self beginSelecting];
    [self.grid selectCellAtIndex:2 animated:NO];
    [self.grid layoutSubviews];
    [self.displayed removeAllObjects];
    TOGridViewCell *selected = [self.grid cellForIndex:2];
    self.grid.frame = CGRectMake(0, 0, 300, 340);
    [self.grid layoutSubviews];
    XCTAssertEqualObjects(self.displayed, (@[@12, @13, @14]));
    XCTAssertEqual([self.grid cellForIndex:2], selected);
    XCTAssertTrue(selected.selected);
    XCTAssertTrue(selected.editing);
    XCTAssertTrue([self.grid cellForIndex:12].editing);
    [self assertVisibleSelectionMatchesModel];
    [self assertVisibleContent];
}

- (void)testSelectionWorksWhenEnabledAfterEditingBegins
{
    [self.grid setEditing:YES animated:NO];
    self.grid.allowsSelectionDuringEditing = YES;
    [self.grid selectCellAtIndex:2 animated:NO];
    XCTAssertEqualObjects(self.grid.indicesOfSelectedCells, @[@2]);
    XCTAssertTrue([self.grid cellForIndex:2].selected);
}
- (void)testEditingPropertyUsesTheEditingTransition
{
    self.grid.allowsSelectionDuringEditing = YES;
    self.grid.editing = YES;
    XCTAssertTrue([self.grid cellForIndex:0].editing);
    [self.grid selectCellAtIndex:2 animated:NO];
    XCTAssertEqualObjects(self.grid.indicesOfSelectedCells, @[@2]);
    self.grid.editing = NO;
    XCTAssertFalse([self.grid cellForIndex:0].editing);
    XCTAssertFalse([self.grid cellForIndex:2].selected);
    XCTAssertEqualObjects(self.grid.indicesOfSelectedCells, @[]);
}

#pragma mark - Degenerate metrics

- (void)testZeroRowHeightDoesNotLoadEveryCell
{
    self.cellSize = CGSizeZero;
    for (NSUInteger i = 60; i < 5000; i++) [self.items addObject:@(i)];
    XCTAssertNoThrow([self.grid reloadGrid]);
    XCTAssertEqual(self.grid.visibleCellViews.count, 0);
    [self.items insertObject:@(-1) atIndex:0];
    XCTAssertNoThrow([self.grid insertCellAtIndex:0 animated:YES]);
    [self deleteItemsAtIndices:@[@0] animated:YES];
    XCTAssertEqual(self.grid.visibleCellViews.count, 0);
}

#pragma mark - Dragging

- (void)testDraggingJustBelowTheSafeAreaScrollsTowardsTheFirstRow
{
    self.window.rootViewController.additionalSafeAreaInsets = UIEdgeInsetsMake(80, 0, 0, 0);
    self.grid.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAutomatic;
    [self.window layoutIfNeeded];
    self.grid.contentOffset = CGPointZero;
    [self.grid layoutIfNeeded];
    CGFloat top = self.grid.adjustedContentInset.top;
    XCTAssertGreaterThanOrEqual(top, 80);
    [self.grid setEditing:YES animated:NO];
    GridFakeTouch *touch = [self beginDraggingCellAtIndex:6];
    XCTAssertEqual(self.grid.adjustedContentInset.top, top);
    touch.point = CGPointMake(50, top + 10);
    [self.grid touchesMoved:[NSSet setWithObject:touch] withEvent:nil];
    [self.grid fireDragTimer:nil];
    XCTAssertLessThan(self.grid.contentOffset.y, 0);
    [self.grid touchesCancelled:[NSSet setWithObject:touch] withEvent:nil];
    XCTAssertTrue(self.grid.panGestureRecognizer.enabled);
}

- (void)testDraggingCellsCarriesTheSelectionWithItsItems
{
    [self beginSelecting];
    [self.grid selectCellsAtIndices:@[@0, @3, @7] animated:NO];
    GridFakeTouch *touch = [self beginDraggingCellAtIndex:0];
    [self moveTouch:touch toIndex:5];
    [self endTouch:touch];
    XCTAssertTrue(self.grid.panGestureRecognizer.enabled);
    XCTAssertEqualObjects(self.items[5], @0);
    XCTAssertEqualObjects(self.grid.indicesOfSelectedCells, (@[@2, @5, @7]));
    XCTAssertEqualObjects([NSSet setWithArray:self.selectedItems], ([NSSet setWithArray:@[@0, @3, @7]]));
    [self assertVisibleSelectionMatchesModel];
    [self assertVisibleContent];
}
- (void)testCancellingADragKeepsTheDraggedCellSelected
{
    [self beginSelecting];
    [self.grid selectCellsAtIndices:@[@0, @4] animated:NO];
    GridFakeTouch *touch = [self beginDraggingCellAtIndex:0];
    [self moveTouch:touch toIndex:5];
    [self.grid touchesCancelled:[NSSet setWithObject:touch] withEvent:nil];
    XCTAssertNil([self.grid valueForKey:@"draggingCell"]);
    XCTAssertEqualObjects(self.grid.indicesOfSelectedCells, (@[@0, @4]));
    [self assertVisibleSelectionMatchesModel];
    [self assertVisibleContent];
}
- (void)testDroppedCellIsNotReinsertedAfterBeingRecycled
{
    self.allocatesCells = YES;
    [self.grid setEditing:YES animated:NO];
    TOGridViewCell *dragged = [self.grid cellForIndex:0];
    GridFakeTouch *touch = [self beginDraggingCellAtIndex:0];
    [self moveTouch:touch toIndex:2];
    [self endTouch:touch];
    // Scroll away before the drop spring finishes.
    self.grid.contentOffset = CGPointMake(0, 1200);
    [self.grid layoutCells];
    XCTAssertNil(dragged.superview);
    [self expectationForPredicate:[NSPredicate predicateWithFormat:@"layer.shouldRasterize == NO"] evaluatedWithObject:dragged handler:nil];
    [self waitForExpectationsWithTimeout:5 handler:nil];
    [self waitForSeconds:0.2];
    XCTAssertNil(dragged.superview);
    [self assertVisibleContent];
}
- (void)testInsertionAndReloadDuringADragEndTheDragFirst
{
    for (NSNumber *useInsertion in @[@YES, @NO]) {
        [self setUp];
        [self beginSelecting];
        [self.grid selectCellAtIndex:7 animated:NO];
        GridFakeTouch *touch = [self beginDraggingCellAtIndex:0];
        [self moveTouch:touch toIndex:5];
        if (useInsertion.boolValue) {
            [self.items insertObject:@1000 atIndex:0];
            XCTAssertNoThrow([self.grid insertCellAtIndex:0 animated:NO]);
        } else {
            [self.grid reloadGrid];
        }
        XCTAssertNil([self.grid valueForKey:@"draggingCell"]);
        XCTAssertTrue(self.grid.scrollEnabled);
        [self.grid layoutIfNeeded];
        [self assertVisibleContent];
        XCTAssertNoThrow([self endTouch:touch]);
        XCTAssertEqualObjects(self.selectedItems, @[@7]);
        [self assertVisibleContent];
        [self tearDown];
    }
}
- (void)testReloadingInsideDidMoveIsSafe
{
    [self.grid setEditing:YES animated:NO];
    __weak typeof(self) weakSelf = self;
    self.onMove = ^(NSInteger from, NSInteger to) { [weakSelf.grid reloadGrid]; };
    GridFakeTouch *touch = [self beginDraggingCellAtIndex:0];
    [self moveTouch:touch toIndex:5];
    XCTAssertNoThrow([self endTouch:touch]);
    XCTAssertEqualObjects(self.items[5], @0);
    XCTAssertNil([self.grid valueForKey:@"draggingCell"]);
    [self.grid layoutIfNeeded];
    [self assertVisibleContent];
}
- (void)testCellsConfiguredDuringADragUseTheirItemsPermissionsAndSelection
{
    [self beginSelecting];
    [self.grid selectCellAtIndex:3 animated:NO];
    [self.uneditableItems addObject:@4];
    GridFakeTouch *touch = [self beginDraggingCellAtIndex:0];
    [self moveTouch:touch toIndex:5];
    // Display positions 0-4 now show items 1-5. Force positions 2 and 3 to be configured again.
    NSMutableDictionary *visible = [self.grid valueForKey:@"visibleCells"];
    for (NSNumber *key in @[@2, @3]) {
        [visible[key] removeFromSuperview];
        [visible removeObjectForKey:key];
    }
    [self.grid layoutCells];
    XCTAssertEqualObjects([self.grid cellForIndex:2].accessibilityValue, @"3");
    XCTAssertTrue([self.grid cellForIndex:2].selected);
    XCTAssertTrue([self.grid cellForIndex:2].editing);
    XCTAssertEqualObjects([self.grid cellForIndex:3].accessibilityValue, @"4");
    XCTAssertFalse([self.grid cellForIndex:3].selected);
    XCTAssertFalse([self.grid cellForIndex:3].editing);
    [self endTouch:touch];
}

#pragma mark - Geometry

- (void)testHitTestingMatchesPaddedCellFrames
{
    self.insets = UIEdgeInsetsMake(0, 20, 0, 20);
    self.cellSize = CGSizeMake(70, 80);
    [self.grid reloadGrid];
    for (NSInteger index = 0; index < 9; index++) {
        CGRect rect = [self.grid rectOfCellAtIndex:index];
        for (NSNumber *x in @[@(CGRectGetMinX(rect) + 2), @(CGRectGetMidX(rect)), @(CGRectGetMaxX(rect) - 2)])
            XCTAssertEqual([self.grid indexOfCellAtPoint:CGPointMake(x.doubleValue, CGRectGetMidY(rect))], index, @"x %@", x);
    }
}
- (void)testRotationClampsToTheBottomInsetWhileDecelerating
{
    [self.grid removeFromSuperview];
    self.grid = [[DeceleratingGrid alloc] initWithFrame:CGRectMake(0, 0, 300, 300)];
    self.grid.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.grid.dataSource = self; self.grid.delegate = self;
    [self.window.rootViewController.view addSubview:self.grid];
    self.grid.contentInset = UIEdgeInsetsMake(0, 0, 50, 0);
    [self.grid layoutIfNeeded];
    CGFloat bottom = self.grid.contentSize.height + 50 - 300;
    self.grid.contentOffset = CGPointMake(0, bottom + 40); // Rubber-banding past the end.
    [UIView animateWithDuration:0.3 animations:^{
        self.grid.frame = CGRectMake(0, 0, 300, 320);
        [self.grid layoutIfNeeded];
    }];
    XCTAssertEqualWithAccuracy(self.grid.contentOffset.y, self.grid.contentSize.height + 50 - 320, 0.5);
}

#pragma mark - Cell state

- (void)testAnimatedUnhighlightAndDeselectRestoreOpaqueContent
{
    TOGridViewCell *cell = [[TOGridViewCell alloc] initWithFrame:CGRectMake(0, 0, 100, 80)];
    cell.highlightedBackgroundView = [UIView new];
    cell.selectedBackgroundView = [UIView new];
    UILabel *label = [UILabel new];
    label.backgroundColor = cell.backgroundColor;
    [cell.contentView addSubview:label];
    [self.window.rootViewController.view addSubview:cell];

    [cell setHighlighted:YES animated:NO];
    XCTAssertEqualObjects(label.backgroundColor, UIColor.clearColor);
    [cell setHighlighted:NO animated:YES];
    [self expectationForPredicate:[NSPredicate predicateWithFormat:@"hidden == YES"] evaluatedWithObject:cell.highlightedBackgroundView handler:nil];
    [self waitForExpectationsWithTimeout:5 handler:nil];
    XCTAssertEqualObjects(label.backgroundColor, cell.backgroundColor);

    [cell setSelected:YES animated:NO];
    XCTAssertEqualObjects(label.backgroundColor, UIColor.clearColor);
    [cell setSelected:NO animated:YES];
    [self expectationForPredicate:[NSPredicate predicateWithFormat:@"hidden == YES"] evaluatedWithObject:cell.selectedBackgroundView handler:nil];
    [self waitForExpectationsWithTimeout:5 handler:nil];
    XCTAssertEqualObjects(label.backgroundColor, cell.backgroundColor);
    [cell removeFromSuperview];
}
@end
