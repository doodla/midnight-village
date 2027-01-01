import 'package:web_socket_channel/web_socket_channel.dart';

/// Not the web: the package's own channel, and nothing more to do to give it up.
(WebSocketChannel, void Function()) openChannel(Uri uri) =>
    (WebSocketChannel.connect(uri), () {});
