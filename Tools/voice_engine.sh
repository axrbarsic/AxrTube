#!/bin/zsh
# Движок голоса sherpa-onnx (Apache-2.0): готовые сборки авторов, версии и суммы в engines.json.
# Переводчик TinyTranslate (Apache-2.0) для Android собирается из исходников: нужны Rust из rustup и Android NDK.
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

version=$(about tinytranslate version)
source=$root/build/tools/tinytranslate
if [[ $(git -C $source rev-parse HEAD 2>/dev/null) != $version ]]; then
  # Берём один снимок без моделей: они весят больше гигабайта, и телефон скачивает только нужные.
  rm -rf $source
  git init -q $source
  git -C $source remote add origin "$(about tinytranslate link)"
  git -C $source config remote.origin.promisor true
  git -C $source config remote.origin.partialclonefilter blob:none
  git -C $source sparse-checkout set --no-cone '/*' '!/models'
  git -C $source fetch -q --depth 1 --filter=blob:none origin $version
  git -C $source checkout -q FETCH_HEAD
fi
wrap=$root/native/interpreter
mark=$(cat $wrap/Cargo.toml $wrap/Cargo.lock $wrap/src/*.rs $0 | shasum -a 256 | cut -c1-12)
engine=$root/build/tools/libaxr_interpreter-${version:0:8}-$mark.so
if [[ ! -f $engine ]]; then
  robot=aarch64-linux-android
  rustup target add $robot >/dev/null 2>&1
  export PATH="${$(rustup which cargo):h}:$(echo ${ANDROID_HOME:-$HOME/Library/Android/sdk}/ndk/*(n[-1]))/toolchains/llvm/prebuilt/darwin-x86_64/bin:$PATH"
  export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$root/build/tools/rust} CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=aarch64-linux-android24-clang
  cd $wrap
  RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384 -C link-arg=-Wl,--build-id=none" cargo build --locked --release --target $robot
  llvm-strip --strip-unneeded $CARGO_TARGET_DIR/$robot/release/libaxr_interpreter.so -o $engine
  cd $root
fi
cp $engine android/app/src/main/jniLibs/arm64-v8a/libaxr_interpreter.so
echo "Движок голоса и переводчик готовы"
