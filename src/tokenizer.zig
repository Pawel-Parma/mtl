const std = @import("std");

const Token = @import("token.zig");

const Tokenizer = @This();
allocator: std.mem.Allocator,

buffer: []const u8,
tokens: Token.Tokens,
index: usize,

pub const Error = error{} || std.mem.Allocator.Error;

pub fn init(allocator: std.mem.Allocator, buffer: []const u8) Tokenizer {
    return .{
        .allocator = allocator,
        .buffer = buffer,
        .tokens = .empty,
        .index = 0,
    };
}

pub fn deinit(self: *Tokenizer) void {
    self.tokens.deinit(self.allocator);
}

pub fn tokenize(self: *Tokenizer) Error!void {
    try self.ensureTokensCapacity();
    while (!self.isEnd()) {
        const token = self.nextToken();
        switch (token.kind) {
            .Newline, .Whitespace => continue,
            else => {},
        }
        try self.tokens.append(self.allocator, token);
    }

    try self.tokens.append(self.allocator, .{ .kind = .Eof, .start = self.buffer.len, .end = self.buffer.len });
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

inline fn ensureTokensCapacity(self: *Tokenizer) !void {
    try self.tokens.ensureTotalCapacityPrecise(self.allocator, self.buffer.len / 3);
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
    return self.index - to_advance;
}

inline fn advanceDigits(self: *Tokenizer, comptime isDigit: fn (u8) callconv(.@"inline") bool) void {
    std.debug.assert(isDigit(self.peek()) or self.peek() == '_');
    while (isDigit(self.peek()) or self.peek() == '_') {
        self.advance();
    }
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

inline fn isIdentifierChar(char: u8) bool {
    return switch (char) {
        'a'...'z', 'A'...'Z', '0'...'9', '_' => true,
        else => false,
    };
}

inline fn isBinaryDigit(char: u8) bool {
    return switch (char) {
        '0'...'1' => true,
        else => false,
    };
}

inline fn isOctalDigit(char: u8) bool {
    return switch (char) {
        '0'...'7' => true,
        else => false,
    };
}

inline fn isDecimalDigit(char: u8) bool {
    return switch (char) {
        '0'...'9' => true,
        else => false,
    };
}

inline fn isDuodecimalDigit(char: u8) bool {
    return switch (char) {
        '0'...'9' => true,
        'a'...'b' => true,
        'A'...'B' => true,
        else => false,
    };
}

inline fn isHexadecimalDigit(char: u8) bool {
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

fn consumeNumber(self: *Tokenizer, comptime isDigit: fn (u8) callconv(.@"inline") bool) Token {
    const start = self.advanceGetIndex();

    var has_digit = false;
    // 0 is bBoOdDzZxX
    var idx: usize = 1;
    while (self.peekAt(idx) != 0) {
        if (isDigit(self.peekAt(idx))) {
            has_digit = true;
            break;
        } else if (self.peekAt(idx) == '_') {
            idx += 1;
        } else {
            break;
        }
    }

    // move into number litreal
    var kind: Token.Kind = .IntegerLiteral;
    if (has_digit) {
        self.advance(); // consume bBoOdDzZxX
        self.advanceDigits(isDigit);
        switch (self.peek()) {
            'i' => {
                self.advance();
                kind = .ComplexIntegerLiteral;
            },
            'j', 'k' => {
                self.advance();
                kind = .QuaternionIntegerLiteral;
            },
            else => {},
        }
    }

    return .{ .kind = kind, .start = start, .end = self.index };
}

// TODO: modularize more, add hex floating
// What I want to have                    | implemented  | test
// ---------------------------------------|--------------|-----------------------
// binary, binary float                   | yes, no      | yes, no
// octal                                  | yes          | yes
// decimal                                | yes          | yes
// duodecimal                             | yes          | yes
// hexadecimal, hexadecimal float         | yes, no      | yes, no
// integer, integer scientific            | yes, yes     | yes, yes
// float, float scientific                | yes, yes     | yes, yes
// complex, quaterion                     | yes, yes     | mostly, mostly  (binary hex float left)
fn numberLiteralToken(self: *Tokenizer) Token {
    std.debug.assert(isDecimalDigit(self.peek()));
    if (self.peek() == '0') {
        // TODO: support ijk
        switch (self.peekNext()) {
            // TODO: support float
            'b', 'B' => return self.consumeNumber(isBinaryDigit),
            'o', 'O' => return self.consumeNumber(isOctalDigit),
            'd', 'D' => return self.consumeNumber(isDecimalDigit),
            'z', 'Z' => return self.consumeNumber(isDuodecimalDigit),
            // TODO: support float
            'x', 'X' => return self.consumeNumber(isHexadecimalDigit),
            else => {},
        }
    }

    var kind: Token.Kind = .IntegerLiteral;
    const start = self.index;

    // digits
    self.advanceDigits(isDecimalDigit);

    // digits[.digits]
    // TODO: and (isdecdifitchar or == '_') ?
    if (self.peek() == '.' and isDecimalDigit(self.peekNext())) {
        self.advance(); // consume '.'
        self.advanceDigits(isDecimalDigit);
        kind = .FloatLiteral;
    }

    // digits[.digits][eE[-]digits]
    if (self.peek() == 'e' or self.peek() == 'E') {
        const exp_start = self.index;
        self.advance();

        // TODO: support +
        const has_minus = self.peek() == '-';
        const has_plus = self.peek() == '+';
        if (has_minus or has_plus) self.advance();

        if (isDecimalDigit(self.peek())) {
            self.advanceDigits(isDecimalDigit);
            if (has_minus) kind = .FloatLiteral;
        } else {
            self.index = exp_start;
        }
    }

    // digits[.digits][eE[-]digits][ijk]
    switch (self.peek()) {
        'i' => {
            self.advance();
            kind = switch (kind) {
                .IntegerLiteral => .ComplexIntegerLiteral,
                .FloatLiteral => .ComplexFloatLiteral,
                else => unreachable,
            };
        },
        'j', 'k' => {
            self.advance();
            kind = switch (kind) {
                .IntegerLiteral => .QuaternionIntegerLiteral,
                .FloatLiteral => .QuaternionFloatLiteral,
                else => unreachable,
            };
        },
        else => {},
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

test "[Complex|Quaternion](Integer base 2, 8, 10, 12, 16) Literals" {
    if (true) {
        return;
    }
    @setEvalBranchQuota(10_000);
    const H = struct {
        var fmt_buf: [128]u8 = undefined;
        var rev_buf: [64]u8 = undefined;
        var sep_buf: [64]u8 = undefined;

        // TODO: check ai, optimize and use bitmask only for isaplha and not all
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

    const kind_variants: []const struct { []const u8, Token.Kind } = &.{
        .{ "", .IntegerLiteral },
        .{ "i", .ComplexIntegerLiteral },
        .{ "j", .QuaternionIntegerLiteral },
        .{ "k", .QuaternionIntegerLiteral },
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
                for (kind_variants) |kind_variant| {
                    const kind_suffix = kind_variant[0];
                    const kind = kind_variant[1];
                    const next_no_digit_kind: Token.Kind = if (next_no_digit < '9') kind else .Identifier;
                    errdefer std.debug.print("ERROR: digits: {s} | prefix: {s} | next_no_digit {c} | kind_suffix: {s} | kind: {} | next_no_digit_kind: {}\n", .{ digits, prefix, next_no_digit, kind_suffix, kind, next_no_digit_kind });
                    errdefer std.debug.print("ERROR: full: {s}{s}{s}\n", .{ prefix, digits, kind_suffix });

                    // all
                    try testTokenize(H.fmt("{s}{s}{s}", .{ prefix, digits, kind_suffix }), &.{kind});
                    try testTokenize(H.fmt("{s}{s}{s}", .{ prefix, reverse_digits, kind_suffix }), &.{kind});

                    // single digit
                    for (digits) |digit| {
                        const number = H.fmt("{s}{c}{s}", .{ prefix, digit, kind_suffix });
                        errdefer std.debug.print("ERROR: number: {s}\n", .{number});
                        try testTokenize(number, &.{kind});
                    }

                    // leading zeros
                    for (digits) |digit| {
                        errdefer std.debug.print("ERROR: [000|000_]\n", .{});
                        try testTokenize(H.fmt("{s}000{c}{s}", .{ prefix, digit, kind_suffix }), &.{kind});
                        try testTokenize(H.fmt("{s}000_{c}{s}", .{ prefix, digit, kind_suffix }), &.{kind});
                    }

                    // underscore
                    inline for (.{ 1, 2, 3, 4, 5, 13 }) |group_size| {
                        errdefer std.debug.print("ERROR: | group_size: {}\n", .{group_size});
                        try testTokenize(H.fmt("{s}{s}{s}", .{ prefix, H.insertEvery(digits, group_size, '_'), kind_suffix }), &.{kind});
                        try testTokenize(H.fmt("{s}{s}{s}", .{ prefix, H.insertEvery(reverse_digits, group_size, '_'), kind_suffix }), &.{kind});
                    }

                    // wierd underscore
                    for (digits) |digit| {
                        errdefer std.debug.print("ERROR: _ digit: {c}\n", .{digit});
                        if (prefix.len != 0) {
                            try testTokenize(H.fmt("{s}_{s}", .{ prefix, kind_suffix }), &.{ .IntegerLiteral, .Identifier });
                            try testTokenize(H.fmt("{s}_{c}{s}", .{ prefix, digit, kind_suffix }), &.{kind});
                            try testTokenize(H.fmt("{s}____{c}{s}", .{ prefix, digit, kind_suffix }), &.{kind});
                        }

                        try testTokenize(H.fmt("{s}{c}_{s}", .{ prefix, digit, kind_suffix }), &.{kind});
                        try testTokenize(H.fmt("{s}{c}__{s}", .{ prefix, digit, kind_suffix }), &.{kind});
                        try testTokenize(H.fmt("{s}{c}__0{s}", .{ prefix, digit, kind_suffix }), &.{kind});
                        try testTokenize(H.fmt("{s}{c}_0_{s}", .{ prefix, digit, kind_suffix }), &.{kind});

                        try testTokenize(H.fmt("{s}{c}{c}{s}", .{ prefix, digit, next_no_digit, kind_suffix }), &.{ .IntegerLiteral, next_no_digit_kind });
                        try testTokenize(H.fmt("{s}{c}{c}0{s}", .{ prefix, digit, next_no_digit, kind_suffix }), &.{ .IntegerLiteral, next_no_digit_kind });
                    }

                    // suffix
                    for (suffixes_table) |suffix_permutations| {
                        for (suffix_permutations) |suffix| {
                            for (digits) |digit| {
                                errdefer std.debug.print("ERROR: suffix: {s} | digit: {c}\n", .{ suffix, digit });
                                if (H.isNoneOrDuoOrHexAndSuffixaA(prefix, suffix)) {
                                    continue;
                                }
                                try testTokenize(H.fmt("{s}{c}{s}{s}", .{ prefix, digit, kind_suffix, suffix }), &.{ kind, .Identifier });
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
}

test "[Complex|Quaternion](Float[Scientific] IntegerScientific base 10) Literals" {
    const H = struct {
        var fmt_buf: [128]u8 = undefined;
        fn fmt(comptime format: []const u8, args: anytype) []const u8 {
            return std.fmt.bufPrint(&fmt_buf, format, args) catch @panic("Format buffer to small");
        }
    };

    const digits = "0123456789";

    const infos: []const struct { []const u8, []const u8, Token.Kind, Token.Kind } = &.{
        .{ "", "", .IntegerLiteral, .FloatLiteral },
        .{ "+", "", .IntegerLiteral, .FloatLiteral },
        .{ "-", "", .FloatLiteral, .FloatLiteral },

        .{ "", "i", .ComplexIntegerLiteral, .ComplexFloatLiteral },
        .{ "+", "i", .ComplexIntegerLiteral, .ComplexFloatLiteral },
        .{ "-", "i", .ComplexFloatLiteral, .ComplexFloatLiteral },

        .{ "", "j", .QuaternionIntegerLiteral, .QuaternionFloatLiteral },
        .{ "+", "j", .QuaternionIntegerLiteral, .QuaternionFloatLiteral },
        .{ "-", "j", .QuaternionFloatLiteral, .QuaternionFloatLiteral },

        .{ "", "k", .QuaternionIntegerLiteral, .QuaternionFloatLiteral },
        .{ "+", "k", .QuaternionIntegerLiteral, .QuaternionFloatLiteral },
        .{ "-", "k", .QuaternionFloatLiteral, .QuaternionFloatLiteral },
    };
    const exponents: []const []const u8 = &.{ "e", "E", "" };
    for (exponents) |exponent| {
        for (infos) |info| {
            const modifier = info[0];
            if (exponent.len == 0 and modifier.len != 0) {
                continue;
            }
            const kind_suffix = info[1];
            const kind = info[2];
            const float_kind = info[3];
            errdefer std.debug.print("ERROR: exponent: \"{s}\" | modifier: \"{s}\" | kind_suffix: {s} | kind: {}]\n", .{ exponent, modifier, kind_suffix, kind });

            // digits
            for (digits) |digit1| {
                for (digits) |digit2| {
                    errdefer std.debug.print("ERROR: all digit1: {c} | digit2: {c}\n", .{ digit1, digit2 });
                    // digit.digit(suffix)
                    try testTokenize(H.fmt("{c}.{c}{s}", .{ digit1, digit2, kind_suffix }), &.{float_kind});

                    // digit(exp)[modifier]digit(suffix)
                    try testTokenize(H.fmt("{c}{s}{s}{c}{s}", .{ digit1, exponent, modifier, digit2, kind_suffix }), &.{kind});
                    // digit.digit(exp)[modifier]digit(suffix)
                    try testTokenize(H.fmt("{c}.{c}{s}{s}{c}{s}", .{ digit1, digit2, exponent, modifier, digit2, kind_suffix }), &.{float_kind});

                    // digit(exp)[modifier](digit)digit(suffix)
                    try testTokenize(H.fmt("{c}{s}{s}{c}{c}{s}", .{ digit1, exponent, modifier, digit1, digit2, kind_suffix }), &.{kind});
                    // digit.digit(exp)[modifier](digit)digit(suffix)
                    try testTokenize(H.fmt("{c}.{c}{s}{s}{c}{c}{s}", .{ digit1, digit2, exponent, modifier, digit1, digit2, kind_suffix }), &.{float_kind});

                    // digit(exp)[modifier]digit(digit)digit(suffix)
                    try testTokenize(H.fmt("{c}{s}{s}{c}{c}{c}{s}", .{ digit1, exponent, modifier, digit2, digit1, digit2, kind_suffix }), &.{kind});
                    // digit.digit(exp)[modifier]digit(digit)digit(suffix)
                    try testTokenize(H.fmt("{c}.{c}{s}{s}{c}{c}{c}{s}", .{ digit1, digit1, exponent, modifier, digit2, digit1, digit2, kind_suffix }), &.{float_kind});

                    // digit(digit)digit(exp)[modifier]digit(suffix)
                    try testTokenize(H.fmt("{c}{c}{c}{s}{s}{c}{s}", .{ digit1, digit2, digit2, exponent, modifier, digit1, kind_suffix }), &.{kind});
                    // digit(digit).digit(exp)[modifier]digit(suffix)
                    try testTokenize(H.fmt("{c}{c}.{c}{s}{s}{c}{s}", .{ digit1, digit2, digit2, exponent, modifier, digit1, kind_suffix }), &.{float_kind});
                }
            }

            // some
            try testTokenize(H.fmt("12345{s}{s}67890{s}", .{ exponent, modifier, kind_suffix }), &.{kind});
            try testTokenize(H.fmt("01234{s}{s}56789{s}", .{ exponent, modifier, kind_suffix }), &.{kind});
            try testTokenize(H.fmt("012.34{s}{s}56789{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});
            try testTokenize(H.fmt("1234567890.0{s}{s}1{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});
            try testTokenize(H.fmt("0123456789.0{s}{s}1{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});
            try testTokenize(H.fmt("12345.67890{s}{s}1{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});
            try testTokenize(H.fmt("0123.456789{s}{s}1{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});

            // underscore
            try testTokenize(H.fmt("123_4{s}{s}56_789_0{s}", .{ exponent, modifier, kind_suffix }), &.{kind});
            try testTokenize(H.fmt("0_123_45{s}{s}6_789{s}", .{ exponent, modifier, kind_suffix }), &.{kind});
            try testTokenize(H.fmt("0_1{s}{s}0_1{s}", .{ exponent, modifier, kind_suffix }), &.{kind});
            try testTokenize(H.fmt("1_2_3_4_4{s}{s}5_6_7_8_9_0{s}", .{ exponent, modifier, kind_suffix }), &.{kind});
            try testTokenize(H.fmt("0_1_2_3_4_5{s}{s}5_6_7_8_9{s}", .{ exponent, modifier, kind_suffix }), &.{kind});
            try testTokenize(H.fmt("0_12.3_45{s}{s}6_789{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});
            try testTokenize(H.fmt("0_123_4.56_789{s}{s}1_2{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});
            try testTokenize(H.fmt("123_45.6_789_0{s}{s}1_2{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});
            try testTokenize(H.fmt("00.0_1{s}{s}0_1{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});
            try testTokenize(H.fmt("0_1.1_0{s}{s}1_0{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});
            try testTokenize(H.fmt("1___1.1___1{s}{s}1____1____{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});

            // suffix
            for ([_][]const u8{ "f", "F", "l", "L" }) |bad_suffix| {
                for (digits) |digit1| {
                    for (digits) |digit2| {
                        // ditit.digit(exponent)[modifier]digit(bad_suffix)
                        try testTokenize(H.fmt("{c}.{c}{s}{s}{c}{s}", .{ digit1, digit2, exponent, modifier, digit2, bad_suffix }), &.{ .FloatLiteral, .Identifier });
                    }
                }
            }

            // big
            try testTokenize(H.fmt("1123{s}{s}1232941232456190123023487{s}", .{ exponent, modifier, kind_suffix }), &.{kind});
            try testTokenize(H.fmt("1212331{s}{s}284376{s}", .{ exponent, modifier, kind_suffix }), &.{kind});

            try testTokenize(H.fmt("1123.1232941232456190123023487{s}{s}1324{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});
            try testTokenize(H.fmt("1212331.284376{s}{s}1920{s}", .{ exponent, modifier, kind_suffix }), &.{float_kind});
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

    try testTokenize("1e--2", &.{ .IntegerLiteral, .Identifier, .Minus, .Minus, .IntegerLiteral });
    try testTokenize("1e---2", &.{ .IntegerLiteral, .Identifier, .Minus, .Minus, .Minus, .IntegerLiteral });
}

// TODO: do test in a for loop for all at onece
test "[Complex|Quaterion](FloatScientific base 2, 16) Literals" {}

fn testTokenize(buffer: []const u8, expected_kinds: []const Token.Kind) !void {
    const allocator = std.testing.allocator;

    var tokenizer = Tokenizer.init(allocator, buffer);
    defer tokenizer.deinit();
    tokenizer.tokenize() catch unreachable;
    const tokens = tokenizer.tokens.items[0 .. tokenizer.tokens.items.len - 1];

    const eof_token = tokenizer.tokens.items[tokenizer.tokens.items.len - 1];
    try std.testing.expect(eof_token.kind == .Eof);
    try std.testing.expect(eof_token.start == buffer.len);
    try std.testing.expect(eof_token.end == buffer.len);

    if (expected_kinds.len != tokens.len) {
        std.debug.print("\nExpected kinds({}): \n", .{expected_kinds.len});
        for (expected_kinds) |expected_kind| {
            std.debug.print("    {any}\n", .{expected_kind});
        }
        std.debug.print("\nTokenized kinds({}): \n", .{tokens.len});
        for (tokens) |token| {
            std.debug.print("    {any}\n", .{token.kind});
        }
        std.debug.print("\n", .{});
    }
    try std.testing.expectEqual(expected_kinds.len, tokens.len);

    for (0.., expected_kinds, tokens) |i, expected_kind, token| {
        errdefer std.debug.print("for kind index {}\n", .{i});
        try std.testing.expectEqual(expected_kind, token.kind);
    }

    var previous_token = tokenizer.tokens.items[0];
    for (tokenizer.tokens.items[1..]) |token| {
        errdefer std.debug.print("previous_token.end = {} !<= token.start = {}\n", .{ previous_token.end, token.start });
        try std.testing.expect(previous_token.end <= token.start);
        previous_token = token;
    }

    for (tokens) |token| {
        errdefer std.debug.print("token.start = {} < token.end = {}\n", .{ token.start, token.end });
        try std.testing.expect(token.start < token.end);
    }

    if (expected_kinds.len == 1) {
        switch (expected_kinds[0]) {
            .Comment, .DocComment, .TopLevelDocComment => {},
            else => {
                const trimmed = std.mem.trim(u8, buffer, " \t\r\n");
                try std.testing.expectEqualStrings(trimmed, tokens[0].string(buffer));
            },
        }
    }
}

// TODO: check fuzz tests
test "fuzz valid integer literals" {
    try std.testing.fuzz({}, fuzzValidIntegerLiterals, .{});
}

test "fuzz entire tokenizer" {
    try std.testing.fuzz({}, fuzzEntireTokenizer, .{
        .corpus = &.{
            "0b1010 0xFF 0z1A 0o77 0d99 12345",
            "fn main() { return 0x0; }",
            "\"unterminated string",
            "// comment at eof",
            "0x 0b2 0zG \x00 \xff",
        },
    });
}

fn fuzzValidIntegerLiterals(_: void, smith: *std.testing.Smith) !void {
    const bases = [_]struct { prefix: []const u8, digits: []const u8 }{
        .{ .prefix = "0b", .digits = "01" },
        .{ .prefix = "0o", .digits = "01234567" },
        .{ .prefix = "0d", .digits = "0123456789" },
        .{ .prefix = "", .digits = "0123456789" },
        .{ .prefix = "0z", .digits = "0123456789ab" },
        .{ .prefix = "0x", .digits = "0123456789abcdef" },
    };

    const base_idx = smith.valueRangeAtMost(u8, 0, bases.len - 1);
    const base = bases[base_idx];

    var buf: [64]u8 = undefined;
    var len: u8 = 0;

    // 1. Write prefix with fuzzer-chosen case (e.g., "0x" or "0X")
    for (base.prefix) |ch| {
        buf[len] = if (smith.value(bool)) std.ascii.toUpper(ch) else std.ascii.toLower(ch);
        len += 1;
    }

    // 2. Write 1..(buf.len - len) valid digits with fuzzer-chosen case
    const digit_count = smith.valueRangeAtMost(u8, 1, @intCast(buf.len - len));
    for (0..digit_count) |_| {
        const d_idx = smith.valueRangeAtMost(u8, 0, @intCast(base.digits.len - 1));
        const d = base.digits[d_idx];
        buf[len] = if (smith.value(bool)) std.ascii.toUpper(d) else std.ascii.toLower(d);
        len += 1;
    }

    const literal = buf[0..len];
    errdefer std.debug.print("FAILED LITERAL: {s}\n", .{literal});
    try testTokenize(literal, &.{.IntegerLiteral});
}

fn fuzzEntireTokenizer(_: void, smith: *std.testing.Smith) !void {
    var buf: [256]u8 = undefined;
    const len = smith.valueRangeAtMost(u8, 0, @intCast(buf.len - 1));
    const input = buf[0..len];
    smith.bytes(input);

    var tokenizer = Tokenizer.init(std.testing.allocator, input);
    var prev_end: usize = 0;
    var token_count: usize = 0;

    try tokenizer.tokenize();
    defer tokenizer.deinit();

    for (tokenizer.tokens.items) |tok| {
        // 1. Span must always stay within input bounds
        std.debug.assert(tok.start <= tok.end);
        std.debug.assert(tok.end <= input.len);

        // 2. Tokens must move forward (no overlapping or infinite loops)
        std.debug.assert(tok.start >= prev_end);

        if (tok.kind == .Eof) break;

        // 3. Every non-EOF token (including .invalid) must consume >= 1 byte
        // (Remove this if your tokenizer stops immediately on .invalid)
        std.debug.assert(tok.end > tok.start);

        prev_end = tok.end;
        token_count += 1;
        std.debug.assert(token_count <= input.len + 1);
    }
}
