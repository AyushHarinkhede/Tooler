import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:qr/qr.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/qr_scan_screen.dart';
import 'package:tooler/services/qr_api_service.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/widgets_3d/qr_code_renderer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/qr'),
      (call) async {
        switch (call.method) {
          case 'startScanner':
            return {'ok': false, 'error': 'Test sandbox camera standby'};
          case 'stopScanner':
          case 'setScannerPaused':
          case 'resetDedupeCooldown':
            return true;
          case 'saveQrToAppStorage':
            return {'ok': true, 'path': '/tmp/test_qr.png', 'fileName': 'test_qr.png'};
          case 'saveQrToGallery':
            return {'ok': true, 'location': 'Pictures/Tooler QR/test_qr.png'};
          case 'shareQrPng':
            return {'ok': true};
          default:
            return null;
        }
      },
    );
  });

  tearDown(() {
    QrApiService().httpGetOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/qr'),
      null,
    );
  });

  test('QrPayloadParser & QrPayloadBuilder handle URLs, UPI, Wi-Fi, Contact, Event, Geo, and Product Barcodes', () {
    final link = QrPayloadParser.parse('example.org/launch');
    expect(link.type, QrContentType.link);
    expect(link.actionUrl, 'https://example.org/launch');
    expect(link.canOpenInBrowser, isTrue);

    final upiUri = QrPayloadBuilder.buildUpi(
      upiId: 'ayush@okaxis',
      payeeName: 'Ayush Store',
      amount: '250',
      note: 'Order 7',
    );
    final parsedUpi = QrPayloadParser.parse(upiUri);
    expect(parsedUpi.type, QrContentType.upi);
    expect(parsedUpi.fields['UPI ID'], 'ayush@okaxis');
    expect(parsedUpi.fields['Amount'], '₹250');

    final wifiStr = QrPayloadBuilder.buildWifi(
      ssid: 'Studio5G',
      security: 'WPA',
      password: 'pass;123',
      hidden: true,
    );
    final parsedWifi = QrPayloadParser.parse(wifiStr);
    expect(parsedWifi.type, QrContentType.wifi);
    expect(parsedWifi.title, 'Studio5G');
    expect(parsedWifi.fields['Password'], 'pass;123');
    expect(parsedWifi.fields['Hidden'], 'true');

    final vcard = QrPayloadBuilder.buildContact(
      name: 'Ayush',
      phone: '+919999999999',
      email: 'a@tooler.app',
      org: 'Tooler',
    );
    final parsedContact = QrPayloadParser.parse(vcard);
    expect(parsedContact.type, QrContentType.contact);
    expect(parsedContact.title, 'Ayush');
    expect(parsedContact.fields['Phone'], '+919999999999');

    final event = QrPayloadBuilder.buildEvent(
      title: 'Tech Meetup',
      location: 'Bengaluru',
    );
    final parsedEvent = QrPayloadParser.parse(event);
    expect(parsedEvent.type, QrContentType.event);
    expect(parsedEvent.title, 'Tech Meetup');

    final prod = QrPayloadParser.parse('8901058000124', format: 'EAN_13');
    expect(prod.type, QrContentType.product);
    expect(prod.canOpenInBrowser, isTrue);
  });

  test('QrApiService resolves URL redirects/titles and OpenFoodFacts barcode data via internet API', () async {
    final service = QrApiService();
    service.httpGetOverride = (uri) async {
      if (uri.host == 'short.test') {
        return (
          statusCode: 200,
          finalUrl: 'https://tooler.example.dev/guide',
          body: '<html><head><title>Tooler Official Guide</title></head></html>',
        );
      }
      if (uri.host == 'world.openfoodfacts.org') {
        return (
          statusCode: 200,
          finalUrl: uri.toString(),
          body: '{"status":1,"product":{"product_name":"Filter Coffee","brands":"Tooler Roasts"}}',
        );
      }
      return (statusCode: 404, finalUrl: uri.toString(), body: '');
    };

    const cfg = QrApiConfig();
    final urlParsed = QrPayloadParser.parse('https://short.test/abc');
    final urlEnriched = await service.enrichScannedPayload(urlParsed, cfg);
    expect(urlEnriched.onlineChecked, isTrue);
    expect(urlEnriched.reachable, isTrue);
    expect(urlEnriched.isHttps, isTrue);
    expect(urlEnriched.redirected, isTrue);
    expect(urlEnriched.resolvedUrl, 'https://tooler.example.dev/guide');
    expect(urlEnriched.pageTitle, 'Tooler Official Guide');

    final prodParsed = QrPayloadParser.parse('8901058000124', format: 'EAN_13');
    final prodEnriched = await service.enrichScannedPayload(prodParsed, cfg);
    expect(prodEnriched.productName, 'Filter Coffee');
    expect(prodEnriched.productBrand, 'Tooler Roasts');
  });

  test('Styled QR renderer builds ECC-High matrices for logos and exports high-res PNG bytes', () async {
    const plainStyle = QrStyleConfig(
      centerLogo: QrCenterLogoPreset.none,
      exportResolution: 512,
    );
    final plainMatrix = buildQrMatrix('https://tooler.dev', plainStyle);
    expect(plainMatrix, isNotNull);
    expect(plainMatrix!.errorCorrectLevel, QrErrorCorrectLevel.medium);

    const styledWithLogo = QrStyleConfig(
      foregroundColor: Color(0xFF1E3A8A),
      backgroundColor: Color(0xFFEFF6FF),
      moduleShape: QrModuleShape.dots,
      centerLogo: QrCenterLogoPreset.upi,
      exportResolution: 512,
    );
    final logoMatrix = buildQrMatrix('upi://pay?pa=tooler@upi', styledWithLogo);
    expect(logoMatrix, isNotNull);
    expect(logoMatrix!.errorCorrectLevel, QrErrorCorrectLevel.high);

    final pngBytes = await renderStyledQrPngBytes(
      data: 'https://tooler.dev',
      style: styledWithLogo,
    );
    expect(pngBytes, isNotNull);
    expect(pngBytes!.take(4).toList(), [0x89, 0x50, 0x4E, 0x47]);

    final codec = await ui.instantiateImageCodec(pngBytes);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 512);
    expect(frame.image.height, 512);
    frame.image.dispose();
  });

  testWidgets('QrScanScreen renders animated scanner, switches to QR Generate, and unlocks FREE Style Studio', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 880));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    QrApiService().httpGetOverride = (uri) async => (
          statusCode: 200,
          finalUrl: uri.toString(),
          body: '<title>Verified Site</title>',
        );

    await tester.pumpWidget(
      MaterialApp(
        home: QrScanScreen(theme: darkTheme),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    // Scan tab UI + bottom switcher
    expect(find.text('QR Scan'), findsWidgets);
    expect(find.text('QR Generate'), findsOneWidget);
    expect(find.text('Auto-Push: ON'), findsOneWidget);
    expect(find.text('Gallery QR'), findsOneWidget);
    expect(find.text('Manual Link'), findsOneWidget);

    // Switch bottom dock to QR Generate
    await tester.tap(find.text('QR Generate'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('QR Generator'), findsOneWidget);
    for (final chip in ['Link', 'Text', 'Wi-Fi', 'Contact', 'UPI payment', 'Event']) {
      expect(find.text(chip), findsOneWidget);
    }
    expect(find.text('Type a web address to make its QR code.'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Save to gallery'), findsOneWidget);
    expect(find.text('Copy text'), findsOneWidget);

    // Pro feature unlocked FREE in Tooler
    expect(find.text('Style'), findsOneWidget);
    expect(find.text('FREE'), findsOneWidget);
    expect(find.text('PRO'), findsNothing);

    // Type a web address -> renders live StyledQrPreviewWidget
    await tester.enterText(find.byType(TextField).first, 'openai.com');
    await tester.pump();
    expect(find.byType(StyledQrPreviewWidget), findsOneWidget);

    // Open FREE Style Studio bottom sheet
    await tester.ensureVisible(find.text('Style'));
    await tester.tap(find.text('Style'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    expect(find.text('QR Style Studio'), findsOneWidget);
    expect(find.text('Code Colour'), findsOneWidget);
    expect(find.text('Background Colour'), findsOneWidget);
    expect(find.text('Logo in the Middle'), findsOneWidget);
    expect(find.text('Gallery Logo'), findsOneWidget);
    expect(find.text('4096 px (4K)'), findsOneWidget);

    // Select a center logo and 2048px resolution inside the FREE studio
    await tester.ensureVisible(find.text('UPI'));
    await tester.tap(find.text('UPI'));
    await tester.pump();
    await tester.ensureVisible(find.text('2048 px (2K)'));
    await tester.tap(find.text('2048 px (2K)'));
    await tester.pump();

    await tester.tap(find.byTooltip('Done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.ensureVisible(find.text('2048 px PNG · ECC High + Logo'));
    expect(find.text('2048 px PNG · ECC High + Logo'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
