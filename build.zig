const std = @import("std");
const Build = std.Build;

//

pub fn build(b: *Build) void {
    const optimize = b.standardOptimizeOption(.{});
    const target = b.standardTargetOptions(.{
        .default_target = .{
            .os_tag = .windows,
            .cpu_arch = .x86_64,
        },
    });

    const package = @import("build.zig.zon");
    const build_options = b.addOptions();
    build_options.addOption([]const u8, "version", package.version);

    const exe = b.addExecutable(.{
        .name = "StellaSora.patched",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    exe.root_module.addOptions("build_options", build_options);

    exe.root_module.addObjectFile(.{
        .src_path = .{
            .owner = b,
            .sub_path = "./assets/IconGroup103.res",
        },
    });

    b.installArtifact(exe);
}
