import 'dart:typed_data';

/// Готовая фраза: номер, место в ролике, русский текст и сжатая речь.
typedef VoicePiece = ({int index, Duration start, Duration end, String text, Uint8List sound});

/// Тот, кто может говорить чужими фразами: телевизору их готовит телефон.
abstract interface class VoiceMouth {
  /// Голос для этого ролика сейчас пришлют. `false` — плеера нет.
  Future<bool> listen(String id);

  /// `false` — этот ролик уже никто не озвучивает.
  Future<bool> give(String id, VoicePiece piece);
  Future<void> stop();
}
