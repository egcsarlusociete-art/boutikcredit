/// Code de parrainage reçu par un lien ou un QR (adresse du type https://…/?ref=CODE).
/// Relevé dès le démarrage, avant toute redirection de l'application.
class PendingReferral {
  static String code = '';

  static void captureFromUrl() {
    try {
      var c = (Uri.base.queryParameters['ref'] ?? '').trim();
      if (c.isEmpty) {
        // Lien de la forme https://…/#/register?ref=CODE
        final f = Uri.base.fragment;
        final i = f.indexOf('?');
        if (i >= 0) c = (Uri.splitQueryString(f.substring(i + 1))['ref'] ?? '').trim();
      }
      c = c.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_-]'), '');
      if (c.isNotEmpty && c.length <= 30) code = c;
    } catch (_) {}
  }
}
