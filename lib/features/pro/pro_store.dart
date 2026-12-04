import 'dart:async';

import 'package:bcc_chat/core/l10n/l10n.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

/// BCC Chat PRO — a one-time purchase (no subscription).
///
/// The store purchase is sent to the server, which checks it with Google Play /
/// the App Store and marks the account PRO (`users/{uid}.pro`). PRO belongs to
/// the account, so it follows the user to any device or reinstall.
class ProStore extends ChangeNotifier {
  ProStore(this._functions);
  final FirebaseFunctions _functions;

  static const productId = 'bccchat_pro';

  StreamSubscription<List<PurchaseDetails>>? _sub;
  ProductDetails? _product;
  bool _busy = false;
  String? _error;
  bool _justActivated = false;

  bool get supported => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
  bool get busy => _busy;
  String? get error => _error;
  bool get justActivated => _justActivated;

  /// Store price in the user's currency (falls back to the US price).
  String get price => _product?.price ?? r'$1.99';

  InAppPurchase get _iap => InAppPurchase.instance;

  /// Call once at startup: purchases interrupted earlier (app killed while
  /// paying, or not yet verified) are delivered again here and finished.
  Future<void> init() async {
    if (!supported || _sub != null) return;
    _sub = _iap.purchaseStream.listen(_onPurchases, onError: (_) {});
    await _loadProduct();
  }

  Future<void> _loadProduct() async {
    try {
      if (!await _iap.isAvailable()) return;
      final r = await _iap.queryProductDetails({productId});
      _product = r.productDetails.isEmpty ? null : r.productDetails.first;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> buy(String uid) async {
    if (!supported) return;
    _setBusy(true, null);
    if (_product == null) await _loadProduct();
    final product = _product;
    if (product == null) {
      _setBusy(false, tr('The store is not available right now. Try again later.'));
      return;
    }
    try {
      // applicationUserName ties the store purchase to this account.
      final started = await _iap.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product, applicationUserName: uid),
      );
      if (!started) _setBusy(false, null);
    } catch (e) {
      _setBusy(false, tr('Could not start the purchase. Try again.'));
    }
  }

  /// Re-checks earlier purchases of this store account (new phone / reinstall).
  Future<void> restore(String uid) async {
    if (!supported) return;
    _setBusy(true, null);
    try {
      await _iap.restorePurchases(applicationUserName: uid);
    } catch (_) {
      _setBusy(false, tr('Could not restore purchases. Try again.'));
      return;
    }
    // If nothing was bought with this store account, the stream stays silent.
    Timer(const Duration(seconds: 8), () {
      if (_busy) _setBusy(false, tr('No previous purchase was found for this store account.'));
    });
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      if (p.productID != productId) continue;
      switch (p.status) {
        case PurchaseStatus.pending:
          _setBusy(true, null);
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          final ok = await _verify(p);
          // Finish the store transaction only once the server has recorded it;
          // otherwise the store re-delivers it next launch and we try again.
          if (ok && p.pendingCompletePurchase) await _iap.completePurchase(p);
        case PurchaseStatus.error:
          _setBusy(false, p.error?.message ?? tr('The purchase failed.'));
          if (p.pendingCompletePurchase) await _iap.completePurchase(p);
        case PurchaseStatus.canceled:
          _setBusy(false, null);
          if (p.pendingCompletePurchase) await _iap.completePurchase(p);
      }
    }
  }

  Future<bool> _verify(PurchaseDetails p) async {
    try {
      await _functions.httpsCallable('verifyPurchase').call<dynamic>({
        'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
        'productId': p.productID,
        'token': p.verificationData.serverVerificationData,
      });
      _justActivated = true;
      _setBusy(false, null);
      return true;
    } on FirebaseFunctionsException catch (e) {
      _setBusy(false, e.message ?? tr('Could not confirm the purchase. Try "Restore purchase" later.'));
    } catch (_) {
      _setBusy(false, tr('Could not confirm the purchase. Try "Restore purchase" later.'));
    }
    return false;
  }

  void _setBusy(bool busy, String? error) {
    _busy = busy;
    _error = error;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
