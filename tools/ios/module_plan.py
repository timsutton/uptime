"""Turn the Linux Swift dependency scanner's commands into frontend response files."""

import json
import subprocess
import sys
from pathlib import Path


def main():
    topology, modules_dir, params_dir, manifest = map(Path, sys.argv[1:5])
    expected = json.loads(topology.read_text())
    scan = subprocess.run(sys.argv[5:], stdout=subprocess.PIPE, check=True)
    nodes = json.loads(scan.stdout)["modules"][2:]
    entries = []
    outputs = {}
    jobs = []
    suffixes = {"clang": ".pcm", "swift": ".swiftmodule"}
    for header, node in zip(nodes[::2], nodes[1::2]):
        ((kind, name),) = header.items()
        details = node["details"][kind]
        output = modules_dir / (name + suffixes[kind])
        deps = node["directDependencies"] + details.get("swiftOverlayDependencies", [])
        required = {n + suffixes[k] for dep in deps for k, n in dep.items()}
        if output.name not in expected or required.difference(expected[output.name]):
            raise ValueError(
                f"Linux scanner found undeclared SDK dependencies for {output.name}"
            )
        outputs[node["modulePath"]] = str(output)
        jobs.append((output.name, details["commandLine"]))
        entry = {"moduleName": name, "isSystem": True}
        if kind == "swift":
            entry.update(modulePath=str(output), isFramework=details["isFramework"])
        else:
            entry.update(
                clangModulePath=str(output), clangModuleMapPath=details["moduleMapPath"]
            )
        entries.append(entry)

    # Scanner jobs use context-hashed filenames. Bazel already keys each
    # action by compiler, SDK, flags, and dependencies, and names its outputs.
    missing = set(expected).difference(Path(path).name for path in outputs.values())
    if missing:
        raise ValueError(
            f"Linux scanner did not find expected SDK modules: {sorted(missing)}"
        )
    cwd = str(Path.cwd())
    for name, command in jobs:
        arguments = []
        if command[0] != "-frontend":
            raise ValueError(f"Unexpected Swift scanner command for {name}")
        # Each remote action may run in a different directory. This is
        # rules_swift's relocatable PCM configuration, minus
        # -fmodule-file-home-is-cwd (see RELOCATABLE_ENV).
        if name.endswith(".pcm"):
            for flag in [
                "-working-directory",
                ".",
                "-fno-modules-check-relocated",
                "-fmodules-hash-content",
                "-fmodules-embed-all-files",
                "-fno-implicit-module-maps",
            ]:
                command.extend(["-Xcc", flag])
        for arg in command[1:]:
            arg = arg.replace(cwd + "/", "")
            if arg == cwd:
                arg = "."
            prefix, sep, path = arg.rpartition("=")
            arg = prefix + sep + outputs.get(path, path)
            arguments.append('"' + arg.replace("\\", "\\\\").replace('"', '\\"') + '"')
        (params_dir / (name + ".rsp")).write_text("\n".join(arguments) + "\n")
    manifest.write_text(json.dumps(entries).replace(cwd + "/", ""))


if __name__ == "__main__":
    main()
