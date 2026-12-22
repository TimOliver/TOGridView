#import <XCTest/XCTest.h>
#import "TOGridViewViewController.h"
#import "TOGridViewTestCell.h"

@interface ExampleLayoutTests : XCTestCase
@end

@implementation ExampleLayoutTests

- (void)testVerticalSafeAreaChangesAdjustTheContentWithoutResizingTheGrid
{
    UIWindowScene *scene = (UIWindowScene *)UIApplication.sharedApplication.connectedScenes.anyObject;
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    TOGridViewViewController *controller = [TOGridViewViewController new];
    window.rootViewController = [[UINavigationController alloc] initWithRootViewController:controller];
    window.hidden = NO;
    [window layoutIfNeeded];

    TOGridView *grid = [controller valueForKey:@"gridView"];
    CGFloat height = CGRectGetHeight(window.bounds);
    CGFloat top = grid.adjustedContentInset.top;
    XCTAssertEqualWithAccuracy(CGRectGetHeight(grid.frame), height, 0.5);
    XCTAssertGreaterThan(top, 0);
    XCTAssertEqualWithAccuracy(grid.contentOffset.y, -top, 0.5);

    controller.additionalSafeAreaInsets = UIEdgeInsetsMake(58, 0, 0, 0);
    [window layoutIfNeeded];
    XCTAssertEqualWithAccuracy(CGRectGetHeight(grid.frame), height, 0.5);
    XCTAssertEqualWithAccuracy(grid.adjustedContentInset.top, top + 58, 0.5);
    window.hidden = YES;
}

- (void)testHeaderSwitchTogglesVariableRowHeights
{
    TOGridViewViewController *controller = [TOGridViewViewController new];
    controller.view.frame = CGRectMake(0, 0, 768, 900);
    [controller.view layoutIfNeeded];
    TOGridView *grid = [controller valueForKey:@"gridView"];
    UISwitch *toggle = [controller valueForKey:@"variableHeightSwitch"];
    UIView *header = grid.headerView;
    XCTAssertTrue(header && [toggle isDescendantOfView:header]);
    XCTAssertFalse(toggle.on);
    NSInteger columns = grid.numberOfCellsPerRow;
    CGFloat fixedHeight = grid.cellSize.height;
    XCTAssertEqual([grid cellForIndex:0].bounds.size.height, fixedHeight);
    XCTAssertEqual([grid cellForIndex:columns].bounds.size.height, fixedHeight);

    toggle.on = YES;
    [toggle sendActionsForControlEvents:UIControlEventValueChanged];
    XCTAssertEqual(grid.numberOfCellsPerRow, columns);
    CGFloat firstHeight = [grid cellForIndex:0].bounds.size.height;
    XCTAssertEqual([grid cellForIndex:columns - 1].bounds.size.height, firstHeight);
    XCTAssertNotEqual([grid cellForIndex:columns].bounds.size.height, firstHeight);

    toggle.on = NO;
    [toggle sendActionsForControlEvents:UIControlEventValueChanged];
    XCTAssertEqual([grid cellForIndex:0].bounds.size.height, fixedHeight);
    XCTAssertEqual([grid cellForIndex:columns].bounds.size.height, fixedHeight);
}

- (void)testGridFitsPhoneAndResizableIPadWidths
{
    TOGridViewViewController *controller = [TOGridViewViewController new];
    [controller loadViewIfNeeded];
    TOGridView *grid = [controller valueForKey:@"gridView"];
    for (NSNumber *width in @[@320, @393, @600, @768, @1024, @1366]) {
        controller.view.frame = CGRectMake(0, 0, width.doubleValue, 900);
        [controller.view setNeedsLayout];
        [controller.view layoutIfNeeded];
        XCTAssertTrue(CGRectEqualToRect(grid.frame, controller.view.bounds));
        XCTAssertGreaterThanOrEqual(grid.numberOfCellsPerRow, 1);
        XCTAssertTrue(isfinite(grid.cellSize.width));
        XCTAssertGreaterThan(grid.cellSize.width, 0);
        XCTAssertGreaterThanOrEqual(grid.cellSize.height, 72);
        for (NSInteger index = 0; index < grid.numberOfCellsPerRow; index++) {
            CGRect frame = [grid rectOfCellAtIndex:index];
            XCTAssertTrue(isfinite(frame.origin.x));
            XCTAssertGreaterThanOrEqual(CGRectGetMinX(frame), 0);
            XCTAssertLessThanOrEqual(CGRectGetMaxX(frame), width.doubleValue);
        }
        CGRect last = [grid rectOfCellAtIndex:grid.numberOfCellsPerRow - 1];
        XCTAssertEqualWithAccuracy(CGRectGetMaxX(last), width.doubleValue, 0.01);
    }
}

- (void)testLargeTextIncreasesRowHeightAndReducesColumns
{
    UIViewController *parent = [UIViewController new];
    TOGridViewViewController *controller = [TOGridViewViewController new];
    [parent addChildViewController:controller];
    [parent.view addSubview:controller.view];
    [controller didMoveToParentViewController:parent];
    controller.view.frame = CGRectMake(0, 0, 1024, 900);
    [controller.view layoutIfNeeded];
    TOGridView *grid = [controller valueForKey:@"gridView"];
    CGFloat previousHeight = grid.cellSize.height;
    NSInteger previousColumns = grid.numberOfCellsPerRow;
    UITraitCollection *traits = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge];
    [parent setOverrideTraitCollection:traits forChildViewController:controller];
    [controller.view setNeedsLayout];
    [controller.view layoutIfNeeded];
    XCTAssertGreaterThan(grid.cellSize.height, previousHeight);
    XCTAssertLessThan(grid.numberOfCellsPerRow, previousColumns);
}

- (void)testSingleColumnSpacingIsZero
{
    TOGridViewViewController *controller = [TOGridViewViewController new];
    [controller loadViewIfNeeded];
    controller.view.frame = CGRectMake(0, 0, 320, 700);
    [controller.view layoutIfNeeded];
    TOGridView *grid = [controller valueForKey:@"gridView"];
    XCTAssertEqual(grid.numberOfCellsPerRow, 1);
    XCTAssertEqual([[grid valueForKey:@"widthBetweenCells"] integerValue], 0);
}

@end
