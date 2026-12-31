#!/bin/zsh
# Движок голоса sherpa-onnx (Apache-2.0): готовые сборки авторов, версии и суммы в engines.json.
# Без слов готовит Android, со словом iphone — iPhone. Сам голос приложение скачивает по просьбе человека.
# Готовое второй раз не трогает.
set -e
tools=${0:A:h}
cd "$tools/../AxrTubeFlutter"
root=$PWD
mkdir -p build/tools
about() { plutil -extract "$1.$2" raw "$tools/engines.json"; }

# Скачивает файл движка $1 в $2 и сверяет сумму.
fetch() {
  [[ -f $2 ]] && return
  local link=$(about $1 link)
  curl -fL --retry 3 --silent --show-error -o $2.part "${link//\{version\}/$(about $1 version)}"
  [[ $(shasum -a 256 $2.part | cut -d' ' -f1) == $(about $1 sha256) ]] || { echo "Сумма не совпала: $1"; exit 1; }
  mv $2.part $2
}

if [[ $1 == iphone ]]; then
  vendor=$root/ios/VoiceStage/Vendor
  mkdir -p $vendor
  for name kit in sherpa-onnx-ios SherpaOnnxC onnxruntime-ios onnxruntime; do
    ready=$root/build/tools/$kit-$(about $name version)
    if [[ ! -d $ready/$kit.xcframework ]]; then
      fetch $name $ready.zip
      mkdir -p $ready/all
      # Только настоящий iPhone, без симулятора.
      unzip -q -o $ready.zip '*/ios-arm64/*' -d $ready/all
      xcodebuild -create-xcframework -framework $ready/all/*.xcframework/ios-arm64/$kit.framework -output $ready/$kit.xcframework >/dev/null
      rm -r $ready/all $ready.zip
    fi
    ln -sfn $ready/$kit.xcframework $vendor/$kit.xcframework
  done
  echo "Движок голоса для iPhone готов"
  exit
fi

file=build/tools/sherpa-onnx-$(about sherpa-onnx version).aar
fetch sherpa-onnx $file
mkdir -p android/app/src/main/jniLibs/arm64-v8a android/app/libs
unzip -p $file jni/arm64-v8a/libsherpa-onnx-jni.so > android/app/src/main/jniLibs/arm64-v8a/libsherpa-onnx-jni.so
unzip -p $file classes.jar > android/app/libs/sherpa-onnx.jar
echo "Движок голоса готов"
