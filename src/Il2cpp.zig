const Il2cpp = @This();

const std = @import("std");

const winapi = @import("winapi.zig");

//

domain_get: *const fn () callconv(.c) *const Domain,
domain_get_assemblies: *const fn (*const Domain, *usize) callconv(.c) [*]const *const Assembly,
domain_assembly_open: *const fn (domain: *const Domain, name: [*:0]const u8) callconv(.c) ?*const Assembly,
assembly_get_image: *const fn (assembly: *const Assembly) callconv(.c) *const Image,
class_from_name: *const fn (image: *const Image, namespace: [*:0]const u8, name: [*:0]const u8) callconv(.c) ?*const Class,
class_get_method_from_name: *const fn (class: *const Class, name: [*:0]const u8, argc: i32) callconv(.c) ?*const Method,
string_new: *const fn ([*:0]const u8) callconv(.c) *const String,
resolve_icall: *const fn ([*:0]const u8) callconv(.c) ?*anyopaque,
object_new: *const fn (class: *const Class) callconv(.c) *anyopaque,

pub fn link(against: usize) Il2cpp {
    var il2cpp: Il2cpp = undefined;
    inline for (@typeInfo(Il2cpp).@"struct".fields) |field| {
        @field(il2cpp, field.name) = @ptrCast(winapi.GetProcAddress(@ptrFromInt(against), "il2cpp_" ++ field.name));
    }

    return il2cpp;
}

pub const Domain = opaque {
    pub fn get(il2cpp: *const Il2cpp) *const Domain {
        return il2cpp.domain_get();
    }

    pub fn assemblies(domain: *const Domain, il2cpp: *const Il2cpp) []const *const Assembly {
        var count: usize = 0;
        return il2cpp.domain_get_assemblies(domain, &count)[0..count];
    }
};

pub const Assembly = opaque {
    pub fn open(il2cpp: *const Il2cpp, domain: *const Domain, name: [*:0]const u8) ?*const Assembly {
        return il2cpp.domain_assembly_open(domain, name);
    }

    pub fn image(assembly: *const Assembly, il2cpp: *const Il2cpp) *const Image {
        return il2cpp.assembly_get_image(assembly);
    }
};

pub const Image = opaque {};

pub const Class = opaque {
    pub fn fromName(il2cpp: *const Il2cpp, image: *const Image, namespace: [*:0]const u8, name: [*:0]const u8) ?*const Class {
        return il2cpp.class_from_name(image, namespace, name);
    }

    pub fn findInDomain(
        il2cpp: *const Il2cpp,
        domain: *const Domain,
        namespace: [*:0]const u8,
        name: [*:0]const u8,
    ) ?*const Class {
        for (domain.assemblies(il2cpp)) |assembly| {
            if (il2cpp.class_from_name(assembly.image(il2cpp), namespace, name)) |class| {
                return class;
            }
        }

        return null;
    }
};

pub const Method = opaque {
    pub const Arity = enum(i32) {
        any = -1,
        zero = 0,
        _,

        pub fn arity(a: u31) Arity {
            return @enumFromInt(a);
        }
    };

    pub fn fromName(il2cpp: *const Il2cpp, class: *const Class, name: [*:0]const u8, arity: Arity) ?*const Method {
        return il2cpp.class_get_method_from_name(class, name, @intFromEnum(arity));
    }

    pub fn findFromName(il2cpp: *const Il2cpp, class: *const Class, name: [*:0]const u8, arity: Arity) ?*const Method {
        return il2cpp.class_get_method_from_name(class, name, @intFromEnum(arity));
    }

    pub inline fn address(method: *const Method) usize {
        return @as(*const usize, @ptrCast(@alignCast(method))).*;
    }
};

pub const String = opaque {
    pub inline fn new(il2cpp: *const Il2cpp, cstr: [*:0]const u8) *const String {
        return il2cpp.string_new(cstr);
    }

    pub inline fn len(string: *const String) usize {
        return @as([*]const u32, @ptrCast(@alignCast(string)))[4];
    }

    pub inline fn chars(string: *const String) []const u16 {
        const raw = @as([*]const u16, @ptrCast(@alignCast(string)))[10..];
        return raw[0..string.len()];
    }
};
