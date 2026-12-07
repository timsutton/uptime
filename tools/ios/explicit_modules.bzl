"""Build the simulator SDK modules as individually cacheable Linux actions."""

def _sdk_modules_impl(ctx):
    compiler = ctx.executable.compiler
    resources = ctx.file.resources
    settings = ctx.file.settings
    compiler_common = depset([resources], transitive = [ctx.attr.compiler_inputs.files])
    scan_common = depset(transitive = [ctx.attr.scan_sdk.files, compiler_common])
    pcm_common = depset(transitive = [ctx.attr.pcm_sdk.files, compiler_common])
    swift_common = depset(transitive = [ctx.attr.swift_sdk.files, compiler_common])
    swift_interfaces = {
        module: target.files
        for target, module in ctx.attr.swift_interfaces.items()
    }

    # Publish each compiler command as a separate response file so downstream
    # cache keys depend only on the arguments for that particular module.
    outputs = {name: ctx.actions.declare_file("modules/" + name) for name in ctx.attr.graph}
    params = {name: ctx.actions.declare_file("params/" + name + ".rsp") for name in outputs}
    manifest = ctx.actions.declare_file("sdk-module-map.json")
    topology = ctx.actions.declare_file("module-edges.json")
    ctx.actions.write(topology, json.encode(ctx.attr.graph))
    ctx.actions.run(
        executable = ctx.attr.planner[DefaultInfo].files_to_run,
        arguments = [
            topology.path,
            outputs.values()[0].dirname,
            params.values()[0].dirname,
            manifest.path,
            compiler.path,
            "-scan-dependencies",
            "-module-name",
            "SimulatorImports",
            "-sdk",
            settings.dirname,
            "-target",
            ctx.attr.triple,
            "-resource-dir",
            resources.path,
            "-I",
            settings.dirname + "/usr/lib/swift/shims",
            "-module-cache-path",
            "sdk-module-cache",
            ctx.file.imports.path,
        ],
        inputs = depset([compiler, topology, ctx.file.imports], transitive = [scan_common]),
        outputs = params.values() + [manifest],
        mnemonic = "ScanSimulatorSDK",
    )

    closure = {}
    for name in ctx.attr.order:
        inputs = [closure[dep] for dep in ctx.attr.graph[name]]
        is_pcm = name.endswith(".pcm")
        if is_pcm:
            sdk_inputs = [pcm_common]
        elif name in swift_interfaces:
            sdk_inputs = [swift_common, swift_interfaces[name]]
        else:
            sdk_inputs = [scan_common]
        ctx.actions.run(
            executable = compiler,
            arguments = ["-frontend", "@" + params[name].path],
            inputs = depset([params[name]], transitive = inputs + sdk_inputs),
            outputs = [outputs[name]],
            mnemonic = "CompileSimulatorPCM" if is_pcm else "CompileSimulatorSwiftModule",
            progress_message = "Compiling simulator SDK module " + name,
        )
        closure[name] = depset([outputs[name]], transitive = inputs)

    return [
        DefaultInfo(files = depset(outputs.values() + [manifest])),
        OutputGroupInfo(manifest = depset([manifest])),
    ]

sdk_modules = rule(
    implementation = _sdk_modules_impl,
    attrs = {
        "compiler": attr.label(executable = True, cfg = "exec", allow_files = True),
        "compiler_inputs": attr.label(cfg = "exec"),
        "graph": attr.string_list_dict(),
        "imports": attr.label(allow_single_file = True),
        "order": attr.string_list(),
        "pcm_sdk": attr.label(),
        "planner": attr.label(executable = True, cfg = "exec"),
        "resources": attr.label(allow_single_file = True),
        "scan_sdk": attr.label(),
        "settings": attr.label(allow_single_file = True),
        "swift_interfaces": attr.label_keyed_string_dict(allow_files = True),
        "swift_sdk": attr.label(),
        "triple": attr.string(),
    },
)
