// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

const _cleRecharge = 'resto_manager_recharge_auto';

/// Empreinte du code en ligne : l'ETag (ou la date) de main.dart.js, qui change
/// à chaque mise en ligne. Null si le serveur ne répond pas.
Future<String?> empreinteVersionEnLigne() async {
  try {
    final r = await html.HttpRequest.request(
      'main.dart.js?v=${DateTime.now().millisecondsSinceEpoch}',
      method: 'HEAD',
      requestHeaders: {'Cache-Control': 'no-cache'},
    );
    if (r.status != 200) return null;
    final h = r.responseHeaders;
    return h['etag'] ?? h['last-modified'] ?? h['content-length'];
  } catch (_) {
    return null;
  }
}

void rechargerPage() => html.window.location.reload();

bool rechargeAutomatiqueEnAttente() =>
    html.window.localStorage[_cleRecharge] == '1';

void marquerRechargeAutomatique() => html.window.localStorage[_cleRecharge] = '1';

void effacerRechargeAutomatique() => html.window.localStorage.remove(_cleRecharge);
