import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

WebSocketChannel connectAiSocket(Uri url, Map<String, String> headers) =>
    IOWebSocketChannel.connect(
      url,
      headers: headers,
      connectTimeout: const Duration(seconds: 15),
    );
