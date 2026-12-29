import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/movie/movie.dart';
import '../../pages/details/details_page.dart';
import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../utils/navigation/route_transitions.dart';
import '../common/interactive_card_shell.dart';
import '../common/poster_skeleton.dart';
import '../common/section_header.dart';

/// Where each tile of the mural goes, in cells: a large poster takes two by
/// two, the rest one.
///
/// Every third row starts with a large one, on alternating sides, so the wall
/// has a rhythm. [columns] is at least three. Pure, for the test.
List<({int column, int row, int span})> muralCells(int columns, int rows) {
  final taken = <(int, int)>{};
  final cells = <({int column, int row, int span})>[];
  void place(int column, int row, int span) {
    for (var c = column; c < column + span; c++) {
      for (var r = row; r < row + span; r++) {
        taken.add((c, r));
      }
    }
    cells.add((column: column, row: row, span: span));
  }

  for (var row = 0; row < rows; row++) {
    if (row % 3 == 0 && row + 1 < rows) {
      final isRight = (row ~/ 3).isOdd;
      place(isRight ? columns - 2 : 0, row, 2);
      // A wide window has room for a second one without crowding the first.
      if (columns >= 7) place(isRight ? 1 : columns - 3, row, 2);
    }
    for (var column = 0; column < columns; column++) {
      if (!taken.contains((column, row))) place(column, row, 1);
    }
  }
  return cells;
}

/// The home page's wall of posters, picked for this viewer.
class TasteMural extends StatelessWidget {
  final List<Movie> movies;

  const TasteMural({super.key, required this.movies});

  static ({int columns, int rows}) _shapeFor(double width) => switch (width) {
        < 600 => (columns: 3, rows: 5),
        < 1100 => (columns: 5, rows: 3),
        _ => (columns: 8, rows: 3),
      };

  @override
  Widget build(BuildContext context) {
    final inset = AppSpacing.pageInset(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - inset * 2;
        final shape = _shapeFor(constraints.maxWidth);
        // Fewer titles than cells would leave holes: drop whole rows instead.
        var rows = shape.rows;
        while (rows > 0 && muralCells(shape.columns, rows).length > movies.length) {
          rows--;
        }
        if (rows == 0) return const SizedBox.shrink();

        final gap = context.rem(AppRem.sm);
        final cell = (width - gap * (shape.columns - 1)) / shape.columns;
        final cellHeight = cell * 1.5; // ratio: a film poster
        double extent(double unit, int span) => unit * span + gap * (span - 1);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: context.l10n.tasteForYou,
              subtitle: context.l10n.tasteForYouSub,
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                inset,
                0,
                inset,
                context.rem(AppRem.lg),
              ),
              child: SizedBox(
                height: extent(cellHeight, rows),
                child: Stack(
                  children: [
                    for (final (i, place)
                        in muralCells(shape.columns, rows).indexed)
                      PositionedDirectional(
                        start: place.column * (cell + gap),
                        top: place.row * (cellHeight + gap),
                        width: extent(cell, place.span),
                        height: extent(cellHeight, place.span),
                        child: _MuralTile(movie: movies[i]),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MuralTile extends StatelessWidget {
  final Movie movie;

  const _MuralTile({required this.movie});

  @override
  Widget build(BuildContext context) {
    void open() => pushPage(context, DetailsPage(movie: movie));
    return Semantics(
      label: movie.name,
      button: true,
      excludeSemantics: true,
      onTap: open,
      child: InteractiveCardShell(
        onTap: open,
        builder: (context, hovered, _) => ClipRRect(
          borderRadius: BorderRadius.circular(context.rem(AppRem.radiusMd)),
          child: (movie.poster ?? '').isEmpty
              ? const MissingPoster()
              : CachedNetworkImage(
                  imageUrl: movie.poster!,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => const PosterSkeleton(),
                  errorWidget: (_, __, ___) => const MissingPoster(),
                ),
        ),
      ),
    );
  }
}
