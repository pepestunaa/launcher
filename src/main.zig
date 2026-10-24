const std = @import("std");
const process = std.process;
const unicode = std.unicode;

const build_options = @import("build_options");
const config = @import("config.zon");
const debug = @import("debug.zig");
const Il2cpp = @import("Il2cpp.zig");
const Interception = @import("Interception.zig");
const winapi = @import("winapi.zig");

//

pub const std_options: std.Options = .{
    .log_level = .debug,
    .logFn = debug.log,
};

const log = std.log.scoped(.asterism);

const game_executable_name = unicode.utf8ToUtf16LeStringLiteral("StellaSora.exe");

const sdk_config_settings = std.fmt.comptimePrint(
    \\{{
    \\  "Version": "",
    \\  "Regions": {{
    \\    "En": {{
    \\      "Sdk_Url": "{s}",
    \\      "Sdk_Url_Lb": "{s}",
    \\      "Push_Sdk_Url": "{s}",
    \\      "Sdk_Pid": "US-NOVA",
    \\      "Brand": "Yostar",
    \\      "Ali": {{
    \\        "Log_Enable": 0,
    \\        "Auto_Detect_Enable": 0,
    \\        "Manual_Detect_Enable": 0,
    \\        "Log": {{
    \\          "Endpoint": "",
    \\          "Project": "",
    \\          "Logstore": "",
    \\          "Access_Key_Id": "",
    \\          "Access_Key_Secret": ""
    \\        }},
    \\        "Internet_Detection": {{
    \\          "Init": {{
    \\            "Secret_Key": "",
    \\            "Endpoint": "",
    \\            "Project": "",
    \\            "Access_Key_Id": "",
    \\            "Access_Key_Secret": ""
    \\          }},
    \\          "Internet_Url": "https://www.google.com",
    \\          "Auto_Url": {{
    \\            "HTTP": [],
    \\            "PING": [],
    \\            "TCPPING": [],
    \\            "MTR": [],
    \\            "DNS": []
    \\          }}
    \\        }}
    \\      }}
    \\    }}
    \\  }}
    \\}}
, .{ config.sdk_server_url, config.sdk_server_url, config.sdk_server_url });

//

var base: usize = 0;
var g_il2cpp: Il2cpp = undefined;

const GetModuleFileNameW = *const fn (?*winapi.HMODULE, [*]u16, u32) callconv(.winapi) u32;
var get_module_file_name_w: ?GetModuleFileNameW = null;

pub fn main(init: process.Init) u8 {
    _ = init;

    winapi.FreeConsole();
    debug.init();

    const unity_player = loadLibrary("UnityPlayer.dll");
    patchUnityDataPath() catch |err|
        fatal("Could not redirect Unity's data path: {t}", .{err});

    const thread = std.Thread.spawn(.{}, initPatches, .{}) catch |err|
        fatal("Could not start patch initialization: {t}", .{err});
    thread.detach();

    const UnityMain: *const fn (
        *winapi.HMODULE,
        ?*winapi.HMODULE,
        winapi.LPWSTR,
        i32,
    ) callconv(.c) void = @ptrCast(winapi.GetProcAddress(unity_player, "UnityMain"));

    UnityMain(winapi.GetModuleHandleA(null).?, null, winapi.GetCommandLineW(), 1);

    return 0;
}

fn patchUnityDataPath() !void {
    const kernel_base = winapi.GetModuleHandleA("KernelBase.dll") orelse
        return error.KernelBaseNotFound;
    const original_address = winapi.GetProcAddress(kernel_base, "GetModuleFileNameW") orelse
        return error.GetModuleFileNameWNotFound;
    const original: GetModuleFileNameW = @ptrCast(original_address);

    var executable_path: [std.os.windows.PATH_MAX_WIDE]u16 = undefined;
    const length = original(null, &executable_path, executable_path.len);
    if (length == 0 or length >= executable_path.len)
        return error.GetModuleFileNameWFailed;

    const path = executable_path[0..length];
    const name_start = (std.mem.lastIndexOfAny(u16, path, &.{ '\\', '/' }) orelse 0) + 1;
    if (std.mem.eql(u16, path[name_start..], game_executable_name))
        return;

    const preserved = try Interception.Preserved.replace(
        @intFromPtr(original_address),
        getModuleFileNameWReplacement,
        Interception.Trampoline.size,
    );
    get_module_file_name_w = @ptrFromInt(preserved.original_fn_entry);
}

fn getModuleFileNameWReplacement(
    module: ?*winapi.HMODULE,
    filename: [*]u16,
    size: u32,
) callconv(.winapi) u32 {
    const original = get_module_file_name_w orelse
        return 0;
    const length = original(module, filename, size);

    const main_module = winapi.GetModuleHandleA(null) orelse
        return length;
    if (module != main_module or length >= size)
        return length;

    const path = filename[0..length];
    const name_start = (std.mem.lastIndexOfAny(u16, path, &.{ '\\', '/' }) orelse 0) + 1;
    if (name_start + game_executable_name.len >= size)
        return length;

    const new_length = name_start + game_executable_name.len;
    @memcpy(filename[name_start..][0..game_executable_name.len], game_executable_name);
    if (new_length < length) @memset(filename[new_length..length], 0);
    filename[new_length] = 0;

    return @intCast(new_length);
}

fn initPatches() void {
    winapi.AllocConsole();

    base = @intFromPtr(loadLibrary("GameAssembly.dll"));

    log.info("{s}", .{build_options.version});

    const is_initialized: *u8 = @ptrFromInt(base + 0x72FFFF0);
    while (is_initialized.* == 0) {
        _ = std.os.windows.ntdll.NtDelayExecution(.FALSE, &@divTrunc((-50 * std.time.ns_per_ms), 100));
    }

    writePatch(
        "resource version check",
        0x112C760,
        &.{ 0x31, 0xC0, 0xC3 },
    ) catch {};

    g_il2cpp = .link(base);
    const domain: *const Il2cpp.Domain = .get(&g_il2cpp);

    if (Il2cpp.Assembly.open(&g_il2cpp, domain, "UnityEngine.CoreModule.dll")) |core_module| {
        if (Il2cpp.Class.fromName(
            &g_il2cpp,
            core_module.image(&g_il2cpp),
            "UnityEngine",
            "TextAsset",
        )) |text_asset| {
            TextAsset.init(text_asset, &g_il2cpp) catch |err| {
                log.err("UnityEngine.TextAsset could not be initialized: {t}", .{err});
            };

            if (Il2cpp.Method.fromName(
                &g_il2cpp,
                text_asset,
                "ToString",
                .zero,
            )) |text_asset_to_string| {
                replacePatch(
                    "UnityEngine.TextAsset.ToString",
                    text_asset_to_string.address(),
                    textAssetToStringReplacement,
                ) catch {};
            } else log.err("UnityEngine.TextAsset.ToString was not found", .{});
        } else log.err("UnityEngine.TextAsset was not found", .{});
    } else log.err("UnityEngine.CoreModule.dll was not found", .{});

    if (Il2cpp.Class.findInDomain(
        &g_il2cpp,
        domain,
        "",
        "ClientConfig",
    )) |client_config| {
        if (Il2cpp.Method.findFromName(
            &g_il2cpp,
            client_config,
            "get_ServerRootURL",
            .zero,
        )) |client_config_get_server_root_url| {
            replacePatch(
                "ClientConfig.get_ServerRootURL",
                client_config_get_server_root_url.address(),
                clientConfigGetServerRootUrlReplacement,
            ) catch {};
        } else log.err("ClientConfig.get_ServerRootURL was not found", .{});

        if (Il2cpp.Method.findFromName(
            &g_il2cpp,
            client_config,
            "GetBackupServerURL",
            .arity(1),
        )) |client_config_get_backup_server_url| {
            replacePatch(
                "ClientConfig.GetBackupServerURL",
                client_config_get_backup_server_url.address(),
                clientConfigGetBackupServerUrlReplacement,
            ) catch {};
        } else log.err("ClientConfig.GetBackupServerURL was not found", .{});

        if (Il2cpp.Method.findFromName(
            &g_il2cpp,
            client_config,
            "get_ServerMetaKey",
            .zero,
        )) |client_config_get_server_meta_key| {
            replacePatch(
                "ClientConfig.get_ServerMetaKey",
                client_config_get_server_meta_key.address(),
                clientConfigGetServerMetaKeyReplacement,
            ) catch {};
        } else log.err("ClientConfig.get_ServerMetaKey was not found", .{});

        if (Il2cpp.Method.findFromName(
            &g_il2cpp,
            client_config,
            "get_ServerGarbleKey",
            .zero,
        )) |client_config_get_server_garble_key| {
            replacePatch(
                "ClientConfig.get_ServerGarbleKey",
                client_config_get_server_garble_key.address(),
                clientConfigGetServerGarbleKeyReplacement,
            ) catch {};
        } else log.err("ClientConfig.get_ServerGarbleKey was not found", .{});
    } else log.err("ClientConfig was not found", .{});

    patchSdkPay(domain);
}

// The Yostar SDK's Steam pay never delivers its callback on a private
// server, which leaves the client's input block latched after a topup
// order. Instead of calling into Steam, the pay wrapper synthesizes the
// SDK's own success response (`YXSDK_OverSea.OnPayRespone` with
// `PayRet.R_CODE = 0`), which unblocks input and drives the order
// collect that delivers the purchase.
fn patchSdkPay(domain: *const Il2cpp.Domain) void {
    const pay_ret_class = Il2cpp.Class.findInDomain(
        &g_il2cpp,
        domain,
        "YoStar.SDK",
        "PayRet",
    ) orelse {
        log.err("YoStar.SDK.PayRet was not found", .{});
        return;
    };
    const oversea = Il2cpp.Class.findInDomain(
        &g_il2cpp,
        domain,
        "",
        "YXSDK_OverSea",
    ) orelse {
        log.err("YXSDK_OverSea was not found", .{});
        return;
    };
    const on_pay_respone = Il2cpp.Method.findFromName(
        &g_il2cpp,
        oversea,
        "OnPayRespone",
        .arity(1),
    ) orelse {
        log.err("YXSDK_OverSea.OnPayRespone was not found", .{});
        return;
    };
    const sdk_manager = Il2cpp.Class.findInDomain(
        &g_il2cpp,
        domain,
        "",
        "SDKManager",
    ) orelse {
        log.err("SDKManager was not found", .{});
        return;
    };
    const pay = Il2cpp.Method.findFromName(
        &g_il2cpp,
        sdk_manager,
        "Pay",
        .arity(3),
    ) orelse {
        log.err("SDKManager.Pay was not found", .{});
        return;
    };

    g_pay_ret_class = pay_ret_class;
    g_on_pay_respone = @ptrFromInt(on_pay_respone.address());

    replacePatch(
        "SDKManager.Pay",
        pay.address(),
        sdkManagerPayReplacement,
    ) catch {};
}

var g_pay_ret_class: ?*const Il2cpp.Class = null;
var g_on_pay_respone: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) void = null;
var g_empty_string: ?*const Il2cpp.String = null;

fn sdkManagerPayReplacement(
    manager: *anyopaque,
    id: ?*const Il2cpp.String,
    pay_url: ?*const Il2cpp.String,
    ex_data: ?*const Il2cpp.String,
) callconv(.c) void {
    _ = id;
    _ = pay_url;
    const on_pay_respone = g_on_pay_respone orelse return;
    const pay_ret_class = g_pay_ret_class orelse return;

    if (g_empty_string == null)
        g_empty_string = Il2cpp.String.new(&g_il2cpp, "");
    const empty: *const Il2cpp.String = g_empty_string.?;

    // SDKManager.SDK sits at offset 0x20; OnPayRespone does not read its
    // receiver, but pass the real channel instance anyway.
    const sdk: ?*anyopaque = @as(*?*anyopaque, @ptrFromInt(@intFromPtr(manager) + 0x20)).*;

    // YoStar.SDK.PayRet: int R_CODE at 0x10, string R_MSG at 0x18,
    // string EXTRA_DATA at 0x20, string ORDER_ID at 0x28.
    const ret = g_il2cpp.object_new(pay_ret_class);
    const base_addr: usize = @intFromPtr(ret);
    @as(*i32, @ptrFromInt(base_addr + 0x10)).* = 0;
    @as(*usize, @ptrFromInt(base_addr + 0x18)).* = @intFromPtr(empty);
    @as(*usize, @ptrFromInt(base_addr + 0x20)).* = @intFromPtr(ex_data orelse empty);
    @as(*usize, @ptrFromInt(base_addr + 0x28)).* = @intFromPtr(empty);

    on_pay_respone(sdk, ret);
}

fn writePatch(comptime name: []const u8, rva: usize, bytes: []const u8) !void {
    Interception.write(base + rva, bytes) catch |err| {
        log.err("Could not patch {s} at RVA 0x{X}: {t}", .{ name, rva, err });
        return err;
    };

    log.info("{s} patched", .{name});
}

fn replacePatch(comptime name: []const u8, address: usize, comptime replacement: anytype) !void {
    _ = Interception.replace(address, replacement) catch |err| {
        log.err("Could not patch {s}: {t}", .{ name, err });
        return err;
    };

    log.info("{s} patched", .{name});
}

fn textAssetToStringReplacement(asset: *const TextAsset) callconv(.c) *const Il2cpp.String {
    return if (std.mem.eql(
        u16,
        asset.getName().chars(),
        unicode.utf8ToUtf16LeStringLiteral("SDKConfigSettings"),
    ))
        .new(&g_il2cpp, sdk_config_settings)
    else
        asset.getText();
}

fn clientConfigGetServerRootUrlReplacement() callconv(.c) *const Il2cpp.String {
    return .new(&g_il2cpp, config.sdk_server_url);
}

// The game retries against a `bak-` host after repeated network
// failures. We don't want that, so preserve the original URL.
fn clientConfigGetBackupServerUrlReplacement(
    url: *const Il2cpp.String,
) callconv(.c) *const Il2cpp.String {
    return url;
}

fn clientConfigGetServerMetaKeyReplacement() callconv(.c) *const Il2cpp.String {
    return .new(&g_il2cpp, config.server_meta_key);
}

fn clientConfigGetServerGarbleKeyReplacement() callconv(.c) *const Il2cpp.String {
    return .new(&g_il2cpp, config.server_garble_key);
}

const ByteArray = opaque {};

const TextAsset = opaque {
    var getNameImpl: ?*const fn (*const TextAsset) callconv(.c) *const Il2cpp.String = null;
    var getBytesImpl: ?*const fn (asset: *const TextAsset) callconv(.c) *const ByteArray = null;
    var decodeStringImpl: ?*const fn (bytes: *const ByteArray, method: ?*const Il2cpp.Method) callconv(.c) *const Il2cpp.String = null;

    pub fn init(class: *const Il2cpp.Class, il2cpp: *const Il2cpp) !void {
        getNameImpl = @ptrCast(
            il2cpp.resolve_icall("UnityEngine.Object::GetName(UnityEngine.Object)") orelse
                return error.TextAssetGetNameNotFound,
        );
        getBytesImpl = @ptrCast(
            il2cpp.resolve_icall("UnityEngine.TextAsset::get_bytes()") orelse
                return error.TextAssetGetBytesNotFound,
        );
        const decode_string = Il2cpp.Method.fromName(il2cpp, class, "DecodeString", .arity(1)) orelse
            return error.TextAssetDecodeStringNotFound;
        decodeStringImpl = @ptrFromInt(decode_string.address());
    }

    pub fn getName(asset: *const TextAsset) *const Il2cpp.String {
        return getNameImpl.?(asset);
    }

    pub inline fn getText(asset: *const TextAsset) *const Il2cpp.String {
        return decodeStringImpl.?(getBytesImpl.?(asset), null);
    }
};

fn loadLibrary(name: [:0]const u8) *winapi.HMODULE {
    return winapi.LoadLibraryA(name) orelse
        fatal(
            "{s} is missing, make sure you've put this exe into the game directory",
            .{name},
        );
}

fn fatal(comptime format: []const u8, args: anytype) noreturn {
    if (base == 0) {
        var message_buffer: [512]u8 = undefined;
        if (std.fmt.bufPrintSentinel(
            &message_buffer,
            format,
            args,
            0,
        ) catch null) |message| {
            _ = winapi.MessageBoxA(
                null,
                message,
                "Asterism",
                winapi.MB_OK | winapi.MB_ICONERROR,
            );
        }
    }

    process.fatal(format, args);
}
