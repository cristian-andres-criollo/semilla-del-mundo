#!/usr/bin/env bash
# Cobertura de las pruebas de los servidores en Rust (cargo test), por archivo.
# Necesita: rustup component add llvm-tools-preview && cargo install cargo-llvm-cov
# Uso (desde la raíz del repo): bash investigacion/cobertura.sh
set -eu
cd "$(dirname "$0")/../servidor"
cargo llvm-cov --workspace --summary-only 2>/dev/null | grep -E "^(Filename|cardinal|nexus|relevo|TOTAL)"
