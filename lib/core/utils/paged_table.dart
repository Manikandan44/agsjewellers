import 'package:flutter/material.dart';

/// One column of a [PagedTable]. [flex] is its share of the width.
class PagedColumn {
  const PagedColumn(this.title, {this.flex = 1});
  final String title;
  final int flex;
}

/// Full-width table with a "Rows per page" pager. Put it inside a ListView:
/// the page's vertical scroll bar scrolls it, and it scrolls sideways only
/// when the screen is narrower than [minWidth].
class PagedTable extends StatefulWidget {
  const PagedTable({
    super.key,
    required this.columns,
    required this.rows,
    this.minWidth = 900,
  });

  final List<PagedColumn> columns;
  final List<List<Widget>> rows;
  final double minWidth;

  @override
  State<PagedTable> createState() => _PagedTableState();
}

class _PagedTableState extends State<PagedTable> {
  int _page = 0;
  int _pageSize = 10;

  Widget _cell(Widget child) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Align(alignment: Alignment.centerLeft, child: child),
      );

  @override
  Widget build(BuildContext context) {
    final all = widget.rows;
    final pages = (all.length / _pageSize).ceil().clamp(1, 100000);
    if (_page >= pages) _page = pages - 1;
    final start = _page * _pageSize;
    final end = (start + _pageSize).clamp(0, all.length);
    final shown = all.sublist(start, end);
    final cs = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        LayoutBuilder(builder: (context, box) {
          final width =
              box.maxWidth < widget.minWidth ? widget.minWidth : box.maxWidth;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              child: Table(
                columnWidths: {
                  for (var i = 0; i < widget.columns.length; i++)
                    i: FlexColumnWidth(widget.columns[i].flex.toDouble()),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                border: TableBorder(
                    horizontalInside: BorderSide(
                        color: Colors.brown.withValues(alpha: 0.25))),
                children: [
                  TableRow(
                    decoration: BoxDecoration(
                        color: Colors.brown.withValues(alpha: 0.08)),
                    children: [
                      for (final c in widget.columns)
                        _cell(Text(c.title,
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: cs.primary))),
                    ],
                  ),
                  for (final r in shown)
                    TableRow(children: [for (final w in r) _cell(w)]),
                ],
              ),
            ),
          );
        }),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              const Text('Rows per page:'),
              DropdownButton<int>(
                value: _pageSize,
                underline: const SizedBox.shrink(),
                items: const [5, 10, 20, 50]
                    .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                    .toList(),
                onChanged: (v) => setState(() {
                  _pageSize = v ?? 10;
                  _page = 0;
                }),
              ),
              Text(all.isEmpty ? '0' : '${start + 1}-$end of ${all.length}'),
              IconButton(
                tooltip: 'Previous',
                onPressed: _page > 0 ? () => setState(() => _page--) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Next',
                onPressed:
                    _page < pages - 1 ? () => setState(() => _page++) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ]),
    );
  }
}
