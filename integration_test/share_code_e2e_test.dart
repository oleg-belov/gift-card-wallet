import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lidl_gift_card/models/gift_card.dart';
import 'package:lidl_gift_card/services/share_code.dart';
import 'package:lidl_gift_card/widgets/barcode_view.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';

/// On-device round trip of a share code (run on an emulator or phone):
///
/// ```
/// flutter test integration_test/share_code_e2e_test.dart -d <device>
/// ```
///
/// Draws a full code exactly as the share sheet does, hands the picture to
/// the barcode scanner the Scan tab uses (ML Kit), and checks that the same
/// cards come back out. That is the part the host tests cannot cover: that
/// the real QR encoder and the real scanner agree on a code of the largest
/// size the app produces. No camera and no app data is needed.
Future<void> main() async {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  /// A synced voucher as the wallet stores it.
  GiftCard voucher(int index) {
    final number = '2112246276802${index.toString().padLeft(5, '0')}';
    return GiftCard(
      id: index + 1,
      cardNumber: number,
      pin: '1234',
      nickname: 'Lidl 100',
      balance: 100,
      initialBalance: 100,
      status: GiftCardStatus.aktiv,
      expiryDate: '2031-10-31',
      lastRefreshed: 1762732800000,
      barcodeFormat: 'code128',
      barcodeValue: '010406753421013490$number',
    );
  }

  /// Draws [code] with the share sheet's QR widget and returns a PNG of it
  /// on disk. A pixel ratio of 3 is a sharp phone screen; a smaller one
  /// gives the kind of picture a 640x480 camera frame holds.
  Future<String> drawCode(
    WidgetTester tester,
    String code,
    double pixelRatio,
  ) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.white,
          body: Center(
            child: RepaintBoundary(
              key: key,
              child: BarcodeView(
                data: code,
                barcodeFormat: 'qr',
                showText: false,
                width: 320,
                height: 320,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/share_code_e2e_$pixelRatio.png');
    await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
    return file.path;
  }

  /// Reads the one code in the picture with the scanner of the Scan tab.
  Future<String> scan(String path) async {
    final capture = await MobileScannerController().analyzeImage(path);
    expect(capture, isNotNull, reason: 'the scanner could not read $path');
    final barcodes = capture!.barcodes;
    expect(barcodes, hasLength(1), reason: 'expected one code in $path');
    return barcodes.single.rawValue!;
  }

  testWidgets('a full code survives the real encoder and the real scanner', (
    tester,
  ) async {
    // The largest code the app produces: a full page of six vouchers.
    final page = paginateShareCode(List.generate(6, voucher)).single;
    expect(page, hasLength(6));
    final code = encodeShareCode(page);
    expect(utf8.encode(code).length, lessThanOrEqualTo(kShareCodeMaxBytes));

    for (final pixelRatio in const [3.0, 0.85]) {
      final raw = await scan(await drawCode(tester, code, pixelRatio));
      expect(raw, code, reason: 'pixel ratio $pixelRatio');

      final decoded = decodeShareCode(raw)!;
      expect(decoded, hasLength(6));
      for (var i = 0; i < page.length; i++) {
        expect(decoded[i].cardNumber, page[i].cardNumber);
        expect(decoded[i].pin, page[i].pin);
        expect(decoded[i].balance, page[i].balance);
        expect(decoded[i].barcodeValue, page[i].barcodeValue);
        expect(decoded[i].lastRefreshed, page[i].lastRefreshed);
      }
    }
  });
}
