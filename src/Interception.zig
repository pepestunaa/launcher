const Interception = @This();

const std = @import("std");
const windows = std.os.windows;

//

pub const ReplaceError = std.process.ProtectMemoryError;
pub const PreservedError = error{AllocateVirtualMemoryFailed} || ReplaceError;

address: usize,
previous_bytes: [Trampoline.size]u8,

pub const Trampoline = packed struct(u96) {
    pub const size = 12;

    mov_prefix: u16 = 0xB848,
    address: u64,
    push: u8 = 0x50,
    ret: u8 = 0xC3,
};

pub const Preserved = struct {
    interception: Interception,
    original_fn_entry: usize,

    pub fn replace(
        address: usize,
        comptime replacement: anytype,
        preserve_bytes: usize,
    ) PreservedError!Preserved {
        var region_size: windows.SIZE_T = std.heap.page_size_min;
        var allocation: ?[*]u8 = null;

        switch (windows.ntdll.NtAllocateVirtualMemory(
            windows.current_process,
            @ptrCast(&allocation),
            0,
            &region_size,
            .{ .COMMIT = true, .RESERVE = true },
            .{ .READWRITE = true },
        )) {
            .SUCCESS => {},
            else => return error.AllocateVirtualMemoryFailed,
        }

        const aligned_allocation: [*]align(std.heap.page_size_min) u8 = @alignCast(allocation.?);
        const trampoline = aligned_allocation[0..region_size];
        @memcpy(
            trampoline[0..preserve_bytes],
            @as([*]const u8, @ptrFromInt(address))[0..preserve_bytes],
        );
        writeJump(trampoline[preserve_bytes..][0..Trampoline.size], address + preserve_bytes);

        try std.process.protectMemory(
            trampoline,
            .{ .read = true, .write = false, .execute = true },
        );

        return .{
            .interception = try Interception.replace(address, replacement),
            .original_fn_entry = @intFromPtr(allocation.?),
        };
    }
};

pub fn replace(address: usize, comptime replacement: anytype) ReplaceError!Interception {
    var int: Interception = undefined;
    int.address = address;
    @memcpy(&int.previous_bytes, @as(*const [Trampoline.size]u8, @ptrFromInt(address)));

    try replaceRaw(address, &replacement);

    return int;
}

pub fn replaceRaw(address: usize, replacement: *const anyopaque) ReplaceError!void {
    var jump: [Trampoline.size]u8 = undefined;
    writeJump(&jump, @intFromPtr(replacement));
    try write(address, &jump);
}

pub fn revert(interception: *const Interception) ReplaceError!void {
    try write(interception.address, &interception.previous_bytes);
}

pub fn write(address: usize, bytes: []const u8) ReplaceError!void {
    const alignment = std.heap.page_size_min;
    const start = std.mem.alignBackward(usize, address, alignment);
    const end = std.mem.alignForward(usize, address + bytes.len, alignment);
    const pages = @as([*]align(alignment) u8, @ptrFromInt(start))[0 .. end - start];

    try std.process.protectMemory(pages, .{ .read = true, .write = true, .execute = true });
    @memcpy(@as([*]u8, @ptrFromInt(address))[0..bytes.len], bytes);
    std.process.protectMemory(pages, .{ .read = true, .write = false, .execute = true }) catch {};
}

fn writeJump(destination: []u8, target: usize) void {
    std.debug.assert(destination.len >= Trampoline.size);

    var writer: std.Io.Writer = .fixed(destination[0..Trampoline.size]);
    writer.writeAll(&.{ 0x48, 0xB8 }) catch unreachable;
    writer.writeInt(u64, target, .little) catch unreachable;
    writer.writeAll(&.{ 0x50, 0xC3 }) catch unreachable;
}
