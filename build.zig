const std = @import("std");

fn addTest(
    b: *std.Build,
    root: *std.Build.Module,
    test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.Optimize,
    comptime step: []const u8,
    comptime desc: []const u8,
) void {
    const unit = b.addExecutable(.{
        .name = step,
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/" ++ step ++ "/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "frame", .module = root },
            },
        }),
    });

    b.installArtifact(unit);

    const run_step = b.step(step, desc);
    const run_cmd = b.addRunArtifact(unit);
    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();

    const exe_tests = b.addTest(.{
        .root_module = unit.root_module,
    });
    const run_exe_tests = b.addRunArtifact(exe_tests);

    const singular_test_step = b.step("test-" ++ step, "Run tests");
    singular_test_step.dependOn(&run_exe_tests.step);

    test_step.dependOn(&run_exe_tests.step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    // It's also possible to define more custom flags to toggle optional features
    // of this build script using `b.option()`. All defined flags (including
    // target and optimize options) will be listed when running `zig build --help`
    // in this directory.

    const mod = b.addModule("frame", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .link_libc = true,
    });

    const mod_tests = b.addTest(.{
        .root_module = mod,
    });

    // A run step that will run the test executable.
    const run_mod_tests = b.addRunArtifact(mod_tests);

    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_mod_tests.step);

    addTest(b, mod, test_step, target, optimize, "simple", "A simple test");
    addTest(b, mod, test_step, target, optimize, "shm_draw", "SHM software rendering and CSD example");

    const scanner = b.addExecutable(.{
        .name = "wl-scanner",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/wl_scanner.zig"),
            .target = b.graph.host,
            .optimize = .ReleaseFast,
        }),
    });
    const gen_cmd = b.addRunArtifact(scanner);
    gen_cmd.addArgs(&.{
        "--out",
        "src/platform/wayland/protocols.zig",
        "protocols/core/wayland.xml",
        "protocols/stable/xdg-shell.xml",
        "protocols/stable/viewporter.xml",
        "protocols/stable/tablet-v2.xml",
        "protocols/staging/xdg-activation-v1.xml",
        "protocols/staging/xdg-dialog-v1.xml",
        "protocols/staging/fractional-scale-v1.xml",
        "protocols/staging/cursor-shape-v1.xml",
        "protocols/staging/tearing-control-v1.xml",
        "protocols/staging/color-management-v1.xml",
        "protocols/unstable/xdg-decoration-unstable-v1.xml",
        "protocols/unstable/relative-pointer-unstable-v1.xml",
        "protocols/unstable/pointer-constraints-unstable-v1.xml",
        "protocols/unstable/pointer-gestures-unstable-v1.xml",
        "protocols/unstable/primary-selection-unstable-v1.xml",
        "protocols/unstable/idle-inhibit-unstable-v1.xml",
        "protocols/unstable/keyboard-shortcuts-inhibit-unstable-v1.xml",
        "protocols/unstable/text-input-unstable-v3.xml",
        "protocols/wlr/wlr-layer-shell-unstable-v1.xml",
    });
    const gen_step = b.step("gen-protocols", "Regenerate src/platform/wayland/protocols.zig from vendored XMLs");
    gen_step.dependOn(&gen_cmd.step);
}
