#!/bin/zsh
cd "$(dirname "$0")"
if [[ -x "./Acornsoft SENTINEL (Rust).app/Contents/MacOS/bbc_sentinel" ]]; then
    exec "./Acornsoft SENTINEL (Rust).app/Contents/MacOS/bbc_sentinel"
elif [[ -x "./target/release/bbc_sentinel" ]]; then
    exec "./target/release/bbc_sentinel"
else
    cargo run --release --offline
fi
