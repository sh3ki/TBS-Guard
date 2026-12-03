import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/api_service.dart';

class ScanArrivalQrScreen extends StatefulWidget {
  const ScanArrivalQrScreen({super.key});

  @override
  State<ScanArrivalQrScreen> createState() => _ScanArrivalQrScreenState();
}

class _ScanArrivalQrScreenState extends State<ScanArrivalQrScreen> {
  final MobileScannerController _controller = MobileScannerController();
  bool _processing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _friendlyErrorMessage(dynamic data) {
    final message = ApiService.extractMessage(data).trim();
    final lower = message.toLowerCase();
    if (lower.contains('already been used') || lower.contains('already used')) {
      return 'This QR code has already been used. Please ask the truck to show its current QR code.';
    }
    if (lower.contains('invalid arrival qr') || lower.contains('invalid qr')) {
      return 'This QR code is not valid for the yard. Please scan the QR code shown on the Queue screen.';
    }
    if (lower.contains('no calling queue entries') || lower.contains('no calling')) {
      return 'This plate has no Calling records. It may already be Arrived, or this QR code may belong to a later queue entry.';
    }
    if (lower.contains('guard session is invalid') || lower.contains('unauthorized') || lower.contains('unauthenticated')) {
      return 'Your Guard session has expired. Please log in again and scan the QR code again.';
    }
    return 'We could not process this QR code. Please try scanning it again.';
  }

  Future<void> _handleDetection(BarcodeCapture capture) async {
    if (_processing) return;
    final value = capture.barcodes
        .map((barcode) => barcode.rawValue?.trim() ?? '')
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    if (value.isEmpty) return;

    setState(() => _processing = true);
    await _controller.stop();
    try {
      final response = await ApiService.post(
        '/guard/queue/scan-arrival-qr',
        token: context.read<AuthProvider>().user?.token,
        body: {'token': value},
      );
      if (!mounted) return;
      final success = response.isSuccessCode && response.data['success'] == true;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: success ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
          icon: Icon(success ? Icons.check_circle : Icons.error, color: Colors.white, size: 54),
          title: Text(
            success ? 'Arrival Confirmed' : 'QR Scan Failed',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          content: Text(
            success
                ? 'Plate ${response.data['plate_no'] ?? '-'} confirmed. ${response.data['arrived_count'] ?? 0} Calling/Floating record(s) marked Arrived.'
                : _friendlyErrorMessage(response.data),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('CLOSE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).pop(success);
    } catch (_) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFFDC2626),
          icon: const Icon(Icons.error, color: Colors.white, size: 54),
          title: const Text('QR Scan Failed', style: TextStyle(color: Colors.white)),
          content: const Text(
            'We could not connect to the yard system. Please check your connection and scan the QR code again.',
            style: TextStyle(color: Colors.white),
            textAlign: TextAlign.center,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('CLOSE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
      if (mounted) {
        setState(() => _processing = false);
        await _controller.start();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text('SCAN QR', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(onPressed: () => _controller.toggleTorch(), icon: const Icon(Icons.flash_on, color: Colors.white)),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(controller: _controller, onDetect: _handleDetection),
          IgnorePointer(
            child: CustomPaint(painter: _QrScannerOverlayPainter()),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 34,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(color: Colors.black.withOpacity(.68), borderRadius: BorderRadius.circular(14)),
              child: const Text(
                'Scan the arrival QR code shown on the Queue screen. All matching Calling records will be marked Arrived.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          if (_processing)
            const ColoredBox(
              color: Color(0x66000000),
              child: Center(child: CircularProgressIndicator(color: Colors.white)),
            ),
        ],
      ),
    );
  }
}

class _QrScannerOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final scanSize = size.width * .72;
    final rect = Rect.fromCenter(center: size.center(Offset.zero), width: scanSize, height: scanSize);
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    const corner = 34.0;
    for (final points in [
      [rect.topLeft, rect.topLeft + const Offset(corner, 0), rect.topLeft + const Offset(0, corner)],
      [rect.topRight, rect.topRight + const Offset(-corner, 0), rect.topRight + const Offset(0, corner)],
      [rect.bottomLeft, rect.bottomLeft + const Offset(corner, 0), rect.bottomLeft + const Offset(0, -corner)],
      [rect.bottomRight, rect.bottomRight + const Offset(-corner, 0), rect.bottomRight + const Offset(0, -corner)],
    ]) {
      canvas.drawLine(points[0], points[1], paint);
      canvas.drawLine(points[0], points[2], paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
