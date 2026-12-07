import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../core/utils/dashboard_button.dart';
import 'package:printing/printing.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/theme/app_theme.dart';
import 'loop_tag_pdf.dart';
import 'stock_repository.dart';

/// Shows the 100 x 15 mm loop tag as it will be printed, and lets the user
/// export / print the PDF again (reprint). The outline and fold line are
/// drawn only on screen; the PDF itself never contains them.
class TagPreviewScreen extends StatefulWidget {
  const TagPreviewScreen({super.key, required this.items});

  final List<Map<String, dynamic>> items;

  @override
  State<TagPreviewScreen> createState() => _TagPreviewScreenState();
}

class _TagPreviewScreenState extends State<TagPreviewScreen> {
  bool _guides = true;
  Uint8List? _pdf;
  List<Uint8List> _pages = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _render();
  }

  Future<void> _render() async {
    try {
      final pdf = await LoopTagPdf.build(widget.items);
      final pages = <Uint8List>[];
      // 600 dpi keeps the barcode bars sharp when zoomed in.
      await for (final page in Printing.raster(pdf, dpi: 600)) {
        pages.add(await page.toPng());
      }
      if (!mounted) return;
      setState(() {
        _pdf = pdf;
        _pages = pages;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not create the tag preview.');
    }
  }

  void _log(String action) {
    for (final item in widget.items) {
      StockRepository.logTagAction(item, action);
    }
  }

  Future<void> _export() async {
    final pdf = _pdf;
    if (pdf == null) return;
    await Printing.sharePdf(
        bytes: pdf, filename: '${widget.items.first['item_code']}_tag.pdf');
    _log('EXPORT');
  }

  Future<void> _print() async {
    final pdf = _pdf;
    if (pdf == null) return;
    final ok = await Printing.layoutPdf(
      onLayout: (_) async => pdf,
      format: LoopTagPdf.pageFormat,
      name: '${widget.items.first['item_code']}_tag',
    );
    if (ok) _log('PRINT');
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.items.length == 1
        ? '${widget.items.first['item_code']}'
        : '${widget.items.length} tags';
    return RoleGuard(
      permission: AppPermission.tagPrint,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Loop Tag - $title'),
          actions: const [DashboardButton()],
        ),
        body: Column(
          children: [
            SwitchListTile(
              dense: true,
              activeThumbColor: AppTheme.primary,
              title: const Text('Show outline & fold line'),
              subtitle: const Text('Preview only - not printed in the PDF.'),
              value: _guides,
              onChanged: (v) => setState(() => _guides = v),
            ),
            Expanded(child: _previewArea()),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pdf == null ? null : _export,
                      icon: const Icon(Icons.download),
                      label: const Text('Export PDF'),
                    ),
                    FilledButton.icon(
                      onPressed: _pdf == null ? null : _print,
                      icon: const Icon(Icons.print),
                      label: const Text('Print / Reprint'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _previewArea() {
    if (_error != null) return Center(child: Text(_error!));
    if (_pages.isEmpty) return const Center(child: CircularProgressIndicator());
    return Container(
      color: const Color(0xFFEFE6D8),
      child: LayoutBuilder(builder: (context, box) {
        // Fit the tag to the available width (with margin) and centre it.
        // Pinch / scroll to zoom in for a closer look at the barcode.
        final width = (box.maxWidth - 32).clamp(200.0, 1100.0).toDouble();
        final height = width * 15 / 100;
        return InteractiveViewer(
          minScale: 1,
          maxScale: 8,
          child: SizedBox(
            width: box.maxWidth,
            height: box.maxHeight,
            child: ListView(
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final png in _pages)
                  Container(
                    height: box.maxHeight / (_pages.length > 1 ? 2 : 1),
                    alignment: Alignment.center,
                    child: SizedBox(
                      width: width,
                      height: height,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Container(
                            decoration: const BoxDecoration(
                              boxShadow: [
                                BoxShadow(color: Colors.black26, blurRadius: 6),
                              ],
                            ),
                            child: Image.memory(png,
                                fit: BoxFit.fill, filterQuality: FilterQuality.high),
                          ),
                          if (_guides)
                            const CustomPaint(painter: _GuidePainter()),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// On-screen guides only: tag outline (65 x 15 body + 35 x 3 tail) and the
/// fold line at 32.5 mm. Positions are proportional to the 100 x 15 mm page.
class _GuidePainter extends CustomPainter {
  const _GuidePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 100; // pixels per mm
    final paint = Paint()
      ..color = Colors.red.shade400
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, 65 * unit, size.height),
      Radius.circular(1.2 * unit),
    );
    canvas.drawRRect(body, paint);

    final tail = RRect.fromRectAndRadius(
      Rect.fromLTWH(65 * unit, (size.height - 3 * unit) / 2, 35 * unit, 3 * unit),
      Radius.circular(1.5 * unit),
    );
    canvas.drawRRect(tail, paint);

    // Dashed fold line at 32.5 mm.
    final x = 32.5 * unit;
    var y = 0.0;
    while (y < size.height) {
      canvas.drawLine(Offset(x, y), Offset(x, (y + 3).clamp(0.0, size.height).toDouble()), paint);
      y += 6;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
