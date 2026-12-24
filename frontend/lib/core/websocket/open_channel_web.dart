import 'package:web/web.dart' as web;
import 'package:web_socket_channel/html.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// The channel, and what gives it up while it is still opening: the package
/// closes a socket only once it is open, and Chrome opens no second one to an
/// address while a first is still opening (it waits minutes for a network that
/// never answers).
(WebSocketChannel, void Function()) openChannel(Uri uri) {
  final socket = web.WebSocket(uri.toString());
  return (
    HtmlWebSocketChannel(socket),
    () {
      if (socket.readyState == web.WebSocket.CONNECTING) socket.close();
    },
  );
}
