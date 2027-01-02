const std = @import("std");

pub const Tokens = std.ArrayList(Token);

const Token = @This();
start: usize,
end: usize,
kind: Kind,

pub inline fn len(token: *const Token) usize {
    return token.end - token.start;
}

pub inline fn string(token: *const Token, buffer: []const u8) []const u8 {
    return buffer[token.start..token.end];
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
        .GreaterThan, .GreaterThanEquals, .LessThan, .LessThanEquals => .Comparison,
        .Pipe => .BinaryOr,
        .Caret => .BinaryXor,
        .Ampersand => .BinaryAnd,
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
        .DoubleEquals, .BangEquals, .GreaterThan, .GreaterThanEquals, .LessThan, .LessThanEquals => .Left,
        .And, .Ampersand, .Or, .Pipe, .Xor, .Caret => .Left,
        .Not, .Bang => .Right,
        .ParenLeft => .Left,
        else => unreachable,
    };
}

pub const Kind = enum(u8) {
    InvalidByte,
    Newline,
    Whitespace,
    Eof,

    Comment,
    DocComment,
    TopLevelDocComment,

    IntegerLiteral,
    FloatLiteral,
    BoolLiteral,
    Identifier,

    Plus,
    Minus,
    Star,
    Slash,
    Percent,
    Bang,
    Ampersand,
    Pipe,
    Caret,
    Equals,
    Colon,
    GreaterThan,
    LessThan,

    PlusEquals,
    MinusEquals,
    StarEquals,
    SlashEquals,
    PercentEquals,
    BangEquals,
    AmpersandEquals,
    PipeEquals,
    CaretEquals,
    DoubleEquals,
    ColonEquals,
    GreaterThanEquals,
    LessThanEquals,

    Comma,
    Period,
    Semicolon,
    At,
    Underscore,

    ParenLeft,
    ParenRight,
    CurlyLeft,
    CurlyRight,

    Pub,
    Var,
    Const,
    Fn,
    Return,
    Not,
    And,
    Or,
    Xor,

    pub fn lexeme(kind: Kind) ?[]const u8 {
        return switch (kind) {
            .InvalidByte, .Newline, .Whitespace, .Eof => null,
            .Comment, .DocComment, .TopLevelDocComment => null,
            .IntegerLiteral, .FloatLiteral, .BoolLiteral, .Identifier => null,

            .Plus => "+",
            .Minus => "-",
            .Star => "*",
            .Slash => "/",
            .Percent => "%",
            .Bang => "!",
            .Ampersand => "&",
            .Pipe => "|",
            .Caret => "^",
            .Equals => "=",
            .Colon => ":",
            .GreaterThan => ">",
            .LessThan => "<",

            .PlusEquals => "+=",
            .MinusEquals => "-=",
            .StarEquals => "*=",
            .SlashEquals => "/=",
            .PercentEquals => "%=",
            .BangEquals => "!=",
            .AmpersandEquals => "&=",
            .PipeEquals => "|=",
            .CaretEquals => "^=",
            .DoubleEquals => "==",
            .ColonEquals => ":=",
            .GreaterThanEquals => ">=",
            .LessThanEquals => "<=",

            .Comma => ",",
            .Period => ".",
            .Semicolon => ";",
            .At => "@",
            .Underscore => "_",

            .ParenLeft => "(",
            .ParenRight => ")",
            .CurlyLeft => "{",
            .CurlyRight => "}",

            .Pub => "pub",
            .Var => "var",
            .Const => "const",
            .Fn => "fn",
            .Return => "return",
            .Not => "not",
            .And => "and",
            .Or => "or",
            .Xor => "xor",
        };
    }

    pub fn symbol(kind: Kind) []const u8 {
        return kind.lexeme() orelse switch (kind) {
            .InvalidByte => "an invalid byte",
            .Newline => "a newline",
            .Whitespace => "a whitespace",
            .Eof => "EOF",

            .Comment => "a comment",
            .DocComment => "a doc comment",
            .TopLevelDocComment => "a top level doc comment",

            .IntegerLiteral => "an integer literal",
            .FloatLiteral => "a float literal",
            .BoolLiteral => "a bool literal",
            .Identifier => "an identifier",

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

    pub fn getKeyword(str: []const u8) ?Kind {
        return keywords.get(str);
    }

    pub const primitive_values: std.StaticStringMap(Kind) = .initComptime([_]struct { []const u8, Token.Kind }{
        .{ "true", .BoolLiteral },
        .{ "false", .BoolLiteral },
    });

    pub fn getPrimitiveValue(str: []const u8) ?Kind {
        return primitive_values.get(str);
    }

    // TODO; generalize or smth
    pub fn getCorrespondingKind(char: u8) Kind {
        return switch (char) {
            '+' => .Plus,
            '-' => .Minus,
            '*' => .Star,
            '/' => .Slash,
            '%' => .Percent,
            '!' => .Bang,
            '&' => .Ampersand,
            '|' => .Pipe,
            '^' => .Caret,
            '=' => .Equals,
            ':' => .Colon,
            '>' => .GreaterThan,
            '<' => .LessThan,

            ',' => .Comma,
            '.' => .Period,
            ';' => .Semicolon,
            '@' => .At,
            '_' => .Underscore,

            '(' => .ParenLeft,
            ')' => .ParenRight,
            '{' => .CurlyLeft,
            '}' => .CurlyRight,
            else => unreachable,
        };
    }

    pub fn getCorrespondingKindEquals(char: u8) Kind {
        return switch (char) {
            '+' => .PlusEquals,
            '-' => .MinusEquals,
            '*' => .StarEquals,
            '/' => .SlashEquals,
            '%' => .PercentEquals,
            '!' => .BangEquals,
            '&' => .AmpersandEquals,
            '|' => .PipeEquals,
            '^' => .CaretEquals,
            '=' => .DoubleEquals,
            ':' => .ColonEquals,
            '>' => .GreaterThanEquals,
            '<' => .LessThanEquals,
            else => unreachable,
        };
    }
};

test "Every operator with precedence has associativity" {
    inline for (std.meta.tags(Kind)) |kind| {
        const tok = Token{ .start = 0, .end = 1, .kind = kind };
        if (tok.precedence() != .Lowest) {
            _ = tok.associativity();
        }
    }
}
