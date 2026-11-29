//! The host of a Roc cell (docs/roc.md): one pure call per invocation, Wire
//! bytes in and out. It imports nothing but its crash report, so the cell can
//! reach nothing; memory is an arena reset before every call, so no call sees
//! another's heap.
const std = @import("std");

const RocStr = extern struct {
    bytes: ?[*]u8,
    capacity_or_alloc_ptr: usize,
    length: usize,

    fn isSmall(self: *const RocStr) bool {
        return @as(isize, @bitCast(self.length)) < 0;
    }
    fn slice(self: *const RocStr) []const u8 {
        if (self.isSmall()) {
            const raw: [*]const u8 = @ptrCast(self);
            return raw[0 .. raw[@sizeOf(RocStr) - 1] & 0x7f];
        }
        return self.bytes.?[0..self.length];
    }
};

extern "env" fn roc_panic(ptr: [*]const u8, len: usize) noreturn;
extern "env" fn roc_dbg(ptr: [*]const u8, len: usize) void;
extern "env" fn roc_expect_failed(ptr: [*]const u8, len: usize) void;

pub const panic = std.debug.FullPanic(panicImpl);
fn panicImpl(msg: []const u8, _: ?usize) noreturn {
    roc_panic(msg.ptr, msg.len);
}

const page = 65536;
var top: usize = 0;
var base: usize = 0;

fn bump(length: usize, alignment: usize) [*]u8 {
    const a = @max(alignment, 8);
    // Each block carries its length just before it, for realloc.
    const start = std.mem.alignForward(usize, top + 8, a);
    const end = start + length;
    const have = @wasmMemorySize(0) * page;
    if (end > have) {
        if (@wasmMemoryGrow(0, (end - have + page - 1) / page) < 0) roc_panic("out of memory", 13);
    }
    @as(*usize, @ptrFromInt(start - 8)).* = length;
    top = end;
    return @ptrFromInt(start);
}

fn rocAlloc(length: usize, alignment: usize) callconv(.c) *anyopaque {
    return bump(length, alignment);
}
fn rocDealloc(_: *anyopaque, _: usize) callconv(.c) void {}
fn rocRealloc(ptr: *anyopaque, new_length: usize, alignment: usize) callconv(.c) *anyopaque {
    const old: [*]u8 = @ptrCast(ptr);
    const old_len = @as(*usize, @ptrFromInt(@intFromPtr(old) - 8)).*;
    const fresh = bump(new_length, alignment);
    @memcpy(fresh[0..@min(old_len, new_length)], old[0..@min(old_len, new_length)]);
    return fresh;
}
fn rocDbg(b: [*]const u8, n: usize) callconv(.c) void {
    roc_dbg(b, n);
}
fn rocExpectFailed(b: [*]const u8, n: usize) callconv(.c) void {
    roc_expect_failed(b, n);
}
fn rocCrashed(b: [*]const u8, n: usize) callconv(.c) void {
    roc_panic(b, n);
}

comptime {
    @export(&rocAlloc, .{ .name = "roc_alloc" });
    @export(&rocDealloc, .{ .name = "roc_dealloc" });
    @export(&rocRealloc, .{ .name = "roc_realloc" });
    @export(&rocDbg, .{ .name = "roc_dbg" });
    @export(&rocExpectFailed, .{ .name = "roc_expect_failed" });
    @export(&rocCrashed, .{ .name = "roc_crashed" });
}

extern fn roc_handle(input: RocStr) callconv(.c) RocStr;

var input_bytes: [*]u8 = undefined;
var output: RocStr = undefined;

/// Resets the arena and returns where the caller writes `len` UTF-8 bytes.
/// The word before them is refcount 0: static data Roc neither frees nor mutates.
export fn pronto_input(len: usize) [*]u8 {
    if (base == 0) base = std.mem.alignForward(usize, @wasmMemorySize(0) * page, 16);
    top = base;
    const at = bump(len + 8, 8);
    @as(*isize, @ptrCast(@alignCast(at))).* = 0;
    input_bytes = at + 8;
    return input_bytes;
}

export fn pronto_call(len: usize) void {
    output = roc_handle(.{ .bytes = input_bytes, .capacity_or_alloc_ptr = len << 1, .length = len });
}

export fn pronto_output_ptr() [*]const u8 {
    return output.slice().ptr;
}

export fn pronto_output_len() usize {
    return output.slice().len;
}
