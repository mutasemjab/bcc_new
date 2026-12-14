import 'package:bcc_chat/core/l10n/l10n.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// BCC Chat PRO — a one-time $1.99 payment with PayPal (no subscription).
///
/// The server creates the PayPal order for the signed-in account. After the
/// buyer pays, PayPal returns to the server, which takes the payment and sets
/// `users/{uid}.pro`. PRO belongs to the account, so it works on every device.
class ProStore extends ChangeNotifier {
  ProStore(this._functions);
  final FirebaseFunctions _functions;

  static const price = r'$1.99';

  bool _busy = false;
  String? _error;

  bool get busy => _busy;
  String? get error => _error;


  /// Opens PayPal's payment page (phone: in-app browser; web: same tab).
  Future<void> buyWithPaypal() async {
    _setBusy(true, null);
    try {
      final r = await _functions.httpsCallable('createPaypalOrder').call<dynamic>({'from': kIsWeb ? 'web' : 'app'});
      final url = Uri.parse((r.data as Map)['approveUrl'] as String);
      final opened =
          kIsWeb
              ? await launchUrl(url, webOnlyWindowName: '_self')
              : await launchUrl(url, mode: LaunchMode.inAppBrowserView);
      if (!opened) throw StateError('not opened');
      // PRO switches on by itself once paid (the account updates live).
      _setBusy(false, null);
    } on FirebaseFunctionsException catch (e) {
      _setBusy(false, e.message ?? tr('Could not start the PayPal payment. Try again.'));
    } catch (_) {
      _setBusy(false, tr('Could not start the PayPal payment. Try again.'));
    }
  }

  void _setBusy(bool busy, String? error) {
    _busy = busy;
    _error = error;
    notifyListeners();
  }
}
