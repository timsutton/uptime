"""Expose the iOS Simulator SDK and compiler runtime to Linux build actions."""

_IMPORTS = Label("//tools/ios:sdk_imports.swift")
MINIMUM_IOS_VERSION = "18.0"

def _artifact(module):
    kind, name = module.items()[0]
    return name + {"clang": ".pcm", "swift": ".swiftmodule"}[kind]

def _sdk_rel(path, prefixes):
    if not path:
        return None
    for prefix in prefixes:
        if path.startswith(prefix):
            return path[len(prefix):]
    return None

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
    prefixes = [str(sdk.realpath) + "/", str(sdk) + "/"]
    graph = {}
    frameworks = {}
    subframeworks = {}
    usr_swift_modules = {}
    module_maps = {}
    swift_interfaces = {}
    link_libs = {}
    for i in range(2, len(nodes), 2):
        kind = nodes[i].keys()[0]
        artifact = _artifact(nodes[i])
        node = nodes[i + 1]
        details = node["details"][kind]
        deps = node["directDependencies"] + details.get("swiftOverlayDependencies", [])
        graph[artifact] = [_artifact(dep) for dep in deps]

        if kind == "clang":
            mm = _sdk_rel(details.get("moduleMapPath"), prefixes)
            if mm:
                module_maps["sdk/" + mm] = True
        else:
            iface = _sdk_rel(details.get("moduleInterfacePath"), prefixes)
            if iface:
                swift_interfaces["sdk/" + iface] = artifact

        for link in node.get("linkLibraries", []):
            link_name = link.get("linkName")
            if not link_name:
                continue
            if link.get("isFramework"):
                frameworks["System/Library/Frameworks/%s.framework" % link_name] = True
                subframeworks["System/Library/SubFrameworks/%s.framework" % link_name] = True
            else:
                link_libs[link_name] = True

        paths = [details.get("moduleMapPath"), details.get("moduleInterfacePath")] + node.get("sourceFiles", [])
        for path in paths:
            rel = _sdk_rel(path, prefixes)
            if not rel:
                continue
            parts = rel.split("/")
            if len(parts) >= 4 and parts[0] == "System" and parts[1] == "Library":
                if parts[2] == "Frameworks":
                    frameworks["/".join(parts[:4])] = True
                elif parts[2] == "SubFrameworks":
                    subframeworks["/".join(parts[:4])] = True
            elif len(parts) >= 4 and parts[0] == "usr" and parts[1] == "lib" and parts[2] == "swift":
                if parts[3].endswith(".swiftmodule"):
                    usr_swift_modules["/".join(parts[:4])] = True

    visited = {}
    for _ in graph:
        for name, deps in graph.items():
            if name not in visited and all([dep in visited for dep in deps]):
                visited[name] = True
        if len(visited) == len(graph):
            break
    if len(visited) != len(graph):
        fail("Incomplete simulator SDK module graph")
    return struct(
        graph = graph,
        order = visited.keys(),
        frameworks = sorted(frameworks.keys()),
        subframeworks = sorted(subframeworks.keys()),
        usr_swift_modules = sorted(usr_swift_modules.keys()),
        module_maps = sorted(module_maps.keys()),
        swift_interfaces = swift_interfaces,
        link_libs = sorted(link_libs.keys()),
    )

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
    triple = "arm64-apple-ios%s-simulator" % settings["Version"]
    scan = _module_graph(ctx, sdk, developer_dir, triple)
    framework_dirs = scan.frameworks + scan.subframeworks
    pcm_globs = [
        "sdk/usr/include/**",
        "sdk/usr/lib/swift/shims/**",
        "sdk/usr/lib/swift/*.modulemap",
        "sdk/usr/lib/swift/*.apinotes",
    ] + ["sdk/%s/**" % d for d in framework_dirs]
    pcm_excludes = [
        "sdk/usr/include/c++/**",
        "**/*.tbd",
        "**/*.swiftmodule/**",
        "**/*.swiftdoc",
        "**/*.swiftsourceinfo",
        "**/*.f90",
        "**/*.dylib",
        "**/*.metallib",
    ]
    scan_swift_globs = [
        "sdk/usr/lib/swift/*.swiftoverlay",
    ] + ["sdk/%s/**" % m for m in scan.usr_swift_modules] + [
        "sdk/%s/**/*.swiftmodule/**" % d
        for d in framework_dirs
    ]
    scan_swift_excludes = [
        "**/*.swiftdoc",
        "**/*.swiftsourceinfo",
        "**/*.private.swiftinterface",
        "**/*x86_64*",
    ]
    linker_globs = [
        "sdk/usr/lib/libSystem*.tbd",
        "sdk/usr/lib/libobjc*.tbd",
        "sdk/usr/lib/swift/libswiftCore.tbd",
        "sdk/usr/lib/swift/libswift_*.tbd",
    ] + [
        "sdk/usr/lib/swift/libswift%s.tbd" % m.split("/")[-1].removesuffix(".swiftmodule")
        for m in scan.usr_swift_modules
    ] + ["sdk/usr/lib/swift/lib%s.tbd" % lib for lib in scan.link_libs] + [
        "sdk/usr/lib/lib%s*.tbd" % lib
        for lib in scan.link_libs
    ] + ["sdk/%s/**/*.tbd" % d for d in framework_dirs]
    ctx.file("BUILD.bazel", """
load("@@//tools/ios:explicit_modules.bzl", "sdk_modules")
package(default_visibility = ["//visibility:public"])
exports_files(["sdk/SDKSettings.json", "version.txt", "libclang_rt.iossim.a"])
filegroup(
    name = "pcm_files",
    srcs = ["sdk/SDKSettings.json"] + glob(%r, exclude = %r, allow_empty = True),
)
filegroup(
    name = "scan_files",
    srcs = [":pcm_files"] + glob(%r, exclude = %r, allow_empty = True),
)
filegroup(
    name = "swift_files",
    srcs = ["sdk/SDKSettings.json"] + glob(["sdk/usr/lib/swift/shims/**"] + %r, allow_empty = True),
)
filegroup(
    name = "linker_files",
    srcs = ["sdk/SDKSettings.json"] + glob(%r, allow_empty = True),
)
sdk_modules(
    name = "modules",
    graph = %r,
    order = %r,
    triple = %r,
    imports = "@@//tools/ios:sdk_imports.swift",
    resources = "@@//tools/swift:macos_swift_resources",
    planner = "@@//tools/ios:module_plan",
    scan_sdk = ":scan_files",
    pcm_sdk = ":pcm_files",
    swift_sdk = ":swift_files",
    swift_interfaces = %r,
    settings = "sdk/SDKSettings.json",
    compiler = "%s",
    compiler_inputs = "%s",
    exec_compatible_with = ["@platforms//os:linux", "@platforms//cpu:x86_64"],
)
filegroup(name = "module_map", srcs = [":modules"], output_group = "manifest")
""" % (
        pcm_globs,
        pcm_excludes,
        scan_swift_globs,
        scan_swift_excludes,
        scan.module_maps,
        linker_globs,
        scan.graph,
        scan.order,
        triple,
        scan.swift_interfaces,
        Label("@swift_toolchain_ubuntu22.04//:usr/bin/swiftc"),
        Label("@swift_toolchain_ubuntu22.04//:swift_sdk_compiler_inputs"),
    ))

simulator_sdk = repository_rule(
    implementation = _simulator_sdk_impl,
    local = True,
)
