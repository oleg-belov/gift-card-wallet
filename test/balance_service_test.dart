import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lidl_gift_card/services/balance_service.dart';

void main() {
  final originalPlatform = InAppWebViewPlatform.instance;

  tearDown(() {
    if (originalPlatform != null) {
      InAppWebViewPlatform.instance = originalPlatform;
    }
  });

  Future<RefreshOutcome> check(BalanceService service) =>
      service.checkCard(cardNumber: '000000000000000000', pin: '0000');

  test(
    'submits the preloaded page once and opens a fresh page for the next card',
    () async {
      final browser = _Browser();
      InAppWebViewPlatform.instance = _BrowserPlatform(browser);
      final service = BalanceService();

      await service.prewarm();

      expect((await check(service)).result.balance, 12.34);
      expect(browser.submittedPages, [1]);
      expect((await check(service)).result.balance, 23.45);
      expect(browser.submittedPages, [1, 2]);
    },
  );

  test('joins a preload that is still opening', () async {
    final browser = _Browser(pauseFirstLoad: true);
    InAppWebViewPlatform.instance = _BrowserPlatform(browser);
    final service = BalanceService();

    final preload = service.prewarm();
    await browser.firstLoadStarted.future;
    final lookup = check(service);
    await Future<void>.delayed(Duration.zero);
    final loadsWhilePreparing = browser.loads;
    browser.finishFirstLoad.complete();

    await preload;
    expect((await lookup).result.balance, 12.34);
    expect(loadsWhilePreparing, 1);
    expect(browser.submittedPages, [1]);
  });

  test('opens a fresh page when the preload fails', () async {
    final browser = _Browser(failFirstLoad: true);
    InAppWebViewPlatform.instance = _BrowserPlatform(browser);
    final service = BalanceService();

    await service.prewarm();

    expect((await check(service)).result.balance, 23.45);
    expect(browser.submittedPages, [2]);
  });

  test('waits for a replacement document after a previous lookup', () async {
    final browser = _Browser(pauseSecondCommit: true);
    InAppWebViewPlatform.instance = _BrowserPlatform(browser);
    final service = BalanceService();

    expect((await check(service)).result.balance, 12.34);
    final preload = service.prewarm();
    await browser.secondLoadStarted.future;
    final lookup = check(service);
    await Future<void>.delayed(Duration.zero);
    final loadsBeforeCommit = browser.loads;
    final submittedBeforeCommit = browser.submittedPages.toList();
    browser.commitSecondPage();

    await preload;
    expect((await lookup).result.balance, 23.45);
    expect(loadsBeforeCommit, 2);
    expect(submittedBeforeCommit, [1]);
    expect(browser.submittedPages, [1, 2]);
  });
}

class _BrowserPlatform extends InAppWebViewPlatform {
  _BrowserPlatform(this.browser);

  final _Browser browser;

  @override
  PlatformHeadlessInAppWebView createPlatformHeadlessInAppWebView(
    PlatformHeadlessInAppWebViewCreationParams params,
  ) => _HeadlessBrowser(params, browser);
}

class _HeadlessBrowser extends PlatformHeadlessInAppWebView {
  _HeadlessBrowser(super.params, this.browser) : super.implementation();

  final _Browser browser;

  @override
  PlatformInAppWebViewController get webViewController => browser;

  @override
  Future<void> run() async {}
}

class _Browser extends PlatformInAppWebViewController {
  _Browser({
    this.pauseFirstLoad = false,
    this.failFirstLoad = false,
    this.pauseSecondCommit = false,
  }) : super.implementation(
         const PlatformInAppWebViewControllerCreationParams(id: 0),
       );

  final bool pauseFirstLoad;
  final bool failFirstLoad;
  final bool pauseSecondCommit;
  final firstLoadStarted = Completer<void>();
  final finishFirstLoad = Completer<void>();
  final secondLoadStarted = Completer<void>();
  final submittedPages = <int>[];
  int loads = 0;
  int _page = 0;
  bool _marked = false;
  String _response = '';

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async {
    final page = ++loads;
    if (page == 1) {
      firstLoadStarted.complete();
      if (failFirstLoad) throw StateError('Navigation failed');
      if (pauseFirstLoad) await finishFirstLoad.future;
    }
    if (page == 2) {
      secondLoadStarted.complete();
      if (pauseSecondCommit) return;
    }
    _commitPage(page);
  }

  void commitSecondPage() => _commitPage(2);

  void _commitPage(int page) {
    _page = page;
    _marked = false;
    _response = '';
  }

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    ContentWorld? contentWorld,
  }) async {
    if (source.contains("return 'marked'")) {
      _marked = true;
      return 'marked';
    }
    if (source.contains('return window.__lidlPreviousPage !== true')) {
      return !_marked;
    }
    if (source.contains('captchaSolved:')) {
      return {
        'form': _page > 0,
        'captchaSolved': _page > 0,
        'inputCount': 2,
        'previousPage': _marked,
      };
    }
    if (source.contains("return 'submitted'")) {
      if (_page == 0 || submittedPages.contains(_page)) return 'no-form';
      submittedPages.add(_page);
      _response = _page == 1
          ? '{"balance":12.34,"status":"ACTIVE"}'
          : '{"balance":23.45,"status":"ACTIVE"}';
      return 'submitted';
    }
    if (source.contains('window.__lidlGiftResult')) return _response;
    if (source.contains('document.body.innerText') ||
        source.contains('window.__lidlGiftRequest')) {
      return '';
    }
    throw StateError('Unexpected WebView operation');
  }
}
