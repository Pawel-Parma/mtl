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
        '0'...'9' => true,
        'a'...'b' => true,
        'A'...'B' => true,
        else => false,
    };
}

fn isHexadecimalDigit(char: u8) bool {
    return switch (char) {
        '0'...'9' => true,
        'a'...'f' => true,
        'A'...'F' => true,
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

test "Integer base 2, 8, 10, 12, 16 Literals" {
    @setEvalBranchQuota(10_000);
    const H = struct {
        var fmt_buf: [128]u8 = undefined;
        var rev_buf: [64]u8 = undefined;
        var sep_buf: [64]u8 = undefined;

        // TODO: check ai
        fn casePermutations(comptime str: []const u8) []const []const u8 {
            comptime {
                var letters: usize = 0;
                for (str) |c| {
                    if (std.ascii.isAlphabetic(c)) letters += 1;
                }

                var out: [1 << letters][]const u8 = undefined;
                for (0..out.len) |mask| {
                    var buf = str[0..str.len].*;
                    var bit: usize = 0;
                    for (&buf) |*c| {
                        if (std.ascii.isAlphabetic(c.*)) {
                            c.* = if ((mask >> @intCast(bit)) & 1 == 1)
                                std.ascii.toUpper(c.*)
                            else
                                std.ascii.toLower(c.*);
                            bit += 1;
                        }
                    }
                    const copy = buf;
                    out[mask] = &copy;
                }

                const res = out;
                return &res;
            }
        }

        fn reverseString(str: []const u8) []const u8 {
            for (str, 0..) |c, i| {
                rev_buf[str.len - 1 - i] = c;
            }
            return rev_buf[0..str.len];
        }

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

        fn isNoneOrDuoOrHexAndSuffixaA(prefix: []const u8, suffix: []const u8) bool {
            if (prefix.len != 0 and (suffix[0] == 'a' or suffix[0] == 'A')) {
                switch (prefix[1]) {
                    'z', 'Z', 'x', 'X' => return true,
                    else => {},
                }
            }
            return false;
        }
    };

    const infos_table = comptime blk: {
        const infos: []const struct { []const u8, []const u8 } = &.{
            .{ "0b", "01" },
            .{ "0o", "01234567" },
            .{ "0d", "0123456789" },
            .{ "", "0123456789" },
            .{ "0z", "0123456789AB" },
            .{ "0x", "0123456789ABCDEF" },
        };
        const CaseTable = struct {
            prefixes: []const []const u8,
            digits: []const []const u8,
        };
        var res: [infos.len]CaseTable = undefined;
        for (infos, 0..) |info, i| {
            res[i] = .{
                .prefixes = H.casePermutations(info[0]),
                .digits = H.casePermutations(info[1]),
            };
        }
        break :blk res;
    };

    const suffixes_table = comptime blk: {
        const suffixes: []const []const u8 = &.{
            "a",   "u",   "l",
            "z",   "ul",  "lu",
            "ull", "llu", "uz",
            "zu",
        };

        var res: [suffixes.len][]const []const u8 = undefined;
        for (suffixes, 0..) |suffix, i| {
            res[i] = H.casePermutations(suffix);
        }
        break :blk res;
    };

    for (infos_table) |table| {
        for (table.digits) |digits| {
            for (table.prefixes) |prefix| {
                const reverse_digits = H.reverseString(digits);
                const next_no_digit: u8 = H.nextNoDigit(digits[digits.len - 1]).?;
                const next_no_digit_kind: Token.Kind = if (next_no_digit < '9') .IntegerLiteral else .Identifier;
                errdefer std.debug.print("ERROR: digits: {s} | prefix: {s} | next_no_digit {c} | next_no_digit_kind: {}\n", .{ digits, prefix, next_no_digit, next_no_digit_kind });
                errdefer std.debug.print("ERROR: full: {s}{s}\n", .{ prefix, digits });

                // all
                try testTokenize(H.fmt("{s}{s}", .{ prefix, digits }), &.{.IntegerLiteral});
                try testTokenize(H.fmt("{s}{s}", .{ prefix, reverse_digits }), &.{.IntegerLiteral});

                // single digit
                for (digits) |digit| {
                    const number = H.fmt("{s}{c}", .{ prefix, digit });
                    errdefer std.debug.print("ERROR: number: {s}\n", .{number});
                    try testTokenize(number, &.{.IntegerLiteral});
                }

                // leading zeros
                for (digits) |digit| {
                    errdefer std.debug.print("ERROR: [000|000_]\n", .{});
                    try testTokenize(H.fmt("{s}000{c}", .{ prefix, digit }), &.{.IntegerLiteral});
                    try testTokenize(H.fmt("{s}000_{c}", .{ prefix, digit }), &.{.IntegerLiteral});
                }

                // underscore
                inline for (.{ 1, 2, 3, 4, 5, 13 }) |group_size| {
                    errdefer std.debug.print("ERROR: | group_size: {}\n", .{group_size});
                    try testTokenize(H.fmt("{s}{s}", .{ prefix, H.insertEvery(digits, group_size, '_') }), &.{.IntegerLiteral});
                    try testTokenize(H.fmt("{s}{s}", .{ prefix, H.insertEvery(reverse_digits, group_size, '_') }), &.{.IntegerLiteral});
                }

                // weird underscore
                for (digits) |digit| {
                    errdefer std.debug.print("ERROR: _ digit: {c}\n", .{digit});
                    if (prefix.len != 0) {
                        try testTokenize(H.fmt("{s}_", .{prefix}), &.{ .IntegerLiteral, .Identifier });
                        try testTokenize(H.fmt("{s}_{c}", .{ prefix, digit }), &.{.IntegerLiteral});
                        try testTokenize(H.fmt("{s}____{c}", .{ prefix, digit }), &.{.IntegerLiteral});
                    }

                    try testTokenize(H.fmt("{s}{c}_", .{ prefix, digit }), &.{ .IntegerLiteral, .Underscore });
                    try testTokenize(H.fmt("{s}{c}__", .{ prefix, digit }), &.{ .IntegerLiteral, .Identifier });
                    try testTokenize(H.fmt("{s}{c}__0", .{ prefix, digit }), &.{.IntegerLiteral});
                    try testTokenize(H.fmt("{s}{c}_0_", .{ prefix, digit }), &.{ .IntegerLiteral, .Underscore });

                    try testTokenize(H.fmt("{s}{c}{c}", .{ prefix, digit, next_no_digit }), &.{ .IntegerLiteral, next_no_digit_kind });
                    try testTokenize(H.fmt("{s}{c}{c}0", .{ prefix, digit, next_no_digit }), &.{ .IntegerLiteral, next_no_digit_kind });
                }

                // suffix
                for (suffixes_table) |suffix_permutations| {
                    for (suffix_permutations) |suffix| {
                        for (digits) |digit| {
                            errdefer std.debug.print("ERROR: suffix: {s} | digit: {c}\n", .{ suffix, digit });
                            if (H.isNoneOrDuoOrHexAndSuffixaA(prefix, suffix)) {
                                continue;
                            }
                            try testTokenize(H.fmt("{s}{c}{s}", .{ prefix, digit, suffix }), &.{ .IntegerLiteral, .Identifier });
                        }
                    }
                }

                // no valid digits
                if (prefix.len != 0) {
                    var prev_no_digit = digits[digits.len - 1];
                    while (H.nextNoDigit(prev_no_digit)) |no_digit| {
                        errdefer std.debug.print("ERROR: prefix: {s} | no_digit: {c}\n", .{ prefix, no_digit });
                        const no_digit_kind = Token.keywords.get(&.{ prefix[1], no_digit }) orelse .Identifier;
                        try testTokenize(H.fmt("{s}{c}", .{ prefix, no_digit }), &.{ .IntegerLiteral, no_digit_kind });
                        prev_no_digit = no_digit;
                    }
                }
            }
        }
    }
}

test "Float[Scientific] IntegerScientific base 10 Literals" {
    const H = struct {
        var fmt_buf: [128]u8 = undefined;
        fn fmt(comptime format: []const u8, args: anytype) []const u8 {
            return std.fmt.bufPrint(&fmt_buf, format, args) catch @panic("Format buffer to small");
        }
    };

    const digits = "0123456789";

    const infos: []const struct { []const u8, Token.Kind } = &.{
        .{ "", .IntegerLiteral },
        .{ "+", .IntegerLiteral },
        .{ "-", .FloatLiteral },
    };
    const exponents: []const []const u8 = &.{ "e", "E", "" };
    for (exponents) |exponent| {
        for (infos) |info| {
            const modifier = info[0];
            if (exponent.len == 0 and modifier.len != 0) {
                continue;
            }
            const kind = info[1];
            errdefer std.debug.print("ERROR: exponent: \"{s}\" | modifier: \"{s}\" | kind: {}]\n", .{ exponent, modifier, kind });

            // digits
            for (digits) |digit1| {
                for (digits) |digit2| {
                    errdefer std.debug.print("ERROR: all digit1: {c} | digit2: {c}\n", .{ digit1, digit2 });
                    // digit.digit
                    try testTokenize(H.fmt("{c}.{c}", .{ digit1, digit2 }), &.{.FloatLiteral});

                    // digit(exp)[modifier]digit
                    try testTokenize(H.fmt("{c}{s}{s}{c}", .{ digit1, exponent, modifier, digit2 }), &.{kind});
                    // digit.digit(exp)[modifier]digit
                    try testTokenize(H.fmt("{c}.{c}{s}{s}{c}", .{ digit1, digit2, exponent, modifier, digit2 }), &.{.FloatLiteral});

                    // digit(exp)[modifier](digit)digit
                    try testTokenize(H.fmt("{c}{s}{s}{c}{c}", .{ digit1, exponent, modifier, digit1, digit2 }), &.{kind});
                    // digit.digit(exp)[modifier](digit)digit
                    try testTokenize(H.fmt("{c}.{c}{s}{s}{c}{c}", .{ digit1, digit2, exponent, modifier, digit1, digit2 }), &.{.FloatLiteral});

                    // digit(exp)[modifier]digit(digit)digit
                    try testTokenize(H.fmt("{c}{s}{s}{c}{c}{c}", .{ digit1, exponent, modifier, digit2, digit1, digit2 }), &.{kind});
                    // digit.digit(exp)[modifier]digit(digit)digit
                    try testTokenize(H.fmt("{c}.{c}{s}{s}{c}{c}{c}", .{ digit1, digit1, exponent, modifier, digit2, digit1, digit2 }), &.{.FloatLiteral});

                    // digit(digit)digit(exp)[modifier]digit
                    try testTokenize(H.fmt("{c}{c}{c}{s}{s}{c}", .{ digit1, digit2, digit2, exponent, modifier, digit1 }), &.{kind});
                    // digit(digit).digit(exp)[modifier]digit
                    try testTokenize(H.fmt("{c}{c}.{c}{s}{s}{c}", .{ digit1, digit2, digit2, exponent, modifier, digit1 }), &.{.FloatLiteral});
                }
            }

            // some
            try testTokenize(H.fmt("12345{s}{s}67890", .{ exponent, modifier }), &.{kind});
            try testTokenize(H.fmt("01234{s}{s}56789", .{ exponent, modifier }), &.{kind});
            try testTokenize(H.fmt("012.34{s}{s}56789", .{ exponent, modifier }), &.{.FloatLiteral});
            try testTokenize(H.fmt("1234567890.0{s}{s}1", .{ exponent, modifier }), &.{.FloatLiteral});
            try testTokenize(H.fmt("0123456789.0{s}{s}1", .{ exponent, modifier }), &.{.FloatLiteral});
            try testTokenize(H.fmt("12345.67890{s}{s}1", .{ exponent, modifier }), &.{.FloatLiteral});
            try testTokenize(H.fmt("0123.456789{s}{s}1", .{ exponent, modifier }), &.{.FloatLiteral});

            // underscore
            try testTokenize(H.fmt("123_4{s}{s}56_789_0", .{ exponent, modifier }), &.{kind});
            try testTokenize(H.fmt("0_123_45{s}{s}6_789", .{ exponent, modifier }), &.{kind});
            try testTokenize(H.fmt("0_1{s}{s}0_1", .{ exponent, modifier }), &.{kind});
            try testTokenize(H.fmt("1_2_3_4_4{s}{s}5_6_7_8_9_0", .{ exponent, modifier }), &.{kind});
            try testTokenize(H.fmt("0_1_2_3_4_5{s}{s}5_6_7_8_9", .{ exponent, modifier }), &.{kind});
            try testTokenize(H.fmt("0_12.3_45{s}{s}6_789", .{ exponent, modifier }), &.{.FloatLiteral});
            try testTokenize(H.fmt("0_123_4.56_789{s}{s}1_2", .{ exponent, modifier }), &.{.FloatLiteral});
            try testTokenize(H.fmt("123_45.6_789_0{s}{s}1_2", .{ exponent, modifier }), &.{.FloatLiteral});
            try testTokenize(H.fmt("00.0_1{s}{s}0_1", .{ exponent, modifier }), &.{.FloatLiteral});
            try testTokenize(H.fmt("0_1.1_0{s}{s}1_0", .{ exponent, modifier }), &.{.FloatLiteral});
            try testTokenize(H.fmt("1___1.1___1{s}{s}1____1", .{ exponent, modifier }), &.{.FloatLiteral});
            try testTokenize(H.fmt("1___1.1___1{s}{s}1____1____", .{ exponent, modifier }), &.{ .FloatLiteral, .Identifier });
            // suffix
            for ([_][]const u8{ "f", "F", "l", "L" }) |suffix| {
                for (digits) |digit1| {
                    for (digits) |digit2| {
                        // digit.digit(exponent)[modifier]digit(bad_suffix)
                        try testTokenize(H.fmt("{c}.{c}{s}{s}{c}{s}", .{ digit1, digit2, exponent, modifier, digit2, suffix }), &.{ .FloatLiteral, .Identifier });
                    }
                }
            }

            // big
            try testTokenize(H.fmt("1123{s}{s}1232941232456190123023487", .{ exponent, modifier }), &.{kind});
            try testTokenize(H.fmt("1212331{s}{s}284376", .{ exponent, modifier }), &.{kind});

            try testTokenize(H.fmt("1123.1232941232456190123023487{s}{s}1324", .{ exponent, modifier }), &.{.FloatLiteral});
            try testTokenize(H.fmt("1212331.284376{s}{s}1920", .{ exponent, modifier }), &.{.FloatLiteral});
        }

        // nothing after exponent
        if (exponent.len != 0) {
            for (digits) |digit1| {
                // digit(exp)
                try testTokenize(H.fmt("{c}{s}", .{ digit1, exponent }), &.{ .IntegerLiteral, .Identifier });
                for (digits) |digit2| {
                    // digit.digit(exp)
                    try testTokenize(H.fmt("{c}.{c}{s}", .{ digit1, digit2, exponent }), &.{ .FloatLiteral, .Identifier });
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

// TODO: Add tests
// What I want to  have             | implemented | test
// -------------------------------- | ------------| -----------------------
// binary float, noexp float        | yes, yes    | no, no
// hexadecimal float, noexp float   | yes, yes    | no, no
test "Float[Scientific] base 2, 16 Literals" {
    @setEvalBranchQuota(10_000);
    const H = struct {
        var fmt_buf: [128]u8 = undefined;
        // TODO: check ai
        fn casePermutations(comptime str: []const u8) []const []const u8 {
            comptime {
                var letters: usize = 0;
                for (str) |c| {
                    if (std.ascii.isAlphabetic(c)) letters += 1;
                }

                var out: [1 << letters][]const u8 = undefined;
                for (0..out.len) |mask| {
                    var buf = str[0..str.len].*;
                    var bit: usize = 0;
                    for (&buf) |*c| {
                        if (std.ascii.isAlphabetic(c.*)) {
                            c.* = if ((mask >> @intCast(bit)) & 1 == 1)
                                std.ascii.toUpper(c.*)
                            else
                                std.ascii.toLower(c.*);
                            bit += 1;
                        }
                    }
                    const copy = buf;
                    out[mask] = &copy;
                }

                const res = out;
                return &res;
            }
        }

        fn fmt(comptime format: []const u8, args: anytype) []const u8 {
            return std.fmt.bufPrint(&fmt_buf, format, args) catch @panic("Format buffer to small");
        }
    };

    const infos_table = comptime blk: {
        const infos: []const struct { []const u8, []const u8 } = &.{
            .{ "0b", "01" },
            .{ "0x", "0123456789ABCDEF" },
        };
        const CaseTable = struct {
            prefixes: []const []const u8,
            digits: []const []const u8,
        };
        var res: [infos.len]CaseTable = undefined;
        for (infos, 0..) |info, i| {
            res[i] = .{
                .prefixes = H.casePermutations(info[0]),
                .digits = H.casePermutations(info[1]),
            };
        }
        break :blk res;
    };

    for (infos_table) |info| {
        for (info.digits) |digits| {
            for (info.prefixes) |prefix| {
                // all
                // try testTokenize(H.fmt("{s}{c}.{c}", .{ prefix, digits }), &.{.FloatLiteral});
                // try testTokenize(H.fmt("{s}{c}.{c}", .{ prefix, digits }), &.{.FloatLiteral});

                //
                for (digits) |digit1| {
                    for (digits) |digit2| {
                        try testTokenize(H.fmt("{s}{c}.{c}", .{ prefix, digit1, digit2 }), &.{.FloatLiteral});
                    }
                }
            }
        }
    }

    try testTokenize("0b1111_1111.1111_1111", &.{.FloatLiteral});
    try testTokenize("0xf_f.f_f", &.{.FloatLiteral});
    try testTokenize("0b1111_1111.1111_1111p12", &.{.FloatLiteral});
    try testTokenize("0xf_f.f_fp12", &.{.FloatLiteral});
}

test "fuzz entire tokenizer" {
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

test "fuzz valid number literals" {
    try std.testing.fuzz({}, fuzzValidIntegerLiterals, .{});
}

fn testTokenize(buffer: []const u8, expected_kinds_nullable: ?[]const Token.Kind) !void {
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

    const expected_kinds = expected_kinds_nullable orelse return;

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

// TODO:
fn fuzzValidIntegerLiterals(_: void, smith: *std.testing.Smith) !void {
    const Spec = struct {
        prefix: []const u8,
        digits: []const u8,
        dot: []const u8,
        exponents: []const []const u8,
        signs: []const []const u8,
        kind: Token.Kind,
    };
    const specs: []const Spec = &.{
        // binary, binary float, binary float noexp
        .{ .prefix = "0b", .digits = "01", .dot = "", .exponents = &.{}, .signs = &.{}, .kind = .IntegerLiteral },
        .{ .prefix = "0b", .digits = "01", .dot = ".", .exponents = &.{ "p", "P" }, .signs = &.{ "", "+", "-" }, .kind = .FloatLiteral },
        .{ .prefix = "0b", .digits = "01", .dot = ".", .exponents = &.{}, .signs = &.{}, .kind = .FloatLiteral },

        // octal
        .{ .prefix = "0o", .digits = "01234567", .dot = "", .exponents = &.{}, .signs = &.{}, .kind = .IntegerLiteral },

        // decimal
        .{ .prefix = "0d", .digits = "0123456789", .dot = "", .exponents = &.{}, .signs = &.{}, .kind = .IntegerLiteral },

        // duodecimal
        .{ .prefix = "0z", .digits = "0123456789ab", .dot = "", .exponents = &.{}, .signs = &.{}, .kind = .IntegerLiteral },

        // hexadecimal, hexadecimal float, hexadecimal float noexp
        .{ .prefix = "0x", .digits = "0123456789abcdef", .dot = "", .exponents = &.{}, .signs = &.{}, .kind = .IntegerLiteral },
        .{ .prefix = "0x", .digits = "0123456789abcdef", .dot = ".", .exponents = &.{ "p", "P" }, .signs = &.{ "", "-", "+" }, .kind = .FloatLiteral },
        .{ .prefix = "0x", .digits = "0123456789abcdef", .dot = ".", .exponents = &.{}, .signs = &.{}, .kind = .FloatLiteral },

        // integer, integer scientific
        .{ .prefix = "", .digits = "01234567890", .dot = "", .exponents = &.{}, .signs = &.{}, .kind = .IntegerLiteral },
        .{ .prefix = "", .digits = "01234567890", .dot = "", .exponents = &.{ "e", "E" }, .signs = &.{ "", "+" }, .kind = .IntegerLiteral },

        // float, float scientific
        .{ .prefix = "", .digits = "01234567890", .dot = ".", .exponents = &.{}, .signs = &.{}, .kind = .FloatLiteral },
        .{ .prefix = "", .digits = "01234567890", .dot = ".", .exponents = &.{ "e", "E" }, .signs = &.{ "", "-", "+" }, .kind = .FloatLiteral },
    };
    _ = specs;
    _ = smith;

    // const spec_idx = smith.valueRangeAtMost(u8, 0, specs.len - 1);
    // const spec = specs[spec_idx];
    //
    // var buf: [512]u8 = undefined;
    // var w: std.Io.Writer = .fixed(&buf);

    // [prefix]
    // for (spec.prefix) |char| {
    // const to_upper = std.ascii.isAlphabetic(char) and smith.nextBool();
    // try w.writeByte(if (to_upper) std.ascii.toUpper(char) else char);
    // }

    // [prefix]digits
    // const int_len = 1 + smith.nextLessThan(usize, 12); // TODO;
    // for (0..int_len) |i| {
    //     // if (i > 0 and smith.nextBool()) try w.writeByte('_');
    //     const digit_idx = smith.nextLessThan(usize, spec.digits.len); // TODO;
    //     var d = spec.digits[digit_idx];
    //     if (std.ascii.isAlphabetic(d) and smith.nextBool()) d = std.ascii.toLower(d);
    //     w.writeByte(d) catch return;
    // }

    // [prefix]digits[.digits]

    // [prefix]digits[.digits][exponent[sign]digits]

    // try testTokenize(w.buffered(), &.{spec.kind});

    // const b = "{prefix} {cdigits1} [{dot}{cdigits2}] [{exponent}{sign}{cdigits3}]";

    // const bases = [_]struct { prefix: []const u8, digits: []const u8 }{
    //     .{ .prefix = "0b", .digits = "01" },
    //     .{ .prefix = "0o", .digits = "01234567" },
    //     .{ .prefix = "0d", .digits = "0123456789" },
    //     .{ .prefix = "", .digits = "0123456789" },
    //     .{ .prefix = "0z", .digits = "0123456789ab" },
    //     .{ .prefix = "0x", .digits = "0123456789abcdef" },
    // };
    //
    // const base_idx = smith.valueRangeAtMost(u8, 0, bases.len - 1);
    // const base = bases[base_idx];
    //
    // var buf: [64]u8 = undefined;
    // var len: u8 = 0;
    //
    // // 1. Write prefix with fuzzer-chosen case (e.g., "0x" or "0X")
    // for (base.prefix) |ch| {
    //     buf[len] = if (smith.value(bool)) std.ascii.toUpper(ch) else std.ascii.toLower(ch);
    //     len += 1;
    // }
    //
    // // 2. Write 1..(buf.len - len) valid digits with fuzzer-chosen case
    // const digit_count = smith.valueRangeAtMost(u8, 1, @intCast(buf.len - len));
    // for (0..digit_count) |_| {
    //     const d_idx = smith.valueRangeAtMost(u8, 0, @intCast(base.digits.len - 1));
    //     const d = base.digits[d_idx];
    //     buf[len] = if (smith.value(bool)) std.ascii.toUpper(d) else std.ascii.toLower(d);
    //     len += 1;
    // }
    //
    // const literal = buf[0..len];
    // errdefer std.debug.print("FAILED LITERAL: {s}\n", .{literal});
    // try testTokenize(literal, &.{.IntegerLiteral});
}
