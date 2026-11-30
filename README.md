# uptime

Learning Bazel with a polyglot multi-platform project: a simple `uptime` executable that prints uptime in seconds.

## Cross-compiling for macOS with hermetic LLVM

Buildbarn's Linux x86-64 workers can build the C, C++, Go, Rust, Swift, and Zig `uptime` CLIs as arm64 Mach-O executables for macOS. Run this command to build and download all six.

```sh
bazel build --config=remote_macos_llvm --remote_download_outputs=toplevel \
  //src/c:uptime //src/cpp:uptime //src/go:uptime \
  //src/rs:uptime //src/swift:uptime //src/zig:uptime
```

Hermetic LLVM supplies Clang and the macOS SDK, and the Swift.org Linux toolchain supplies `swiftc`. The iOS app still uses Xcode through `--config=remote_macos`.
