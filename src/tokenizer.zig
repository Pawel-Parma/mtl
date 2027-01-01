const std = @import("std");

const Token = @import("token.zig");

const Tokenizer = @This();

buffer: []const u8,
index: usize,
processed_loc_total: usize,
processed_loc_code: usize,

pub const Error = error{} || std.mem.Allocator.Error;

pub fn init(buffer: []const u8) Tokenizer {
    return .{
        .buffer = buffer,
        .index = 0,
        .processed_loc_total = 0,
        .processed_loc_code = 0,
    };
}

pub fn tokenize(self: *Tokenizer, allocator: std.mem.Allocator, comptime no_comment: bool) Error!Token.Tokens {
    var tokens: Token.Tokens = .empty;
    try tokens.ensureTotalCapacity(allocator, self.buffer.len / 5);

    var has_line_of_code = false;
    while (!self.isEnd()) {
        const token = self.nextToken();
        switch (token.kind) {
            .Whitespace => continue,
            .Comment => {
                if (no_comment) continue;
            },
            .Newline => {
                if (has_line_of_code) {
                    self.processed_loc_code += 1;
                    has_line_of_code = false;
                }
                continue;
            },
            .DocComment, .TopLevelDocComment => {},
            else => {
                has_line_of_code = true;
            },
        }
        try tokens.append(allocator, token);
    }

    if (self.buffer.len > 0) {
        self.processed_loc_total += 1;
        if (has_line_of_code) {
            self.processed_loc_code += 1;
        }
    }

    try tokens.append(allocator, .{ .kind = .Eof, .start = self.buffer.len, .end = self.buffer.len });

    return tokens;
}

pub fn nextToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isEnd());
    return switch (self.peek()) {
        '\r', '\n' => self.newlineToken(),
        ' ', '\t' => self.whitespaceToken(),
        '(', ')', '{', '}', ',', '.', ';', '@' => self.charToken(),
        ':', '=', '+', '-', '*', '%', '!', '&', '|', '^', '>', '<' => self.charEqualsToken(),
        '/' => self.slashToken(),
        '_' => self.underscoreToken(),
        'a'...'z', 'A'...'Z' => self.identifierToken(),
        '0'...'9' => self.numberLiteralToken(),
        else => self.invalidByte(),
    };
}

inline fn advance(self: *Tokenizer) void {
    self.index += 1;
}

inline fn advanceGetIndex(self: *Tokenizer) usize {
    self.index += 1;
    return self.index - 1;
}

fn advanceOsNewlineGetIndex(self: *Tokenizer) usize {
    std.debug.assert(isNewlineStart(self.peek()));
    var to_advance: u32 = 1;
    if (self.peek() == '\r' and self.peekNext() == '\n') {
        to_advance = 2;
    }

    self.index += to_advance;
    self.processed_loc_total += 1;
    return self.index - to_advance;
}

/// May advance the tokenizer past a run of digits where between digits there may be a run of '_'
/// eg.: 1234___5___6789
inline fn advanceDigits(self: *Tokenizer, isDigit: *const fn (u8) bool) void {
    std.debug.assert(isDigit(self.peek()));
    var index: usize = 0;
    while (isDigit(self.peekAt(index))) {
        self.index += index + 1; // consumes the previous run of '_' and current digit
        index = 0;
        while (self.peekAt(index) == '_') : (index += 1) {}
    }
}

fn advanceNumberExponent(self: *Tokenizer) enum { None, Integer, Float } {
    std.debug.assert(self.peek() == 'e' or self.peek() == 'E' or self.peek() == 'p' or self.peek() == 'P');
    // (e|E|p|P)
    const exponent_start = self.advanceGetIndex();

    const has_minus = self.peek() == '-';
    const has_plus = self.peek() == '+';
    // (e|E|p|P)[+|-]
    if (has_minus or has_plus) self.advance();

    if (isDecimalDigit(self.peek())) {
        // (e|E|p|P)[+|-]digits
        self.advanceDigits(isDecimalDigit);
        if (has_minus) return .Float;
        return .Integer;
    }

    // Fail
    self.index = exponent_start;
    return .None;
}

inline fn peekAt(self: *const Tokenizer, offset: usize) u8 {
    return if (self.index + offset < self.buffer.len) self.buffer[self.index + offset] else 0;
}

inline fn peek(self: *const Tokenizer) u8 {
    return self.peekAt(0);
}

inline fn peekNext(self: *const Tokenizer) u8 {
    return self.peekAt(1);
}

inline fn isAtEnd(self: *const Tokenizer, offset: usize) bool {
    return self.index + offset >= self.buffer.len;
}

inline fn isEnd(self: *const Tokenizer) bool {
    return self.isAtEnd(0);
}

inline fn isNewlineStart(char: u8) bool {
    return switch (char) {
        '\r', '\n' => true,
        else => false,
    };
}

inline fn isWhitespaceChar(char: u8) bool {
    return switch (char) {
        ' ', '\t' => true,
        else => false,
    };
}

inline fn isIdentifierChar(char: u8) bool {
    return switch (char) {
        'a'...'z', 'A'...'Z', '0'...'9', '_' => true,
        else => false,
    };
}

fn isBinaryDigit(char: u8) bool {
    return switch (char) {
        '0'...'1' => true,
        else => false,
    };
}

fn isOctalDigit(char: u8) bool {
    return switch (char) {
        '0'...'7' => true,
        else => false,
    };
}

fn isDecimalDigit(char: u8) bool {
    return switch (char) {
        '0'...'9' => true,
        else => false,
    };
}

fn isDuodecimalDigit(char: u8) bool {
    return switch (char) {
        '0'...'9', 'a'...'b', 'A'...'B' => true,
        else => false,
    };
}

fn isHexadecimalDigit(char: u8) bool {
    return switch (char) {
        '0'...'9', 'a'...'f', 'A'...'F' => true,
        else => false,
    };
}

fn newlineToken(self: *Tokenizer) Token {
    std.debug.assert(isNewlineStart(self.peek()));
    const start = self.advanceOsNewlineGetIndex();
    return .{ .kind = .Newline, .start = start, .end = self.index };
}

fn whitespaceToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isEnd());
    const start = self.advanceGetIndex();
    while (isWhitespaceChar(self.peek())) {
        self.advance();
    }
    return .{ .kind = .Whitespace, .start = start, .end = self.index };
}

fn charToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isEnd());
    const kind = Token.getCorrespondingKind(self.peek());
    const start = self.advanceGetIndex();
    return .{ .kind = kind, .start = start, .end = self.index };
}

fn charEqualsToken(self: *Tokenizer) Token {
    std.debug.assert(!self.isEnd());
    const char = self.peek();
    const start = self.advanceGetIndex();
    if (self.peek() == '=') {
        self.advance();
        return .{ .kind = Token.getCorrespondingKindEquals(char), .start = start, .end = self.index };
    }
    return .{ .kind = Token.getCorrespondingKind(char), .start = start, .end = self.index };
}

fn slashToken(self: *Tokenizer) Token {
    std.debug.assert(self.peek() == '/');
    switch (self.peekNext()) {
        '/' => {
            const start = self.advanceGetIndex();
            const kind: Token.Kind = switch (self.peekNext()) {
                '!' => .TopLevelDocComment,
                '/' => .DocComment,
                else => .Comment,
            };
            while (!self.isEnd() and !isNewlineStart(self.peek())) {
                self.advance();
            }
            return .{ .kind = kind, .start = start, .end = self.index };
        },
        '=' => {
            return self.charEqualsToken();
        },
        else => {
            return .{ .kind = .Slash, .start = self.advanceGetIndex(), .end = self.index };
        },
    }
}

fn underscoreToken(self: *Tokenizer) Token {
    std.debug.assert(self.peek() == '_');
    if (!isIdentifierChar(self.peekNext())) {
        const start = self.advanceGetIndex();
        return .{ .kind = .Underscore, .start = start, .end = self.index };
    }
    return self.identifierToken();
}

fn identifierToken(self: *Tokenizer) Token {
    std.debug.assert(isIdentifierChar(self.peek()) and !isDecimalDigit(self.peek()));
    const start = self.index;
    while (isIdentifierChar(self.peek())) {
        self.advance();
    }
    const word = self.buffer[start..self.index];
    const kind = Token.keywords.get(word) orelse Token.primitive_values.get(word) orelse .Identifier;
    return .{ .kind = kind, .start = start, .end = self.index };
}

fn numberLiteralToken(self: *Tokenizer) Token {
    std.debug.assert(isDecimalDigit(self.peek()));

    var allow_float = true;
    var exponent: enum { E, P, None } = .E;
    var isDigit: *const fn (u8) bool = isDecimalDigit;

    var kind: Token.Kind = .IntegerLiteral;
    const start = self.index;

    if (self.peek() == '0') {
        switch (self.peekNext()) {
            'b', 'B' => {
                allow_float = true;
                exponent = .P;
                isDigit = isBinaryDigit;
            },
            'o', 'O' => {
                allow_float = false;
                exponent = .None;
                isDigit = isOctalDigit;
            },
            'd', 'D' => {
                allow_float = false;
                exponent = .None;
                isDigit = isDecimalDigit;
            },
            'z', 'Z' => {
                allow_float = false;
                exponent = .None;
                isDigit = isDuodecimalDigit;
            },
            'x', 'X' => {
                allow_float = true;
                exponent = .P;
                isDigit = isHexadecimalDigit;
            },
            else => {},
        }

        // [prefix]
        if (exponent != .E) {
            // skip 0specifier
            var index: usize = 2;
            // skip _ run
            while (self.peekAt(index) == '_') : (index += 1) {}
            if (isDigit(self.peekAt(index))) {
                // if digit then valid prefix
                self.index += index;
            } else {
                // not a valid prefix, return '0' digit token
                self.advance();
                return .{ .kind = kind, .start = start, .end = self.index };
            }
        }
    }

    // [prefix]digits
    self.advanceDigits(isDigit);

    // [prefix]digits[.digits]
    if (allow_float and self.peek() == '.' and isDigit(self.peekNext())) {
        self.advance();
        self.advanceDigits(isDigit);
        kind = .FloatLiteral;
    }

    // [prefix]digits[.digits][exponent]
    switch (exponent) {
        .E => {
            if (self.peek() == 'e' or self.peek() == 'E') {
                kind = switch (self.advanceNumberExponent()) {
                    .Float => .FloatLiteral,
                    else => kind,
                };
            }
        },
        .P => {
            if (self.peek() == 'p' or self.peek() == 'P') {
                kind = switch (self.advanceNumberExponent()) {
                    .None => kind,
                    else => .FloatLiteral,
                };
            }
        },
        .None => {
            std.debug.assert(!allow_float);
        },
    }

    return .{ .kind = kind, .start = start, .end = self.index };
}

fn invalidByte(self: *Tokenizer) Token {
    std.debug.assert(!self.isEnd());
    const start = self.advanceGetIndex();
    return .{ .kind = .InvalidByte, .start = start, .end = self.index };
}

test "Empty File" {
    try testTokenize("", &.{});
}

test "Null Byte" {
    try testTokenize("\x00", &.{.InvalidByte});
    try testTokenize("\x00 ", &.{.InvalidByte});
    try testTokenize("\x00\n", &.{.InvalidByte});
    try testTokenize("\x00 \n", &.{.InvalidByte});
    try testTokenize("\x00 asdasd", &.{ .InvalidByte, .Identifier });
}

test "Comments" {
    const infos: []const struct { []const u8, Token.Kind } = &.{
        .{ "", .Comment },
        .{ "/", .DocComment },
        .{ "!", .TopLevelDocComment },
    };
    inline for (infos) |info| {
        const char = info[0];
        const kind = info[1];
        try testTokenize("//" ++ char, &.{kind});
        try testTokenize("//" ++ char ++ " /", &.{kind});
        try testTokenize("//" ++ char ++ " " ++ char, &.{kind});
        try testTokenize("//" ++ char ++ " /" ++ char, &.{kind});
        try testTokenize("//" ++ char ++ " //" ++ char, &.{kind});
        try testTokenize("//" ++ char ++ char, &.{kind});
        try testTokenize("//" ++ char ++ " 113 * 445", &.{kind});
        try testTokenize("//" ++ char ++ " comment", &.{kind});
        try testTokenize("//" ++ char ++ "\x00", &.{kind});
        try testTokenize("//" ++ char ++ " \x00\n", &.{kind});
        try testTokenize("//" ++ char ++ "\x12\xa0", &.{kind});
        try testTokenize("//" ++ char ++ "\x22\x92\x1b\xfa", &.{kind});
        try testTokenize("//" ++ char ++ " comment\n endofcommment", &.{ info[1], .Identifier });
    }
}

test "Keywords" {
    for (Token.keywords.keys(), Token.keywords.values()) |key, value| {
        try testTokenize(key, &.{value});
    }

    try testTokenize("pub const var", &.{ .Pub, .Const, .Var });
    try testTokenize("  fn       pub    and ", &.{ .Fn, .Pub, .And });
    try testTokenize("\nor\n\nfn\nreturn\n", &.{ .Or, .Fn, .Return });
}

test "Operators" {
    const operators: []const u8 = &.{ ':', '=', '+', '-', '*', '/', '%', '!', '&', '|', '^', '>', '<' };
    inline for (operators) |operator| {
        try testTokenize(&.{operator}, &.{Token.getCorrespondingKind(operator)});
        try testTokenize(&.{ operator, '=' }, &.{Token.getCorrespondingKindEquals(operator)});
    }
}

test "Symbols" {
    const operators: []const u8 = &.{ '(', ')', '{', '}', ',', '.', ';', '@', '_' };
    inline for (operators) |operator| {
        try testTokenize(&.{operator}, &.{Token.getCorrespondingKind(operator)});
    }
}

test "Bool Literal" {
    try testTokenize("true", &.{.BoolLiteral});
    try testTokenize("false", &.{.BoolLiteral});
}

test "Identifiers" {
    try testTokenize("aasdaj1", &.{.Identifier});
    try testTokenize("somethin", &.{.Identifier});
    try testTokenize("a1", &.{.Identifier});

    try testTokenize("_", &.{.Underscore});
    try testTokenize("_1", &.{.Identifier});
    try testTokenize("_a", &.{.Identifier});
    try testTokenize("__", &.{.Identifier});
}

test "Number Literals" {
    const H = struct {
        var fmt_buf: [512]u8 = undefined;
        var sep_buf: [512]u8 = undefined;

        fn nextNoDigit(digit: u8) ?u8 {
            return switch (digit) {
                '9' => 'a',
                'z', 'Z' => null,
                else => digit + 1,
            };
        }

        fn fmt(comptime format: []const u8, args: anytype) []const u8 {
            return std.fmt.bufPrint(&fmt_buf, format, args) catch @panic("Format buffer to small");
        }

        fn insertEvery(s: []const u8, group_size: usize, sep: u8) []const u8 {
            var idx: usize = 0;
            for (s, 0..) |c, i| {
                if (i > 0 and i % group_size == 0) {
                    sep_buf[idx] = sep;
                    idx += 1;
                }
                sep_buf[idx] = c;
                idx += 1;
            }
            return sep_buf[0..idx];
        }
    };

    const Info = struct {
        prefixes: []const []const u8,
        digits: []const u8,
        dot: []const u8,
        exponents: []const []const u8,
        signs: []const []const u8,
        kind: Token.Kind,
    };

    const infos: []const Info = &.{
        // integer binary
        .{ .prefixes = &.{ "0b", "0B" }, .digits = "01", .dot = "", .exponents = &.{""}, .signs = &.{""}, .kind = .IntegerLiteral },

        // integer octal
        .{ .prefixes = &.{ "0o", "0O" }, .digits = "01234567", .dot = "", .exponents = &.{""}, .signs = &.{""}, .kind = .IntegerLiteral },

        // integer decimal
        .{ .prefixes = &.{ "0d", "0D", "" }, .digits = "0123456789", .dot = "", .exponents = &.{""}, .signs = &.{""}, .kind = .IntegerLiteral },

        // integer duodecimal
        .{ .prefixes = &.{ "0z", "0Z" }, .digits = "0123456789ab", .dot = "", .exponents = &.{""}, .signs = &.{""}, .kind = .IntegerLiteral },
        .{ .prefixes = &.{ "0z", "0Z" }, .digits = "0123456789AB", .dot = "", .exponents = &.{""}, .signs = &.{""}, .kind = .IntegerLiteral },

        // integer hexadecimal
        .{ .prefixes = &.{ "0x", "0X" }, .digits = "0123456789abcdef", .dot = "", .exponents = &.{""}, .signs = &.{""}, .kind = .IntegerLiteral },
        .{ .prefixes = &.{ "0x", "0X" }, .digits = "0123456789ABCDEF", .dot = "", .exponents = &.{""}, .signs = &.{""}, .kind = .IntegerLiteral },

        // integer decimal exp
        .{ .prefixes = &.{""}, .digits = "0123456789", .dot = "", .exponents = &.{ "e", "E" }, .signs = &.{ "+", "" }, .kind = .IntegerLiteral },

        // float binary, float binary noexp
        .{ .prefixes = &.{ "0b", "0B" }, .digits = "01", .dot = ".", .exponents = &.{ "p", "P", "" }, .signs = &.{ "+", "-", "" }, .kind = .FloatLiteral },
        // float binary nodot
        .{ .prefixes = &.{ "0b", "0B" }, .digits = "01", .dot = "", .exponents = &.{ "p", "P" }, .signs = &.{ "+", "-", "" }, .kind = .FloatLiteral },

        // float hexadecimal, float hexadecimal noexp
        .{ .prefixes = &.{ "0x", "0X" }, .digits = "0123456789abcdef", .dot = ".", .exponents = &.{ "p", "P", "" }, .signs = &.{ "+", "-", "" }, .kind = .FloatLiteral },
        .{ .prefixes = &.{ "0x", "0X" }, .digits = "0123456789ABCDEF", .dot = ".", .exponents = &.{ "p", "P", "" }, .signs = &.{ "+", "-", "" }, .kind = .FloatLiteral },
        // float hexadecimal nodot
        .{ .prefixes = &.{ "0x", "0X" }, .digits = "0123456789abcdef", .dot = "", .exponents = &.{ "p", "P" }, .signs = &.{ "+", "-", "" }, .kind = .FloatLiteral },
        .{ .prefixes = &.{ "0x", "0X" }, .digits = "0123456789ABCDEF", .dot = "", .exponents = &.{ "p", "P" }, .signs = &.{ "+", "-", "" }, .kind = .FloatLiteral },

        // float decimal, float decimal noexp
        .{ .prefixes = &.{""}, .digits = "0123456789", .dot = ".", .exponents = &.{ "e", "E", "" }, .signs = &.{ "+", "-", "" }, .kind = .FloatLiteral },
        // float decimal nodot
        .{ .prefixes = &.{""}, .digits = "0123456789", .dot = "", .exponents = &.{ "e", "E" }, .signs = &.{"-"}, .kind = .FloatLiteral },
    };

    const suffixes: []const []const u8 = &.{
        "a",   "A",   "u",   "U",
        "l",   "L",   "z",   "Z",
        "ul",  "UL",  "lu",  "LU",
        "ull", "ULL", "llu", "LLU",
        "uz",  "UZ",  "zu",  "ZU",
        "f",   "F",   "d",   "D",
    };

    for (infos) |info| {
        const digits = info.digits;
        const dot = info.dot;
        const kind = info.kind;

        const digit_l0 = digits[digits.len - 1];
        const digit_l1 = digits[digits.len - 2];

        for (info.prefixes) |prefix| {
            for (info.exponents) |exponent| {
                const active_signs: []const []const u8 = if (exponent.len > 0) info.signs else &.{""};
                const exponent_digits: []const u8 = if (exponent.len > 0) "12_89" else "";

                for (active_signs) |sign| {
                    var fraction_digits: []const u8 = ""; // Can't do it in a if expression bc of some compiler bug
                    if (dot.len > 0) fraction_digits = &.{ '0', '1', '_', digit_l1, digit_l0 };

                    errdefer std.debug.print(
                        "Error: prefix: '{s}' | digits: {s} | dot: '{s}' | fraciton_digits: {s} | exponent: '{s}' | sign: '{s}' | exponent_digits: {s}\n",
                        .{ prefix, digits, dot, fraction_digits, exponent, sign, exponent_digits },
                    );

                    // all
                    try testTokenize(H.fmt("{s}{s}{s}{s}{s}{s}{s}", .{ prefix, digits, dot, fraction_digits, exponent, sign, exponent_digits }), &.{kind});

                    // single digit
                    for (digits) |digit| {
                        const frac_one: []const u8 = if (dot.len > 0) &.{digit} else "";
                        try testTokenize(H.fmt("{s}{c}{s}{s}{s}{s}{s}", .{ prefix, digit, dot, frac_one, exponent, sign, exponent_digits }), &.{kind});
                    }

                    // leading zeros
                    // This compiler bug doesn't occur here, I don't know what's the problem
                    const fraction_zeros: []const u8 = if (dot.len > 0) &.{ '0', '0', '0', '_', digit_l0 } else "";
                    try testTokenize(H.fmt("{s}00_00{s}{s}{s}{s}{s}{s}", .{ prefix, digits, dot, fraction_zeros, exponent, sign, exponent_digits }), &.{kind});

                    // underscore
                    inline for (.{ 1, 2, 3, 4, 8, 13, 16 }) |group_size| {
                        const grouped = H.insertEvery(digits, group_size, '_');
                        const fraction_grouped = if (dot.len > 0) grouped else "";
                        try testTokenize(H.fmt("{s}{s}{s}{s}{s}{s}{s}", .{ prefix, grouped, dot, fraction_grouped, exponent, sign, exponent_digits }), &.{kind});
                    }

                    // weird underscore
                    if (prefix.len != 0) {
                        try testTokenize(H.fmt("{s}_", .{prefix}), &.{ .IntegerLiteral, .Identifier });
                        try testTokenize(H.fmt("{s}_{s}{s}{s}{s}{s}{s}", .{ prefix, digits, dot, fraction_digits, exponent, sign, exponent_digits }), &.{kind});
                        try testTokenize(H.fmt("{s}____{s}{s}{s}{s}{s}{s}", .{ prefix, digits, dot, fraction_digits, exponent, sign, exponent_digits }), &.{kind});
                    }
                    const fraction_weird: []const u8 = if (dot.len > 0) &.{ '0', '_', '_', '_', '_', digit_l0 } else "";
                    const exponent_weird = if (exponent.len > 0) "1____9" else "";
                    try testTokenize(H.fmt("{s}{s}____0{s}{s}{s}{s}{s}", .{ prefix, digits, dot, fraction_weird, exponent, sign, exponent_weird }), &.{kind});
                    try testTokenize(H.fmt("{s}{s}{s}{s}{s}{s}{s}_", .{ prefix, digits, dot, fraction_digits, exponent, sign, exponent_digits }), &.{ kind, .Underscore });
                    try testTokenize(H.fmt("{s}{s}{s}{s}{s}{s}{s}____", .{ prefix, digits, dot, fraction_digits, exponent, sign, exponent_digits }), &.{ kind, .Identifier });

                    // suffix
                    const is_duo = prefix.len == 2 and (prefix[1] == 'z' or prefix[1] == 'Z');
                    const is_hex = prefix.len == 2 and (prefix[1] == 'x' or prefix[1] == 'X');
                    for (suffixes) |suffix| {
                        const is_duo_digit = isDuodecimalDigit(suffix[0]);
                        const is_hex_digit = isHexadecimalDigit(suffix[0]);
                        if (is_hex and is_hex_digit or is_duo and is_duo_digit) continue;
                        try testTokenize(H.fmt("{s}{s}{s}{s}{s}{s}{s}{s}", .{ prefix, digits, dot, fraction_digits, exponent, sign, exponent_digits, suffix }), &.{ kind, .Identifier });
                    }

                    // no valid digits
                    const next_no_digit = H.nextNoDigit(digits[digits.len - 1]).?;
                    const no_digit_kind: Token.Kind = if (next_no_digit <= '9') .IntegerLiteral else .Identifier;
                    if (prefix.len != 0) {
                        try testTokenize(H.fmt("{s}{c}", .{ prefix, next_no_digit }), &.{ .IntegerLiteral, .Identifier });
                    }
                    if (dot.len > 0) {
                        try testTokenize(H.fmt("{s}{s}.{c}", .{ prefix, digits, next_no_digit }), &.{ .IntegerLiteral, .Period, no_digit_kind });
                    }
                    if (exponent.len > 0) {
                        try testTokenize(H.fmt("{s}{s}{c}1", .{ prefix, digits, next_no_digit }), &.{ .IntegerLiteral, no_digit_kind });
                    }
                }

                // nothing after exponent
                if (exponent.len > 0) {
                    const base_kind: Token.Kind = if (dot.len > 0) .FloatLiteral else .IntegerLiteral;
                    const fraction_digits = if (dot.len > 0) digits else "";
                    try testTokenize(H.fmt("{s}{s}{s}{s}{s}", .{ prefix, digits, dot, fraction_digits, exponent }), &.{ base_kind, .Identifier });
                    try testTokenize(H.fmt("{s}{s}{s}{s}{s}-", .{ prefix, digits, dot, fraction_digits, exponent }), &.{ base_kind, .Identifier, .Minus });
                }
            }
        }
    }

    try testTokenize("1.1", &.{.FloatLiteral});
    try testTokenize("1_1.1_1", &.{.FloatLiteral});
    try testTokenize("1_.1_", &.{ .IntegerLiteral, .Underscore, .Period, .IntegerLiteral, .Underscore });
    try testTokenize("1_._1_", &.{ .IntegerLiteral, .Underscore, .Period, .Identifier });

    try testTokenize("1e-1", &.{.FloatLiteral});
    try testTokenize("1_1e-1_1", &.{.FloatLiteral});
    try testTokenize("1_e-1_", &.{ .IntegerLiteral, .Identifier, .Minus, .IntegerLiteral, .Underscore });
    try testTokenize("1_e-___1_", &.{ .IntegerLiteral, .Identifier, .Minus, .Identifier });

    try testTokenize("1e--2", &.{ .IntegerLiteral, .Identifier, .Minus, .Minus, .IntegerLiteral });
    try testTokenize("1e---2", &.{ .IntegerLiteral, .Identifier, .Minus, .Minus, .Minus, .IntegerLiteral });
}

test "Fuzz Tokenizer" {
    try std.testing.fuzz({}, fuzzEntireTokenizer, .{
        .corpus = &.{
            "",
            "0b1010_0101 0o77_1 0d99_0 0z1A_B 0xFF_00 123_456",
            "0b1.1 0b1.0p-2 0xf_f.f_f 0x1.921fb5p+1 123.456e-7 1e+10",
            "0b_1 0x_ 0b1_ 1_.1_ 1_._1_ 1e--2 0x1.p2 0bi 0b1i 12j 3.4k",
            "fn pub const var if else while for return true false and or",
            "_ _1 __ foo_bar123",
            "+ += - -= * *= / /= % %= ! != = == < <= > >= & &= | |= ^ ^= : :=",
            "( ) { } , . ; @ _",
            "// comment\n/// doc comment\n//! top-level doc\n// no newline",
            "   \t\r\n  ",
            "\x00 \xff 0x 0b2 0zG",
        },
    });
}

test "Fuzz Valid Number Literals" {
    try std.testing.fuzz({}, fuzzValidIntegerLiterals, .{});
}

fn testTokenize(buffer: []const u8, expected: ?[]const Token.Kind) !void {
    const allocator = std.testing.allocator;

    var tokenizer = Tokenizer.init(buffer);
    var tokens = tokenizer.tokenize(allocator, false) catch |err| {
        std.debug.print("ERROR: Out of memory", .{});
        return err;
    };
    defer tokens.deinit(allocator);

    const eof_token = tokens.items[tokens.items.len - 1];
    try std.testing.expect(eof_token.kind == .Eof);
    try std.testing.expect(eof_token.start == buffer.len);
    try std.testing.expect(eof_token.end == buffer.len);

    const tokens_no_eof = tokens.items[0 .. tokens.items.len - 1];

    for (tokens_no_eof) |token| {
        errdefer std.debug.print("ERROR: bad token: kind: {any} | span: {}..{} | string: {s}\n", .{ token.kind, token.start, token.end, token.string(buffer) });
        try std.testing.expect(token.kind != .Eof);
        try std.testing.expect(token.start < token.end);
    }

    var previous_token = tokens.items[0];
    for (tokens.items[1..]) |token| {
        errdefer std.debug.print("ERROR: bad chain boundries: previous_token.end = {} !<= token.start = {}\n", .{ previous_token.end, token.start });
        try std.testing.expect(previous_token.end <= token.start);
        previous_token = token;
    }

    const expected_kinds = expected orelse return;

    if (expected_kinds.len != tokens_no_eof.len) {
        std.debug.print("\nERROR:\n", .{});
        std.debug.print("Expected kinds({}): \n", .{expected_kinds.len});
        for (expected_kinds) |expected_kind| {
            std.debug.print("    {any}\n", .{expected_kind});
        }
        std.debug.print("\nTokenized kinds({}): \n", .{tokens_no_eof.len});
        for (tokens_no_eof) |token| {
            std.debug.print("    {any}\n", .{token.kind});
        }
        std.debug.print("\n", .{});
    }
    try std.testing.expectEqual(expected_kinds.len, tokens_no_eof.len);

    for (0.., expected_kinds, tokens_no_eof) |i, expected_kind, token| {
        errdefer std.debug.print("ERROR: incorrect kind: for index: {}\n", .{i});
        try std.testing.expectEqual(expected_kind, token.kind);
    }

    if (expected_kinds.len == 1) {
        switch (expected_kinds[0]) {
            .Comment, .DocComment, .TopLevelDocComment => {},
            else => {
                const trimmed = std.mem.trim(u8, buffer, " \t\r\n");
                try std.testing.expectEqualStrings(trimmed, tokens_no_eof[0].string(buffer));
            },
        }
    }
}

fn fuzzEntireTokenizer(_: void, smith: *std.testing.Smith) !void {
    var buf: [512]u8 = undefined;
    const len = smith.valueRangeAtMost(u9, 0, @intCast(buf.len - 1));
    const input = buf[0..len];
    smith.bytes(input);
    try testTokenize(input, null);
}

fn fuzzValidIntegerLiterals(_: void, smith: *std.testing.Smith) !void {
    const Info = struct {
        prefix: []const u8,
        digits: []const u8,
        dot: []const u8,
        exponent: []const u8,
        signs: []const []const u8,
        kind: Token.Kind,
    };
    const infos: []const Info = &.{
        // binary, binary float, binary float nodot, binary float noexp
        .{ .prefix = "0b", .digits = "01", .dot = "", .exponent = "", .signs = &.{}, .kind = .IntegerLiteral },
        .{ .prefix = "0b", .digits = "01", .dot = ".", .exponent = "p", .signs = &.{ "", "+", "-" }, .kind = .FloatLiteral },
        .{ .prefix = "0b", .digits = "01", .dot = "", .exponent = "p", .signs = &.{ "", "+", "-" }, .kind = .FloatLiteral },
        .{ .prefix = "0b", .digits = "01", .dot = ".", .exponent = "", .signs = &.{}, .kind = .FloatLiteral },

        // octal
        .{ .prefix = "0o", .digits = "01234567", .dot = "", .exponent = "", .signs = &.{}, .kind = .IntegerLiteral },

        // decimal
        .{ .prefix = "0d", .digits = "0123456789", .dot = "", .exponent = "", .signs = &.{}, .kind = .IntegerLiteral },

        // duodecimal
        .{ .prefix = "0z", .digits = "0123456789ab", .dot = "", .exponent = "", .signs = &.{}, .kind = .IntegerLiteral },

        // hexadecimal, hexadecimal float, hexadecimal float nodot, hexadecimal float noexp
        .{ .prefix = "0x", .digits = "0123456789abcdef", .dot = "", .exponent = "", .signs = &.{}, .kind = .IntegerLiteral },
        .{ .prefix = "0x", .digits = "0123456789abcdef", .dot = ".", .exponent = "p", .signs = &.{ "", "-", "+" }, .kind = .FloatLiteral },
        .{ .prefix = "0x", .digits = "0123456789abcdef", .dot = "", .exponent = "p", .signs = &.{ "", "-", "+" }, .kind = .FloatLiteral },
        .{ .prefix = "0x", .digits = "0123456789abcdef", .dot = ".", .exponent = "", .signs = &.{}, .kind = .FloatLiteral },

        // integer, integer scientific
        .{ .prefix = "", .digits = "0123456789", .dot = "", .exponent = "", .signs = &.{}, .kind = .IntegerLiteral },
        .{ .prefix = "", .digits = "0123456789", .dot = "", .exponent = "e", .signs = &.{ "", "+" }, .kind = .IntegerLiteral },

        // float, float scientific, float scientific nodot
        .{ .prefix = "", .digits = "0123456789", .dot = ".", .exponent = "", .signs = &.{}, .kind = .FloatLiteral },
        .{ .prefix = "", .digits = "0123456789", .dot = ".", .exponent = "e", .signs = &.{ "", "-", "+" }, .kind = .FloatLiteral },
        .{ .prefix = "", .digits = "0123456789", .dot = "", .exponent = "e", .signs = &.{"-"}, .kind = .FloatLiteral },
    };

    const Builder = struct {
        const Builder = @This();
        writer: *std.Io.Writer,
        smith: *std.testing.Smith,

        pub fn randomIndex(self: *Builder, len: usize) usize {
            const index = self.smith.valueRangeAtMost(u64, 0, @intCast(len - 1));
            return @intCast(index);
        }

        /// Assumes lower case input
        pub fn writeRandomCase(self: *Builder, str: []const u8) !u8 {
            var len: u8 = 0;
            for (str) |char| {
                const should_to_upper = self.smith.valueRangeAtMost(bool, false, true);
                const can_to_upper = std.ascii.isAlphabetic(char);
                try self.writer.writeByte(if (can_to_upper and should_to_upper) std.ascii.toUpper(char) else char);
                len += 1;
            }
            return len;
        }

        pub fn writeUnderscoreRun(self: *Builder, at_most: u8) !u8 {
            const len = self.smith.valueRangeAtMost(u8, 0, at_most);
            for (0..len) |_| {
                try self.writer.writeByte('_');
            }
            return len;
        }

        pub fn writeRandomDigit(self: *Builder, digits: []const u8) !u8 {
            const digit = digits[self.randomIndex(digits.len)];
            return self.writeRandomCase(&.{digit});
        }

        pub fn writeRandomDigits(self: *Builder, digits: []const u8, at_most: u8) !u8 {
            std.debug.assert(at_most > 0);

            var len: u8 = 0;
            const target_len = self.smith.valueRangeAtMost(u8, 1, at_most);
            len += try self.writeRandomDigit(digits);

            const Strategy = enum { Dense, Grouped, Extreme };
            const strategy = self.smith.valueRangeAtMost(Strategy, .Dense, .Extreme);

            while (len < target_len) {
                const max_underscores: u8 = switch (strategy) {
                    .Dense => 0,
                    .Grouped => @min(2, target_len - len - 1),
                    .Extreme => target_len - len - 1,
                };

                len += try self.writeUnderscoreRun(max_underscores);
                len += try self.writeRandomDigit(digits);
            }
            return len;
        }

        pub fn writeDot(self: *Builder) !u8 {
            try self.writer.writeByte('.');
            return 1;
        }

        pub fn writeRandomSign(self: *Builder, signs: []const []const u8) !u8 {
            const sign = signs[self.randomIndex(signs.len)];
            try self.writer.writeAll(sign);
            return @intCast(sign.len);
        }
    };

    var buf: [256]u8 = undefined;
    var buf_len_left: u8 = 255;
    var writer: std.Io.Writer = .fixed(&buf);

    var b = Builder{ .smith = smith, .writer = &writer };

    const info = infos[b.randomIndex(infos.len)];

    // [prefix]
    if (info.prefix.len > 0) {
        buf_len_left -= try b.writeRandomCase(info.prefix);
        // msg: '19' because the rest needs space if it executes
        // I think the exact number is '15' but lets leave it like that
        buf_len_left -= try b.writeUnderscoreRun(buf_len_left - 19);
    }

    // [prefix]digits
    // Same as msg but with '15' and '11'
    buf_len_left -= try b.writeRandomDigits(info.digits, buf_len_left - 15);

    // [prefix]digits[.digits]
    if (info.dot.len > 0) {
        buf_len_left -= try b.writeDot();
        // Same as msg but with '11' and '6'
        buf_len_left -= try b.writeRandomDigits(info.digits, buf_len_left - 11);
    }

    // [prefix]digits[.digits][exponent[sign]digits]
    if (info.exponent.len > 0) {
        buf_len_left -= try b.writeRandomCase(info.exponent);
        buf_len_left -= try b.writeRandomSign(info.signs);
        // Can consume the rest safely
        buf_len_left -= try b.writeRandomDigits("0123456789", buf_len_left);
    }

    try testTokenize(writer.buffered(), &.{info.kind});
}
