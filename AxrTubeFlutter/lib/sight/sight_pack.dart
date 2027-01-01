import 'dart:io';

import 'package:http/http.dart' as http;

import '../dub/voice_pack.dart';

const _package = 'DepthAnythingV3_small_504.mlpackage';

/// Нейросеть глубины Depth Anything 3 Small для Core ML (Apache-2.0): по одному кадру видит, что ближе, а что дальше.
VoicePack sightPack(Directory folder, http.Client client, Future<String?> Function(String path) hash) => VoicePack(
  folder,
  client,
  hash,
  home: Uri.parse(
    'https://huggingface.co/mlboydaisuke/Depth-Anything-3-Small-CoreML/resolve/'
    'abdd18fa1b541d5784d8072ec703295c5a28c488/',
  ),
  files: const [
    ('$_package/Manifest.json', 617, '2115f70a36f8a7c517cd077c613dc7fc9fb5f1c0968554987ef06a83f756504c'),
    (
      '$_package/Data/com.apple.CoreML/model.mlmodel',
      317344,
      'a020ba5653ae81cd04f10b52fb99624d14f3bda9ac84c00c2d9cb85c6a310c52',
    ),
    (
      '$_package/Data/com.apple.CoreML/weights/weight.bin',
      68565888,
      'a4c37eb95467b3e099af1ac34b73d15f5028e5522687e0682d6f7f93d98b7921',
    ),
  ],
);

/// Где лежит скачанная нейросеть; `null` — её ещё нет.
String? sightModel(VoicePack pack) => pack.isReady ? '${pack.path}/$_package' : null;
