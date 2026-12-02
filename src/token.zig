const std = @import("std");
const File = @import("file.zig");

pub const Tokens = std.ArrayList(Token);

const Token = @This();
start: usize,
end: usize,
kind: Kind,

pub const Kind = enum {
    InvalidByte,
    Newline,
    Whitespace,
    Eof,

    Comment,
    DocComment,
    TopLevelDocComment,

    Pub,
    Var,
    Const,

    Colon,
    Equals,
    ColonEquals,

    IntegerLiteral,
    IntegerScientificLiteral,
    FloatLiteral,
    FloatScientificLiteral,
    BoolLiteral,

    Identifier,

    Plus,
    Minus,
    Star,
    Slash,
    Percent,

    PlusEquals,
    MinusEquals,
    StarEquals,
    SlashEquals,
    PercentEquals,

    GraterThan,
    LesserThan,

    DoubleEquals,
    BangEquals,
    GraterEqualsThan,
    LesserEqualsThan,

    And,
    Not,
    Or,
    Xor,

    ParenLeft,
    ParenRight,
    CurlyLeft,
    CurlyRight,

    Bang,

    Fn,
    Return,

    Comma,
    Semicolon,
    Underscore,

    At,
};

pub const Precedence = enum {
    Lowest,
    Xor,
    Or,
    And,
    Equality,
    Sum,
    Product,
    Prefix,
    Suffix,

    pub inline fn lessThan(self: Precedence, right: Precedence) bool {
        return @backingInt(self) < @backingInt(right);
    }
};

pub inline fn precedence(self: *const Token) Precedence {
    return switch (self.kind) {
        .Or => .Or,
        .Xor => .Xor,
        .And => .And,
        .DoubleEquals, .BangEquals, .GraterThan, .GraterEqualsThan, .LesserThan, .LesserEqualsThan => .Equality,
        .Plus, .Minus => .Sum,
        .Star, .Slash, .Percent => .Product,
        .Not => .Prefix,
        .ParenLeft => .Suffix,
        else => .Lowest,
    };
}

pub const Associativity = enum {
    Left,
    Right,
};

pub inline fn associativity(self: *const Token) Associativity {
    return switch (self.kind) {
        .Plus, .Minus, .Star, .Slash, .Percent => .Left,
        .DoubleEquals, .BangEquals, .GraterThan, .GraterEqualsThan, .LesserThan, .LesserEqualsThan => .Left,
        .And, .Or, .Xor => .Left,
        .Not => .Right,
        .ParenLeft => .Left,
        else => .Left,
    };
}

pub const keywords: std.StaticStringMap(Kind) = .initComptime([_]struct { []const u8, Token.Kind }{
    .{ "pub", .Pub },
    .{ "const", .Const },
    .{ "var", .Var },
    .{ "true", .BoolLiteral },
    .{ "false", .BoolLiteral },
    .{ "and", .And },
    .{ "or", .Or },
    .{ "not", .Not },
    .{ "fn", .Fn },
    .{ "return", .Return },
});

pub fn getCorrespondingKind(char: u8) Token.Kind {
    return switch (char) {
        ';' => .Semicolon,
        ',' => .Comma,
        '(' => .ParenLeft,
        ')' => .ParenRight,
        '{' => .CurlyLeft,
        '}' => .CurlyRight,
        '-' => .Minus,
        '+' => .Plus,
        '*' => .Star,
        '%' => .Percent,
        ':' => .Colon,
        '=' => .Equals,
        '>' => .GraterThan,
        '<' => .LesserThan,
        '^' => .Xor,
        '!' => .Bang,
        '@' => .At,
        else => unreachable,
    };
}

pub fn getCorrespondingKindEquals(char: u8) Token.Kind {
    return switch (char) {
        '+' => .PlusEquals,
        '-' => .MinusEquals,
        '*' => .StarEquals,
        '%' => .PercentEquals,
        ':' => .ColonEquals,
        '=' => .DoubleEquals,
        '>' => .GraterEqualsThan,
        '<' => .LesserEqualsThan,
        '!' => .BangEquals,
        else => unreachable,
    };
}

pub inline fn len(self: *const Token) usize {
    return self.end - self.start;
}

pub inline fn string(self: *const Token, buffer: []const u8) []const u8 {
    return buffer[self.start..self.end];
}
