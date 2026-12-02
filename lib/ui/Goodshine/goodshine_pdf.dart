import 'package:get/get.dart';

import '../../api/repository/api_repository.dart';
import '../Report/PdfPreviewScreen.dart';

/// Downloads the Goodshine PDF and shows it with the share button.
Future<void> openGutscheinPdf(String storeId, int saleId, String? code) async {
  final bytes = await CallService().getGiftCardPdf(storeId, saleId);
  Get.to(() => PdfPreviewScreen(
        pdfBytes: bytes,
        title: 'Gutschein',
        fileName: 'Gutschein-${code ?? saleId}.pdf',
      ));
}
