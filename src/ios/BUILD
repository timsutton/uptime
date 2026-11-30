load("@build_bazel_rules_apple//apple:ios.bzl", "ios_application")
load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")
load("@platforms//host:constraints.bzl", "HOST_CONSTRAINTS")
load("//tools/ios:sdk.bzl", MINIMUM_OS = "MINIMUM_IOS_VERSION")

# A minimal iOS app that displays uptime. Run it in the simulator with:
#   bazel run //src/ios:app
#
# Only for local simulator builds for now: there is no provisioning profile, so
# it can't be installed on a device.

# Building for iOS needs Xcode, so skip these targets in builds of //... on other
# hosts. This checks the host rather than the target platform, because
# ios_application always builds for an iOS platform. For the same reason,
# --config=remote_linux, whose workers run Linux, filters these out by tag.
MACOS_HOST_ONLY = [] if "@platforms//os:osx" in HOST_CONSTRAINTS else ["@platforms//:incompatible"]

BUNDLE_ID = "ca.macops.uptime"

LINUX_WORKER = [
    "@platforms//cpu:x86_64",
    "@platforms//os:linux",
]

swift_library(
    name = "app_lib",
    srcs = ["UptimeApp.swift"],
    tags = ["requires-macos"],
    target_compatible_with = MACOS_HOST_ONLY,
)

ios_application(
    name = "app",
    bundle_id = BUNDLE_ID,
    families = ["iphone"],
    infoplists = ["Info.plist"],
    minimum_os_version = MINIMUM_OS,
    tags = ["requires-macos"],
    target_compatible_with = MACOS_HOST_ONLY,
    deps = [":app_lib"],
)

# These need a Linux worker and an Xcode SDK passed in by the client. Skip them
# elsewhere, including in cquery //src/..., which considers manual targets too.
REMOTE_LINUX_ONLY = select({
    ":remote_linux_platform": [],
    "//conditions:default": ["@platforms//:incompatible"],
})

# Compile the same app entry point with Swift.org's Linux compiler, using
# the simulator SDK's textual Swift interfaces and Objective-C headers.
genrule(
    name = "simulator_object",
    srcs = [
        "UptimeApp.swift",
        "@ios_simulator_sdk//:modules",
        "@ios_simulator_sdk//:version.txt",
        "@ios_simulator_sdk//:module_map",
        "//tools/swift:macos_swift_resources",
        "@ios_simulator_sdk//:files",
        "@ios_simulator_sdk//:sdk/SDKSettings.json",
    ],
    outs = ["UptimeApp.o"],
    cmd = """
        sdk=$$(dirname "$(location @ios_simulator_sdk//:sdk/SDKSettings.json)")
        PWD=/proc/self/cwd $(location @swift_toolchain_ubuntu22.04//:usr/bin/swiftc) \\
            -parse-as-library -target arm64-apple-ios%s-simulator -sdk "$$sdk" \\
            -resource-dir "$(location //tools/swift:macos_swift_resources)" \\
            -I "$$sdk/usr/lib/swift/shims" \\
            -Xfrontend -clang-target -Xfrontend "arm64-apple-ios$$(cat $(location @ios_simulator_sdk//:version.txt))-simulator" \\
            -Xfrontend -disable-implicit-swift-modules -Xcc -fno-implicit-modules \\
            -Xfrontend -explicit-swift-module-map-file -Xfrontend "$(location @ios_simulator_sdk//:module_map)" \\
            -c $(location UptimeApp.swift) -o "$@"
    """ % MINIMUM_OS,
    exec_compatible_with = LINUX_WORKER,
    tags = ["manual"],
    target_compatible_with = REMOTE_LINUX_ONLY,
    tools = [
        "@swift_toolchain_ubuntu22.04//:simulator_compiler_inputs",
        "@swift_toolchain_ubuntu22.04//:usr/bin/swiftc",
    ],
)

genrule(
    name = "simulator_executable",
    srcs = [
        ":simulator_object",
        "@ios_simulator_sdk//:files",
        "@ios_simulator_sdk//:libclang_rt.iossim.a",
        "@ios_simulator_sdk//:sdk/SDKSettings.json",
        "@ios_simulator_sdk//:version.txt",
    ],
    outs = ["Uptime"],
    cmd = """
        sdk=$$(dirname "$(location @ios_simulator_sdk//:sdk/SDKSettings.json)")
        $(location @llvm//tools:ld64.lld) -arch arm64 \\
            -platform_version ios-simulator %s "$$(cat $(location @ios_simulator_sdk//:version.txt))" \\
            -syslibroot "$$sdk" -L"$$sdk/usr/lib/swift" -lswiftCore -lSystem \\
            $(location :simulator_object) $(location @ios_simulator_sdk//:libclang_rt.iossim.a) -o "$@"
    """ % MINIMUM_OS,
    exec_compatible_with = LINUX_WORKER,
    tags = ["manual"],
    target_compatible_with = REMOTE_LINUX_ONLY,
    tools = ["@llvm//tools:ld64.lld"],
)

genrule(
    name = "linux_simulator_app",
    srcs = [
        ":simulator_executable",
        "Info.plist",
    ],
    outs = ["Uptime.app.zip"],
    cmd = "$(location //tools/ios:bundle) $(location :simulator_executable) $(location Info.plist) %s %s $@" % (BUNDLE_ID, MINIMUM_OS),
    exec_compatible_with = LINUX_WORKER,
    tags = ["manual"],
    target_compatible_with = REMOTE_LINUX_ONLY,
    tools = ["//tools/ios:bundle"],
)

config_setting(
    name = "remote_linux_platform",
    values = {"platforms": "//tools/platforms:linux_x86_64_remote"},
)

alias(
    name = "simulator_app",
    actual = select({
        ":remote_linux_platform": ":linux_simulator_app",
        "//conditions:default": ":app",
    }),
    tags = ["manual"],
)
