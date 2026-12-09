const std = @import("std");

const File = @import("file.zig");
const Token = @import("token.zig");
const Node = @import("node.zig");

const Diagnostic = @import("diagnostic.zig");

const Parser = @This();
allocator: std.mem.Allocator,
file: File,

ast: Node.Nodes,
current: usize,
diagnostics: Diagnostic.Diagnostics,

pub const Error = error{
    ParsingFailed,
} || std.mem.Allocator.Error;

pub fn init(allocator: std.mem.Allocator, file: File) Parser {
    return .{
        .allocator = allocator,
        .file = file,
        .ast = .empty,
        .current = 0,
        .diagnostics = .empty,
    };
}

pub fn parse(self: *Parser) Error!void {
    try self.ensureAstCapacity();
    while (!self.isAtEnd()) {
        self.parseTopLevelStatement() catch {
            self.synchronizeTopLevel();
        };
    }
    if (self.diagnostics.items.len != 0) {
        return Error.ParsingFailed;
    }
}

fn parseTopLevelStatement(self: *Parser) Error!void {
    const token = self.peek();
    return switch (token.kind) {
        .Var, .Const => try self.parseDeclaration(),
        .Fn => try self.parseFunction(),
        .Pub => try self.parsePub(),
        .Comment, .DocComment, .TopLevelDocComment => self.parseTopLevelComment(),
        else => self.reportError("Unexpected top level token <Cyan:{any}>\n", .{token.kind}),
    };
}

fn parseStatement(self: *Parser) Error!void {
    const token = self.peek();
    return switch (token.kind) {
        .Var, .Const => try self.parseDeclaration(),
        .CurlyLeft => try self.parseBlock(),
        .Return => try self.parseReturn(),
        .Underscore => try self.parseUnderscore(),
        .Identifier, .At => try self.parseExpressionStatement(),
        .Comment, .DocComment => self.parseComment(),
        else => self.reportError("Unexpected token <Cyan:{any}>\n", .{token.kind}),
    };
}
inline fn ensureAstCapacity(self: *Parser) !void {
    try self.ast.ensureTotalCapacity(self.allocator, self.file.tokens.items.len);
}

inline fn isComment(kind: Token.Kind) bool {
    return kind == .Comment or kind == .DocComment;
}

inline fn index(self: *Parser) usize {
    return self.current;
}

inline fn nextIndex(self: *Parser) usize {
    // TODO: simplify
    var i = self.current + 1;
    while (i < self.file.tokens.items.len and isComment(self.file.tokens.items[i].kind)) {
        i += 1;
    }
    return i;
}

inline fn advance(self: *Parser) void {
    self.current = self.nextIndex();
}

inline fn advanceGetIndex(self: *Parser) usize {
    const idx = self.index();
    self.advance();
    return idx;
}

inline fn peek(self: *Parser) Token {
    return self.file.tokens.items[self.index()];
}

inline fn peekNext(self: *Parser) Token {
    return self.file.tokens.items[self.nextIndex()];
}

inline fn isAtEnd(self: *Parser) bool {
    return self.peek().kind == .Eof;
}

inline fn isNextAtEnd(self: *Parser) bool {
    return self.peekNext().kind == .Eof;
}

fn expectOneOf(self: *Parser, comptime kinds: []const Token.Kind) !Token {
    const token = self.peek();
    inline for (kinds) |kind| {
        if (token.kind == kind) {
            self.advance();
            return token;
        }
    }

    if (kinds.len == 1) {
        if (kinds[0] == .Semicolon) {
            return self.reportMissingSemicolon("Expected <Cyan:{any}>, found <Cyan:{any}>\n", .{ kinds[0], token.kind });
        }
        return self.reportError("Expected <Cyan:{any}>, found <Cyan:{any}>\n", .{ kinds[0], token.kind });
    } else {
        return self.reportError("Expected <Cyan:{any}>, found <Cyan:{any}>\n", .{ kinds, token.kind });
    }
}

inline fn expect(self: *Parser, comptime kind: Token.Kind) !void {
    _ = try self.expectOneOf(&.{kind});
}

fn synchronizeTopLevel(self: *Parser) void {
    var curly_balance: i32 = 0;
    while (!self.isAtEnd()) {
        const token = self.peek();
        switch (token.kind) {
            .Const, .Var => if (curly_balance == 0) {
                break;
            },
            .Fn, .Pub => break,
            .CurlyLeft => curly_balance += 1,
            .CurlyRight => curly_balance -= 1,
            else => {},
        }
        self.advance();
    }
}

fn synchronize(self: *Parser) void {
    while (!self.isAtEnd()) {
        const token = self.peek();
        if (token.kind == .CurlyRight) break;
        self.advance();
        if (token.kind == .Semicolon) break;
    }
}

inline fn makeLeaf(kind: Node.Kind, token_index: ?usize) Node {
    return .{ .kind = kind, .children = 0, .token_index = token_index };
}

inline fn pushNode(self: *Parser, node: Node) !void {
    try self.ast.append(self.allocator, node);
}

inline fn pushNodes(self: *Parser, nodes: []const Node) !void {
    try self.ast.appendSlice(self.allocator, nodes);
}

inline fn lastPushedIndex(self: *Parser) usize {
    return @intCast(self.ast.items.len - 1);
}

fn nodesToHeapSlice(self: *Parser, nodes: anytype) ![]Node {
    var slice: std.ArrayList(Node) = .empty;
    switch (@TypeOf(nodes)) {
        Node => try slice.append(self.allocator, nodes),
        else => inline for (nodes) |node| {
            switch (@TypeOf(node)) {
                Node => try slice.append(self.allocator, node),
                []Node => try slice.appendSlice(self.allocator, node),
                else => @compileError("unexpected type"),
            }
        },
    }
    return slice.items;
}

fn reportError(self: *Parser, comptime fmt: []const u8, args: anytype) Error {
    try self.diagnostics.append(self.allocator, try .init(self.allocator, fmt, args, self.peek(), false));
    return Error.ParsingFailed;
}

fn reportMissingSemicolon(self: *Parser, comptime fmt: []const u8, args: anytype) Error {
    var idx = self.current;
    while (idx > 0) {
        idx -= 1;
        if (!isComment(self.file.tokens.items[idx].kind)) {
            break;
        }
    }
    const token = self.file.tokens.items[idx];

    try self.diagnostics.append(self.allocator, try .init(self.allocator, fmt, args, token, true));
    return Error.ParsingFailed;
}

fn parseTopLevelComment(self: *Parser) void {
    self.advance();
}

fn parseComment(self: *Parser) void {
    self.advance();
}

fn parseDeclaration(self: *Parser) !void {
    const declaration_index = self.index();
    const declaration = try self.expectOneOf(&.{ .Var, .Const });
    try self.pushNode(.{ .kind = .Declaration, .children = 3, .token_index = declaration_index });

    const name_identifier_index = self.index();
    try self.expect(.Identifier);
    try self.pushNode(makeLeaf(.Identifier, name_identifier_index));

    const token = switch (declaration.kind) {
        .Const => try self.expectOneOf(&.{ .Colon, .Equals }),
        .Var => try self.expectOneOf(&.{ .Colon, .ColonEquals }),
        else => unreachable,
    };
    if (token.kind == .Colon) {
        try self.pushNode(.{ .kind = .Expression, .children = 1 });
        const expression = try self.parseExpressionWithPrecedence(Token.Precedence.Lowest);
        try self.pushNodes(expression);
        try self.expect(.Equals);
    } else {
        try self.pushNode(makeLeaf(.Expression, null));
    }

    try self.parseExpression();
    try self.expect(.Semicolon);
}

fn parseFunction(self: *Parser) !void {
    const fn_index = self.index();
    try self.expect(.Fn);
    try self.pushNode(.{ .kind = .Function, .children = 4, .token_index = fn_index });

    const identifier_index = self.index();
    try self.expect(.Identifier);
    try self.pushNode(makeLeaf(.Identifier, identifier_index));

    try self.expect(.ParenLeft);
    try self.parseParameters();
    try self.expect(.ParenRight);

    // TODO: change to expression
    const type_index = self.index();
    try self.expect(.Identifier);
    try self.pushNode(makeLeaf(.Identifier, type_index));

    try self.parseBlock();
}

fn parseParameters(self: *Parser) !void {
    try self.pushNode(.{ .kind = .Parameters, .children = 0 });
    const parameters_index = self.lastPushedIndex();

    var children: usize = 0;
    if (!self.isAtEnd() and self.peek().kind != .ParenRight) {
        try self.parseParameter();
        children += 1;
    }
    while (!self.isAtEnd() and self.peek().kind == .Comma) {
        self.advance();
        if (!self.isAtEnd() and self.peek().kind == .ParenRight) {
            break;
        }
        try self.parseParameter();
        children += 1;
    }

    if (!self.isAtEnd() and self.peek().kind == .Comma) {
        self.advance();
    }

    self.ast.items[parameters_index].children = children;
}

fn parseParameter(self: *Parser) !void {
    try self.pushNode(.{ .kind = .Parameter, .children = 2 });

    const parameter_identifier_index = self.index();
    try self.expect(.Identifier);
    try self.pushNode(makeLeaf(.Identifier, parameter_identifier_index));
    try self.expect(.Colon);

    const type_index = self.index();
    // TODO: change to expression
    try self.expect(.Identifier);
    try self.pushNode(makeLeaf(.Identifier, type_index));
}

fn parsePub(self: *Parser) !void {
    const token_index = self.advanceGetIndex();
    try self.pushNode(.{ .kind = .Public, .children = 1, .token_index = token_index });

    const token = self.peek();
    return switch (token.kind) {
        .Var, .Const => self.parseDeclaration(),
        .Fn => self.parseFunction(),
        else => self.reportError("unexpected token <Cyan:{any}> after pub\n", .{token.kind}),
    };
}

fn parseBlock(self: *Parser) Error!void {
    try self.expect(.CurlyLeft);
    try self.pushNode(.{ .kind = .Scope, .children = 0 });
    const scope_index = self.lastPushedIndex();

    var children: usize = 0;
    while (!self.isAtEnd() and self.peek().kind != .CurlyRight) {
        if (isComment(self.peek().kind)) {
            self.parseComment();
            continue;
        }
        self.parseStatement() catch {
            self.synchronize();
            continue;
        };
        children += 1;
    }
    try self.expect(.CurlyRight);

    self.ast.items[scope_index].children = children;
}

fn parseReturn(self: *Parser) !void {
    const return_index = self.index();
    try self.expect(.Return);
    if (!self.isAtEnd() and self.peek().kind != .Semicolon) {
        try self.pushNode(.{ .kind = .Return, .children = 1, .token_index = return_index });
        try self.parseExpression();
    } else {
        try self.pushNode(.{ .kind = .Return, .children = 0, .token_index = return_index });
    }
    try self.expect(.Semicolon);
}

fn parseUnderscore(self: *Parser) !void {
    try self.expect(.Underscore);
    try self.pushNode(.{ .kind = .IgnoreResult, .children = 1 });
    try self.expect(.Equals);
    try self.parseExpression();
    try self.expect(.Semicolon);
}

fn parseExpressionStatement(self: *Parser) !void {
    const start_index = self.index();
    const id = try self.expectOneOf(&.{ .Identifier, .At });
    switch (id.kind) {
        .Identifier => {
            try self.pushNode(.{ .kind = .ExpressionStatement, .children = 1 });
            self.current = start_index;
            const token_next = self.peekNext();
            switch (token_next.kind) {
                .ParenLeft => {
                    const expression = try self.parseExpressionWithPrecedence(Token.Precedence.Lowest);
                    try self.pushNodes(expression);
                },
                .Equals, .PlusEquals, .MinusEquals, .StarEquals, .SlashEquals, .PercentEquals => {
                    try self.pushNode(.{ .kind = .Mutation, .children = 3 });
                    try self.pushNode(makeLeaf(.Identifier, self.index()));
                    self.advance();
                    const kind: Node.Kind = switch (token_next.kind) {
                        .Equals => .Equals,
                        .PlusEquals => .PlusEquals,
                        .MinusEquals => .MinusEquals,
                        .StarEquals => .StarEquals,
                        .SlashEquals => .SlashEquals,
                        .PercentEquals => .PercentEquals,
                        else => unreachable,
                    };
                    try self.pushNode(makeLeaf(kind, null));
                    self.advance();
                    try self.parseExpression();
                },
                else => {
                    self.advance();
                    return self.reportError("Unexpected token <Cyan:{any}> in parseExpressionStatement\n", .{token_next.kind});
                },
            }
        },
        .At => {
            try self.pushNode(.{ .kind = .Builtin, .children = 2 });

            const identifier_index = self.index();
            try self.expect(.Identifier);
            try self.pushNode(makeLeaf(.Identifier, identifier_index));

            try self.expect(.ParenLeft);
            try self.pushNodes(try self.parseArguments());
            try self.expect(.ParenRight);
        },
        else => unreachable,
    }

    try self.expect(.Semicolon);
}

inline fn parseExpression(self: *Parser) !void {
    try self.pushNode(.{ .kind = .Expression, .children = 1 });
    const expression = try self.parseExpressionWithPrecedence(Token.Precedence.Lowest);
    try self.pushNodes(expression);
}

fn parseExpressionWithPrecedence(self: *Parser, precedence: Token.Precedence) Error![]Node {
    var left = try self.parsePrefix();
    while (!self.isAtEnd()) {
        const next = self.peek();
        const next_precedence = next.precedence();
        if (next_precedence == .Lowest or next_precedence.lessThan(precedence) or (next_precedence == precedence and next.associativity() == .Left)) {
            break;
        }
        left = try self.parseInfixOrSuffix(left);
    }
    return left;
}

fn parsePrefix(self: *Parser) Error![]Node {
    const start_index = self.index();
    const token = self.peek();
    const token_index = self.advanceGetIndex();
    switch (token.kind) {
        .Identifier, .IntegerLiteral, .FloatLiteral, .BoolLiteral => {
            return self.nodesToHeapSlice(makeLeaf(Node.Kind.fromTokenKind(token.kind), token_index));
        },
        .Minus, .Not => {
            const kind: Node.Kind = switch (token.kind) {
                .Minus => .UnaryMinus,
                else => Node.Kind.fromTokenKind(token.kind),
            };
            const node = Node{ .kind = kind, .children = 1, .token_index = token_index };
            const expression = try self.parseExpressionWithPrecedence(Token.Precedence.Prefix);
            return self.nodesToHeapSlice(.{ node, expression });
        },
        .ParenLeft => {
            const grouping = Node{ .kind = .Grouping, .children = 1, .token_index = token_index };
            const expression = try self.parseExpressionWithPrecedence(Token.Precedence.Lowest);
            try self.expect(.ParenRight);
            return self.nodesToHeapSlice(.{ grouping, expression });
        },
        .At => {
            const builtin_node = Node{ .kind = .Builtin, .children = 2 };

            const identifier_index = self.index();
            try self.expect(.Identifier);
            const identifier_node = makeLeaf(.Identifier, identifier_index);

            try self.expect(.ParenLeft);
            const arguments = try self.parseArguments();
            try self.expect(.ParenRight);

            return self.nodesToHeapSlice(.{ builtin_node, identifier_node, arguments });
        },
        else => {
            self.current = start_index;
            return self.reportError("Unexpected prefix: <Cyan:{any}>\n", .{token.kind});
        },
    }
}

fn parseInfixOrSuffix(self: *Parser, left: []Node) ![]Node {
    const start_index = self.index();
    const token = self.peek();
    const token_index = self.advanceGetIndex();
    switch (token.kind) {
        .Plus, .Minus, .Star, .Slash, .Percent, .DoubleEquals, .BangEquals, .GraterThan, .GraterThanEquals, .LesserThan, .LesserThanEquals, .And, .Or, .Xor => {
            const kind: Node.Kind = switch (token.kind) {
                .Minus => .BinaryMinus,
                else => Node.Kind.fromTokenKind(token.kind),
            };
            const operator = Node{ .kind = kind, .children = 2, .token_index = token_index };
            const expression = try self.parseExpressionWithPrecedence(token.precedence());
            return self.nodesToHeapSlice(.{ operator, left, expression });
        },
        .ParenLeft => {
            const call = Node{ .kind = .Call, .children = 2, .token_index = token_index };
            const arguments = try self.parseArguments();
            try self.expect(.ParenRight);
            return self.nodesToHeapSlice(.{ call, left, arguments });
        },
        else => {
            self.current = start_index;
            return self.reportError("Unexpected infix or suffix: <Cyan:{any}>\n", .{token.kind});
        },
    }
}

fn parseArguments(self: *Parser) ![]Node {
    var arguments: std.ArrayList(Node) = .empty;
    try arguments.append(self.allocator, .{ .kind = .Arguments, .children = 0 });

    var children: usize = 0;
    if (!self.isAtEnd() and self.peek().kind != .ParenRight) {
        try self.parseArgument(&arguments);
        children += 1;
    }
    while (!self.isAtEnd() and self.peek().kind == .Comma) {
        self.advance();
        if (!self.isAtEnd() and self.peek().kind == .ParenRight) {
            break;
        }
        try self.parseArgument(&arguments);
        children += 1;
    }

    if (!self.isAtEnd() and self.peek().kind == .Comma) {
        self.advance();
    }

    arguments.items[0].children = children;
    return arguments.items;
}

fn parseArgument(self: *Parser, arguments: *std.ArrayList(Node)) !void {
    try arguments.append(self.allocator, .{ .kind = .Argument, .children = 1 });
    try arguments.append(self.allocator, .{ .kind = .Expression, .children = 1 });
    const expression = try self.parseExpressionWithPrecedence(Token.Precedence.Lowest);
    try arguments.appendSlice(self.allocator, expression);
}
