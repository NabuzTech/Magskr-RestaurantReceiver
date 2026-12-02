import 'package:flutter/material.dart';
import 'package:get/get.dart' hide FormData, MultipartFile;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api/repository/api_repository.dart';
import '../../constants/constant.dart';
import '../Offers/offers_widgets.dart';
import 'goodshine_detail.dart';

/// Scans the QR code of a Good Shine (it contains just the code) and pops it as a String.
class GoodshineScan extends StatefulWidget {
  const GoodshineScan({super.key});

  @override
  State<GoodshineScan> createState() => _GoodshineScanState();
}

class _GoodshineScanState extends State<GoodshineScan> {
  bool _done = false;
  // QR only (faster, fewer misses); autoZoom helps with a small or far code.
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    autoZoom: true,
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    final code = capture.barcodes
        .map((b) => (b.rawValue ?? b.displayValue)?.trim())
        .whereType<String>()
        .firstWhere(
        (c) => c.isNotEmpty,
        orElse: () => '');
    if (code.isEmpty) return;
    _done = true; // one result only, the camera keeps firing
    Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('scan_qr'.tr)),
        body: Stack(children: [
          Positioned.fill(child: _scanner()),
          Positioned(
            left: 16,
            right: 16,
            bottom: 32,
            child: Text('scan_hint'.tr,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, shadows: [Shadow(blurRadius: 6)])),
          ),
        ]),
      );

  Widget _scanner() => MobileScanner(
          controller: _controller,
          onDetect: _onDetect,
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('camera_not_available'.tr, textAlign: TextAlign.center),
            ),
          ),
        );
}

/// Scan a Good Shine QR from any screen: find the card and open its detail.
Future<void> scanGoodshine(BuildContext context) async {
  final code = await Navigator.push<String>(
      context, MaterialPageRoute(builder: (_) => const GoodshineScan()));
  if (code == null || !context.mounted) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    final storeId = prefs.getString(valueShared_STORE_KEY) ?? '';
    if (storeId.isEmpty) throw 'order_not_found'.tr;
    final card = await CallService().lookupGiftCard(storeId, code);
    if (!context.mounted) return;
    await showOfferSheet(context,
        GoodshineDetail(storeId: storeId, cardId: card.id, readOnly: prefs.getInt(valueShared_ROLE_ID) == 5));
  } catch (e) {
    offerError(e);
  }
}
