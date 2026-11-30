# uptime

Learning Bazel with a polyglot multi-platform project: a simple `uptime` executable that prints uptime in seconds.

## Cross-compiling for macOS with hermetic LLVM

Buildbarn's Linux x86-64 workers can build the C, C++, Go, Rust, Swift, and Zig `uptime` CLIs as arm64 Mach-O executables for macOS. Run this command to build and download all six.

```sh
bazel build --config=remote_macos_llvm --remote_download_outputs=toplevel \
  //src/c:uptime //src/cpp:uptime //src/go:uptime \
  //src/rs:uptime //src/swift:uptime //src/zig:uptime
```

Hermetic LLVM supplies Clang and the macOS SDK, and the Swift.org Linux toolchain supplies `swiftc`. The standard iOS application target uses Xcode through `--config=remote_macos`.

## Building the iOS Simulator app

Use the same target for local and remote builds. On a Mac, the default build
uses local Xcode and produces `bazel-bin/src/ios/app.ipa`.

```sh
bazel build //src/ios:simulator_app
```

With `--config=remote_linux`, the target selects the Linux cross-build and
produces `bazel-bin/src/ios/Uptime.app.zip`.

From a client with Xcode's iPhoneSimulator SDK and Clang simulator runtime,
build the arm64 SwiftUI app with Bazel. The compile, link, and bundle actions
run on Buildbarn's Linux x86-64 workers. The command uploads the SDK inputs
to the configured cluster (tested with the iOS 27.3 SDK).

```sh
bazel build --config=remote_linux --remote_download_outputs=toplevel \
  //src/ios:simulator_app
```

On macOS this uses the Xcode chosen with `xcode-select`. To use another one, or
a staged copy of the SDK and runtime on a Linux client, pass
`--repo_env=IOS_DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer`.
`DEVELOPER_DIR` works too.

The SDK imports in `tools/ios/sdk_imports.swift` form a separate Bazel dependency.
The client scans them when configuring the repository. The Linux Swift compiler
scans them for its own frontend arguments, then Bazel builds each Clang PCM
and Swift module in a separate remote action. Editing the app source reuses
these outputs. Add new direct SDK imports to the imports file when the app
needs another framework.

To build just the Swift object or the Mach-O executable, select
`//src/ios:simulator_object` or `//src/ios:simulator_executable`.
To install the Linux-built app on a booted arm64 iOS Simulator on a Mac:

```sh
unzip -o bazel-bin/src/ios/Uptime.app.zip -d /tmp/uptime-simulator
xcrun simctl install booted /tmp/uptime-simulator/Uptime.app
xcrun simctl launch booted ca.macops.uptime
```

This experimental target packages this app's executable and Info.plist.
Device provisioning and distribution builds are outside its scope.
