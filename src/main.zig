const std = @import("std");
const Io = std.Io;

const nightlight = @import("nightlight");

var end: bool = false;

// Hotkey ids (delivered in MSG.wParam for WM_HOTKEY).
const HK_WARMER = 0; // Ctrl+Alt+Z: lower the temperature
const HK_COOLER = 1; // Ctrl+Alt+C: raise the temperature

const STEP_KELVIN = 200;

fn sigintHandler(sig: c_int) callconv(.c) void {
    _ = sig;
    std.debug.print("SIGINT received - Shutting down...\n", .{});
    end = true;
}

fn adjustTemp(delta: i32) !void {
    const current: i32 = try nightlight.getTemperature();
    const next = std.math.clamp(current + delta, nightlight.MIN_KELVIN, nightlight.MAX_KELVIN);
    try nightlight.setTemperature(@intCast(next));
    std.debug.print("temp {}K -> {}K (night light enabled={})\n", .{ current, next, try nightlight.isEnabled() });
}

pub fn main(init: std.process.Init) !void {
    _ = init;
    const fn_ptr: *anyopaque = @constCast(&sigintHandler);
    _ = nightlight.SetConsoleCtrlHandler(fn_ptr, std.os.windows.BOOL.TRUE);

    const mods = nightlight.MOD_ALT | nightlight.MOD_CONTROL;
    if (nightlight.RegisterHotKey(null, HK_WARMER, mods, 'Z') == .FALSE or
        nightlight.RegisterHotKey(null, HK_COOLER, mods, 'C') == .FALSE)
    {
        std.debug.print("RegisterHotKey failed: {}\n", .{std.os.windows.GetLastError()});
        return;
    }
    std.debug.print("Registered hotkeys: Ctrl+Alt+Z (warmer), Ctrl+Alt+C (cooler)\n", .{});
    defer _ = nightlight.UnregisterHotKey(null, HK_WARMER);
    defer _ = nightlight.UnregisterHotKey(null, HK_COOLER);

    while (!end) {
        var msg: nightlight.MSG = undefined;
        _ = nightlight.GetMessageW(&msg, null, 0, 0);
        if (msg.message == nightlight.WM_HOTKEY) {
            const delta: i32 = switch (msg.wParam) {
                HK_WARMER => -STEP_KELVIN,
                HK_COOLER => STEP_KELVIN,
                else => continue,
            };
            adjustTemp(delta) catch |err| switch (err) {
                error.TempFieldMissing => std.debug.print(
                    "temperature field absent from settings blob - move the night light strength slider once in Windows Settings, then retry\n",
                    .{},
                ),
                else => std.debug.print("adjustTemp failed: {}\n", .{err}),
            };
        }
    }
}
