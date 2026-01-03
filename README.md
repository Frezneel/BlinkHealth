# BlinkHealth HR Monitor

Flutter app to monitor Coospo H808S heart rate over BLE and (optionally) ANT+.

## Features
- BLE scan/connect for standard Heart Rate Service (0x180D)
- ANT+ service availability checks (integration stub)
- Local CSV logging at 1 Hz
- Rust logging scaffold using flutter_rust_bridge 2.11.1
- Android home screen widget (2x1) for live BPM

## Setup
1) Install Flutter + Android SDK
2) (Optional) Install ANT+ Plugins Service + ANT Radio Service on the device
3) Run dependencies:
```
flutter pub get
```

## Rust bridge (flutter_rust_bridge 2.11.1)
Install Rust and ensure `flutter_rust_bridge_codegen` and `cargo-expand` are available:
```
cargo install flutter_rust_bridge_codegen
cargo install cargo-expand
```

Then run codegen:
```
tool/gen_bridge.ps1
```

This generates bindings into `lib/bridge/` and
`rust/src/bridge_generated.h`.

## Run
```
flutter run
```
