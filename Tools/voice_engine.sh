#!/bin/zsh
# Движок голоса sherpa-onnx (Apache-2.0): готовые сборки авторов, версии и суммы в engines.json.
# Переводчик TinyTranslate и распознавание речи TinyASR (Apache-2.0) собираются из исходников вместе:
# нужны Rust из rustup и Android NDK.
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

# Берёт исходники движка $1: один снимок без моделей. Они весят больше гигабайта, и телефон скачивает только нужные.
source_of() {
  local version=$(about $1 version) source=$root/build/tools/$1
  [[ $(git -C $source rev-parse HEAD 2>/dev/null) == $version ]] && return
  rm -rf $source
  git init -q $source
  git -C $source remote add origin "$(about $1 link)"
  git -C $source config remote.origin.promisor true
  git -C $source config remote.origin.partialclonefilter blob:none
  git -C $source sparse-checkout set --no-cone '/*' '!/models'
  git -C $source fetch -q --depth 1 --filter=blob:none origin $version
  git -C $source checkout -q FETCH_HEAD
}

# Собирает переводчик и распознавание для Android или, со словом iphone, для iPhone и Mac (там идут проверки).
# Место готового — в $engine.
interpreter() {
  local version=$(about tinytranslate version) ear=$(about tinyasr version) wrap=$root/native/interpreter
  source_of tinytranslate
  source_of tinyasr
  local voices=()
  if [[ $1 == iphone ]]; then
    $tools/crowd_engine.sh iphone
    voices=($root/build/tools/AxrVoices-iphone/libaxr_voices.a)
  fi
  local mark=$(cat $voices $wrap/Cargo.toml $wrap/Cargo.lock $wrap/src/*.rs $wrap/include/AxrInterpreter/* $tools/voice_engine.sh | shasum -a 256 | cut -c1-12)
  engine=$root/build/tools/AxrInterpreter-${version:0:8}-${ear:0:8}-$mark-${1:-android}
  [[ -d $engine ]] && return
  local work=$engine.work
  rm -rf $work
  mkdir -p $work
  export PATH="${$(rustup which cargo):h}:$(echo ${ANDROID_HOME:-$HOME/Library/Android/sdk}/ndk/*(n[-1]))/toolchains/llvm/prebuilt/darwin-x86_64/bin:$PATH"
  export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$root/build/tools/rust} CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=aarch64-linux-android24-clang
  cd $wrap
  if [[ $1 == iphone ]]; then
    rustup target add aarch64-apple-ios aarch64-apple-darwin >/dev/null 2>&1
    grep -oE 'axr_(interpreter|ear|talk|crowd)_[a-z]+' include/AxrInterpreter/axr_interpreter.h | sort -u | sed 's/^/_/' > $work/names
    local frame=()
    for target sdk system least in aarch64-apple-ios iphoneos ios 26.0 aarch64-apple-darwin macosx macos 14.0; do
      IPHONEOS_DEPLOYMENT_TARGET=26.0 MACOSX_DEPLOYMENT_TARGET=14.0 cargo rustc --locked --lib --release --target $target --crate-type staticlib
      # Движков на Rust в приложении несколько. Наружу выпускаем только свои имена, иначе они перепутаются.
      mkdir -p $work/$system
      # Кто говорит, на iPhone внутри, а на Mac лежит отдельно: там это нужно только проверкам.
      local own=()
      [[ $system == ios ]] && own=(-force_load $voices)
      xcrun --sdk $sdk ld -r -arch arm64 -platform_version $system $least $least -force_load $CARGO_TARGET_DIR/$target/release/libaxr_interpreter.a $own \
        -exported_symbols_list $work/names -o $work/$system/all.o
      # Обработчиков сбоев в одной программе бывает не больше трёх, и они уже заняты. Переводчик обходится без своего.
      llvm-objcopy --remove-section __LD,__compact_unwind --remove-section __TEXT,__eh_frame $work/$system/all.o
      xcrun ar -crs $work/$system/libaxr_interpreter.a $work/$system/all.o
      frame+=(-library $work/$system/libaxr_interpreter.a -headers $wrap/include)
    done
    xcodebuild -create-xcframework $frame -output $work/AxrInterpreter.xcframework >/dev/null
    rm -r $work/ios $work/macos $work/names
  else
    rustup target add aarch64-linux-android >/dev/null 2>&1
    # Файл для Android общедоступный: домашней папке внутри делать нечего.
    RUSTFLAGS="--remap-path-prefix=$HOME=/build -C link-arg=-Wl,-z,max-page-size=16384 -C link-arg=-Wl,--build-id=none" \
      cargo rustc --locked --lib --release --target aarch64-linux-android --crate-type cdylib
    llvm-strip --strip-unneeded $CARGO_TARGET_DIR/aarch64-linux-android/release/libaxr_interpreter.so -o $work/libaxr_interpreter.so
  fi
  mv $work $engine
  cd $root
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
  interpreter iphone
  ln -sfn $engine/AxrInterpreter.xcframework $vendor/AxrInterpreter.xcframework
  echo "Движок голоса и переводчик для iPhone готовы"
  exit
fi

file=build/tools/sherpa-onnx-$(about sherpa-onnx version).aar
fetch sherpa-onnx $file
mkdir -p android/app/src/main/jniLibs/arm64-v8a android/app/libs
unzip -p $file jni/arm64-v8a/libsherpa-onnx-jni.so > android/app/src/main/jniLibs/arm64-v8a/libsherpa-onnx-jni.so
unzip -p $file classes.jar > android/app/libs/sherpa-onnx.jar

interpreter
cp $engine/libaxr_interpreter.so android/app/src/main/jniLibs/arm64-v8a/
echo "Движок голоса и переводчик готовы"
