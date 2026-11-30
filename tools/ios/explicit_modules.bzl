"""Build the simulator SDK modules as individually cacheable Linux actions."""

# Clang records the absolute paths of imported modules in each PCM, taking the
# working directory from PWD. This spelling resolves in every action's directory.
# (-fmodule-file-home-is-cwd, which rules_swift uses, crashes Swift 6.4.1 while
# loading SDK framework modules that have umbrella headers.)
RELOCATABLE_ENV = {"PWD": "/proc/self/cwd"}

def _sdk_modules_impl(ctx):
    compiler = ctx.executable.compiler
    resources = ctx.file.resources
    settings = ctx.file.settings
    common = depset([resources], transitive = [ctx.attr.sdk.files, ctx.attr.compiler_inputs.files])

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
        inputs = depset([compiler, topology, ctx.file.imports], transitive = [common]),
        outputs = params.values() + [manifest],
        mnemonic = "ScanSimulatorSDK",
    )

    closure = {}
    for name in ctx.attr.order:
        inputs = [closure[dep] for dep in ctx.attr.graph[name]]
        ctx.actions.run(
            executable = compiler,
            arguments = ["-frontend", "@" + params[name].path],
            inputs = depset([params[name]], transitive = inputs + [common]),
            outputs = [outputs[name]],
            env = RELOCATABLE_ENV,
            mnemonic = "CompileSimulatorPCM" if name.endswith(".pcm") else "CompileSimulatorSwiftModule",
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
        "planner": attr.label(executable = True, cfg = "exec"),
        "resources": attr.label(allow_single_file = True),
        "sdk": attr.label(),
        "settings": attr.label(allow_single_file = True),
        "triple": attr.string(),
    },
)
