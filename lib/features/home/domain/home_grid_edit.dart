import 'home_grid_layout.dart';
import 'home_grid_shape.dart';
import 'home_grid_split.dart';

/// A discrete edit in the coordinate space of the GUI's displayed layout.
sealed class HomeGridEdit {
  const HomeGridEdit();

  /// Returns null for an inapplicable edit, or [layout] for a no-op.
  HomeGridLayout? apply(HomeGridLayout layout);
}

enum HomeGridMergeEdge { left, right, top, bottom }

class HomeGridDrag extends HomeGridEdit {
  const HomeGridDrag({
    required this.from,
    required this.to,
    this.single = false,
    this.edge,
  });

  final GridCell from;
  final GridCell to;
  final bool single;

  /// Null points at the center of the destination cell (move, not merge).
  final HomeGridMergeEdge? edge;

  @override
  HomeGridLayout? apply(HomeGridLayout layout) {
    final edge = this.edge;
    final tile = layout.tileAt(from);
    if (tile == null) return null;
    if (edge == null && from == to) return layout;
    final base = single ? homeGridLayoutExtractCell(layout, tile, from) : layout;
    final dragged = single ? base.tileAt(from)! : tile;
    final bounds = dragged.bounds;
    final plan = homeGridPlanDrop(
      layout: base,
      draggedKey: dragged.key,
      pointerCell: to,
      grabCell: (x: from.x - bounds.left, y: from.y - bounds.top),
      pointerFractionX: switch (edge) {
        HomeGridMergeEdge.left => 0,
        HomeGridMergeEdge.right => 1,
        _ => 0.5,
      },
      pointerFractionY: switch (edge) {
        HomeGridMergeEdge.top => 0,
        HomeGridMergeEdge.bottom => 1,
        _ => 0.5,
      },
    );
    // A requested merge must not silently fall back to a move on an empty
    // cell or a tile's internal seam.
    if (plan == null || (edge != null && (!plan.isMerge || plan.side != edge.name))) {
      return null;
    }
    final next = homeGridDropResult(base, plan);
    return identical(next, base) ? layout : next;
  }
}

class HomeGridCut extends HomeGridEdit {
  HomeGridCut(Iterable<GridSeam> cuts)
    : cuts = Set.unmodifiable(cuts.map((cut) => gridSeam(cut.a, cut.b)));

  final Set<GridSeam> cuts;

  @override
  HomeGridLayout? apply(HomeGridLayout layout) {
    final occupied = layout.occupancy;
    for (final cut in cuts) {
      final tile = occupied[cut.a];
      if (tile == null || tile != occupied[cut.b] || !gridNeighbours(cut.a, cut.b)) {
        return null;
      }
    }
    return homeGridLayoutWithCuts(layout, cuts);
  }
}

enum HomeGridChangeStatus { conflict, invalid, unchanged, saved }

typedef HomeGridChange = ({
  HomeGridChangeStatus status,
  HomeGridLayout? layout,
  HomeGridLayout? previous,
});
