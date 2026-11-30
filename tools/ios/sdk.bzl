"""Expose the iOS Simulator SDK and compiler runtime to Linux build actions."""

_IMPORTS = Label("//tools/ios:sdk_imports.swift")
MINIMUM_IOS_VERSION = "18.0"

_SDK = "Platforms/iPhoneSimulator.platform/Developer/SDKs/iPhoneSimulator.sdk"

def _artifact(module):
    kind, name = module.items()[0]
    return name + {"clang": ".pcm", "swift": ".swiftmodule"}[kind]

def _module_graph(ctx, sdk, developer_dir, triple):
    # Bazel needs the SDK import graph before it can register module actions.
    # Scan just our imports with the selected Xcode at repository setup.
    ctx.watch(ctx.path(_IMPORTS))
    if ctx.os.name == "linux":
        # A Linux client can stage the SDK and runtime without a runnable Xcode.
        compiler_repo = "@swift_toolchain_ubuntu22.04-aarch64" if ctx.os.arch in ["aarch64", "arm64"] else "@swift_toolchain_ubuntu22.04"
        compiler = ctx.path(Label(compiler_repo + "//:usr/bin/swiftc"))
        args = [str(compiler), "-I", str(sdk.get_child("usr/lib/swift/shims"))]
    else:
        args = [developer_dir + "/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"]
    result = ctx.execute(args + [
        "-scan-dependencies",
        "-sdk",
        str(sdk),
        "-target",
        triple,
        "-module-name",
        "SimulatorImports",
        str(ctx.path(_IMPORTS)),
    ])
    if result.return_code:
        fail("Scanning simulator imports failed: " + result.stderr)
    nodes = json.decode(result.stdout)["modules"]
    graph = {}
    for i in range(2, len(nodes), 2):
        kind = nodes[i].keys()[0]
        node = nodes[i + 1]
        deps = node["directDependencies"] + node["details"][kind].get("swiftOverlayDependencies", [])
        graph[_artifact(nodes[i])] = [_artifact(dep) for dep in deps]
    visited = {}
    for _ in graph:
        for name, deps in graph.items():
            if name not in visited and all([dep in visited for dep in deps]):
                visited[name] = True
        if len(visited) == len(graph):
            break
    if len(visited) != len(graph):
        fail("Incomplete simulator SDK module graph")
    return graph, visited.keys()

def _developer_dir(ctx):
    developer_dir = ctx.getenv("IOS_DEVELOPER_DIR") or ctx.getenv("DEVELOPER_DIR")
    if developer_dir:
        return developer_dir
    if ctx.os.name == "mac os x":
        # Fetch again after `xcode-select --switch`. Bazel doesn't notice a
        # watched symlink to a directory changing, only a file read through it.
        ctx.watch("/var/db/xcode_select_link/%s/SDKSettings.json" % _SDK)
        result = ctx.execute(["/usr/bin/xcode-select", "--print-path"])
        if result.return_code == 0:
            return result.stdout.strip()
    fail("Pass --repo_env=IOS_DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer")

def _simulator_sdk_impl(ctx):
    developer_dir = _developer_dir(ctx)
    sdk = ctx.path(developer_dir).get_child(_SDK)
    if not sdk.exists:
        fail("No iPhoneSimulator SDK under {}. Select an Xcode that has one, or set IOS_DEVELOPER_DIR.".format(developer_dir))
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
    triple = "arm64-apple-ios%s-simulator" % settings["Version"]
    graph, order = _module_graph(ctx, sdk, developer_dir, triple)
    ctx.file("BUILD.bazel", """
load("@@//tools/ios:explicit_modules.bzl", "sdk_modules")
package(default_visibility = ["//visibility:public"])
exports_files(["sdk/SDKSettings.json", "version.txt", "libclang_rt.iossim.a"])
filegroup(name = "files", srcs = glob(["sdk/**"]))
sdk_modules(
    name = "modules",
    graph = %r,
    order = %r,
    triple = %r,
    imports = "@@//tools/ios:sdk_imports.swift",
    resources = "@@//tools/swift:macos_swift_resources",
    planner = "@@//tools/ios:module_plan",
    sdk = ":files",
    settings = "sdk/SDKSettings.json",
    compiler = "%s",
    compiler_inputs = "%s",
    exec_compatible_with = ["@platforms//os:linux", "@platforms//cpu:x86_64"],
)
filegroup(name = "module_map", srcs = [":modules"], output_group = "manifest")
""" % (graph, order, triple, Label("@swift_toolchain_ubuntu22.04//:usr/bin/swiftc"), Label("@swift_toolchain_ubuntu22.04//:swift_sdk_compiler_inputs")))

simulator_sdk = repository_rule(
    implementation = _simulator_sdk_impl,
    local = True,
)
