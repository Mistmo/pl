package cjcj.executor

import cjcj.visitor.*
import cjcj.scanner.TokenKind
import std.collection.{ArrayList, HashMap}

public class TypeChecker <: Visitor<Type> {
    private var context: Context
    private var currentClass: ?TClass = None
    private var inLoop: Bool = false
    private var currentFuncReturnType: ?Type = None

    public init(context: Context) {
        this.context = context
    }

    public func check(program: Program): Unit {
        // 1. Register all classes
        for (decl in program.decls) {
            if (let Some(classDecl) <- (decl as ClassDecl)) {
                let classType = TypeManager.INSTANCE.getTClass(classDecl.identifier.value)
                context.declare(id: classDecl.identifier.value, ty: TMetaType(0, classType), value: None, kind: DefKind.Let)
            }
        }

        // 2. Register all global variables and functions, and class members
        for (decl in program.decls) {
            match (decl) {
                case d: ClassDecl =>
                    let classType = TypeManager.INSTANCE.getTClass(d.identifier.value)
                    for (member in d.body.decls) {
                        match (member) {
                            case v: VarDecl =>
                                let ty = TypeManager.typeNodeToType(v.declType.getOrThrow())
                                let isMutable = v.keyword.kind == TokenKind.VAR
                                classType.addMember(v.identifier.value, ty, isMutable)
                            case f: FuncDecl =>
                                let ty = TypeManager.funcDeclToType(f)
                                classType.addMember(f.identifier.value, ty, false)
                            case _ => ()
                        }
                    }
                case v: VarDecl =>
                    let ty = TypeManager.typeNodeToType(v.declType.getOrThrow())
                    context.declare(id: v.identifier.value, ty: ty, value: None, kind: DefKind.Var)
                case f: FuncDecl =>
                    let ty = TypeManager.funcDeclToType(f)
                    context.declare(id: f.identifier.value, ty: ty, value: None, kind: DefKind.Func)
                case m: MainDecl => () // Main is handled separately or implicitly
                case _ => ()
            }
        }

        // 3. Check bodies
        for (decl in program.decls) {
            decl.traverse(this)
        }
    }

    protected override func visit(program: Program): Type {
        // Should not be called directly as we handle decls in check()
        TypeManager.TUnit
    }

    protected override func visit(decl: ClassDecl): Type {
        let prevClass = currentClass
        let classType = TypeManager.INSTANCE.getTClass(decl.identifier.value)
        currentClass = Some(classType)
        
        // Create a new context for the class scope if needed, but members are accessed via 'this'
        // However, methods need to know they are inside a class.
        
        // Check members
        for (member in decl.body.decls) {
            member.traverse(this)
        }
        
        // Check constructor initialization
        // "MEMBER_NOT_INITIALIZED_AFTER_INIT // 构造函数执行完毕后，成员变量未初始化。"
        // This is a dynamic check in spec: "在构造函数执行完毕后动态地检查成员变量是否全部初始化。"
        // Wait, spec says: "仓颉中，对初始化的检查是静态完成的，但是 njucj 中暂时不要求实现对此的静态检查功能，而是在构造函数执行完毕后动态地检查成员变量是否全部初始化。"
        // So we don't need to check it here in TypeChecker?
        // "如果没有初始化，应当在类的声明 CLassDecL 上报错 MEMBER_NOT_INITIALIZED_AFTER_INIT。"
        // This sounds like a runtime error if it happens at runtime?
        // Or maybe it means we should check it statically if possible?
        // "njucj 中暂时不要求实现对此的静态检查功能" -> So we don't check it here.
        
        currentClass = prevClass
        TypeManager.TUnit
    }

    protected override func visit(decl: VarDecl): Type {
        let declaredType = TypeManager.typeNodeToType(decl.declType.getOrThrow())
        
        if (let Some(expr) <- decl.initializer) {
            let exprType = expr.traverse(this)
            if (!TypeManager.isSubtype(exprType, declaredType)) {
                throw CjcjRuntimeErrorWithLocation(ErrorCode.DEF_TYPE_MISMATCH, 
                    "Expected type ${declaredType}, found ${exprType}", decl)
            }
        } else {
             if (context.level == ContextLevel.Global) {
                 // Global variables must have initializer? The spec says:
                 // "保证全局变量可以按从上到下的顺序初始化... 
                 // GLOBAL_NO_INITIALIZER // 全局变量定义时缺少初始化表达式。"
                 // But wait, spec says "保证全局变量可以按从上到下的顺序初始化", implying they HAVE initializers.
                 // ErrorCode says GLOBAL_NO_INITIALIZER exists.
                 throw CjcjRuntimeErrorWithLocation(ErrorCode.GLOBAL_NO_INITIALIZER, "Global variable must have initializer", decl)
             }
             // Class members can be uninitialized (checked in constructor)
        }
        
        if (context.level != ContextLevel.Global && currentClass.isNone()) {
             // Local variable
             context.declare(id: decl.identifier.value, ty: declaredType, value: None, kind: DefKind.Var)
        } else if (context.level == ContextLevel.Global) {
             // Global variable already declared in step 2, but we need to check initializer now.
             // And maybe update context? No, context has type.
        }
        
        TypeManager.TUnit
    }

    protected override func visit(decl: FuncDecl): Type {
        let funcType = TypeManager.funcDeclToType(decl)
        
        // Create new context for function body
        let prevContext = context
        let prevReturnType = currentFuncReturnType
        currentFuncReturnType = Some(funcType.returnType)
        
        // We need to create a child context.
        // Context(parent: Context, level: ContextLevel)
        
        let newLevel = if (let Some(cls) <- currentClass) {
             // Method
             // We need to handle 'this'.
             // But ContextLevel.Func takes FuncDeclWithContext which is runtime.
             // We might need a new ContextLevel for TypeChecking or just use a dummy one.
             ContextLevel.Main // Placeholder
        } else {
             ContextLevel.Main // Placeholder
        }
        
        let funcContext = Context(context, newLevel)
        context = funcContext
        
        // Add parameters to context
        for (param in decl.params) {
            let paramType = TypeManager.typeNodeToType(param.paramType)
            context.declare(id: param.identifier.value, ty: paramType, value: None, kind: DefKind.Param)
        }
        
        // Add 'this' if in class
        if (let Some(cls) <- currentClass) {
            context.declare(id: "this", ty: cls, value: None, kind: DefKind.Let)
        }

        // Check body
        let bodyType = if (let Some(b) <- decl.block) {
            b.traverse(this)
        } else {
            TypeManager.TUnit
        }
        
        // Check return type
        let returnType = funcType.returnType
        if (returnType == TypeManager.TUnit) {
            // Implicit return Unit is fine
        } else {
            // If body doesn't return (e.g. is Unit), and return type is not Unit, that's an error?
            // Spec says: "语句块的类型为最后一个表达式的类型。"
            // But function body is a Block.
            // If the block evaluates to something that is not subtype of returnType, is it an error?
            // Usually we check explicit returns.
            // "FUNC_RETURN_TYPE_MISMATCH // 函数返回值类型与声明的返回类型不匹配。"
            // This usually applies to 'return' statements.
            // If the function flows off the end, it returns Unit.
            if (!TypeManager.isSubtype(bodyType, returnType) && bodyType != TypeManager.TNothing) {
                 // If bodyType is Nothing, it means it returns/breaks/continues/throws everywhere?
                 // Wait, Nothing is subtype of everything.
                 // If bodyType is Unit (default for block ending with statement), and returnType is Int, error.
                 if (returnType != TypeManager.TUnit) {
                     // But wait, if the last expression is a return, the block type might be Nothing?
                     // Let's check Block visitor.
                     // If block ends with return, its type is Nothing.
                     // If block ends with expr, its type is expr type.
                     // If expr type is not subtype of returnType, error.
                     throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_RETURN_TYPE_MISMATCH, "Function body type ${bodyType} does not match return type ${returnType}", decl)
                 }
            }
        }
        
        context = prevContext
        currentFuncReturnType = prevReturnType
        TypeManager.TUnit
    }
    
    protected override func visit(decl: MainDecl): Type {
        let prevContext = context
        context = Context(context, ContextLevel.Main)
        
        decl.block.traverse(this)
        
        context = prevContext
        TypeManager.TUnit
    }

    protected override func visit(block: Block): Type {
        var lastType = TypeManager.TUnit
        for (node in block.nodes) {
            lastType = node.traverse(this)
        }
        lastType
    }

    protected override func visit(expr: BinaryExpr): Type {
        let leftTy = expr.left.traverse(this)
        let rightTy = expr.right.traverse(this)
        let op = expr.oper.kind
        
        match (op) {
            case TokenKind.ADD =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                if (leftTy == TypeManager.TString && rightTy == TypeManager.TString) { return TypeManager.TString }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.ADD_TYPE_MISMATCH, "Cannot add ${leftTy} and ${rightTy}", expr)
            case TokenKind.SUB =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.SUB_TYPE_MISMATCH, "Cannot subtract ${leftTy} and ${rightTy}", expr)
            case TokenKind.MUL =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                if (leftTy == TypeManager.TString && rightTy == TypeManager.TInt64) { return TypeManager.TString }
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TString) { return TypeManager.TString }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.MUL_TYPE_MISMATCH, "Cannot multiply ${leftTy} and ${rightTy}", expr)
            case TokenKind.DIV =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.DIV_TYPE_MISMATCH, "Cannot divide ${leftTy} and ${rightTy}", expr)
            case TokenKind.MOD =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.MOD_TYPE_MISMATCH, "Cannot mod ${leftTy} and ${rightTy}", expr)
            case TokenKind.EXP =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.EXP_TYPE_MISMATCH, "Cannot pow ${leftTy} and ${rightTy}", expr)
            case TokenKind.LT | TokenKind.GT | TokenKind.LE | TokenKind.GE =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TBool }
                if (leftTy == TypeManager.TString && rightTy == TypeManager.TString) { return TypeManager.TBool }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.CMP_TYPE_MISMATCH, "Cannot compare ${leftTy} and ${rightTy}", expr)
            case TokenKind.EQUAL | TokenKind.NOTEQ =>
                if (leftTy == rightTy) { return TypeManager.TBool }
                // TODO: Check if types are comparable?
                if (leftTy == TypeManager.TInt64 || leftTy == TypeManager.TString || leftTy == TypeManager.TBool || leftTy == TypeManager.TUnit) {
                     throw CjcjRuntimeErrorWithLocation(if (op == TokenKind.EQUAL) { ErrorCode.EQ_TYPE_MISMATCH } else { ErrorCode.NEQ_TYPE_MISMATCH }, 
                        "Cannot compare ${leftTy} and ${rightTy}", expr)
                }
                 // If types are not basic types, they might still be comparable (e.g. classes, options)
                 // Spec doesn't explicitly forbid comparing classes.
                 // But "EQ_TYPE_MISMATCH // 比较两个不一样的类型。"
                 // If leftTy == rightTy, we returned Bool.
                 // If they are different, we fall through here.
                 throw CjcjRuntimeErrorWithLocation(if (op == TokenKind.EQUAL) { ErrorCode.EQ_TYPE_MISMATCH } else { ErrorCode.NEQ_TYPE_MISMATCH }, 
                        "Cannot compare ${leftTy} and ${rightTy}", expr)
            case TokenKind.AND | TokenKind.OR =>
                if (leftTy == TypeManager.TBool && rightTy == TypeManager.TBool) { return TypeManager.TBool }
                throw CjcjRuntimeErrorWithLocation(if (op == TokenKind.AND) { ErrorCode.AND_TYPE_MISMATCH } else { ErrorCode.OR_TYPE_MISMATCH }, 
                    "Logical ops require Bool", expr)
            case _ => throw Exception("Unknown binary operator")
        }
    }

    protected override func visit(expr: UnaryExpr): Type {
        let operandTy = expr.right.traverse(this)
        match (expr.oper.kind) {
            case TokenKind.SUB =>
                if (operandTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.NEG_TYPE_MISMATCH, "Negation requires Int64", expr)
            case TokenKind.NOT =>
                if (operandTy == TypeManager.TBool) { return TypeManager.TBool }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.NOT_TYPE_MISMATCH, "Not requires Bool", expr)
            case _ => throw Exception("Unknown unary operator")
        }
    }

    protected override func visit(expr: LitConstExpr): Type {
        match (expr.literal.kind) {
            case TokenKind.INTEGER_LITERAL => TypeManager.TInt64
            case TokenKind.STRING_LITERAL => TypeManager.TString
            case TokenKind.BOOL_LITERAL => TypeManager.TBool
            case TokenKind.UNIT_LITERAL => TypeManager.TUnit
            case _ => throw Exception("Unknown literal type")
        }
    }


    protected override func visit(expr: RefExpr): Type {
        // Check if it is a variable
        if (let record <- context.getType(expr.identifier.value)) {
            return record
        }
        
        // Check if it is a class name or Option (for static access like Option<T>.Some)
        // But RefExpr with type arguments is parsed as RefExpr.
        // If it's Option<T>, it's a RefExpr with identifier "Option" and typeArguments.
        
        if (expr.identifier.value == "Option") {
             if (expr.typeArguments.size != 1) {
                 throw Exception("Option requires 1 type argument")
             }
             let inner = TypeManager.typeNodeToType(expr.typeArguments[0])
             return TMetaType(0, TypeManager.INSTANCE.getTOption(inner))
        }
        
        // Check if it is a class
        // If it is a class name, it returns TMetaType(TClass)
        // But wait, constructor call is CallExpr(RefExpr(ClassName), args).
        // So RefExpr(ClassName) should return the type of the class constructor? 
        // Or just TMetaType, and CallExpr handles it?
        // Let's say it returns TMetaType.
        
        // We need to check if the class exists.
        // We registered classes in step 1.
        // But context.get should return it if we registered it as Let.
        // We did: context.declare(id: classDecl.identifier.value, ty: TMetaType(0, classType), value: None, kind: DefKind.Let)
        // So context.get should work.

        throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Undefined variable ${expr.identifier.value}", expr)
    }

    protected override func visit(expr: AssignExpr): Type {
        let leftTy = expr.left.traverse(this)
        let rightTy = expr.right.traverse(this)
        
        // Check mutability
        // We need to know if the left side is mutable.
        // This requires checking what expr.left is.
        match (expr.left) {
            case r: RefExpr =>
                if (!context.isMutable(r.identifier.value)) {
                    throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_IMMUT_DECL, "Cannot assign to immutable variable", expr)
                }
            case m: MemberAccess =>
                let baseTy = m.baseExpr.traverse(this)
                match (baseTy) {
                    case c: TClass =>
                        if (let Some((_, isMutable)) <- c.getMemberInfo(m.field.value)) {
                            if (!isMutable) {
                                throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_IMMUT_DECL, "Cannot assign to immutable member ${m.field.value}", expr)
                            }
                        }
                    case _ => ()
                }
            case _ => 
                throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_IMMUT_DECL, "Invalid assignment target", expr)
        }

        if (!TypeManager.isSubtype(rightTy, leftTy)) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_TYPE_MISMATCH, "Cannot assign ${rightTy} to ${leftTy}", expr)
        }
        TypeManager.TUnit
    }
    
    protected override func visit(expr: IfExpr): Type {
        let condTy = expr.condition.traverse(this)
        if (condTy != TypeManager.TBool) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.IF_TYPE_MISMATCH, "If condition must be Bool", expr)
        }
        
        let thenTy = expr.ifBlock.traverse(this)
        let elseTy = expr.elseBranch.traverse(this)
        
        if (TypeManager.isSubtype(thenTy, elseTy)) { return elseTy }
        if (TypeManager.isSubtype(elseTy, thenTy)) { return thenTy }
        
        // If incompatible, return Unit.
        TypeManager.TUnit
    }

    protected override func visit(expr: WhileExpr): Type {
        let condTy = expr.condition.traverse(this)
        if (condTy != TypeManager.TBool) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.WHILE_TYPE_MISMATCH, "While condition must be Bool", expr)
        }
        
        let prevInLoop = inLoop
        inLoop = true
        expr.block.traverse(this)
        inLoop = prevInLoop
        
        TypeManager.TUnit
    }
    
    protected override func visit(expr: JumpExpr): Type {
        if (!inLoop) {
            match (expr.keyword.kind) {
                case TokenKind.BREAK => throw CjcjRuntimeErrorWithLocation(ErrorCode.BREAK_OUTSIDE_LOOP, "Break outside loop", expr)
                case TokenKind.CONTINUE => throw CjcjRuntimeErrorWithLocation(ErrorCode.CONTINUE_OUTSIDE_LOOP, "Continue outside loop", expr)
                case _ => ()
            }
        }
        TypeManager.TNothing
    }
    
    protected override func visit(expr: ReturnExpr): Type {
        // Check return type against function signature
        if (let Some(expectedType) <- currentFuncReturnType) {
            let actualType = if (let Some(val) <- expr.expr) {
                val.traverse(this)
            } else {
                TypeManager.TUnit
            }
            
            if (!TypeManager.isSubtype(actualType, expectedType)) {
                throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_RETURN_TYPE_MISMATCH, "Return type mismatch: expected ${expectedType}, found ${actualType}", expr)
            }
        } else {
            // Should not happen if we are inside a function
            // But maybe return in global scope? (Not allowed by parser usually)
        }
        
        TypeManager.TNothing
    }

    protected override func visit(expr: CallExpr): Type {
        let calleeTy = expr.callee.traverse(this)
        
        match (calleeTy) {
            case f: TFunction =>
                if (expr.arguments.size != f.paramTypes.size) {
                    throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_COUNT_MISMATCH, "Arg count mismatch", expr)
                }
                for (i in 0..expr.arguments.size) {
                    let argTy = expr.arguments[i].traverse(this)
                    if (!TypeManager.isSubtype(argTy, f.paramTypes[i])) {
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_TYPE_MISMATCH, "Arg type mismatch at ${i}", expr)
                    }
                }
                f.returnType
            case m: TMetaType =>
                // Constructor call or Option.Some/None
                match (m.representedType) {
                    case c: TClass =>
                        // Constructor
                        // We need to find 'init' method of the class.
                        if (let Some(initTy) <- c.getMember("init")) {
                             if (let Some(fInit) <- (initTy as TFunction)) {
                                 // Check args
                                 if (expr.arguments.size != fInit.paramTypes.size) {
                                    throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_COUNT_MISMATCH, "Constructor arg count mismatch", expr)
                                }
                                for (i in 0..expr.arguments.size) {
                                    let argTy = expr.arguments[i].traverse(this)
                                    if (!TypeManager.isSubtype(argTy, fInit.paramTypes[i])) {
                                        throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_TYPE_MISMATCH, "Constructor arg type mismatch at ${i}", expr)
                                    }
                                }
                             }
                        } else {
                            // Default constructor?
                            if (expr.arguments.size != 0) {
                                throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_COUNT_MISMATCH, "Default constructor takes 0 args", expr)
                            }
                        }
                        c
                    case o: TOption =>
                        // Option.Some(x) or Option.None
                        // Wait, Option.None is a property, not a call?
                        // "Option<T>.None 的形式" -> It's a member access on TMetaType?
                        // "Option<T>.Some 视为一个函数"
                        // So if callee is MemberAccess(TMetaType(Option), "Some") -> TFunction
                        // But here calleeTy is TMetaType(Option).
                        // This means expr.callee is RefExpr("Option<T>").
                        // But we are in CallExpr.
                        // So expr.callee must be MemberAccess(RefExpr("Option<T>"), "Some").
                        // So calleeTy should be the type of "Some", which is TFunction.
                        // So we shouldn't be here if it's Some.
                        // Unless MemberAccess on TMetaType is not handled in visit(MemberAccess).
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.CALLEE_NOT_FUNCTION, "Cannot call type", expr)
                    case _ => throw CjcjRuntimeErrorWithLocation(ErrorCode.CALLEE_NOT_FUNCTION, "Cannot call type", expr)
                }
                // todo 处理buildin函数
            case _ => throw CjcjRuntimeErrorWithLocation(ErrorCode.CALLEE_NOT_FUNCTION, "Not a function", expr)
        }
    }

    protected override func visit(expr: MemberAccess): Type {
        checkMemberAccess(expr)
    }

    private func checkMemberAccess(expr: MemberAccess): Type {
        let baseTy = expr.baseExpr.traverse(this)
        let memberName = expr.field.value
        
        match (baseTy) {
            case c: TClass =>
                if (let Some(ty) <- c.getMember(memberName)) {
                    ty
                } else {
                    throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Member ${memberName} not found in ${c}", expr)
                }
            case m: TMetaType =>
                // Static access?
                match (m.representedType) {
                    case o: TOption =>
                        if (memberName == "Some") {
                            // Return function type: (T) -> Option<T>
                            let paramTypes = ArrayList<Type>([o.inner])
                            TypeManager.INSTANCE.getTFunction(paramTypes, o)
                        } else if (memberName == "None") {
                            // Return Option<T>
                            o
                        } else {
                            throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Member ${memberName} not found in Option", expr)
                        }
                    case _ => throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Static member access not supported", expr)
                }
            case o: TOption =>
                if (memberName == "isSome" || memberName == "isNone") {
                    TypeManager.INSTANCE.getTFunction(ArrayList<Type>(), TypeManager.TBool)
                } else if (memberName == "getOrThrow") {
                    TypeManager.INSTANCE.getTFunction(ArrayList<Type>(), o.inner)
                } else {
                    throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Member ${memberName} not found in Option", expr)
                }
            case _ => throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Member access on non-class type ${baseTy}", expr)
        }
    }
    
    protected override func visit(expr: MemberAccessWithRef): Type {
        checkMemberAccess(expr)
    }
    
    protected override func visit(expr: ThisSuperExpr): Type {
        if (let record <- context.getType("this")) {
            record
        } else {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.THIS_SUPER_OUTSIDE_CLASS, "this used outside class", expr)
        }
    }
}
