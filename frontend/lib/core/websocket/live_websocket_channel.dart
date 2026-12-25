import 'package:web_socket_channel/web_socket_channel.dart';

import 'open_channel_stub.dart'
    if (dart.library.js_interop) 'open_channel_web.dart'
    as platform;
import 'websocket_channel.dart';

/// A real connection to [uri] (`web_socket_channel`), opening from the start.
/// [close] ends it whether it is open or still opening.
class LiveWebSocketChannel implements WebSocketChannelInterface {
  LiveWebSocketChannel(Uri uri) : this._(platform.openChannel(uri));

  LiveWebSocketChannel._((WebSocketChannel, void Function()) opened)
    : _channel = opened.$1,
      _giveUpOpening = opened.$2;

  final WebSocketChannel _channel;
  final void Function() _giveUpOpening;
  bool _isClosed = false;

  @override
  Stream<dynamic> get stream => _channel.stream;

  @override
  Future<void> get ready => _channel.ready;

  @override
  void send(dynamic data) => _channel.sink.add(data);

  @override
  Future<void> close([int? code, String? reason]) async {
    _isClosed = true;
    _giveUpOpening();
    await _channel.sink.close(code, reason);
  }

  @override
  bool get isClosed => _isClosed;

  @override
  int? get closeCode => _channel.closeCode;
}
