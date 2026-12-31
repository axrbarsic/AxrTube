#!/bin/zsh
# Движок голоса sherpa-onnx (Apache-2.0) для Android: готовая сборка авторов, версия и сумма в engines.json.
# Сам голос приложение скачивает по просьбе человека. Готовое второй раз не трогает.
set -e
tools=${0:A:h}
cd "$tools/../AxrTubeFlutter"
read -r version sum link <<< $(python3 -I -c 'import json, sys
one = json.load(open(sys.argv[1]))["sherpa-onnx"]
print(one["version"], one["sha256"], one["link"].replace("{version}", one["version"]))' $tools/engines.json)
file=build/tools/sherpa-onnx-$version.aar
mkdir -p build/tools android/app/src/main/jniLibs/arm64-v8a android/app/libs
if [[ ! -f $file ]]; then
  curl -fL --retry 3 -o $file.part $link
  [[ $(shasum -a 256 $file.part | cut -d' ' -f1) == $sum ]] || { echo "Сумма не совпала"; exit 1; }
  mv $file.part $file
fi
unzip -p $file jni/arm64-v8a/libsherpa-onnx-jni.so > android/app/src/main/jniLibs/arm64-v8a/libsherpa-onnx-jni.so
unzip -p $file classes.jar > android/app/libs/sherpa-onnx.jar
echo "Движок голоса готов"
