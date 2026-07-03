const std = @import("std");
const windows = std.os.windows;

pub const MOD_ALT = 0x0001;
pub const MOD_CONTROL = 0x0002;
pub const MOD_NOREPEAT = 0x4000;
pub const MOD_SHIFT = 0x0004;
pub const MOD_WIN = 0x0008;

pub const WM_HOTKEY = 0x0312;

pub extern fn RegisterHotKey(hWnd: ?windows.HWND, id: c_int, fsModifiers: c_uint, vk: c_int) callconv(.winapi) windows.BOOL;

pub extern fn UnregisterHotKey(hWnd: ?windows.HWND, id: c_int) callconv(.winapi) windows.BOOL;

pub extern fn SetConsoleCtrlHandler(handlerRoutine: *anyopaque, add: windows.BOOL) callconv(.winapi) windows.BOOL;

pub const WPARAM = usize;
pub const LPARAM = windows.LPARAM;

pub const POINT = extern struct {
    x: windows.LONG,
    y: windows.LONG,
};

pub const MSG = extern struct {
    hwnd: ?windows.HWND,
    message: c_uint,
    wParam: WPARAM,
    lParam: LPARAM,
    time: windows.DWORD,
    pt: POINT,
    lPrivate: windows.DWORD,
};

pub extern fn GetMessageW(lpMsg: *MSG, hWnd: ?windows.HWND, wMsgFilterMin: c_uint, wMsgFilterMax: c_uint) callconv(.winapi) c_int;

pub const MIN_KELVIN = 1200; // maximum warmth
pub const MAX_KELVIN = 6500; // neutral (no tint)

pub const HKEY = windows.HANDLE;
pub const REGSAM = windows.DWORD;

pub const HKEY_CURRENT_USER: HKEY = @ptrFromInt(0x80000001);

pub const KEY_READ: REGSAM = 0x20019;
pub const KEY_SET_VALUE: REGSAM = 0x0002;
pub const REG_BINARY: windows.DWORD = 3;
pub const ERROR_SUCCESS: windows.LONG = 0;
pub const ERROR_MORE_DATA: windows.LONG = 234;

pub extern "advapi32" fn RegOpenKeyExW(
    hKey: HKEY,
    lpSubKey: ?[*:0]const u16,
    ulOptions: windows.DWORD,
    samDesired: REGSAM,
    phkResult: *HKEY,
) callconv(.winapi) windows.LONG;

pub extern "advapi32" fn RegQueryValueExW(
    hKey: HKEY,
    lpValueName: ?[*:0]const u16,
    lpReserved: ?*windows.DWORD,
    lpType: ?*windows.DWORD,
    lpData: ?[*]u8,
    lpcbData: ?*windows.DWORD,
) callconv(.winapi) windows.LONG;

pub extern "advapi32" fn RegSetValueExW(
    hKey: HKEY,
    lpValueName: ?[*:0]const u16,
    Reserved: windows.DWORD,
    dwType: windows.DWORD,
    lpData: [*]const u8,
    cbData: windows.DWORD,
) callconv(.winapi) windows.LONG;

pub extern "advapi32" fn RegCloseKey(hKey: HKEY) callconv(.winapi) windows.LONG;
const STATE_SUBKEY = blk: {
    @setEvalBranchQuota(10000);
    break :blk std.unicode.utf8ToUtf16LeStringLiteral(
        "Software\\Microsoft\\Windows\\CurrentVersion\\CloudStore\\Store\\DefaultAccount\\Current\\" ++
            "default$windows.data.bluelightreduction.bluelightreductionstate\\" ++
            "windows.data.bluelightreduction.bluelightreductionstate",
    );
};

const SETTINGS_SUBKEY = blk: {
    @setEvalBranchQuota(10000);
    break :blk std.unicode.utf8ToUtf16LeStringLiteral(
        "Software\\Microsoft\\Windows\\CurrentVersion\\CloudStore\\Store\\DefaultAccount\\Current\\" ++
            "default$windows.data.bluelightreduction.settings\\" ++
            "windows.data.bluelightreduction.settings",
    );
};

// There is no public API for night light — Windows only exposes it through
// these CloudStore registry blobs, which are serialized settings objects.
// We don't parse the whole structure; we just pull out the values we need with
// a base-128 varint reader (the integer encoding the blob actually uses).

const MAGIC = [_]u8{ 0x43, 0x42, 0x01, 0x00 }; // "CB" + version, starts every blob

// The data section holds tag-prefixed fields whose presence (and therefore
// offsets) vary between machines and settings, so nothing after the prologue
// can be addressed by fixed offset. The night-time color temperature is the
// field tagged 0xcf 0x28, holding Kelvin as a zigzag- then VLQ-encoded
// integer (format reverse-engineered in github.com/Enyium/sem-reg-rs).
const TEMP_TAG = [_]u8{ 0xcf, 0x28 };

// Prologue (19 bytes) + inner magic (4 bytes); fields start here.
const DATA_START = 23;

// The timestamp lives in the first record at offsets 10..15. Windows re-applies
// night light whenever this value grows, so we don't need a real clock — just a
// monotonic increment (see bumpTimestamp).
const TS_START = 10;
const TS_END = 15;

// CloudStore "Data" blobs are small serialized settings objects; this is
// comfortably larger than any observed size.
const BLOB_BUF_SIZE = 512;

/// Read the "Data" REG_BINARY blob from `subkey` under HKCU into `buf`, and
/// verify it starts with the expected CloudStore header.
fn readBlob(subkey: [*:0]const u16, buf: []u8) ![]u8 {
    var hkey: HKEY = undefined;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, subkey, 0, KEY_READ, &hkey) != ERROR_SUCCESS)
        return error.OpenKeyFailed;
    defer _ = RegCloseKey(hkey);

    const value_name = std.unicode.utf8ToUtf16LeStringLiteral("Data");
    var size: windows.DWORD = @intCast(buf.len);
    if (RegQueryValueExW(hkey, value_name, null, null, buf.ptr, &size) != ERROR_SUCCESS)
        return error.QueryValueFailed;

    const blob = buf[0..size];
    if (blob.len < MAGIC.len or !std.mem.eql(u8, blob[0..MAGIC.len], &MAGIC))
        return error.BadMagic;
    return blob;
}

/// Write `blob` back to the "Data" value of `subkey` under HKCU.
fn writeBlob(subkey: [*:0]const u16, blob: []const u8) !void {
    var hkey: HKEY = undefined;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, subkey, 0, KEY_SET_VALUE, &hkey) != ERROR_SUCCESS)
        return error.OpenKeyFailed;
    defer _ = RegCloseKey(hkey);

    const value_name = std.unicode.utf8ToUtf16LeStringLiteral("Data");
    if (RegSetValueExW(hkey, value_name, 0, REG_BINARY, blob.ptr, @intCast(blob.len)) != ERROR_SUCCESS)
        return error.SetValueFailed;
}

/// Make the blob's timestamp strictly larger so Windows re-reads it. We just
/// increment the first byte in the timestamp region that isn't already 0xff —
/// that always increases the little-endian value without needing carry logic.
fn bumpTimestamp(blob: []u8) void {
    for (blob[TS_START..TS_END]) |*b| {
        if (b.* != 0xff) {
            b.* += 1;
            return;
        }
    }
}

/// Locate the temperature field's value bytes: the two VLQ bytes following
/// the 0xcf 0x28 tag. Returns null when the blob has no temperature field
/// (Windows then uses its own default; adjusting the slider once in Settings
/// makes it appear).
fn findTempValue(blob: []u8) ?usize {
    const tag = std.mem.indexOfPos(u8, blob, DATA_START, &TEMP_TAG) orelse return null;
    const pos = tag + TEMP_TAG.len;
    // Kelvin in 1200..6500 zigzag-encodes to 2400..13000, which is always a
    // two-byte VLQ: a continuation byte (bit 7 set) then a final byte.
    if (pos + 2 > blob.len or blob[pos] & 0x80 == 0 or blob[pos + 1] & 0x80 != 0)
        return null;
    return pos;
}

/// True when night light is currently active. The state blob marks this with
/// the bytes 0x10 0x00 directly after the inner header; when inactive the
/// field is simply absent.
pub fn isEnabled() !bool {
    var buf: [BLOB_BUF_SIZE]u8 = undefined;
    const blob = try readBlob(STATE_SUBKEY, &buf);
    return blob.len > DATA_START + 1 and blob[DATA_START] == 0x10 and blob[DATA_START + 1] == 0x00;
}

/// Current color temperature in Kelvin.
pub fn getTemperature() !u16 {
    var buf: [BLOB_BUF_SIZE]u8 = undefined;
    const blob = try readBlob(SETTINGS_SUBKEY, &buf);
    const pos = findTempValue(blob) orelse return error.TempFieldMissing;
    const zigzag = @as(u32, blob[pos] & 0x7f) | (@as(u32, blob[pos + 1]) << 7);
    return @intCast(zigzag / 2);
}

/// Set the color temperature in Kelvin and write it back to the registry.
pub fn setTemperature(kelvin: u16) !void {
    if (kelvin < MIN_KELVIN or kelvin > MAX_KELVIN) return error.OutOfRange;

    var buf: [BLOB_BUF_SIZE]u8 = undefined;
    const blob = try readBlob(SETTINGS_SUBKEY, &buf);
    const pos = findTempValue(blob) orelse return error.TempFieldMissing;

    const zigzag = @as(u32, kelvin) * 2;
    blob[pos] = @intCast((zigzag & 0x7f) | 0x80);
    blob[pos + 1] = @intCast(zigzag >> 7);

    bumpTimestamp(blob);
    try writeBlob(SETTINGS_SUBKEY, blob);
}
