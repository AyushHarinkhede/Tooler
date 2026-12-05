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
import 'package:tooler/widgets_3d/tooler_hover_sheet.dart';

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

    // Expanded QR scenarios: WhatsApp, Phone, SMS, Email, Location, Social
    final wa = QrPayloadBuilder.buildWhatsApp(
      phone: '+91 98765-43210',
      message: 'Hello Tooler',
    );
    expect(wa, 'https://wa.me/919876543210?text=Hello%20Tooler');
    expect(QrPayloadParser.parse(wa).type, QrContentType.link);

    final tel = QrPayloadBuilder.buildPhone('+91 98765 43210');
    expect(tel, 'tel:+919876543210');
    expect(QrPayloadParser.parse(tel).type, QrContentType.phone);

    final sms = QrPayloadBuilder.buildSms(phone: '+919876543210', message: 'Hi');
    final parsedSms = QrPayloadParser.parse(sms);
    expect(parsedSms.type, QrContentType.sms);
    expect(parsedSms.fields['Phone'], '+919876543210');
    expect(parsedSms.fields['Message'], 'Hi');

    final mail = QrPayloadBuilder.buildEmail(
      email: 'team@tooler.app',
      subject: 'Invoice QR',
      body: 'Attached',
    );
    final parsedMail = QrPayloadParser.parse(mail);
    expect(parsedMail.type, QrContentType.email);
    expect(parsedMail.fields['Email'], 'team@tooler.app');
    expect(parsedMail.fields['Subject'], 'Invoice QR');

    final geoPayload = QrPayloadBuilder.buildLocation(
      latitude: '28.6139',
      longitude: '77.2090',
      label: 'India Gate',
    );
    final parsedGeo = QrPayloadParser.parse(geoPayload);
    expect(parsedGeo.type, QrContentType.geo);
    expect(parsedGeo.fields['Label'], 'India Gate');

    expect(
      QrPayloadBuilder.buildSocial(platform: 'Instagram', handle: '@tooler.app'),
      'https://instagram.com/tooler.app',
    );
    expect(
      QrPayloadBuilder.buildSocial(platform: 'YouTube', handle: 'toolerapp'),
      'https://youtube.com/@toolerapp',
    );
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

    // Scan tab UI + bottom switcher: clutter removed per redesign
    expect(find.text('QR Scan'), findsWidgets);
    expect(find.text('QR Generate'), findsOneWidget);
    expect(find.text('Setup'), findsOneWidget);
    expect(find.text('Auto Scan'), findsOneWidget);
    expect(find.text('API Setup'), findsNothing);
    expect(find.text('Live ON'), findsNothing);
    expect(find.text('Manual OFF'), findsNothing);
    expect(find.text('Auto-Push: ON'), findsNothing);
    expect(find.text('Auto-Push: OFF'), findsNothing);
    expect(find.text('URL + DNS'), findsNothing);
    expect(find.text('Gallery QR'), findsOneWidget);
    expect(find.text('Manual Link'), findsOneWidget);

    // Switch bottom dock to QR Generate
    await tester.tap(find.text('QR Generate'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Standalone 'QR Generator' subtitle, empty captions, and outside theme strip removed
    expect(find.text('QR Generator'), findsNothing);
    expect(find.text('Type a web address to make its QR code.'), findsNothing);
    expect(find.text('Sunset Coral'), findsNothing);

    for (final chip in [
      'Link',
      'WhatsApp',
      'UPI payment',
      'Wi-Fi',
      'Contact',
      'Phone',
      'SMS',
      'Email',
      'Location',
      'Social',
      'Event',
      'Text',
    ]) {
      expect(find.text(chip), findsOneWidget);
    }
    expect(find.text('Import QR Image'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Save to gallery'), findsOneWidget);
    expect(find.text('Copy text'), findsOneWidget);

    // Upgraded Styles button with no FREE badge/caption
    expect(find.text('Styles'), findsOneWidget);
    expect(find.text('FREE'), findsNothing);
    expect(find.text('PRO'), findsNothing);
    expect(
      find.text(
        'Give the code your own colours and a logo in the middle, and save it at high resolution.',
      ),
      findsNothing,
    );
    expect(find.text('Style & Export Free'), findsNothing);

    // Type a web address -> renders live StyledQrPreviewWidget
    await tester.enterText(find.byType(TextField).first, 'openai.com');
    await tester.pump();
    expect(find.byType(StyledQrPreviewWidget), findsOneWidget);

    // Open QR Styles Studio bottom sheet (where themes live exclusively)
    await tester.ensureVisible(find.text('Styles'));
    await tester.tap(find.text('Styles'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('QR Styles Studio'), findsOneWidget);
    expect(find.text('Themes'), findsWidgets);
    expect(find.text('Corner Eye Style'), findsOneWidget);
    expect(find.text('Frame & Banner'), findsOneWidget);
    expect(find.text('Gradient'), findsOneWidget);
    expect(find.text('FREE'), findsNothing);

    // Pick Sunset Coral theme, Diamond pattern, Leaf eye style & Scan Me frame
    await tester.tap(find.text('Sunset Coral').last);
    await tester.pump();
    expect(find.text('Gradient Direction'), findsOneWidget);
    await tester.ensureVisible(find.text('Diamond'));
    await tester.tap(find.text('Diamond'));
    await tester.pump();
    await tester.ensureVisible(find.text('Leaf'));
    await tester.tap(find.text('Leaf'));
    await tester.pump();
    await tester.ensureVisible(find.text('Scan Me'));
    await tester.tap(find.text('Scan Me'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    expect(find.text('QR Styles Studio'), findsOneWidget);
    expect(find.text('Code Colour'), findsOneWidget);
    expect(find.text('Background Colour'), findsOneWidget);
    expect(find.text('Logo in the Middle'), findsOneWidget);
    expect(find.text('Gallery Logo'), findsOneWidget);
    expect(find.text('4096 px (4K)'), findsOneWidget);

    // Select a center logo and 2048px resolution inside QR Styles Studio
    await tester.ensureVisible(find.text('UPI'));
    await tester.tap(find.text('UPI'));
    await tester.pump();
    await tester.ensureVisible(find.text('2048 px (2K)'));
    await tester.tap(find.text('2048 px (2K)'));
    await tester.pump();

    await tester.tap(find.byTooltip('Done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.ensureVisible(find.text('2048 px · Diamond'));
    expect(find.text('2048 px · Diamond'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test('QrPayloadParser handles Crypto, JSON, ISBN, and UPI bank PSP handles', () {
    final upi = QrPayloadParser.parse('upi://pay?pa=store@okaxis&pn=Tooler&am=99');
    expect(upi.type, QrContentType.upi);
    expect(upi.fields['Provider'], 'Google Pay · Axis Bank');

    final crypto = QrPayloadParser.parse('ethereum:0x1234567890abcdef1234567890abcdef12345678?amount=0.5');
    expect(crypto.type, QrContentType.crypto);
    expect(crypto.fields['Network'], 'ETHEREUM');

    final jsonQr = QrPayloadParser.parse('{"name":"Pass #42","seat":"A12"}');
    expect(jsonQr.type, QrContentType.jsonData);
    expect(jsonQr.title, 'Pass #42');
    expect(jsonQr.fields['seat'], 'A12');

    final isbn = QrPayloadParser.parse('9780143127550');
    expect(isbn.type, QrContentType.product);
  });

  test('QrApiService multi-API cascade resolves BeautyFacts, OpenLibrary ISBN, Geo Nominatim, and Google DNS', () async {
    final service = QrApiService();
    service.httpGetOverride = (uri) async {
      if (uri.host == 'world.openfoodfacts.org') {
        return (statusCode: 404, finalUrl: uri.toString(), body: '{"status":0}');
      }
      if (uri.host == 'world.openbeautyfacts.org') {
        return (
          statusCode: 200,
          finalUrl: uri.toString(),
          body: '{"status":1,"product":{"product_name":"Lip Therapy Rosy","brands":"Vaseline","quantity":"20g"}}',
        );
      }
      if (uri.host == 'openlibrary.org') {
        return (
          statusCode: 200,
          finalUrl: uri.toString(),
          body: '{"ISBN:9780143127550":{"title":"Sapiens","authors":[{"name":"Yuval Noah Harari"}],"number_of_pages":464}}',
        );
      }
      if (uri.host == 'nominatim.openstreetmap.org') {
        return (
          statusCode: 200,
          finalUrl: uri.toString(),
          body: '{"display_name":"Connaught Place, New Delhi, India","address":{"city":"New Delhi","state":"Delhi","country":"India"}}',
        );
      }
      if (uri.host == 'dns.google') {
        return (
          statusCode: 200,
          finalUrl: uri.toString(),
          body: '{"Answer":[{"type":1,"data":"93.184.216.34"}]}',
        );
      }
      return (
        statusCode: 200,
        finalUrl: uri.toString(),
        body: '<title>Example Domain</title><meta name="description" content="Info site">',
      );
    };

    const cfg = QrApiConfig();

    final beauty = await service.enrichScannedPayload(
      QrPayloadParser.parse('8901030123456', format: 'EAN_13'),
      cfg,
    );
    expect(beauty.productName, 'Lip Therapy Rosy');
    expect(beauty.productBrand, 'Vaseline');
    expect(beauty.sourceApi, 'OpenBeautyFacts v2 API');

    final book = await service.enrichScannedPayload(
      QrPayloadParser.parse('9780143127550', format: 'EAN_13'),
      cfg,
    );
    expect(book.productName, 'Sapiens');
    expect(book.extraData['Author'], 'Yuval Noah Harari');
    expect(book.sourceApi, 'OpenLibrary Books API');

    final geo = await service.enrichScannedPayload(
      QrPayloadParser.parse('geo:28.6315,77.2167'),
      cfg,
    );
    expect(geo.pageTitle, 'New Delhi, Delhi');
    expect(geo.extraData['Country'], 'India');

    final link = await service.enrichScannedPayload(
      QrPayloadParser.parse('https://example.org'),
      cfg,
    );
    expect(link.dnsIp, '93.184.216.34');
    expect(link.extraData['DNS IP'], '93.184.216.34');
  });

  testWidgets('ToolerHoverSheet + QrScanScreen removes duplicate header/captions, fixes camera orientation, and positions controls in order', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 880));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    bool pausedCalled = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/qr'),
      (call) async {
        switch (call.method) {
          case 'startScanner':
            return {
              'ok': true,
              'textureId': 7,
              'width': 1280,
              'height': 960,
              'sensorOrientation': 90,
              'displayRotation': 0,
              'handlesCropAndRotation': false,
              'facing': 'back',
              'hasFlash': true,
              'torch': false,
              'maxZoom': 4.0,
            };
          case 'setScannerPaused':
            if (call.arguments is Map && call.arguments['paused'] == true) {
              pausedCalled = true;
            }
            return true;
          case 'stopScanner':
          case 'resetDedupeCooldown':
            return true;
          default:
            return null;
        }
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ToolerHoverSheet(
          title: 'QR Scan',
          subtitle: 'Scanner',
          tag: 'Scanner',
          theme: darkTheme,
          child: QrScanScreen(theme: darkTheme),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    // Duplicate inner captions & unwanted clutter removed
    expect(find.text('Internet API + Instant Browser Push'), findsNothing);
    expect(find.text('LIVE SCAN · API READY'), findsNothing);
    expect(find.text('Universal Internet QR Engine'), findsNothing);

    // Only HoverSheet title + Bottom dock tab say 'QR Scan' (no 3rd duplicate)
    expect(find.text('QR Scan'), findsNWidgets(2));

    // Verify camera Texture orientation (ImageReaderSurfaceProducer path: handlesCropAndRotation=false -> 1 quarterTurn)
    final rotBoxFinder = find.ancestor(
      of: find.byType(Texture),
      matching: find.byType(RotatedBox),
    );
    expect(rotBoxFinder, findsOneWidget);
    expect(tester.widget<RotatedBox>(rotBoxFinder).quarterTurns, 1);

    // Controls layout order: Viewfinder -> Flash/Back Cam/Gallery QR/Manual Link -> Zoom Slider -> History / Auto Scan / Setup
    final flashY = tester.getCenter(find.text('Flash')).dy;
    final zoomY = tester.getCenter(find.byType(Slider)).dy;
    final historyY = tester.getCenter(find.text('History')).dy;
    final autoScanY = tester.getCenter(find.text('Auto Scan')).dy;
    final setupY = tester.getCenter(find.text('Setup')).dy;

    expect(find.text('API Setup'), findsNothing);
    expect(find.text('Live ON'), findsNothing);
    expect(find.text('URL + DNS'), findsNothing);
    expect(find.text('Auto-Push: ON'), findsNothing);

    expect(flashY, lessThan(zoomY));
    expect(zoomY, lessThan(historyY));
    expect(zoomY, lessThan(autoScanY));
    expect(zoomY, lessThan(setupY));

    // Toggle Auto Scan OFF -> pauses native scanner & shows manual 'Scan Frame Now' button
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(pausedCalled, isTrue);
    expect(find.text('Scan Frame Now'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('SurfaceTexture path (handlesCropAndRotation=true) avoids double rotation', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 880));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/qr'),
      (call) async {
        if (call.method == 'startScanner') {
          return {
            'ok': true,
            'textureId': 9,
            'width': 1280,
            'height': 960,
            'sensorOrientation': 90,
            'displayRotation': 0,
            'handlesCropAndRotation': true,
            'facing': 'back',
            'hasFlash': true,
            'torch': false,
            'maxZoom': 4.0,
          };
        }
        return true;
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ToolerHoverSheet(
          title: 'QR Scan',
          subtitle: 'Scanner',
          tag: 'Scanner',
          theme: darkTheme,
          child: QrScanScreen(theme: darkTheme),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    final rotBoxFinder = find.ancestor(
      of: find.byType(Texture),
      matching: find.byType(RotatedBox),
    );
    expect(rotBoxFinder, findsOneWidget);
    expect(tester.widget<RotatedBox>(rotBoxFinder).quarterTurns, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test('QrThemePreset presets and extended shapes/eyes/frames render high-res PNG bytes', () async {
    expect(QrThemePreset.presets.length, greaterThanOrEqualTo(16));
    expect(QrModuleShape.values.length, 11);
    expect(QrEyeStyle.values.length, 7);
    expect(QrFrameStyle.values.length, 6);

    final neonStyle = const QrStyleConfig().applyTheme(QrThemePreset.presets.last).copyWith(
      moduleShape: QrModuleShape.clover,
      eyeStyle: QrEyeStyle.shield,
      frameStyle: QrFrameStyle.cornerBrackets,
      gradientDirection: QrGradientDirection.radial,
      centerLogo: QrCenterLogoPreset.whatsapp,
      frameLabel: 'TOOLER QR',
      exportResolution: 512,
    );
    final bytes = await renderStyledQrPngBytes(
      data: 'https://github.com/AyushHarinkhede/Tooler',
      style: neonStyle,
    );
    expect(bytes, isNotNull);
    expect(bytes!.take(4).toList(), [0x89, 0x50, 0x4E, 0x47]);

    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 512);
    expect(frame.image.height, 512);
    frame.image.dispose();
  });

  testWidgets('QR Generate imports QR image via gallery decode and re-renders exact payload with Tooler Styles', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 880));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const importedUpiRaw = 'upi://pay?pa=merchant@okaxis&pn=ToolerStore&am=250&mc=5411&tr=ORD77';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/qr'),
      (call) async {
        if (call.method == 'scanGalleryImage') {
          return {
            'ok': true,
            'rawValue': importedUpiRaw,
            'format': 'QR_CODE',
          };
        }
        return true;
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ToolerHoverSheet(
          title: 'QR Scan',
          subtitle: 'Scanner',
          tag: 'Scanner',
          theme: darkTheme,
          child: QrScanScreen(theme: darkTheme, initialModeIndex: 1),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('QR Generator'), findsNothing);
    expect(find.text('Import QR Image'), findsOneWidget);

    await tester.ensureVisible(find.text('Import QR Image'));
    await tester.tap(find.text('Import QR Image'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.textContaining('Imported QR'), findsOneWidget);
    expect(find.text(importedUpiRaw), findsOneWidget);
    final preview = tester.widget<StyledQrPreviewWidget>(
      find.byType(StyledQrPreviewWidget),
    );
    expect(preview.data, importedUpiRaw);

    await tester.tap(find.text('Edit Fields'));
    await tester.pump();
    expect(find.text('Edit Fields'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Scan-to-Browser process animation shows stages and Edit QR loads scanned code into Generator', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 880));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    QrApiService().httpGetOverride = (uri) async => (
          statusCode: 200,
          finalUrl: uri.toString(),
          body: '<title>Verified Tooler Demo</title>',
        );
    addTearDown(() => QrApiService().httpGetOverride = null);

    await tester.pumpWidget(
      MaterialApp(
        home: QrScanScreen(theme: darkTheme),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // Open upgraded Manual Link / Edit Code dialog
    await tester.tap(find.text('Manual Link'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Scan Link or Edit Code'), findsOneWidget);
    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'https://tooler.app/demo');
    await tester.pump();
    expect(find.text('Detected: LINK'), findsOneWidget);

    await tester.tap(find.text('Scan & Resolve'));
    await tester.pump(const Duration(milliseconds: 60));

    // Stage 1: QR Locked & Decoded process overlay appears
    expect(find.text('QR Locked & Decoded'), findsOneWidget);
    expect(find.text('Decoded'), findsOneWidget);
    expect(find.text('Browser'), findsOneWidget);

    // Advance into Pushing to Browser stage, then cancel before Browser route pushes
    await tester.pump(const Duration(milliseconds: 240));
    expect(find.text('Opening in Browser...'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 250));

    // Verify result card has Edit QR & Style + Edit Text actions
    await tester.ensureVisible(find.text('Edit QR & Style'));
    expect(find.text('Edit QR & Style'), findsOneWidget);
    expect(find.text('Edit Text'), findsOneWidget);

    // Tap Edit QR & Style -> opens QR Generate with scanned link populated
    await tester.tap(find.text('Edit QR & Style'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('QR Generator'), findsNothing);
    final linkField = tester.widget<TextField>(find.byType(TextField).first);
    expect(linkField.controller?.text, 'https://tooler.app/demo');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
