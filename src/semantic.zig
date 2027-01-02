const std = @import("std");

const Unit = @import("unit.zig");
const Token = @import("token.zig");
const Node = @import("node.zig");
const Declaration = @import("declaration.zig");
const Diagnostics = @import("diagnostics.zig");
const Builtin = @import("builtin.zig");
// TODO: refactor for more safety, use self.expect

const Semantic = @This();
allocator: std.mem.Allocator,
unit: *const Unit,
lazy_analysis: bool,
lazy_visited: std.StringArrayHashMapUnmanaged(void),
diagnostics: *Diagnostics,

selected: u32,
global_scope: *Declaration.Scope,
all_scopes: Declaration.Scopes,
scopes: Declaration.Scopes,

pub const Error = error{
    SemanticAnalysisFailed,
} || std.mem.Allocator.Error;

pub fn init(allocator: std.mem.Allocator, unit: *const Unit, diagnostics: *Diagnostics) !Semantic {
    return .{
        .allocator = allocator,
        .unit = unit,
        .lazy_analysis = false,
        .lazy_visited = .empty,
        .diagnostics = diagnostics,
        .selected = 0,
        .global_scope = try makeScope(allocator),
        .all_scopes = .empty,
        .scopes = .empty,
    };
}

pub fn deinit(self: *Semantic) void {
    self.lazy_visited.deinit(self.allocator);
    for (self.scopes.items) |scope| {
        scope.deinit();
    }
    self.scopes.deinit(self.allocator);
}

pub fn analyze(self: *Semantic) !void {
    try self.populateGlobalScope();
    try self.startAnalysisFromMain();
}

fn makeScope(allocator: std.mem.Allocator) !*Declaration.Scope {
    const scope = try allocator.create(Declaration.Scope);
    scope.* = .init(allocator);
    return scope;
}

fn appendScope(self: *Semantic, scope: *Declaration.Scope) !void {
    try self.scopes.append(self.allocator, scope);
    try self.all_scopes.append(self.allocator, scope);
}

fn popScope(self: *Semantic) void {
    _ = self.scopes.pop().?;
}

inline fn advance(self: *Semantic) void {
    self.selected += 1;
}

fn toAdvanceWithChildren(self: *Semantic, node_index: u32) u32 {
    var to_advance = self.get(node_index).children;
    var selected = node_index + 1;
    while (!self.isIndexAtEnd(selected) and to_advance != 0) {
        to_advance += self.get(selected).children;
        to_advance -= 1;
        selected += 1;
    }
    return selected - node_index;
}

fn advanceWithChildren(self: *Semantic) void {
    const to_advance = self.toAdvanceWithChildren(self.selected);
    self.selected += to_advance;
}

inline fn peek(self: *Semantic) Node {
    return self.unit.ast.items[self.selected];
}

inline fn get(self: *Semantic, node_index: u32) Node {
    return self.unit.ast.items[node_index];
}

inline fn isIndexAtEnd(self: *Semantic, token_index: u32) bool {
    return token_index >= self.unit.ast.items.len;
}

inline fn isAtEnd(self: *Semantic) bool {
    return self.isIndexAtEnd(self.selected);
}

fn getPtrIfInScope(self: *Semantic, identifier: []const u8) ?*Declaration {
    if (self.global_scope.getPtr(identifier)) |id| {
        return id;
    }
    var i: usize = self.scopes.items.len;
    while (i > 1) : (i -= 1) {
        const scope = self.scopes.items[i - 1];
        if (scope.getPtr(identifier)) |id| {
            return id;
        }
    }
    return null;
}

inline fn isInScope(self: *Semantic, identifier: []const u8) bool {
    return self.getPtrIfInScope(identifier) != null;
}

fn getCurrentScope(self: *Semantic) *Declaration.Scope {
    if (self.scopes.items.len > 0) {
        return self.scopes.items[self.scopes.items.len - 1];
    }
    return self.global_scope;
}

fn reportError(self: *Semantic, comptime fmt: []const u8, args: anytype) Error {
    try self.diagnostics.append(fmt, args, .{ .semantic = {} });
    return Error.SemanticAnalysisFailed;
}

fn populateGlobalScope(self: *Semantic) Error!void {
    self.lazy_analysis = true;
    while (!self.isAtEnd()) {
        const node = self.peek();
        switch (node.kind) {
            .Declaration => try self.declarationNode(false),
            .Function => try self.functionNode(false),
            .Public => try self.publicNode(),
            else => return self.reportError("Unsupported node for populateGlobalScope: {any}\n", .{node}),
        }
    }
    try self.populateNotAnalized();
    self.lazy_analysis = false;
}

fn populateNotAnalized(self: *Semantic) Error!void {
    // self.printer.printColor("\n<Magenta:Pre>", .{});
    var analized = false;
    var i: usize = 0;
    while (!analized) {
        i += 1;
        // self.printer.printColor("\n<Magenta:Mid:{d}>", .{i});

        // self.lazy_visited = .init(self.allocator);
        // if (self.lazy_analysis) {
        //     if (self.lazy_visited.contains(node_name)) {
        //         return self.reportError("Dependency cycles are not allowed end: {any}\n", .{node});
        //     }
        //     try self.lazy_visited.put(node_name, void{});
        // }
        analized = true;
        var iterator = self.global_scope.iterator();
        while (iterator.next()) |entry| {
            const declaration = entry.value_ptr;
            const name = entry.key_ptr.*;
            if (declaration.kind == .PubFn or declaration.kind == .Fn) continue;
            if (declaration.symbol_type != .NotAnalized and declaration.declared_type != .NotAnalized) continue;

            // self.printer.dprintsn("");
            // self.printer.dprintsn(entry.key_ptr.*);
            // self.printer.dprintanyn(declaration.declared_type);
            // self.printer.dprintanyn(declaration.symbol_type);

            if (declaration.declared_type == .NotAnalized) {
                // TODO: add null check
                // self.printer.dprintsn("new declared");
                self.lazy_analysis = true;
                const declared_type = try self.resolveTypeIdentifier(declaration.node_index.? + 1);
                self.lazy_analysis = false;
                // self.printer.dprintanyn(declared_type);
                if (declared_type == .NotAnalized) {
                    analized = false;
                } else {
                    declaration.declared_type = declared_type;
                }
            }
            if (declaration.symbol_type == .NotAnalized) {
                // self.printer.dprintsn("new expression");
                const expression_type = try self.inferType(declaration.node_index.? + 3);
                // self.printer.dprintanyn(expression_type);
                if (expression_type == .NotAnalized) {
                    analized = false;
                } else {
                    declaration.symbol_type = expression_type;
                }
                declaration.symbol_type = expression_type;
            }
            if (declaration.symbol_type != .NotAnalized and declaration.declared_type != .NotAnalized) {
                if (declaration.declared_type) |_| {
                    if (!declaration.symbol_type.equals(declaration.declared_type.?)) {
                        return self.reportError("Type mismatch in declaration of '{s}', expected {any}, got {any}\n", .{ name, declaration.declared_type, declaration.symbol_type });
                    }
                    declaration.symbol_type = declaration.declared_type.?;
                }
            }
        }
    }
    // self.printer.printColor("<Magenta:After>\n", .{});
}

fn declarationNode(self: *Semantic, comptime is_public: bool) !void {
    const declaration = self.peek();
    self.advance();

    const identifier_index = self.selected;
    const identifier_name = self.peek().string(self.unit);
    self.advance();
    if (Declaration.Type.isPrimitive(identifier_name)) {
        return self.reportError("Cannot declare variable '{s}', shadows primitive type\n", .{identifier_name});
    }
    if (self.isInScope(identifier_name)) {
        return self.reportError("Cannot declare variable '{s}', shadows declaration\n", .{identifier_name});
    }

    const type_expression_index = self.selected;
    self.advanceWithChildren();

    const expression_index = self.selected;
    self.advanceWithChildren();

    const expression_type = try self.inferType(expression_index);
    const declared_type = try self.resolveTypeIdentifier(type_expression_index) orelse blk: {
        // self.printer.dprintsn("null ret");
        break :blk expression_type;
    };
    if (expression_type != .NotAnalized and declared_type != .NotAnalized and !declared_type.equals(expression_type)) {
        return self.reportError("Type mismatch in declaration of '{s}', expected {any}, got {any}\n", .{ identifier_name, declared_type, expression_type });
    }

    var current_scope = self.getCurrentScope();
    const kind: Declaration.Kind = switch (declaration.token(self.unit).?.kind) {
        .Const => if (is_public) .PubConst else .Const,
        .Var => if (is_public) .PubVar else .Var,
        else => unreachable,
    };
    if ((kind == .Var or kind == .PubVar) and declared_type == .Type) {
        return self.reportError("variable {s} of type {any} must be const\n", .{ identifier_name, expression_type });
    }
    try current_scope.put(identifier_name, .{
        .kind = kind,
        .symbol_type = declared_type,
        .declared_type = declared_type,
        .node_index = identifier_index,
    });
}

fn inferType(self: *Semantic, node_index: u32) Error!Declaration.Type {
    const node = self.get(node_index);
    switch (node.kind) {
        .IntegerLiteral, .IntScientificLiteral => return .ComptimeInt,
        .FloatLiteral, .FloatScientificLiteral => return .ComptimeFloat,
        .BoolLiteral => return .Bool,
        .UnaryMinus, .UnaryNot => {
            const child_type = try self.inferType(node_index + 1);
            if (!child_type.allowsOperation(node.kind)) {
                return self.reportError("Operation {any} is not allowed on type {any}\n", .{ node.kind, child_type });
            }
            return child_type;
        },
        .BinaryPlus, .BinaryMinus, .BinaryStar, .BinarySlash, .BinaryPercent, .BinaryDoubleEquals, .BinaryBangEquals, .BinaryGraterThan, .BinaryGraterEqualsThan, .BinaryLesserThan, .BinaryLesserEqualsThan, .BinaryAnd, .BinaryOr, .BinaryXor => {
            const left_type = try self.inferType(node_index + 1);
            const right_type = try self.inferType(node_index + 1 + self.toAdvanceWithChildren(node_index + 1));
            if (left_type == .NotAnalized or right_type == .NotAnalized) return .NotAnalized;
            if (!left_type.equals(right_type)) {
                return self.reportError("Type mismatch in binary operator, expected {any}, got {any}\n", .{ left_type, right_type });
            }
            if (!left_type.allowsOperation(node.kind)) {
                return self.reportError("Operation {any} is not allowed on type {any}\n", .{ node.kind, left_type });
            }
            if (!right_type.allowsOperation(node.kind)) {
                return self.reportError("Operation {any} is not allowed on type {any}\n", .{ node.kind, right_type });
            }
            return switch (node.kind) {
                .BinaryDoubleEquals, .BinaryBangEquals, .BinaryGraterThan, .BinaryGraterEqualsThan, .BinaryLesserThan, .BinaryLesserEqualsThan, .BinaryAnd, .BinaryOr => .Bool,
                else => Declaration.Type.subsetType(left_type, right_type) catch {
                    return self.reportError("Types {any}, {any} are not compatible\n", .{ node.kind, right_type });
                },
            };
        },
        .Identifier => {
            const node_name = node.string(self.unit);
            if (Declaration.Type.isPrimitive(node_name)) {
                return .Type;
            }
            if (self.getPtrIfInScope(node_name)) |declaration| {
                declaration.used = true;
                return declaration.symbol_type;
            }
            if (self.lazy_analysis) {
                return .NotAnalized;
            }
            return self.reportError("Undefined identifier '{s}'\n", .{node_name});
        },
        .Expression, .Grouping => return self.inferType(node_index + 1),
        .Call => {
            if (self.lazy_analysis) {
                return self.reportError("Cannot call functions on top level declarations\n", .{});
            }
            const prev_selected = self.selected;
            self.selected = node_index;
            const function_type = try self.callNode(null);
            self.selected = prev_selected;
            return function_type;
        },
        .Builtin => {
            const identifier = self.get(node_index + 1);
            const identifier_name = identifier.string(self.unit);
            const builtin = Builtin.lookup(identifier_name) orelse {
                return self.reportError("Builtin {any} does not exist\n", .{identifier_name});
            };
            var number_of_arguments: u32 = 0;
            var return_type: Declaration.Type = undefined;
            switch (builtin) {
                .Typeof => {
                    number_of_arguments = 1;
                    return_type = .Type;
                },
                else => return self.reportError("Builtin {any} cannot have its type infered\n", .{identifier_name}),
            }

            const arguments_index = node_index + 2;
            const arguments = self.get(arguments_index);
            if (arguments.children != number_of_arguments) {
                return self.reportError("Builtin {any} requires {d} arguments, got {d}\n", .{ identifier_name, number_of_arguments, arguments.children });
            }
            var i: u32 = 0;
            var j: u32 = 1;
            while (i < arguments.children) {
                // self.printer.dprintanyn(self.get(arguments_index + j + 1));
                // TODO: verify arguments types
                _ = try self.inferType(arguments_index + j + 1);
                j += self.toAdvanceWithChildren(arguments_index + j);
                i += 1;
            }
            return return_type;
        },
        else => return self.reportError("Unsupported node for inferType: {any}\n", .{node}),
    }
}

fn resolveTypeIdentifier(self: *Semantic, node_index: u32) !?Declaration.Type {
    // // TODO: make it expression to allow const b: @typeof(a) = ...
    const start_node = self.get(node_index);
    // self.printer.dprintanyn(start_node);
    // self.printer.dprintsn("0");
    if (start_node.children == 0) {
        // self.printer.dprintsn("nnnnnn");
        return null;
    }

    const node = self.get(node_index + 1);
    // self.printer.dprintsn("1");
    // self.printer.dprintanyn(node.kind);
    switch (node.kind) {
        .Identifier => {
            // self.printer.dprintsn("2");
            // defer self.printer.dprintsn("END");
            // self.printer.printString("Node: ");
            // const node = self.get(node_index);
            // self.printer.dprintanyn(node);
            // if (node.token_index == null) {
            //     if (node.kind == .Builtin) {
            //         const fa = self.get(node_index + 5);
            //         const fan = fa.string(self.file);
            //         if (Declaration.Type.isPrimitive(fan)) {
            //             self.printer.printString("Primitive Type: ");
            //             self.printer.dprintanyn(.Type);
            //             return .Type;
            //         } else if (self.getPtrIfInScope(fan)) |declaration| {
            //             declaration.used = true; // TODO:
            //             return declaration.symbol_type;
            //         } else if (self.lazy_analysis) {
            //             self.printer.printString("Did not find declaration");
            //             self.printer.dprintanyn(.NotAnalized);
            //             return .NotAnalized;
            //         } else {
            //             return self.reportError("Unknown type identifier '{s}'\n", .{fan});
            //         }
            //     } else {
            //         return null;
            //     }
            // }
            //
            const node_name = node.string(self.unit);
            if (Declaration.Type.lookup(node_name)) |t| {
                return t;
            } else if (self.getPtrIfInScope(node_name)) |declaration| {
                declaration.used = true;
                // a Xt Xe
                // ^ + X
                const declaration_index = declaration.node_index.?;
                const toAdvanceTypeExpression = self.toAdvanceWithChildren(declaration_index + 1);
                return self.resolveTypeIdentifier(declaration_index + toAdvanceTypeExpression + 1);
            } else if (self.lazy_analysis) {
                return .NotAnalized;
            } else {
                return self.reportError("Unknown type identifier '{s}'\n", .{node_name});
            }
        },
        .Builtin => {
            // const fa = self.get(node_index + 5);
            // const fan = fa.string(self.file);
            // if (Declaration.Type.isPrimitive(fan)) {
            //     self.printer.printString("Primitive Type: ");
            //     self.printer.dprintanyn(.Type);
            //     return .Type;
            // } else if (self.getPtrIfInScope(fan)) |declaration| {
            //     declaration.used = true; // TODO:
            //     return declaration.symbol_type;
            // } else if (self.lazy_analysis) {
            //     self.printer.printString("Did not find declaration");
            //     self.printer.dprintanyn(.NotAnalized);
            //     return .NotAnalized;
            // } else {
            //     return self.reportError("Unknown type identifier '{s}'\n", .{fan});
            // }
            // self.printer.dprintanyn(node);
            return null;
        },
        // .Call => {},
        else => return self.reportError("Type has to be a primitive, identifier of type or builtin returning a type, found {any}\n", .{node.kind}),
    }
}

fn functionNode(self: *Semantic, is_public: bool) !void {
    const kind: Declaration.Kind = if (is_public) .PubFn else .Fn;
    const node_index = self.selected;
    self.advance();
    const node_name = self.peek().string(self.unit);
    self.advance();
    self.advanceWithChildren();
    const symbol_type = Declaration.Type.lookup(self.peek().string(self.unit)) orelse .NotAnalized;
    self.advance();
    self.advanceWithChildren();
    var current_scope = self.getCurrentScope();
    try current_scope.put(node_name, .{
        .kind = kind,
        .symbol_type = symbol_type,
        .declared_type = symbol_type,
        .node_index = node_index,
    });
}

fn publicNode(self: *Semantic) !void {
    self.advance();
    const node = self.peek();
    switch (node.kind) {
        .Declaration => try self.declarationNode(true),
        .Function => try self.functionNode(true),
        else => return self.reportError("Unsupported node for publicNode: {any}\n", .{node}),
    }
}

fn startAnalysisFromMain(self: *Semantic) !void {
    const main = self.global_scope.get("main") orelse {
        return self.reportError("Function main not found\n", .{});
    };

    if (main.kind != .PubFn) {
        return self.reportError("Function main has to be public\n", .{});
    }

    const main_index = main.node_index.?;
    const main_arguments = self.get(main_index + 2);
    if (main_arguments.children != 0) {
        return self.reportError("Function main cannot take arguments\n", .{});
    }
    const main_allowed_return_types = .{ "void", "u8" };
    const main_return_type = self.get(main_index + 3).string(self.unit);
    var is_one_of_allowed_return_types = false;
    inline for (main_allowed_return_types) |t| {
        if (std.mem.eql(u8, main_return_type, t)) {
            is_one_of_allowed_return_types = true;
            break;
        }
    }
    if (!is_one_of_allowed_return_types) {
        return self.reportError("Function main can only have {any} as return types, found {s}\n", .{ main_allowed_return_types, main_return_type });
    }

    self.selected = main_index;
    _ = try self.callNode(null);
}

fn scopeNode(self: *Semantic) Error!void {
    const scope = try makeScope(self.allocator);
    try self.appendScope(scope);
    defer self.popScope();

    const node = self.peek();
    self.advance();
    var i: u32 = 0;
    while (i < node.children) : (i += 1) {
        try self.semanticPass();
    }
    try self.checkScopeVarUsage(false);
}

fn semanticPass(self: *Semantic) Error!void {
    const node = self.peek();
    switch (node.kind) {
        .Declaration => try self.declarationNode(false),
        .Scope => try self.scopeNode(),
        .ExpressionStatement => try self.expressionStatementNode(),
        .Return => try self.returnNode(),
        .IgnoreResult => try self.ignoreResultNode(),
        .Builtin => try self.builtinNode(),
        else => return self.reportError("Unsupported node for semanticPass: {any}\n", .{node}),
    }
}

fn expressionStatementNode(self: *Semantic) !void {
    self.advance();
    const node = self.peek();
    switch (node.kind) {
        .Call => _ = try self.callNode(.Void),
        .Mutation => try self.mutationNode(),
        else => return self.reportError("Unsupported node for expressionStatement: {any}\n", .{node}),
    }
}

fn callNode(self: *Semantic, required_type: ?Declaration.Type) !Declaration.Type {
    // TODO: support recursion
    self.advance();
    const function_indentifier = self.peek();
    self.advance();
    const function_name = function_indentifier.string(self.unit);
    const declaration = self.getPtrIfInScope(function_name) orelse {
        return self.reportError("Undefined function '{s}'\n", .{function_name});
    };

    if (declaration.kind != .Fn and declaration.kind != .PubFn) {
        return self.reportError("'{s}' is not a function\n", .{function_name});
    }

    const function_index = declaration.node_index.?;
    const function_type_index = function_index + 2 + self.toAdvanceWithChildren(function_index + 2);
    const function_type_identifier = self.get(function_type_index);
    const function_type = Declaration.Type.lookup(function_type_identifier.string(self.unit)) orelse {
        return self.reportError("{any} is not a primitive type\n", .{function_type_identifier});
    };
    if (required_type != null and !function_type.equals(required_type.?)) {
        return self.reportError("value of type {any} ignored\n", .{function_type});
    }

    const parameters_index = declaration.node_index.? + 2;
    const parameters = self.get(parameters_index);

    const arguments_index = self.selected;
    const arguments = self.peek();
    self.advanceWithChildren();

    if (arguments.children != parameters.children) {
        return self.reportError("Number of arguments does not match number of parameters", .{});
    }

    // TODO: add support for passing in types as parameters, eg. fn a(T: type, a: T, b: T) T {...}, same as lazy analysis
    const parameters_scope = try makeScope(self.allocator);
    var i: u32 = 1;
    var j: u32 = 1;
    while (i < arguments.children * 3) {
        const parameter_identifier = self.get(parameters_index + i + 1);
        const parameter_name = parameter_identifier.string(self.unit);
        if (self.global_scope.contains(parameter_name)) {
            return self.reportError("Cannot declare variable '{s}', shadows declaration\n", .{parameter_name});
        }
        const parameter_identifier_type = self.get(parameters_index + i + 2);
        const parameter_type = Declaration.Type.lookup(parameter_identifier_type.string(self.unit)) orelse {
            return self.reportError("{any} is not a primitive type\n", .{parameter_identifier_type});
        };
        const argument_type = try self.inferType(arguments_index + j + 1);
        if (!argument_type.canCastTo(parameter_type)) {
            return self.reportError("argument type: {any} cannot cast to parameter type: {any}\n", .{ argument_type, parameter_type });
        }
        try parameters_scope.put(parameter_name, .{
            .kind = .Var,
            .symbol_type = parameter_type,
            .declared_type = parameter_type,
            .node_index = parameters_index + i,
        });
        i += 3;
        j += self.toAdvanceWithChildren(arguments_index + j);
    }

    const prev_selected = self.selected;
    self.selected = declaration.node_index.? + 3 + self.toAdvanceWithChildren(declaration.node_index.? + 2);
    // TODO: change scope so non globals can be redeclared
    try self.appendScope(parameters_scope);
    try self.scopeNode();
    try self.checkScopeVarUsage(true);
    self.popScope();
    self.selected = prev_selected;

    return function_type;
}

fn checkScopeVarUsage(self: *Semantic, is_function_scope: bool) !void {
    const scope = self.getCurrentScope();
    var iterator = scope.iterator();
    while (iterator.next()) |entry| {
        const declaration = entry.value_ptr;
        const name = entry.key_ptr.*;
        switch (declaration.kind) {
            .Const => {
                if (declaration.used == false) {
                    return self.reportError("'{s}' declared but never used\n", .{name});
                }
            },
            .Var => {
                if (declaration.used == false) {
                    return self.reportError("'{s}' declared but never used\n", .{name});
                }
                if (declaration.mutated == false and !is_function_scope) {
                    return self.reportError("'{s}' declared as var but never mutated\n", .{name});
                }
            },
            .Fn, .PubConst, .PubVar, .PubFn => unreachable,
        }
    }
}

fn mutationNode(self: *Semantic) !void {
    self.advance();
    const identifier_node = self.peek();
    const identifier_name = identifier_node.string(self.unit);
    self.advance();
    const identifier_declaration = self.getPtrIfInScope(identifier_name) orelse {
        return self.reportError("Undefined identifier '{s}'\n", .{identifier_name});
    };
    if (identifier_declaration.kind == .Const or identifier_declaration.kind == .PubConst) {
        return self.reportError("Cannot assign to constant {s}\n", .{identifier_name});
    }
    identifier_declaration.mutated = true;
    identifier_declaration.used = true;

    const operation_node = self.peek();
    self.advance();
    if (!identifier_declaration.symbol_type.allowsOperation(operation_node.kind)) {
        return self.reportError("Operation {any} is not allowed on type {any}\n", .{ operation_node.kind, identifier_declaration.symbol_type });
    }
    const expression_node_index = self.selected;
    const expression_type = try self.inferType(expression_node_index);
    self.advanceWithChildren();
    if (!expression_type.allowsOperation(operation_node.kind)) {
        return self.reportError("Operation {any} is not allowed on type {any}\n", .{ operation_node.kind, identifier_declaration.symbol_type });
    }
    if (!expression_type.canCastTo(identifier_declaration.symbol_type)) {
        return self.reportError("Type mismatch in mutation operator, expected {any}, got {any}\n", .{ identifier_declaration.symbol_type, expression_type });
    }
}

fn returnNode(self: *Semantic) !void {
    // TODO: analyze return type
    const node = self.peek();
    self.advance();
    if (node.children == 1) {
        _ = try self.inferType(self.selected);
        self.advanceWithChildren();
    }
}

fn ignoreResultNode(self: *Semantic) !void {
    self.advance();
    self.advance();
    _ = try self.inferType(self.selected);
    self.advanceWithChildren();
}

fn builtinNode(self: *Semantic) !void {
    self.advance();
    const identifier = self.peek();
    self.advance();
    const identifier_name = identifier.string(self.unit);
    const builtin = Builtin.lookup(identifier_name) orelse {
        return self.reportError("Builtin {any} does not exist\n", .{identifier_name});
    };
    const number_of_arguments: ?u32 = null;
    switch (builtin) {
        .Print => {},
        else => return self.reportError("Builtin {any} cannot have its type infered\n", .{identifier_name}),
    }

    const arguments = self.peek();
    self.advance();
    if (number_of_arguments != null and arguments.children != number_of_arguments) {
        return self.reportError("Builtin {any} requires {d} arguments, got {d}\n", .{ identifier_name, number_of_arguments, arguments.children });
    }
    var i: u32 = 0;
    while (i < arguments.children) : (i += 1) {
        // TODO: verify arguments types
        const argument_index = self.selected;
        _ = try self.inferType(argument_index + 1);
        self.advanceWithChildren();
    }
}
