import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

/// The HTML of an email. Nothing in it runs, and nothing is fetched unless
/// [online]: a picture from the internet tells the sender that it was opened.
class MailHtml extends StatelessWidget {
  const MailHtml({
    super.key,
    required this.html,
    required this.pictures,
    required this.online,
    required this.onLink,
  });

  final String html;
  final Map<String, Uint8List> pictures;
  final bool online;
  final ValueChanged<Uri> onLink;

  static final _remote = RegExp(
    r'''<img[^>]+src\s*=\s*["']?\s*https?:''',
    caseSensitive: false,
  );

  /// Whether [html] has pictures from the internet.
  static bool hasRemote(String html) => _remote.hasMatch(html);

  @override
  Widget build(BuildContext context) => HtmlWidget(
    html,
    key: ValueKey(online),
    factoryBuilder: () => _Factory(pictures, online),
    textStyle: const TextStyle(
      color: Color(0xff1a1a1a),
      fontSize: 15.2,
      height: 1.45,
    ),
    onTapUrl: (url) {
      final link = Uri.tryParse(url.trim());
      if (link != null &&
          const {'https', 'http', 'mailto'}.contains(link.scheme)) {
        onLink(link);
      }
      return true;
    },
  );
}

class _Factory extends WidgetFactory {
  _Factory(this._pictures, this._online);

  final Map<String, Uint8List> _pictures;
  final bool _online;

  @override
  Widget? buildImageWidget(BuildTree tree, ImageSource src) {
    final url = src.url;
    if (url.startsWith('cid:')) {
      final bytes = _pictures[Uri.decodeComponent(url.substring(4))];
      return bytes == null
          ? null
          : Image.memory(
              bytes,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            );
    }
    if (!_online && !url.startsWith('data:')) return null;
    return super.buildImageWidget(tree, src);
  }

  @override
  ImageProvider? imageProviderFromNetwork(String url) =>
      _online ? super.imageProviderFromNetwork(url) : null;
}
