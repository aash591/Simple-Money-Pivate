import 'package:web_socket_channel/web_socket_channel.dart';

WebSocketChannel connectAiSocket(Uri url, Map<String, String> headers) =>
    WebSocketChannel.connect(url);
