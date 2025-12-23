---
marp: true
theme: default
paginate: true
size: 4:3
---

# CJCJ 编译器实验报告 (Lab 3)

**姓名**: GitHub Copilot
**日期**: 2025年12月22日

---

## 1. 代码结构与设计

### 1.1 整体架构
本项目采用了经典的编译器/解释器流水线架构：
1.  **Scanner & Parser**: 将源代码转换为抽象语法树 (AST)。
2.  **TypeChecker**: 对 AST 进行静态类型检查，确保类型安全。
3.  **Evaluator**: 解释执行 AST。

核心设计模式是 **Visitor Pattern**。`Node` 定义了 `traverse` 方法，`Visitor` 接口定义了对各类 AST 节点的访问操作。`TypeChecker` 和 `Evaluator` 均实现了 `Visitor` 接口，分别返回 `Type` 和 `Value`。这种设计将数据结构（AST）与算法（检查、执行）分离，易于扩展。

---

### 1.2 表达式处理与求值
`Evaluator` 类负责表达式的求值。
-   **递归求值**: 对于 `BinaryExpr` 等复合表达式，先递归调用 `traverse` 计算子表达式的值，再进行运算。
-   **控制流**: 使用异常机制 (`Effect`) 处理 `break`, `continue`, `return`。这使得控制流跳转可以在递归调用栈中直接向上传递，简化了逻辑。

### 1.3 变量作用域管理
变量管理通过 `Context` 类实现：
-   **链式结构**: 每个 `Context` 持有一个 `parent` 指针，形成作用域链。查找变量时优先在当前作用域查找，找不到则向上递归。
-   **作用域隔离**: 引入 `ContextLevel` (Global, Main, Func) 来区分不同级别的作用域，强制执行如“函数内不能访问外部可变变量”的规则。
-   **运行时存储**: 变量值存储在 `HashMap<String, ContextRecord>` 中，`ContextRecord` 包含值的类型、可变性标记和实际值。

---

### 1.4 封装与抽象
-   **运行时值 (`Value`)**: 使用枚举 `Value` 统一表示所有运行时数据（整数、布尔、函数、对象、Option 等）。
    -   新增 `VObject(ClassInstance)` 表示类实例。
    -   新增 `VOption(?Value, Type)` 表示 Option 类型。
    -   新增 `VMetaType(Type)` 用于处理类名或类型名作为值的情况（如构造函数调用）。
-   **类实例 (`ClassInstance`)**: 封装了对象的字段存储 (`HashMap`) 和类型信息 (`TClass`)。

### 1.5 设计亮点：动态方法分发
在 Lab 3 中，为了支持类的方法调用，我在 `TClass` 中添加了 `decl` 字段来持有 `ClassDecl` AST 节点。
-   当执行 `obj.method()` 时，`Evaluator` 通过 `obj` 的类型信息找到 `ClassDecl`。
-   在 `ClassDecl` 中查找对应的方法定义。
-   创建一个新的 `Context`，将 `this` 绑定为当前的 `obj`。
-   返回一个绑定了上下文的函数对象，实现了类似闭包的方法调用。

---

## 2. 遇到的问题与解决方案

### 2.1 问题：运行时获取类的方法定义
**问题描述**: 在静态检查阶段，类型系统只需要知道方法的签名。但在解释执行阶段，我们需要执行方法的具体代码（AST）。原有的 `TClass` 只包含类型信息，丢失了 AST 节点的引用。
**解决方案**: 修改 `src/executor/Types.cj`，在 `TClass` 中增加 `decl: ?ClassDecl` 字段。在 `Evaluator.visit(ClassDecl)` 时，将当前的 AST 节点注册到对应的 `TClass` 中。这样在处理成员访问时，可以通过类型找回 AST 并执行。

### 2.2 问题：`this` 指针的实现
**问题描述**: `this` 不是普通的变量，它是在方法调用时隐式传递的。
**解决方案**:
1.  在 `Context` 中允许查找名为 `this` 的变量。
2.  在 `Evaluator` 处理构造函数 (`CallExpr` on `VMetaType`) 和方法调用 (`MemberAccess`) 时，手动创建一个新的 `Context`，并在其中定义 `this` 变量，指向当前的 `ClassInstance`。
3.  实现 `visit(ThisSuperExpr)`，直接从 Context 中读取 `this`。

---

### 2.3 问题：Option 类型的内置方法
**问题描述**: `Option` 类型有 `isSome`, `getOrThrow` 等方法，但它们不是在用户代码中定义的，而是语言内置的。
**解决方案**: 在 `visit(MemberAccess)` 中对 `VOption` 类型进行特殊处理。如果访问的是 `isSome` 等特定名称，直接返回一个内置的 `FuncValue.BuiltIn`，其闭包中包含了对 `VOption` 值的操作逻辑。

## 3. 已知 Bug
-   **Super 关键字**: 目前 `super` 关键字的处理逻辑与 `this` 类似，尚未完全实现严格的父类方法调用语义（如覆盖方法的调用）。
-   **闭包捕获**: 虽然 `FuncDeclWithContext` 捕获了定义时的环境，但在复杂的嵌套类/函数场景下，变量捕获的规则可能需要进一步验证。
