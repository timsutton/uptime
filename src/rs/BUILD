load("@crates//uptime:data.bzl", "aliases", "all_crate_deps")
load("@rules_rs//rs:rust_binary.bzl", "rust_binary")

rust_binary(
    name = "uptime",
    srcs = ["uptime.rs"],
    aliases = aliases(),
    deps = all_crate_deps(normal = True),
)
