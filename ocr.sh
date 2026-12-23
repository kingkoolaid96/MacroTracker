# Run from build.sh. All binary dependencies stay in the ignored build directory.
mkdir -p build/ocr build/lib/arm64-v8a build/assets
fetch(){
    if [[ ! -f "$1" ]]; then curl -fsSL --retry 3 "$2" -o "$1.part"; mv "$1.part" "$1"; fi
    echo "$3  $1" | sha256sum -c -
}
fetch build/ocr/tess.aar https://jitpack.io/cz/adaptech/tesseract4android/tesseract4android/4.9.0/tesseract4android-4.9.0.aar bce5d6413a1a5ae3d7240033fbbc851ba3217d0a08d9769400e17a077f42cb2a
fetch build/ocr/eng.traineddata https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/main/eng.traineddata 7d4322bd2a7749724879683fc3912cb542f19906c83bcc1a52132556427170b2
unzip -p build/ocr/tess.aar classes.jar > build/ocr/classes.jar
unzip -joq build/ocr/tess.aar 'jni/arm64-v8a/*.so' -d build/lib/arm64-v8a
cp build/ocr/eng.traineddata build/assets/
cp THIRD_PARTY.txt build/assets/
