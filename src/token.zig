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
    Fn,
    Return,

    Colon,
    Equals,
    ColonEquals,

    IntegerLiteral,
    FloatLiteral,
    ComplexIntegerLiteral,
    ComplexFloatLiteral,
    QuaternionIntegerLiteral,
    QuaternionFloatLiteral,
    BoolLiteral,

    Identifier,

    Plus,
    Minus,
    Star,
    Slash,
    Percent,
    Bang,
    Ampersend,
    Pipe,
    Caret,

    PlusEquals,
    MinusEquals,
    StarEquals,
    SlashEquals,
    PercentEquals,
    AmpersendEquals,
    PipeEquals,
    CaretEquals,

    Not,
    And,
    Or,
    Xor,

    GraterThan,
    LesserThan,

    DoubleEquals,
    BangEquals,
    GraterThanEquals,
    LesserThanEquals,

    ParenLeft,
    ParenRight,
    CurlyLeft,
    CurlyRight,

    Comma,
    Period,
    Semicolon,
    At,
    Underscore,
};

pub inline fn len(self: *const Token) usize {
    return self.end - self.start;
}

pub inline fn string(self: *const Token, buffer: []const u8) []const u8 {
    return buffer[self.start..self.end];
}

pub const Precedence = enum {
    Lowest,
    Or,
    Xor,
    And,
    Equality,
    Comparison,
    BinaryOr,
    BinaryXor,
    BinaryAnd,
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
        .DoubleEquals, .BangEquals => .Equality,
        .GraterThan, .GraterThanEquals, .LesserThan, .LesserThanEquals => .Comparison,
        .Pipe => .BinaryOr,
        .Caret => .BinaryXor,
        .Ampersend => .BinaryAnd,
        .Plus, .Minus => .Sum,
        .Star, .Slash, .Percent => .Product,
        .Not, .Bang => .Prefix,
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
        .DoubleEquals, .BangEquals, .GraterThan, .GraterThanEquals, .LesserThan, .LesserThanEquals => .Left,
        .And, .Ampersend, .Or, .Pipe, .Xor, .Caret => .Left,
        .Not, .Bang => .Right,
        .ParenLeft => .Left,
        else => unreachable,
    };
}

pub const keywords: std.StaticStringMap(Kind) = .initComptime([_]struct { []const u8, Token.Kind }{
    .{ "pub", .Pub },
    .{ "var", .Var },
    .{ "const", .Const },
    .{ "fn", .Fn },
    .{ "return", .Return },
    .{ "not", .Not },
    .{ "and", .And },
    .{ "or", .Or },
    .{ "xor", .Xor },
});

pub const primitive_values: std.StaticStringMap(Kind) = .initComptime([_]struct { []const u8, Token.Kind }{
    .{ "true", .BoolLiteral },
    .{ "false", .BoolLiteral },
});

pub fn getCorrespondingKind(char: u8) Token.Kind {
    return switch (char) {
        ':' => .Colon,
        '=' => .Equals,
        '+' => .Plus,
        '-' => .Minus,
        '*' => .Star,
        '/' => .Slash,
        '%' => .Percent,
        '!' => .Bang,
        '&' => .Ampersend,
        '|' => .Pipe,
        '^' => .Caret,
        '>' => .GraterThan,
        '<' => .LesserThan,
        '(' => .ParenLeft,
        ')' => .ParenRight,
        '{' => .CurlyLeft,
        '}' => .CurlyRight,
        ',' => .Comma,
        '.' => .Period,
        ';' => .Semicolon,
        '@' => .At,
        '_' => .Underscore,
        else => unreachable,
    };
}

pub fn getCorrespondingKindEquals(char: u8) Token.Kind {
    return switch (char) {
        ':' => .ColonEquals,
        '=' => .DoubleEquals,
        '+' => .PlusEquals,
        '-' => .MinusEquals,
        '*' => .StarEquals,
        '/' => .SlashEquals,
        '%' => .PercentEquals,
        '!' => .BangEquals,
        '&' => .AmpersendEquals,
        '|' => .PipeEquals,
        '^' => .CaretEquals,
        '>' => .GraterThanEquals,
        '<' => .LesserThanEquals,
        else => unreachable,
    };
}
test "every operator with precedence has an associativity" {
    inline for (std.meta.tags(Kind)) |kind| {
        const tok = Token{ .start = 0, .end = 1, .kind = kind };
        if (tok.precedence() != .Lowest) {
            _ = tok.associativity();
        }
    }
}
