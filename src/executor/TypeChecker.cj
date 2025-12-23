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
                // Check for duplicate class definition
                if (context.tryGetType(classDecl.identifier.value).isSome()) {
                    throw CjcjRuntimeErrorWithLocation(ErrorCode.DUPLICATED_DEF, 
                        "Type '${classDecl.identifier.value}' is already defined", classDecl)
                }
                let classType = TypeManager.INSTANCE.getTClass(classDecl.identifier.value)
                classType.decl = Some(classDecl)
                context.declare(id: classDecl.identifier.value, ty: TypeManager.INSTANCE.getTMetaType(classType), value: None, kind: DefKind.LetWithInit)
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
                                classType.addMember(v.identifier.value, ty, isMutable, v.initializer.isSome())
                            case f: FuncDecl =>
                                if (f.keyword.kind != TokenKind.INIT) {
                                    let ty = TypeManager.funcDeclToType(f)
                                    classType.addMember(f.identifier.value, ty, false, true)
                                }
                            case _ => ()
                        }
                    }
                case v: VarDecl =>
                    // Check for duplicate definition
                    if (context.tryGetType(v.identifier.value).isSome()) {
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.DUPLICATED_DEF, 
                            "Variable '${v.identifier.value}' is already defined", v)
                    }
                    let ty = TypeManager.typeNodeToType(v.declType.getOrThrow())
                    let hasInit = v.initializer.isSome()
                    let kind = match (v.keyword.kind) {
                        case TokenKind.LET => if (hasInit) { DefKind.LetWithInit } else { DefKind.Let }
                        case TokenKind.VAR => DefKind.Var
                        case _ => DefKind.Var
                    }
                    context.declare(id: v.identifier.value, ty: ty, value: None, kind: kind)
                case f: FuncDecl =>
                    // Check for duplicate definition
                    if (context.tryGetType(f.identifier.value).isSome()) {
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.DUPLICATED_DEF, 
                            "Function '${f.identifier.value}' is already defined", f)
                    }
                    let ty = TypeManager.funcDeclToType(f)
                    context.declare(id: f.identifier.value, ty: ty, value: None, kind: DefKind.Func)
                case m: MainDecl => () // Main is handled separately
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
                    "Expected type '${declaredType}', found '${exprType}'", decl)
            }
        } else {
             if (context.level == ContextLevel.Global) {
                 throw CjcjRuntimeErrorWithLocation(ErrorCode.GLOBAL_NO_INITIALIZER, "Global variable must have initializer", decl)
             }
             // Class members and local variables can be uninitialized
        }
        
        // Local variable declaration - register in context
        if (context.level != ContextLevel.Global && currentClass.isNone()) {
            let hasInit = decl.initializer.isSome()
            let kind = match (decl.keyword.kind) {
                case TokenKind.LET => if (hasInit) { DefKind.LetWithInit } else { DefKind.Let }
                case TokenKind.VAR => DefKind.Var
                case _ => DefKind.Var
            }
            context.declare(id: decl.identifier.value, ty: declaredType, value: None, kind: kind)
        }
        
        TypeManager.TUnit
    }

    protected override func visit(decl: FuncDecl): Type {
        // Skip constructor type checking for now (return type is Unit)
        if (decl.keyword.kind == TokenKind.INIT) {
            // Check constructor body
            let prevContext = context
            let funcContext = Context(context, ContextLevel.Main)
            context = funcContext
            
            // Add parameters
            for (param in decl.params) {
                let paramType = TypeManager.typeNodeToType(param.paramType)
                context.declare(id: param.identifier.value, ty: paramType, value: None, kind: DefKind.Param)
            }
            
            // Add 'this' for class methods
            if (let Some(cls) <- currentClass) {
                context.declare(id: "this", ty: cls, value: None, kind: DefKind.LetWithInit)
            }
            
            if (let Some(b) <- decl.block) {
                b.traverse(this)
            }
            
            context = prevContext
            return TypeManager.TUnit
        }
        
        let funcType = TypeManager.funcDeclToType(decl)
        
        // Create new context for function body
        let prevContext = context
        let prevReturnType = currentFuncReturnType
        currentFuncReturnType = Some(funcType.returnType)
        
        let funcContext = Context(context, ContextLevel.Main)
        context = funcContext
        
        // Add parameters to context
        for (param in decl.params) {
            let paramType = TypeManager.typeNodeToType(param.paramType)
            context.declare(id: param.identifier.value, ty: paramType, value: None, kind: DefKind.Param)
        }
        
        // Add 'this' if in class
        if (let Some(cls) <- currentClass) {
            context.declare(id: "this", ty: cls, value: None, kind: DefKind.LetWithInit)
        }

        // Check body
        let bodyType = if (let Some(b) <- decl.block) {
            b.traverse(this)
        } else {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_BODY, "Function '${decl.identifier.value}' is missing body", decl)
        }
        
        // Check return type - the body type should be subtype of declared return type
        let returnType = funcType.returnType
        if (!TypeManager.isSubtype(bodyType, returnType)) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_RETURN_TYPE_MISMATCH, 
                "Function body type '${bodyType}' does not match return type '${returnType}'", decl)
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

    protected override func visit(arg: Argument): Type {
        arg.expr.traverse(this)
    }

    protected override func visit(block: Block): Type {
        var lastType = TypeManager.TUnit
        for (node in block.nodes) {
            lastType = node.traverse(this)
        }
        lastType
    }

    protected override func visit(expr: BinaryExpr): Type {
        let op = expr.oper.kind
        
        // Handle short-circuit operators separately
        if (op == TokenKind.AND || op == TokenKind.OR) {
            let leftTy = expr.left.traverse(this)
            if (leftTy != TypeManager.TBool && leftTy != TypeManager.TNothing) {
                throw CjcjRuntimeErrorWithLocation(if (op == TokenKind.AND) { ErrorCode.AND_TYPE_MISMATCH } else { ErrorCode.OR_TYPE_MISMATCH }, 
                    "Logical ops require Bool, got ${leftTy}", expr.left)
            }
            let rightTy = expr.right.traverse(this)
            if (rightTy != TypeManager.TBool && rightTy != TypeManager.TNothing) {
                throw CjcjRuntimeErrorWithLocation(if (op == TokenKind.AND) { ErrorCode.AND_TYPE_MISMATCH } else { ErrorCode.OR_TYPE_MISMATCH }, 
                    "Logical ops require Bool, got ${rightTy}", expr.right)
            }
            return TypeManager.TBool
        }
        
        let leftTy = expr.left.traverse(this)
        let rightTy = expr.right.traverse(this)
        
        match (op) {
            case TokenKind.ADD =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                if (leftTy == TypeManager.TString && rightTy == TypeManager.TString) { return TypeManager.TString }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.ADD_TYPE_MISMATCH, "cannot add '${leftTy}' and '${rightTy}'", expr)
            case TokenKind.SUB =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.SUB_TYPE_MISMATCH, "cannot subtract '${leftTy}' and '${rightTy}'", expr)
            case TokenKind.MUL =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                if (leftTy == TypeManager.TString && rightTy == TypeManager.TInt64) { return TypeManager.TString }
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TString) { return TypeManager.TString }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.MUL_TYPE_MISMATCH, "cannot multiply '${leftTy}' and '${rightTy}'", expr)
            case TokenKind.DIV =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.DIV_TYPE_MISMATCH, "cannot divide '${leftTy}' and '${rightTy}'", expr)
            case TokenKind.MOD =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.MOD_TYPE_MISMATCH, "cannot mod '${leftTy}' and '${rightTy}'", expr)
            case TokenKind.EXP =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TInt64 }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.EXP_TYPE_MISMATCH, "cannot pow '${leftTy}' and '${rightTy}'", expr)
            case TokenKind.LT | TokenKind.GT | TokenKind.LE | TokenKind.GE =>
                if (leftTy == TypeManager.TInt64 && rightTy == TypeManager.TInt64) { return TypeManager.TBool }
                if (leftTy == TypeManager.TString && rightTy == TypeManager.TString) { return TypeManager.TBool }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.CMP_TYPE_MISMATCH, "cannot compare '${leftTy}' and '${rightTy}'", expr)
            case TokenKind.EQUAL | TokenKind.NOTEQ =>
                if (leftTy == rightTy) { return TypeManager.TBool }
                throw CjcjRuntimeErrorWithLocation(if (op == TokenKind.EQUAL) { ErrorCode.EQ_TYPE_MISMATCH } else { ErrorCode.NEQ_TYPE_MISMATCH }, 
                    "cannot compare '${leftTy}' and '${rightTy}'", expr)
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

    protected override func visit(expr: ParenExpr): Type {
        expr.parenthesizedExpr.traverse(this)
    }

    protected override func visit(expr: RefExpr): Type {
        // Check if it is a variable
        if (let Some(ty) <- context.tryGetType(expr.identifier.value)) {
            return ty
        }
        
        // Check if it is Option<T>
        if (expr.identifier.value == "Option") {
             if (expr.typeArguments.size != 1) {
                 throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Option requires 1 type argument", expr)
             }
             let inner = TypeManager.typeNodeToType(expr.typeArguments[0])
             return TypeManager.INSTANCE.getTMetaType(TypeManager.INSTANCE.getTOption(inner))
        }

        throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Undefined variable '${expr.identifier.value}'", expr)
    }

    protected override func visit(expr: AssignExpr): Type {
        let rightTy = expr.right.traverse(this)
        
        // Check mutability based on left side
        match (expr.left) {
            case r: RefExpr =>
                let leftTy = r.traverse(this)
                if (let Some(defKind) <- context.tryGetDefKind(r.identifier.value)) {
                    match (defKind) {
                        case DefKind.Func => 
                            throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_IMMUT_DECL, "Cannot assign to function '${r.identifier.value}'", expr)
                        case DefKind.LetWithInit | DefKind.Param =>
                            // Let with initializer or function parameter - cannot be reassigned  
                            throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_IMMUT_DECL, "Cannot assign to immutable variable '${r.identifier.value}'", expr)
                        case DefKind.Let =>
                            // Let without initializer - can be assigned once (checked at runtime)
                            // In static check, we allow it (ASSIGN_IMMUT_VAR is a runtime error)
                            if (!TypeManager.isSubtype(rightTy, leftTy)) {
                                throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_TYPE_MISMATCH, "Cannot assign '${rightTy}' to '${leftTy}'", expr)
                            }
                        case DefKind.Var => 
                            if (!TypeManager.isSubtype(rightTy, leftTy)) {
                                throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_TYPE_MISMATCH, "Cannot assign '${rightTy}' to '${leftTy}'", expr)
                            }
                    }
                } else {
                    throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Undefined variable '${r.identifier.value}'", r)
                }
            case m: MemberAccess =>
                let leftTy = m.traverse(this)
                let baseTy = m.baseExpr.traverse(this)
                match (baseTy) {
                    case c: TClass =>
                        if (let Some((_, isMutable, hasInit)) <- c.getMemberFullInfo(m.field.value)) {
                            // For immutable members with initializer, report ASSIGN_IMMUT_DECL
                            // For immutable members without initializer, allow (checked at runtime)
                            if (!isMutable && hasInit) {
                                throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_IMMUT_DECL, "Cannot assign to immutable member '${m.field.value}'", expr)
                            }
                        }
                        if (!TypeManager.isSubtype(rightTy, leftTy)) {
                            throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_TYPE_MISMATCH, "Cannot assign '${rightTy}' to '${leftTy}'", expr)
                        }
                    case _ => throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_IMMUT_DECL, "Invalid assignment target", expr)
                }
            case _ => 
                throw CjcjRuntimeErrorWithLocation(ErrorCode.ASSIGN_IMMUT_DECL, "Invalid assignment target", expr)
        }

        TypeManager.TUnit
    }
    
    protected override func visit(expr: IfExpr): Type {
        let condTy = expr.condition.traverse(this)
        if (condTy != TypeManager.TBool && condTy != TypeManager.TNothing) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.IF_TYPE_MISMATCH, "If condition must be Bool", expr.condition)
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
        if (condTy != TypeManager.TBool && condTy != TypeManager.TNothing) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.WHILE_TYPE_MISMATCH, "While condition must be Bool", expr.condition)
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
                    throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_COUNT_MISMATCH, "Expected ${f.paramTypes.size} arguments, got ${expr.arguments.size}", expr)
                }
                for (i in 0..expr.arguments.size) {
                    let argTy = expr.arguments[i].traverse(this)
                    if (!TypeManager.isSubtype(argTy, f.paramTypes[i])) {
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_TYPE_MISMATCH, "Expected '${f.paramTypes[i]}', got '${argTy}'", expr.arguments[i])
                    }
                }
                f.returnType
            case m: TMetaType =>
                // Constructor call
                match (m.representedType) {
                    case c: TClass =>
                        // Find 'init' method of the class
                        if (let Some(classDecl) <- c.decl) {
                            var initFound = false
                            for (member in classDecl.body.decls) {
                                if (let Some(funcDecl) <- (member as FuncDecl)) {
                                    if (funcDecl.keyword.kind == TokenKind.INIT) {
                                        initFound = true
                                        let initType = TypeManager.funcDeclToType(funcDecl)
                                        if (expr.arguments.size != initType.paramTypes.size) {
                                            throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_COUNT_MISMATCH, 
                                                "Constructor expects ${initType.paramTypes.size} arguments, got ${expr.arguments.size}", expr)
                                        }
                                        for (i in 0..expr.arguments.size) {
                                            let argTy = expr.arguments[i].traverse(this)
                                            if (!TypeManager.isSubtype(argTy, initType.paramTypes[i])) {
                                                throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_TYPE_MISMATCH, 
                                                    "Expected '${initType.paramTypes[i]}', got '${argTy}'", expr.arguments[i])
                                            }
                                        }
                                        break
                                    }
                                }
                            }
                            if (!initFound) {
                                // Default constructor takes no args
                                if (expr.arguments.size != 0) {
                                    throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_COUNT_MISMATCH, 
                                        "Default constructor takes 0 arguments", expr)
                                }
                            }
                        } else {
                            if (expr.arguments.size != 0) {
                                throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_COUNT_MISMATCH, 
                                    "Default constructor takes 0 arguments", expr)
                            }
                        }
                        return c
                    case o: TOption =>
                        // This shouldn't happen - Option.Some should return TFunction
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.CALLEE_NOT_FUNCTION, "Cannot call type directly", expr)
                    case _ => 
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.CALLEE_NOT_FUNCTION, "Cannot call type", expr)
                }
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
        if (let Some(ty) <- context.tryGetType("this")) {
            ty
        } else {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.THIS_SUPER_OUTSIDE_CLASS, "'this' used outside class", expr)
        }
    }
}
