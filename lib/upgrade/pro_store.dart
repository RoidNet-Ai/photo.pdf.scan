import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../iap_config.dart';

/// The RevenueCat public SDK key is a build input, never source:
///   --dart-define=RC_ANDROID_KEY=goog_xxx --dart-define=RC_IOS_KEY=appl_xxx
///
/// Fail-closed: with no key for its own platform, on a configure failure or
/// offline, paid content stays LOCKED and the free tier stays open. Only a
/// Pro entitlement (live, or cached from an earlier one in `pro_cached`)
/// unlocks paid content; a missing key or a billing failure never does.
abstract final class BillingConfig {
  static const String androidKey = String.fromEnvironment('RC_ANDROID_KEY');
  static const String iosKey = String.fromEnvironment('RC_IOS_KEY');
  static const String entitlement = IAPConfig.entitlementId;

  static String get apiKey {
    if (kIsWeb) return '';
    return defaultTargetPlatform == TargetPlatform.iOS ? iosKey : androidKey;
  }
}

enum PurchaseOutcome { success, cancelled, failed, unavailable }

/// The one store the app talks to, so a purchase made on the paywall is seen
/// by every screen that holds content back.
class ProStore extends ChangeNotifier {
  ProStore._();

  static final ProStore instance = ProStore._();

  static const proCacheKey = 'pro_cached';

  bool _configured = false;
  bool _pro = false;
  bool _busy = false;
  bool _started = false;
  bool _ready = false;
  String? _error;
  final Map<String, String> _prices = <String, String>{};
  Offerings? _offerings;
  final Completer<void> _readyCompleter = Completer<void>();

  bool get configured => _configured;
  bool get pro => _pro;
  bool get busy => _busy;
  String? get error => _error;

  /// True once the first entitlement check has settled, however it settled.
  bool get ready => _ready;
  Future<void> ensureReady() => _readyCompleter.future;

  /// True when free-tier limits and paywalls apply. Fail-closed: this is
  /// simply "not Pro", whether or not a store is configured or reachable.
  bool get gating => !_pro;

  bool _isPro(CustomerInfo info) =>
      info.entitlements.active.containsKey(BillingConfig.entitlement);

  void _setPro(bool pro, {bool persist = true}) {
    if (persist) {
      unawaited(
        SharedPreferencesAsync()
            .setBool(proCacheKey, pro)
            .catchError((_) {}),
      );
    }
    if (_pro == pro) return;
    _pro = pro;
    notifyListeners();
  }

  /// Test hook: pretend the store resolved an entitlement, so a widget test
  /// can walk the paid screens without a store, a device or an account.
  @visibleForTesting
  void debugSetPro(bool value) => _setPro(value, persist: false);

  @visibleForTesting
  void debugReset({bool pro = false}) {
    _configured = false;
    _busy = false;
    _started = false;
    _ready = false;
    _error = null;
    _prices.clear();
    _offerings = null;
    _pro = pro;
    notifyListeners();
  }

  Future<void> _loadCachedPro() async {
    try {
      final cached = await SharedPreferencesAsync().getBool(proCacheKey);
      if (cached == true && !_pro) {
        _pro = true;
        notifyListeners();
      }
    } catch (_) {
      // No cache is a safe, locked free state.
    }
  }

  /// Reads the cached entitlement first, then the store's own answer. A
  /// failure at any step keeps the cached value and the paid tier locked
  /// for everyone else.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await _loadCachedPro();
    final key = BillingConfig.apiKey;
    if (key.isEmpty) {
      debugPrint('billing: no SDK key for this platform, fail-closed');
      _settle();
      return;
    }
    try {
      await Purchases.configure(PurchasesConfiguration(key));
      _configured = true;
      Purchases.addCustomerInfoUpdateListener((info) => _setPro(_isPro(info)));
      _setPro(_isPro(await Purchases.getCustomerInfo()));
    } catch (e) {
      _configured = false;
      _error = 'init';
      debugPrint('billing: could not reach the store: $e');
    }
    _settle();
  }

  void _settle() {
    _ready = true;
    if (!_readyCompleter.isCompleted) _readyCompleter.complete();
    notifyListeners();
  }

  Package? _packageFor(Offerings all, String productId) {
    // The default offering first, then any other offering that carries it.
    final ordered = <Offering>[
      if (all.getOffering(IAPConfig.offeringId) != null)
        all.getOffering(IAPConfig.offeringId)!,
      if (all.current != null) all.current!,
      ...all.all.values,
    ];
    for (final offering in ordered) {
      for (final package in offering.availablePackages) {
        final id = package.storeProduct.identifier;
        // Google appends the base plan to subscription ids, so a lifetime
        // product matches exactly while a subscription matches by prefix.
        // Store ids may also carry the bundle prefix on Apple.
        if (id == productId ||
            id.startsWith('$productId:') ||
            id.endsWith('.$productId') ||
            id.contains('.$productId:')) {
          return package;
        }
      }
    }
    return null;
  }

  Future<Offerings?> _loadOfferings() async {
    if (_offerings != null) return _offerings;
    try {
      _offerings = await Purchases.getOfferings();
    } catch (e) {
      debugPrint('billing: offerings failed: $e');
      return null;
    }
    return _offerings;
  }

  /// The store's own formatted price, or null when the store has no such
  /// product. The app never invents a price.
  Future<String?> priceFor(String productId) async {
    if (!_configured) return null;
    final cached = _prices[productId];
    if (cached != null) return cached;
    final offerings = await _loadOfferings();
    if (offerings == null) return null;
    final price = _packageFor(offerings, productId)?.storeProduct.priceString;
    if (price == null || price.trim().isEmpty) return null;
    _prices[productId] = price;
    return price;
  }

  Future<PurchaseOutcome> buy(String productId) async {
    if (!_configured) return PurchaseOutcome.unavailable;
    if (_busy) return PurchaseOutcome.failed;
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      final offerings = await _loadOfferings();
      final package = offerings == null
          ? null
          : _packageFor(offerings, productId);
      if (package == null) return PurchaseOutcome.unavailable;
      final result = await Purchases.purchase(PurchaseParams.package(package));
      _setPro(_isPro(result.customerInfo));
      return _pro ? PurchaseOutcome.success : PurchaseOutcome.failed;
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        return PurchaseOutcome.cancelled;
      }
      _error = 'purchase';
      debugPrint('billing: purchase failed: $code');
      return PurchaseOutcome.failed;
    } catch (e) {
      _error = 'purchase';
      debugPrint('billing: purchase failed: $e');
      return PurchaseOutcome.failed;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<bool> restore() async {
    if (!_configured) return _pro;
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      _setPro(_isPro(await Purchases.restorePurchases()));
      return _pro;
    } catch (e) {
      _error = 'restore';
      debugPrint('billing: restore failed: $e');
      return _pro;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
