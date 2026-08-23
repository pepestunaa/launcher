const windows = @import("std").os.windows;
pub const HANDLE = windows.HANDLE;
pub const HMODULE = windows.HMODULE;
pub const LPWSTR = windows.LPWSTR;

pub const MB_OK: u32 = 0x00000000;
pub const MB_ICONERROR: u32 = 0x00000010;

//

pub const PROC = opaque {};

pub extern "kernel32" fn GetModuleHandleA(name: ?[*:0]const u8) callconv(.winapi) ?*HMODULE;
pub extern "kernel32" fn LoadLibraryA(lib_file_name: [*:0]const u8) callconv(.winapi) ?*HMODULE;
pub extern "kernel32" fn GetProcAddress(module: *HMODULE, proc_name: [*:0]const u8) callconv(.winapi) ?*PROC;
pub extern "kernel32" fn GetCommandLineW() callconv(.winapi) LPWSTR;
pub extern "kernel32" fn FreeConsole() callconv(.winapi) void;
pub extern "kernel32" fn AllocConsole() callconv(.winapi) void;
pub extern "user32" fn MessageBoxA(window: ?*anyopaque, text: [*:0]const u8, caption: [*:0]const u8, flags: u32) callconv(.winapi) i32;
