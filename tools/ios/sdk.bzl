"""Expose the iOS Simulator SDK and compiler runtime to Linux build actions."""

def _simulator_sdk_impl(ctx):
    developer_dir = ctx.getenv("IOS_DEVELOPER_DIR")
    if not developer_dir:
        fail("Pass --repo_env=IOS_DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer")

    sdk = ctx.path(developer_dir).get_child("Platforms/iPhoneSimulator.platform/Developer/SDKs/iPhoneSimulator.sdk")
    ctx.symlink(sdk, "sdk")
    settings = json.decode(ctx.read(sdk.get_child("SDKSettings.json")))
    ctx.file("version.txt", settings["Version"] + "\n")

    clang = ctx.path(developer_dir).get_child("Toolchains/XcodeDefault.xctoolchain/usr/lib/clang")

    # Xcode exposes the same Clang resources under major and full version names.
    runtimes = {}
    for entry in clang.readdir():
        runtime = entry.get_child("lib/darwin/libclang_rt.iossim.a")
        if runtime.exists:
            runtimes[str(runtime.realpath)] = runtime
    if len(runtimes) != 1:
        fail("Expected one iOS Simulator compiler runtime under {}".format(clang))
    ctx.symlink(runtimes.values()[0], "libclang_rt.iossim.a")
    ctx.file("BUILD.bazel", """
package(default_visibility = ["//visibility:public"])
exports_files(["sdk/SDKSettings.json", "version.txt", "libclang_rt.iossim.a"])
filegroup(name = "files", srcs = glob(["sdk/**"]))
""")

simulator_sdk = repository_rule(
    implementation = _simulator_sdk_impl,
    local = True,
)
