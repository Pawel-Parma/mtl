const std = @import("std");

const File = @import("file.zig");
const Token = @import("token.zig");
const Node = @import("node.zig");

pub const Scope = *std.StringHashMap(Declaration);
pub const Scopes = std.ArrayList(Scope);

const Declaration = @This();
node_index: ?u32,
kind: Kind,
symbol_type: Type,
declared_type: ?Type,
mutated: bool = false,
used: bool = false,

pub const Error = error{
    IncompatibleTypes,
};

pub const Kind = enum {
    PubConst,
    PubVar,
    PubFn,
    Const,
    Var,
    Fn,
};

pub const Type = enum {
    NotAnalized,

    I8,
    I16,
    I32,
    I64,
    I128,

    U8,
    U16,
    U32,
    U64,
    U128,

    F16,
    F32,
    F64,
    F80,
    F128,

    ComptimeInt,
    ComptimeFloat,

    Bool,

    Void,

    Type,

    Function,

    pub const primitives: std.StaticStringMap(Type) = .initComptime([_]struct { []const u8, Type }{
        .{ "i8", .I8 },                    .{ "i16", .I16 },                      .{ "i32", .I32 },   .{ "i64", .I64 },   .{ "i128", .I128 },
        .{ "u8", .U8 },                    .{ "u16", .U16 },                      .{ "u32", .U32 },   .{ "u64", .U64 },   .{ "u128", .U128 },
        .{ "f16", .F16 },                  .{ "f32", .F32 },                      .{ "f64", .F64 },   .{ "f80", .F80 },   .{ "f128", .F128 },
        .{ "comptime_int", .ComptimeInt }, .{ "comptime_float", .ComptimeFloat }, .{ "bool", .Bool }, .{ "void", .Void }, .{ "type", .Type },
    });

    pub inline fn lookup(type_name: []const u8) ?Type {
        return primitives.get(type_name);
    }

    pub inline fn isPrimitive(type_name: []const u8) bool {
        return lookup(type_name) != null;
    }

    pub fn allowsOperation(self: Type, operation: Node.Kind) bool {
        if (self == .NotAnalized) return true;
        return switch (operation) {
            .BinaryPlus, .BinaryMinus, .BinaryStar, .BinarySlash => self.isInt() or self.isFloat(),
            .UnaryMinus => (self.isInt() and !self.isUnsigned()) or self.isFloat(),
            .PlusEquals, .MinusEquals, .StarEquals, .SlashEquals => self.isInt() or self.isFloat(),
            .BinaryPercent, .PercentEquals => self.isInt(),
            .BinaryDoubleEquals, .BinaryBangEquals => self.isInt() or self.isFloat() or self.isBool() or self.isType(),
            .BinaryGraterThan, .BinaryGraterEqualsThan, .BinaryLesserThan, .BinaryLesserEqualsThan => self.isInt() or self.isFloat(),
            .BinaryAnd, .BinaryOr, .UnaryNot => self.isBool(),
            .BinaryXor => self.isInt() or self.isBool(),
            .Equals => true,
            else => false,
        };
    }

    pub fn equals(left: Type, right: Type) bool {
        return left.canCastTo(right) or right.canCastTo(left);
    }

    pub fn canCastTo(self: Type, to: Type) bool {
        return switch (self) {
            .ComptimeInt => to.isInt() or to.isFloat(),
            .ComptimeFloat => to.isFloat(),
            else => self == to,
        };
    }

    pub fn subsetType(left: Type, right: Type) Error!Type {
        if (left == right) {
            return left;
        }

        if (right == .ComptimeInt and (left.isInt() or left.isFloat())) {
            return left;
        }
        if (left == .ComptimeInt and (right.isInt() or right.isFloat())) {
            return right;
        }

        if (right == .ComptimeFloat and left.isFloat()) {
            return left;
        }
        if (left == .ComptimeFloat and right.isFloat()) {
            return right;
        }

        return Error.IncompatibleTypes;
    }

    inline fn isInt(self: Type) bool {
        return switch (self) {
            .ComptimeInt, .I8, .I16, .I32, .I64, .I128, .U8, .U16, .U32, .U64, .U128 => true,
            else => false,
        };
    }

    inline fn isFloat(self: Type) bool {
        return switch (self) {
            .ComptimeFloat, .F16, .F32, .F64, .F80, .F128 => true,
            else => false,
        };
    }

    inline fn isBool(self: Type) bool {
        return self == .Bool;
    }

    inline fn isType(self: Type) bool {
        return self == .Type;
    }
    inline fn isUnsigned(self: Type) bool {
        return switch (self) {
            .U8, .U16, .U32, .U64, .U128 => true,
            else => false,
        };
    }
};

pub inline fn node(self: *const Declaration, file: File) ?Node {
    const node_index = self.node_index orelse return null;
    return file.ast.items[node_index];
}

pub inline fn string(self: *const Declaration, file: File) []const u8 {
    return self.node(file).?.string(file);
}
