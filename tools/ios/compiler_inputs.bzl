"""Narrow rules_swift's toolchain inputs to what the simulator compiles need."""

_TOOLS = ["swiftc", "swift-frontend", "swift-plugin-server"]

def _is_needed(file):
    if file.dirname.endswith("/usr/bin"):
        return file.basename in _TOOLS
    if ".so" not in file.basename:
        return False
    return "/usr/lib/swift/host/" in file.path or file.dirname.endswith("/usr/lib/swift/linux")

def _compiler_inputs_impl(ctx):
    return [DefaultInfo(files = depset([f for f in ctx.files.srcs if _is_needed(f)]))]

# All of swift_sdk_compiler_inputs exceeds the Linux worker's 1 GiB file cache,
# which made a cold build over three times slower.
compiler_inputs = rule(
    implementation = _compiler_inputs_impl,
    attrs = {"srcs": attr.label_list(allow_files = True)},
)
