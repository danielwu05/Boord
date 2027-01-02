import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens an address in the browser or the mail program. False when nothing
/// could open it.
final linksProvider = Provider<Future<bool> Function(Uri link)>(
  (ref) => (link) async {
    try {
      return await launchUrl(link, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  },
);
