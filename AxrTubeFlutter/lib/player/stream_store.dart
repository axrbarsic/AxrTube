import 'package:flutter/services.dart';

import '../youtube/source_resolver.dart';

/// Кэш просмотра, каким его видят экраны. Сами куски лежат в службе плеера.
abstract interface class StreamStore {
  Future<int> size();

  /// Скачано ли от ролика хоть что-нибудь.
  Future<bool> has(String videoId);

  /// Лежит ли ролик на телефоне целиком.
  Future<bool> isWhole(String videoId);
  Future<void> setLimit(int megabytes);
  Future<void> clear();

  /// Первая минута ролика заранее.
  Future<void> prepare(PlayableSource source);
}

class SystemStreams implements StreamStore {
  const SystemStreams();

  static const _channel = MethodChannel('axrtube/streams');

  @override
  Future<int> size() async => await _channel.invokeMethod<int>('size') ?? 0;
  @override
  Future<bool> has(String videoId) async => await _channel.invokeMethod<bool>('has', videoId) ?? false;
  @override
  Future<bool> isWhole(String videoId) async {
    try {
      return await _channel.invokeMethod<bool>('isWhole', videoId) ?? false;
    } on MissingPluginException {
      return false; // на Android кэш этого не считает
    }
  }

  @override
  Future<void> setLimit(int megabytes) => _channel.invokeMethod('limit', megabytes);
  @override
  Future<void> clear() => _channel.invokeMethod('clear');
  @override
  Future<void> prepare(PlayableSource source) => _channel.invokeMethod('prepare', {
    'id': source.info.videoId,
    'url': '${source.url}',
    'agent': source.agent,
    'hls': source.isHls,
  });
}
