$ErrorActionPreference = "Stop"

flutter_rust_bridge_codegen generate `
  --rust-input crate::api `
  --rust-root rust `
  --dart-output lib/bridge `
  --c-output rust/src/bridge_generated.h
