# Copilot Instructions for cjcj Project

This project is a compiler/interpreter for a custom language (likely a Cangjie subset), written in Cangjie (`.cj`).

## Architecture

The project follows a standard compiler pipeline structure:

1.  **Scanner** (`src/scanner`): Tokenizes source code.
2.  **Parser** (`src/parser`): Parses tokens into an Abstract Syntax Tree (AST).
3.  **AST** (`src/visitor`): Defines the AST nodes (`Node`, `Program`, `Expr`, `Decl`) and implements the Visitor pattern.
    -   `Node` is the base class, supporting `traverse`, `prettyPrint`, and `yamlPrint`.
    -   `NodeId` is used for node identity.
4.  **Executor** (`src/executor`): Interprets the AST.
    -   `Evaluator`: Implements `Visitor<Value>` to execute the code.
    -   `Context`: Manages variable scopes and definitions (`Let`, `Var`, `Func`, `Param`).
    -   `Value`: Represents runtime values.
    -   **Control Flow**: Uses exceptions (`BreakEffect`, `ContinueEffect`, `ReturnEffect`) to handle control flow changes during AST traversal.
5.  **PrettyPrinter** (`src/prettyPrinter`): Formats ASTs.

## Key Conventions

-   **Visitor Pattern**: All AST operations (execution, printing, analysis) should use the Visitor pattern defined in `src/visitor/Visitor.cj`.
-   **Error Handling**:
    -   Runtime errors use `CjcjRuntimeErrorWithLocation`.
    -   Control flow signals (break, continue, return) are implemented as exceptions inheriting from `Effect`.
-   **Testing**: Tests are located in `src/test` and use `std.unittest` with `@Test` annotations.
-   **Build System**: Uses `cjpm`.
    -   Build: `cjpm build`
    -   Run: `cjpm run`
    -   Test: `cjpm test`

## Developer Workflows

-   **Adding a new AST node**:
    1.  Define the node in `src/visitor`.
    2.  Add a `visit` method in `src/visitor/Visitor.cj`.
    3.  Implement the `visit` method in `src/executor/Evaluator.cj` and other visitors.
-   **Debugging**: The `main.cj` entry point supports printing the AST (`printAst`) which is useful for debugging parsing issues.

## Code Style

-   Follow standard Cangjie formatting.
-   Use `match` expressions for handling AST node types in visitors.
-   Prefer `Option` (`?Type`) for nullable values.
