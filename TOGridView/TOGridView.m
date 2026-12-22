//
//  TOGridView.m
//
//  Copyright 2013-2015 Timothy Oliver. All rights reserved.
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to
//  deal in the Software without restriction, including without limitation the
//  rights to use, copy, modify, merge, publish, distribute, sublicense, and/or
//  sell copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS
//  OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
//  WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR
//  IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

#import "TOGridView+Private.h"

static const NSTimeInterval TOGridViewScrollAnimationDuration = 0.5;

@implementation TOGridViewScrollAnimation

- (void)start
{
    self.startTime = CACurrentMediaTime();
    // The display link retains this object, which only holds the grid weakly.
    self.displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    [self.displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)tick:(CADisplayLink *)link
{
    TOGridView *grid = self.grid;
    if (grid == nil) {
        [self.displayLink invalidate];
        self.displayLink = nil;
        return;
    }
    // Stop if the user takes over the scroll view.
    if (grid.isTracking || grid.isDragging) {
        [self finish];
        return;
    }
    CGFloat progress = MIN(1.0, (CACurrentMediaTime() - self.startTime) / TOGridViewScrollAnimationDuration);
    if (progress >= 1.0) {
        grid.contentOffset = self.to;
        [self finish];
        return;
    }
    // Ease in and out, like UIView's default animation curve.
    CGFloat eased = progress < 0.5 ? 4.0 * progress * progress * progress : 1.0 - pow(-2.0 * progress + 2.0, 3.0) * 0.5;
    grid.contentOffset = CGPointMake(self.from.x + (self.to.x - self.from.x) * eased,
                                     self.from.y + (self.to.y - self.from.y) * eased);
}

- (void)finish
{
    if (self.displayLink == nil)
        return;
    [self.displayLink invalidate];
    self.displayLink = nil;
    TOGridView *grid = self.grid;
    if (grid.cellScrollAnimation == self)
        grid.cellScrollAnimation = nil;
    void (^completion)(void) = self.completion;
    self.completion = nil;
    if (completion)
        completion();
}

@end

@implementation TOGridView

@dynamic delegate; // UIScrollView owns the weak delegate storage.
@synthesize cellSize = _cellSize;
@synthesize dataSource = _dataSource;
@synthesize prefetchDataSource = _prefetchDataSource;

#pragma mark - View Lifecycle

- (instancetype)initWithFrame:(CGRect)frame
{
    if (self = [super initWithFrame:frame])
    {
        // Default configuration for the UIScrollView
        self.bounces                    = YES;
        self.scrollsToTop               = YES;
        self.backgroundColor            = [UIColor blackColor];
        self.scrollEnabled              = YES;
        self.alwaysBounceVertical       = YES;
        
        // Disable the ability to tap multiple cells at the same time. (Otherwise it gets REALLY messy)
        self.multipleTouchEnabled       = NO;
        self.exclusiveTouch             = YES;
        
        // The sets to handle the recycling and repurposing/reuse of cells
        self.recycledCells              = [NSMutableArray array];
        self.visibleCells               = [NSMutableDictionary dictionary];
        self.cellContainerView          = [[UIView alloc] initWithFrame:self.bounds];
        self.cellContainerView.bounds   = self.bounds;
        [self insertSubview:self.cellContainerView atIndex:0];
        
        // Default settings for when dragging cells near the boundaries of the grid view
        self.dragScrollBoundaryDistance = 80;
        self.dragScrollMaxVelocity      = 20;
        
        // Default state handling for touch events
        self.numberOfCellsPerRow        = 1;
        self.draggingOverIndex          = -1;
        self.draggingCellIndex          = -1;
        _prefetchRowCount               = 2;
        _keepsPrefetchedCellsAttached   = YES;
        _estimatedCellPreparationDuration = 0.001;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(didReceiveMemoryWarning:)
                                                   name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    }
    
    return self;
}

- (void)dealloc
{
    [_cellPreparationDisplayLink invalidate];
    [_cellScrollAnimation.displayLink invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (instancetype)initWithFrame:(CGRect)frame withCellClass:(Class)cellClass
{
    if (self = [self initWithFrame:frame])
        [self registerCellClass:cellClass];
    
    return self;
}

- (void)registerCellClass:(Class)cellClass
{
    if (cellClass != Nil && ![cellClass isSubclassOfClass:TOGridViewCell.class])
        [NSException raise:NSInvalidArgumentException format:@"Cell classes must inherit from TOGridViewCell."];
    self.cellClass = cellClass;
    [self invalidateCellPreparation];
    [self schedulePrefetchUpdate];
}

/* Kickstart the loading of the cells when this view is added to the view hierarchy */
- (void)didMoveToSuperview
{
    [super didMoveToSuperview];
    // Removal can happen while the owning controller and data source are deallocating.
    if (self.superview != nil)
        [self reloadGrid];
}

- (void)didMoveToWindow
{
    [super didMoveToWindow];
    if (self.window == nil)
        [self invalidatePrefetching];
    else
        [self schedulePrefetchUpdate];
}

#pragma mark - Public Cell API

- (void)reloadGrid
{    
    // Visible keys follow a drag's preview order; end it before reloading everything.
    [self endDraggingCell];
    [self invalidatePrefetching];
    [self finishInsertion];
    [self finishDeletion];

    /* Use the delegate+dataSource to set up the rendering logistics of the cells */
    [self resetCellMetrics];
    
    /* Remove any existing cells */
    [self invalidateVisibleCells];
    
    /* Perform a redraw operation */
    [self layoutCells];
}

/* The origin of each cell */
- (CGPoint)originOfCellAtIndex:(NSInteger)cellIndex
{
    CGPoint origin = CGPointZero;
    
    origin.y    =   self.offsetFromHeader;                   /* The height of the header view */
    origin.y    +=  self.offsetOfCellsInRow;                 /* Relative offset of the cell in each row */
    origin.y    +=  self.cellPaddingInsets.top;            /* The inset padding arond the cells in the scrollview */
    origin.y    += [self offsetForRow:cellIndex / self.numberOfCellsPerRow];
    
    origin.x    =  self.cellPaddingInsets.left;
    origin.x    += ((cellIndex % self.numberOfCellsPerRow) * (self.cellSize.width+self.widthBetweenCells));
    
    return origin;
}

- (CGSize)sizeOfCellAtIndex:(NSInteger)cellIndex
{
    CGSize cellSize = self.cellSize;
    if (_rowOffsets && cellIndex >= 0 && cellIndex < self.numberOfCells) {
        NSInteger row = cellIndex / self.numberOfCellsPerRow;
        const CGFloat *offsets = _rowOffsets.bytes;
        cellSize.height = offsets[row + 1] - offsets[row] - _rowSpacing;
    }
    
    //if there's supposed to be NO padding between the edge of the view and the cell,
    //and this cell is short by uneven necessity of the number of cells per row
    //(eg, 1024/3 on iPad = 341.333333333 pixels per cell :S), pad it out
    if ((self.cellPaddingInsets.left <= 0.0f + FLT_EPSILON && self.cellPaddingInsets.right <= 0.0f + FLT_EPSILON) && (cellIndex+1) % self.numberOfCellsPerRow == 0)
    {
        CGPoint org = [self originOfCellAtIndex:cellIndex];
        if (org.x + cellSize.width < CGRectGetWidth(self.bounds) + FLT_EPSILON)
            cellSize.width = CGRectGetWidth(self.bounds) - org.x;
    }
    
    return cellSize;
}

- (CGRect)rectOfCellAtIndex:(NSInteger)cellIndex
{
    return (CGRect){[self originOfCellAtIndex:cellIndex], [self sizeOfCellAtIndex:cellIndex]};
}

- (TOGridViewCell *)cellForIndex:(NSInteger)index
{
    return self.visibleCells[@(index)];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    [self layoutGridSubviews];
}

- (void)scrollToCellAtIndex:(NSInteger)cellIndex toPosition:(TOGridViewScrollPosition)position animated:(BOOL)animated completed:(void (^)(void))completed
{
    // Position the cell within the viewport that the insets leave visible.
    UIEdgeInsets insets = self.adjustedContentInset;
    CGRect cellRect = [self rectOfCellAtIndex:cellIndex];
    CGFloat height = CGRectGetHeight(self.bounds);
    CGFloat viewportHeight = height - (insets.top + insets.bottom);
    CGFloat scrollPosition = 0.0f;
    
    switch (position)
    {
        case TOGridViewScrollPositionTop:
            scrollPosition = CGRectGetMinY(cellRect) - insets.top;
            break;
        case TOGridViewScrollPositionMiddle:
            scrollPosition = CGRectGetMidY(cellRect) - insets.top - (viewportHeight * 0.5f);
            break;
        case TOGridViewScrollPositionBottom:
            scrollPosition = CGRectGetMaxY(cellRect) - insets.top - viewportHeight;
            break;
        default:
            break;
    }
    
    // Clamp to the scrollable range, including the insets at either end.
    CGFloat minimum = -insets.top;
    CGFloat maximum = MAX(minimum, self.contentSize.height + insets.bottom - height);
    scrollPosition = MIN(MAX(scrollPosition, minimum), maximum);
    CGPoint destination = CGPointMake(self.contentOffset.x, scrollPosition);
    
    // A newer request supersedes any scroll still in flight.
    [self.cellScrollAnimation finish];
    
    if (animated)
    {
        // Step the offset each frame, so layout reconciles every intermediate viewport.
        // (Assigning contentOffset in a UIView animation block moves the model value
        // at once, which recycles the cells the animation then scrolls past.)
        TOGridViewScrollAnimation *animation = [TOGridViewScrollAnimation new];
        animation.grid = self;
        animation.from = self.contentOffset;
        animation.to = destination;
        animation.completion = completed;
        self.cellScrollAnimation = animation;
        [animation start];
    }
    else
    {
        self.contentOffset = destination;
        [self layoutCells];
        if (completed)
            completed();
    }
}

/* Dequeue a recycled cell for reuse */
- (TOGridViewCell *)dequeueReusableCell
{
    // Keep dispatching through the original selector for existing subclasses.
    return [self dequeReusableCell];
}

- (TOGridViewCell *)dequeReusableCell
{
    TOGridViewCell *cell = nil;
    
    //Grab a cell that was previously recycled
    if ([self.recycledCells count] > 0)
    {
        cell = self.recycledCells.lastObject;
        [self.recycledCells removeLastObject];
        [cell prepareForReuse];
        return cell;
    }
    
    //If there are no cells available, create a new one and set it up
    Class cellClass = self.cellClass ?: TOGridViewCell.class;
    cell = [[cellClass alloc] initWithFrame:(CGRect){CGPointZero, self.cellSize}];
    if (cell == nil)
        [NSException raise:NSInternalInconsistencyException format:@"The registered cell class must return a cell from initWithFrame:."];
    [cell setHighlighted:NO animated:NO];
    
    return cell;
}

- (UIView *)dequeueReusableDecorationView
{
    return nil;
}

#pragma mark - Cell Updates

- (BOOL)insertCellAtIndex:(NSInteger)index animated:(BOOL)animated
{
    return [self insertCellsAtIndices:@[@(index)] animated:animated completionHandler:nil];
}

- (BOOL)insertCellAtIndex:(NSInteger)index animated:(BOOL)animated completionHandler:(void (^)(void))completionHandler
{
    return [self insertCellsAtIndices:@[@(index)] animated:animated completionHandler:completionHandler];
}

- (BOOL)insertCellsAtIndices:(NSArray<NSNumber *> *)indices animated:(BOOL)animated
{
    return [self insertCellsAtIndices:indices animated:animated completionHandler:nil];
}

- (BOOL)insertCellsAtIndices:(NSArray<NSNumber *> *)indices animated:(BOOL)animated completionHandler:(void (^)(void))completionHandler
{
    return [self performInsertionAtIndices:indices animated:animated completionHandler:completionHandler];
}

- (BOOL)deleteCellAtIndex:(NSInteger)index animated:(BOOL)animated
{
    return [self deleteCellsAtIndices:@[@(index)] animated:animated completionHandler:nil];
}

- (BOOL)deleteCellAtIndex:(NSInteger)index animated:(BOOL)animated completionHandler:(void (^)(void))completionHandler
{
    return [self deleteCellsAtIndices:@[@(index)] animated:animated completionHandler:completionHandler];
}

- (BOOL)deleteCellsAtIndices:(NSArray<NSNumber *> *)indices animated:(BOOL)animated
{
    return [self deleteCellsAtIndices:indices animated:animated completionHandler:nil];
}

- (BOOL)deleteCellsAtIndices:(NSArray<NSNumber *> *)indices animated:(BOOL)animated completionHandler:(void (^)(void))completionHandler
{
    return [self performDeletionAtIndices:indices animated:animated completionHandler:completionHandler];
}

- (BOOL)reloadCellAtIndex:(NSInteger)index
{
    return [self reloadCellsAtIndices:@[@(index)]];
}

- (BOOL)reloadCellsAtIndices:(NSArray<NSNumber *> *)indices
{
    return [self performReloadAtIndices:indices];
}

/* This is called manually by the delegate object */
- (void)unhighlightCellAtIndex:(NSInteger)index animated:(BOOL)animated
{
    TOGridViewCell *cell = [self cellForIndex:index];
    if (cell)
        [cell setHighlighted:NO animated:animated];
}

- (NSArray<NSNumber *> *)indicesOfSelectedCells
{
    return [[self.selectedCells allObjects] sortedArrayUsingSelector:@selector(compare:)] ?: @[];
}

- (BOOL)selectCellAtIndex:(NSInteger)index animated:(BOOL)animated
{
    return [self selectCellsAtIndices:@[@(index)] animated:animated];
}

- (BOOL)selectCellsAtIndices:(NSArray<NSNumber *> *)indices animated:(BOOL)animated
{
    return [self performSelectionAtIndices:indices animated:animated];
}

- (BOOL)deselectCellAtIndex:(NSInteger)index
{
    return [self deselectCellsAtIndices:@[@(index)]];
}

- (BOOL)deselectCellsAtIndices:(NSArray<NSNumber *> *)indices
{
    return [self performDeselectionAtIndices:indices];
}

#pragma mark - Touch Handling

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    [self handleTouchesBegan:touches withEvent:event];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    [self handleTouchesMoved:touches withEvent:event];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    [self handleTouchesEnded:touches withEvent:event];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    [self handleTouchesCancelled:touches withEvent:event];
}

#pragma mark - Accessors

- (void)setCellPrefetchingEnabled:(BOOL)cellPrefetchingEnabled
{
    if (_cellPrefetchingEnabled == cellPrefetchingEnabled)
        return;
    _cellPrefetchingEnabled = cellPrefetchingEnabled;
    _cellPreparationSuspendedForMemoryWarning = NO;
    [self invalidateCellPreparation];
    [self schedulePrefetchUpdate];
}

- (void)setKeepsPrefetchedCellsAttached:(BOOL)keepsPrefetchedCellsAttached
{
    if (_keepsPrefetchedCellsAttached == keepsPrefetchedCellsAttached)
        return;
    _keepsPrefetchedCellsAttached = keepsPrefetchedCellsAttached;
    [self invalidateCellPreparation];
    [self schedulePrefetchUpdate];
}

- (void)setPrefetchDataSource:(id<TOGridViewDataSourcePrefetching>)prefetchDataSource
{
    if (_prefetchDataSource == prefetchDataSource)
        return;
    _prefetchDataSource = prefetchDataSource;
    [self invalidatePrefetching];
}

- (void)setPrefetchRowCount:(NSUInteger)prefetchRowCount
{
    if (_prefetchRowCount == prefetchRowCount)
        return;
    _prefetchRowCount = prefetchRowCount;
    if (prefetchRowCount == 0)
        [self invalidatePrefetching];
    else
        [self schedulePrefetchUpdate];
}

- (void)setDelegate:(id<TOGridViewDelegate>)delegate
{
    if (self.delegate == delegate)
        return;
    
    _cellLayoutGeneration++;
    [self invalidateCellPreparation];
    [self schedulePrefetchUpdate];
    [super setDelegate:delegate];
    
    //Update the flags with the state of the new delegate
    _gridViewFlags.delegateDecorationView        = [delegate respondsToSelector:@selector(gridView:decorationViewForRowWithIndex:)];
    _gridViewFlags.delegateBoundaryInsets        = [delegate respondsToSelector:@selector(boundaryInsetsForGridView:)];
    _gridViewFlags.delegateNumberOfCellsPerRow   = [delegate respondsToSelector:@selector(numberOfCellsPerRowForGridView:)];
    _gridViewFlags.delegateSizeOfCells           = [delegate respondsToSelector:@selector(sizeOfCellsForGridView:)];
    _gridViewFlags.delegateHeightOfRows          = [delegate respondsToSelector:@selector(heightOfRowsInGridView:)];
    _gridViewFlags.delegateHeightForRow          = [delegate respondsToSelector:@selector(gridView:heightForRowWithCellRange:)];
    _gridViewFlags.delegateDidLongTapCell        = [delegate respondsToSelector:@selector(gridView:didLongTapCellAtIndex:)];
    _gridViewFlags.delegateDidTapCell            = [delegate respondsToSelector:@selector(gridView:didTapCellAtIndex:)];
    _gridViewFlags.delegateDidMoveCell           = [delegate respondsToSelector:@selector(gridView:didMoveCellAtIndex:toIndex:)];
    _gridViewFlags.delegateVerticalOffsetOfCells = [delegate respondsToSelector:@selector(verticalOffsetOfCellsInRowsInGridView:)];
    _gridViewFlags.delegateWillDisplayCell       = [delegate respondsToSelector:@selector(gridView:willDisplayCell:atIndex:)];
    _gridViewFlags.delegateDidEndDisplayingCell  = [delegate respondsToSelector:@selector(gridView:didEndDisplayingCell:atIndex:)];
    _gridViewFlags.delegateDidSelectCell         = [delegate respondsToSelector:@selector(gridView:didSelectCellAtIndex:)];
    _gridViewFlags.delegateDidDeselectCell       = [delegate respondsToSelector:@selector(gridView:didDeselectCellAtIndex:)];
}

- (void)setDataSource:(id<TOGridViewDataSource>)dataSource
{
    if (self.dataSource == dataSource)
        return;
    
    _cellLayoutGeneration++;
    _dataSource = dataSource;
    _prefetchNeedsDataSourceReload = YES;
    [self invalidatePrefetching];
    
    //Update the flags with the current state of the data source
    _gridViewFlags.dataSourceCellForIndex       = [dataSource respondsToSelector:@selector(gridView:cellForIndex:)];
    _gridViewFlags.dataSourceNumberOfCells      = [dataSource respondsToSelector:@selector(numberOfCellsInGridView:)];
    _gridViewFlags.dataSourceCanEditCell        = [dataSource respondsToSelector:@selector(gridView:canEditCellAtIndex:)];
    _gridViewFlags.dataSourceCanMoveCell        = [dataSource respondsToSelector:@selector(gridView:canMoveCellAtIndex:)];
    _gridViewFlags.dataSourceCanHighlightCell   = [dataSource respondsToSelector:@selector(gridView:canHighlightCellAtIndex:)];
    _gridViewFlags.dataSourceCanLongTapCell     = [dataSource respondsToSelector:@selector(gridView:canLongTapCellAtIndex:)];
}

- (void)setHeaderView:(UIView *)headerView
{
    if (self.headerView == headerView)
        return;
    [self finishInsertion];
    [self finishDeletion];
    
    //remove the older header view and set up the new header view
    [self.headerView removeFromSuperview];
    _headerView = headerView;
    self.headerView.frame = CGRectMake(0, 0, CGRectGetWidth(self.frame), CGRectGetHeight(self.headerView.frame));
    self.headerView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    
    //Set the origin of the first cell to be beneath this header view
    self.offsetFromHeader = CGRectGetHeight(headerView.bounds);
    
    //add the view to the scroll view
    if (headerView != nil)
        [self addSubview:headerView];
    
    //reset the size of the scroll view to account for this new header views
    self.contentSize = [self contentSizeOfScrollView];
    
    //the footer sits below the cells, which have just moved
    if (self.footerView)
        self.footerView.frame = [self footerViewFrame];
    
    //update any and all visible cells as well
    [self invalidateVisibleCells];
    [self layoutCells];
}

- (void)setFooterView:(UIView *)footerView
{
    if (self.footerView == footerView)
        return;
    [self finishInsertion];
    [self finishDeletion];
    
    //remove the older footer view and set up the new one
    [self.footerView removeFromSuperview];
    _footerView = footerView;
    // Like the header, the footer spans the grid's width.
    self.footerView.frame = CGRectMake(0, 0, CGRectGetWidth(self.bounds), CGRectGetHeight(self.footerView.frame));
    self.footerView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    
    //add the view to the scroll view
    if (footerView != nil)
        [self addSubview:footerView];
    
    //reset the size of the scroll view to account for this new footer view, then place it below the cells
    self.contentSize = [self contentSizeOfScrollView];
    if (footerView != nil)
        footerView.frame = [self footerViewFrame];
    
    //update any and all visible cells as well
    [self invalidateVisibleCells];
    [self layoutCells];
}

- (void)setBackgroundView:(UIView *)backgroundView
{
    if (self.backgroundView == backgroundView)
        return;
    
    //remove the old background view and set up the new one
    [self.backgroundView removeFromSuperview];
    _backgroundView = backgroundView;
    self.backgroundView.autoresizingMask = UIViewAutoresizingFlexibleHeight | UIViewAutoresizingFlexibleWidth;
    self.backgroundView.frame = self.bounds;
    
    //make sure to insert it BELOW any visible cells
    if (backgroundView != nil)
        [self insertSubview:backgroundView atIndex:0];
}

// Use the same geometry hooks as configureCell: so subclasses can depend on height.
- (BOOL)cellsMatchLayout:(NSDictionary<NSNumber *, TOGridViewCell *> *)cells
{
    for (NSNumber *key in cells.allKeys) {
        NSInteger index = key.integerValue;
        CGRect frame = { [self originOfCellAtIndex:index], [self sizeOfCellAtIndex:index] };
        if (!CGRectEqualToRect(cells[key].frame, frame))
            return NO;
    }
    return YES;
}

- (void)setFrame:(CGRect)frame
{
    CGRect previousBounds = self.bounds;
    
    [super setFrame:frame];

    // Moving the view (or assigning its current frame) does not change cell geometry.
    if (CGSizeEqualToSize(previousBounds.size, self.bounds.size))
        return;

    // Check before finishing updates, while we can still recognise a pending edit or drag.
    BOOL canKeepCells = previousBounds.size.width == self.bounds.size.width &&
        !self.draggingCell && !self.insertingCells && !self.deletingCells &&
        !self.pauseCellLayout && !self.freezeLayoutSubviews && !_prefetchNeedsDataSourceReload &&
        _hasReconciledCellRange && _reconciledCellLayoutGeneration == _cellLayoutGeneration &&
        [_visibleCellTraits isEqual:self.traitCollection];

    [self finishInsertion];
    [self finishDeletion];

    //If we were in the middle of dragging a cell, kill it
    if (self.editing)
        [self cancelDraggingCell];
    
    // Animated bounds changes (such as rotation) are handled in layoutSubviews.
    if (self.boundsChangeAnimation == nil)
    {
        TOGridViewRowAnchor anchor = _gridViewFlags.delegateHeightForRow ? [self rowAnchorForBounds:previousBounds] : (TOGridViewRowAnchor){NSNotFound, 0};
        NSInteger count = self.numberOfCells, columns = self.numberOfCellsPerRow;
        NSUInteger generation = _cellLayoutGeneration;
        if (!canKeepCells)
            [self invalidateVisibleCells];

        // Even a height-only resize can change delegate metrics and the minimum content size.
        BOOL keepPrepared = canKeepCells && self.cellPrefetchingEnabled && self.keepsPrefetchedCellsAttached &&
            (!_preparedCellTraits || [_preparedCellTraits isEqual:self.traitCollection]);
        [self resetCellMetricsPreservingPreparedCells:keepPrepared];
        if (canKeepCells) {
            BOOL matches = count == self.numberOfCells && columns == self.numberOfCellsPerRow &&
                [self cellsMatchLayout:self.visibleCells];
            // A variable row just outside the viewport may have changed independently.
            if (matches && keepPrepared && ![self cellsMatchLayout:_preparedCells])
                [self invalidateCellPreparation];
            // A reset advances the generation once. A callback may have invalidated it again.
            if (matches && _cellLayoutGeneration == generation + 1 && [_visibleCellTraits isEqual:self.traitCollection])
                _reconciledCellLayoutGeneration = _cellLayoutGeneration;
            else
                [self invalidateVisibleCells];
        }
        [self restoreRowAnchor:anchor];
    }
    else {
        _gridViewBeforeRotationState.bounds = previousBounds;
    }
}

/* The property setter performs the same transition as the explicit method. */
- (void)setEditing:(BOOL)editing
{
    [self setEditing:editing animated:NO];
}

- (void)setAllowsSelectionDuringEditing:(BOOL)allowsSelectionDuringEditing
{
    if (_allowsSelectionDuringEditing == allowsSelectionDuringEditing)
        return;
    _allowsSelectionDuringEditing = allowsSelectionDuringEditing;
    // Prepared cells captured the previous selection policy.
    _cellLayoutGeneration++;
    [self invalidateCellPreparation];
    if (!self.editing)
        return;
    
    // Editing already began, so start or end the selection store now.
    if (allowsSelectionDuringEditing) {
        if (self.selectedCells == nil)
            self.selectedCells = [NSMutableSet set];
    } else {
        self.selectedCells = nil;
        [self enumerateCellDictionary:self.visibleCells withBlock:^(NSInteger index, TOGridViewCell *cell) {
            [cell setSelected:NO animated:NO];
        }];
    }
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated
{
    [self invalidateCellPreparation];
    [self schedulePrefetchUpdate];
    _editing = editing;
    
    [self updateCellsForEditingAnimated:animated];
}

- (NSRange)visibleCellRange
{
    return [self rangeOfVisibleCellsInBounds:self.bounds];
}

- (NSArray<TOGridViewCell *> *)visibleCellViews
{
    return [self.visibleCells allValues] ?: @[];
}

- (CABasicAnimation *)boundsChangeAnimation
{
    CABasicAnimation *boundsAnimation = nil;
    for (NSString *key in self.layer.animationKeys) {
        if ([key isEqualToString:@"bounds"]) {
            boundsAnimation = (CABasicAnimation *)[self.layer animationForKey:key];
            break;
        }
        else if ([key rangeOfString:@"bounds"].location != NSNotFound && [key rangeOfString:@"size"].location != NSNotFound)
            boundsAnimation = (CABasicAnimation *)[self.layer animationForKey:key];
    }
    
    return boundsAnimation;
}

- (void)setPauseCellLayout:(BOOL)pauseCellLayout
{
    _cellLayoutGeneration++;
    _pauseCellLayout = pauseCellLayout;
    // Indices may be remapped during an edit or drag. Cancel the old requests even
    // if the entire operation finishes before the deferred update runs.
    if (pauseCellLayout)
        [self invalidatePrefetching];
    else
        [self schedulePrefetchUpdate];
}

- (void)setVisibleCells:(NSMutableDictionary<NSNumber *, TOGridViewCell *> *)visibleCells
{
    _cellLayoutGeneration++;
    _visibleCells = visibleCells;
}

- (void)setContentInset:(UIEdgeInsets)contentInset
{
    [super setContentInset:contentInset];
    [self resetCellMetrics];
}

@end
