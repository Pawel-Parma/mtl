# mtl
A small experimental compiler front-end written in Zig.

> [!important]  
> This project uses nominated zig versions  
> nominated version: 0.17.1

## Build
1. Install the nominated zig version 
2. Build the project:
```bash
zig build
```

## Usage
```bash
zig build run -- [options] <file_path>
```

Options:
 - --help, -h          Print help message
 - --version, -v       Print version 
 - --debug, -d         Enable debug mode

When debug mode is enabled Tokens, AST and Scopes will be printed when available.  
\<file\_path\> is the entrypoint file.

## Example programs

1. Minimal empty program:  

Each entrypoint file requires a public main function.  
```zig
pub fn main() void {

}
```

2. Variable declaration and mutation:

```zig
pub fn main() void {
    const a: u32 = 12;
    const b: f32 = 12.3;
    const int: type = i32;
    const c: int = 13;
    const d = 14;
    var e: int = 15 + c;
    var f := 16 + e * d;
    
    e = 1;
    f += 12;
}
```

3. Function declaration:

```zig
pub fn main() void {
    _ = add(1, 2);
    return;
}

fn add(a: u8, b: u8) u8 {
    return a + b;
}
```

## TODO:
 - Add tests to ansi
 - Refactor printer, node, parser
 - Add tests to printer, parser
 - Refactor declaration, builtin, semantic 
 - Add tests to semantic
 - Remove most of mtl/ because they are tests and not examples
 - change i32 to s32
 - more design
     
