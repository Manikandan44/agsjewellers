import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter_esc_pos_utils/flutter_esc_pos_utils.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:permission_handler/permission_handler.dart';
import 'package:printing/printing.dart';
import 'package:thermal_printer/thermal_printer.dart';

/// Builds the slip PDF for the given page width in mm.
typedef SlipPdfBuilder = Future<Uint8List> Function(double widthMm);

/// Opens a sheet to pick a Bluetooth / USB / WiFi thermal printer and prints
/// the slip on it.
Future<void> printSlipDirect(
  BuildContext context,
  SlipPdfBuilder buildPdf,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ThermalPrinterSheet(buildPdf: buildPdf),
  );
}

class _ThermalPrinterSheet extends StatefulWidget {
  final SlipPdfBuilder buildPdf;

  const _ThermalPrinterSheet({required this.buildPdf});

  @override
  State<_ThermalPrinterSheet> createState() => _ThermalPrinterSheetState();
}

class _ThermalPrinterSheetState extends State<_ThermalPrinterSheet> {
  PrinterType _type = PrinterType.bluetooth;

  // Printable width of the print head: 72 mm for a 3 inch (80 mm) roll,
  // 48 mm for a 2 inch (58 mm) roll.
  double _paperMm = 72;

  final List<PrinterDevice> _devices = [];
  final _ip = TextEditingController();
  StreamSubscription<PrinterDevice>? _scanSub;
  Timer? _scanTimer;
  bool _scanning = false;
  bool _printing = false;
  String? _message;

  @override
  void dispose() {
    _scanSub?.cancel();
    _scanTimer?.cancel();
    _ip.dispose();
    super.dispose();
  }

  Future<void> _askPermissions() async {
    if (!Platform.isAndroid) return;
    // Android 12+ needs the Bluetooth permissions, older versions need
    // location for scanning. A denied permission shows up as a scan error.
    await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
      Permission.locationWhenInUse,
    ].request();
  }

  Future<void> _scan() async {
    await _scanSub?.cancel();
    _scanTimer?.cancel();
    setState(() {
      _devices.clear();
      _message = null;
      _scanning = true;
    });

    try {
      if (_type == PrinterType.bluetooth) await _askPermissions();

      _scanSub = PrinterManager.instance.discovery(type: _type).listen(
        (device) {
          if (!mounted) return;
          final exists = _devices.any(
            (d) =>
                d.name == device.name &&
                d.address == device.address &&
                d.vendorId == device.vendorId &&
                d.productId == device.productId,
          );
          if (!exists) setState(() => _devices.add(device));
        },
        onError: (Object e) {
          if (mounted) setState(() => _message = 'Scan failed: $e');
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _scanning = false;
          _message = 'Scan failed: $e';
        });
      }
      return;
    }

    _scanTimer = Timer(const Duration(seconds: 8), () async {
      await _scanSub?.cancel();
      if (mounted) {
        setState(() {
          _scanning = false;
          if (_devices.isEmpty) {
            _message = _type == PrinterType.bluetooth
                ? 'No printer found. Pair the printer in the phone Bluetooth '
                    'settings first, then scan again.'
                : 'No USB printer found. Connect the cable (OTG) and scan again.';
          }
        });
      }
    });
  }

  /// Draws the slip, then turns it into ESC/POS bytes. Printing it as a
  /// picture keeps Tamil names and the exact slip layout.
  Future<List<int>> _slipBytes() async {
    final pdf = await widget.buildPdf(_paperMm);

    Uint8List? png;
    // 203 dpi is the print head resolution of common thermal printers:
    // 72 mm = 576 dots, 48 mm = 384 dots.
    await for (final page in Printing.raster(pdf, dpi: 203)) {
      png = await page.toPng();
      break;
    }
    if (png == null) throw 'The slip could not be drawn.';

    final image = img.decodeImage(png);
    if (image == null) throw 'The slip picture could not be read.';

    final profile = await CapabilityProfile.load();
    final generator = Generator(
      _paperMm > 60 ? PaperSize.mm80 : PaperSize.mm58,
      profile,
    );

    return [
      ...generator.reset(),
      ...generator.imageRaster(image, align: PosAlign.center),
      ...generator.feed(3),
      ...generator.cut(),
    ];
  }

  Future<void> _connect(PrinterDevice? device) async {
    if (_type == PrinterType.usb) {
      await PrinterManager.instance.connect(
        type: _type,
        model: UsbPrinterInput(
          name: device!.name,
          productId: device.productId,
          vendorId: device.vendorId,
        ),
      );
    } else if (_type == PrinterType.bluetooth) {
      await PrinterManager.instance.connect(
        type: _type,
        model: BluetoothPrinterInput(
          name: device!.name,
          address: device.address!,
          isBle: false,
          autoConnect: false,
        ),
      );
    } else {
      await PrinterManager.instance.connect(
        type: _type,
        model: TcpPrinterInput(ipAddress: _ip.text.trim()),
      );
    }
  }

  Future<void> _print(PrinterDevice? device) async {
    if (_type == PrinterType.network && _ip.text.trim().isEmpty) {
      setState(() => _message = 'Enter the printer IP address.');
      return;
    }

    await _scanSub?.cancel();
    _scanTimer?.cancel();
    setState(() {
      _scanning = false;
      _printing = true;
      _message = null;
    });

    try {
      final bytes = await _slipBytes();
      await _connect(device);
      await PrinterManager.instance.send(type: _type, bytes: bytes);
      // Let the printer finish receiving before the link is closed.
      await Future<void>.delayed(const Duration(seconds: 2));
      await PrinterManager.instance.disconnect(type: _type);
      if (mounted) setState(() => _message = 'Slip sent to the printer.');
    } catch (e) {
      debugPrint('THERMAL PRINT ERROR: $e');
      if (mounted) setState(() => _message = 'Print failed: $e');
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNetwork = _type == PrinterType.network;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Thermal Printer',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          SegmentedButton<PrinterType>(
            segments: const [
              ButtonSegment(
                value: PrinterType.bluetooth,
                icon: Icon(Icons.bluetooth),
                label: Text('Bluetooth'),
              ),
              ButtonSegment(
                value: PrinterType.usb,
                icon: Icon(Icons.usb),
                label: Text('USB'),
              ),
              ButtonSegment(
                value: PrinterType.network,
                icon: Icon(Icons.wifi),
                label: Text('WiFi'),
              ),
            ],
            selected: {_type},
            onSelectionChanged: _printing
                ? null
                : (value) {
                    _scanSub?.cancel();
                    _scanTimer?.cancel();
                    setState(() {
                      _type = value.first;
                      _devices.clear();
                      _scanning = false;
                      _message = null;
                    });
                  },
          ),
          const SizedBox(height: 10),
          SegmentedButton<double>(
            segments: const [
              ButtonSegment(value: 72, label: Text('3 inch (80 mm)')),
              ButtonSegment(value: 48, label: Text('2 inch (58 mm)')),
            ],
            selected: {_paperMm},
            onSelectionChanged: _printing
                ? null
                : (value) => setState(() => _paperMm = value.first),
          ),
          const SizedBox(height: 12),
          if (isNetwork) ...[
            TextField(
              controller: _ip,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Printer IP address (example 192.168.1.50)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _printing ? null : () => _print(null),
              icon: const Icon(Icons.print),
              label: const Text('Print'),
            ),
          ] else ...[
            OutlinedButton.icon(
              onPressed: (_scanning || _printing) ? null : _scan,
              icon: _scanning
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search),
              label: Text(_scanning ? 'Searching...' : 'Search printers'),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final device in _devices)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        _type == PrinterType.usb ? Icons.usb : Icons.print,
                      ),
                      title: Text(
                        device.name.isEmpty ? 'Unnamed printer' : device.name,
                      ),
                      subtitle: Text(device.address ?? ''),
                      trailing: const Text('Print'),
                      enabled: !_printing,
                      onTap: () => _print(device),
                    ),
                ],
              ),
            ),
          ],
          if (_printing)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: LinearProgressIndicator(),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_message!, textAlign: TextAlign.center),
            ),
        ],
      ),
    );
  }
}
