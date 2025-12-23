package cjcj.executor

import cjcj.visitor.*
import cjcj.scanner.TokenKind
import cjcj.scanner.Token
import std.convert.*
import std.collection.ArrayList
import std.collection.collectArray
import std.reflect.ClassTypeInfo

open class Effect <: Exception {
    Effect(public let from: Node) {}

    public func toString(): String {
        "Unhandled Effect ${ClassTypeInfo.of(this).name} from token: ${getPosition(from)}"
    }
}

class BreakEffect <: Effect {
    BreakEffect(from: Node) {
        super(from)
    }
}

class ContinueEffect <: Effect {
    ContinueEffect(from: Node) {
        super(from)
    }
}

class ReturnEffect <: Effect {
    ReturnEffect(from: Node, public let value: Value) {
        super(from)
    }
}

public open class Evaluator <: Visitor<Value> {
    Evaluator(private var context: Context) {}

    public func evalBody(block: Block, decl: Decl, retTy: ?Type): Value {
        var returnVal: Value
        try {
            returnVal = block.traverse(this)
        } catch (e: ReturnEffect) {
            returnVal = e.value
        } catch (e: ContinueEffect) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.CONTINUE_OUTSIDE_LOOP, "", e.from)
        } catch (e: BreakEffect) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.BREAK_OUTSIDE_LOOP, "", e.from)
        }
        if (let Some(ty) <- retTy && returnVal.ty != ty) {
            throw CjcjRuntimeErrorWithLocation(
                ErrorCode.FUNC_RETURN_TYPE_MISMATCH,
                "Function `${decl.identifier.value}` expects return type `${ty}`, " + "but got `${returnVal.ty}`.",
                decl
            )
        }
        returnVal
    }

    public open override func visit(_: Program): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Program")
    }
    public open override func visit(expr: BinaryExpr): Value {
        let left = expr.left.traverse(this)
        if (expr.oper.kind == TokenKind.AND || expr.oper.kind == TokenKind.OR) {
            let isOr = (expr.oper.kind == TokenKind.OR)
            let lvalue = left.castBooleanOrThrow {
                CjcjRuntimeErrorWithLocation(if (isOr) {
                    ErrorCode.OR_TYPE_MISMATCH
                } else {
                    ErrorCode.AND_TYPE_MISMATCH
                }, "operator's left operand is not a Boolean: ${left}", expr)
            }
            if ((lvalue && isOr) || (!lvalue && !isOr)) {
                // when and: isOr = false, return false
                // when or: isOr = true, return true
                return Value.from(isOr)
            }
            let right = expr.right.traverse(this)
            return Value.from(right.castBooleanOrThrow {
                CjcjRuntimeErrorWithLocation(if (isOr) {
                    ErrorCode.OR_TYPE_MISMATCH
                } else {
                    ErrorCode.AND_TYPE_MISMATCH
                }, "operator's right operand is not a Boolean: ${right}", expr.right)
            })
        }
        let right = expr.right.traverse(this)
        try {
            match (expr.oper.kind) {
                case TokenKind.ADD => opAdd(left, right)
                case TokenKind.SUB => opSub(left, right)
                case TokenKind.MUL => opMul(left, right)
                case TokenKind.DIV => opDiv(left, right)
                case TokenKind.MOD => opMod(left, right)
                case TokenKind.EQUAL => opEqual(left, right)
                case TokenKind.NOTEQ => opNotEq(left, right)
                case TokenKind.LT => opLt(left, right)
                case TokenKind.LE => opLe(left, right)
                case TokenKind.GT => opGt(left, right)
                case TokenKind.GE => opGe(left, right)
                case TokenKind.EXP => opExp(left, right)
                case _ => throw UnsupportedException("Unimplemented Binary Operator `${expr.oper.kind}`")
            }
        } catch (e: OverflowException) {
            match (e.message) {
                case "add" => throw CjcjRuntimeErrorWithLocation(ErrorCode.ADD_OVERFLOW,
                    "overflow add: left = ${left}, right = ${right}", expr)
                case "sub" => throw CjcjRuntimeErrorWithLocation(ErrorCode.SUB_OVERFLOW,
                    "overflow sub: left = ${left}, right = ${right}", expr)
                case "mul" => throw CjcjRuntimeErrorWithLocation(ErrorCode.MUL_OVERFLOW,
                    "overflow mul: left = ${left}, right = ${right}", expr)
                case "pow" => throw CjcjRuntimeErrorWithLocation(ErrorCode.EXP_OVERFLOW,
                    "overflow exp: left = ${left}, right = ${right}", expr)
                case _ => throw Exception("unknown overflow operation `${e.message}`")
            }
        } catch (e: CjcjRuntimeError) {
            throw CjcjRuntimeErrorWithLocation(e.code, e.extraMessage, expr)
        }
    }

    public open override func visit(expr: UnaryExpr): Value {
        let right = expr.right.traverse(this)
        withLocation(expr) {
            match (expr.oper.kind) {
                case TokenKind.NOT => opNot(right)
                case TokenKind.SUB => opNeg(right)
                case _ => throw UnsupportedException("Unimplemented Unary Operator `${expr.oper.kind}`")
            }
        }
    }

    public open override func visit(par: ParenExpr): Value {
        par.parenthesizedExpr.traverse(this)
    }

    public open override func visit(lit: LitConstExpr): Value {
        match (lit.literal.kind) {
            case TokenKind.INTEGER_LITERAL => Value.from(Int64.parse(lit.literal.value))
            case TokenKind.STRING_LITERAL => Value.from(lit.literal.value)
            case TokenKind.BOOL_LITERAL => Value.from(Bool.parse(lit.literal.value))
            case TokenKind.UNIT_LITERAL => Value.from(())
            case _ => throw UnsupportedException("Unimplemented Literal Type `${lit.literal}`")
        }
    }

    public open override func visit(expr: AssignExpr): Value {
        let right = expr.right.traverse(this)
        let lvalue = expr.left.traverse(LValueEvaluator())
        withLocation(expr.left) {context.set(lvalue.record, right)}
        Value.VUnit
    }

    public open override func visit(ref: RefExpr): Value {
        if (ref.identifier.value == "Option") {
             if (ref.typeArguments.size == 1) {
                 let innerTy = TypeManager.typeNodeToType(ref.typeArguments[0])
                 let optionTy = TypeManager.INSTANCE.getTOption(innerTy)
                 return Value.VMetaType(optionTy)
             }
        }
        withLocation(ref) {context.get(ref.identifier.value)}
    }

    public open override func visit(block: Block): Value {
        var ret = Value.VUnit
        for (stmt in block.nodes.iterator()) {
            ret = stmt.traverse(this)
        }
        return ret
    }

    public open override func visit(expr: IfExpr): Value {
        if (expr.condition.traverse(this).castBooleanOrThrow {
            CjcjRuntimeErrorWithLocation(ErrorCode.IF_TYPE_MISMATCH, "if condition is not a Boolean", expr.condition)
        }) {
            expr.ifBlock.traverse(Evaluator(Context(context, context.level)))
        } else {
            expr.elseBranch.traverse(Evaluator(Context(context, context.level)))
        }
    }

    public open override func visit(expr: WhileExpr): Value {
        while (expr.condition.traverse(this).castBooleanOrThrow {
                CjcjRuntimeErrorWithLocation(ErrorCode.WHILE_TYPE_MISMATCH, "while condition is not a Boolean",
                    expr.condition)
            }) {
            try {
                expr.block.traverse(Evaluator(Context(context, context.level)))
            } catch (_: ContinueEffect) {
                continue
            } catch (_: BreakEffect) {
                break
            }
        }
        Value.from(())
    }

    private func evalCallExpr(call: CallExpr): Value {
        let callee = call.callee.traverse(this)
        match (callee) {
            case Value.VFunc(FuncValue.Normal(fnWithCtxt)) =>
                let fn = fnWithCtxt.decl
                if (fn.params.size != call.arguments.size) {
                    throw CjcjRuntimeErrorWithLocation(
                        ErrorCode.CALL_ARG_COUNT_MISMATCH,
                        "Function `${fn.identifier.value}` expects ${fn.params.size} arguments, " +
                            "but got ${call.arguments.size}.",
                        call
                    )
                }
                let ctxt = Context(fnWithCtxt)

                for (((param, arg), ty) in fn
                        .params
                        .iterator()
                        .zip(call.arguments.iterator())
                        .zip(fnWithCtxt.ty.paramTypes.iterator())) {
                    withLocation(arg) {
                        ctxt.declare(
                            id: param.name.value,
                            ty: ty,
                            value: arg.expr.traverse(this),
                            kind: DefKind.Param
                        )
                    }
                }

                let eval = Evaluator(ctxt)
                eval.evalBody(fn.block.getOrThrow(), fn, fnWithCtxt.ty.returnType)
            case Value.VFunc(FuncValue.BuiltIn(_, fn)) => withLocation(call.callee) {
                fn(call.arguments.iterator().map {it => it.traverse(this)} |> collectArray)
            }
            case Value.VMetaType(ty) =>
                match (ty) {
                    case c: TClass =>
                        // Constructor call
                        let instance = ClassInstance(c)
                        let objVal = Value.VObject(instance)
                        
                        if (let Some(classDecl) <- c.decl) {
                            // Create context for initialization with 'this'
                            let initContext = Context(context, ContextLevel.Main)
                            initContext.declare(id: "this", ty: Some(c), value: Some(objVal), kind: DefKind.Let)
                            let initEval = Evaluator(initContext)

                            // 1. Initialize fields
                            for (decl in classDecl.body.decls) {
                                if (let Some(varDecl) <- (decl as VarDecl)) {
                                    if (let Some(initExpr) <- varDecl.initializer) {
                                        let initVal = initExpr.traverse(initEval)
                                        instance.setField(varDecl.identifier.value, initVal)
                                    }
                                }
                            }
                            
                            // 2. Call 'init'
                            var initFound = false
                            for (decl in classDecl.body.decls) {
                                if (let Some(funcDecl) <- (decl as FuncDecl)) {
                                    if (funcDecl.keyword.kind == TokenKind.INIT) {
                                        initFound = true
                                        
                                        // Bind arguments
                                        if (funcDecl.params.size != call.arguments.size) {
                                            throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_COUNT_MISMATCH, "Constructor arg count mismatch", call)
                                        }
                                        
                                        for (((param, arg), ty) in funcDecl.params.iterator().zip(call.arguments.iterator()).zip(TypeManager.funcDeclToType(funcDecl).paramTypes.iterator())) {
                                            initContext.declare(id: param.name.value, ty: ty, value: arg.expr.traverse(this), kind: DefKind.Param)
                                        }
                                        
                                        initEval.evalBody(funcDecl.block.getOrThrow(), funcDecl, TypeManager.TUnit)
                                        break
                                    }
                                }
                            }
                            
                            if (!initFound) {
                                if (call.arguments.size != 0) {
                                     throw CjcjRuntimeErrorWithLocation(ErrorCode.CALL_ARG_COUNT_MISMATCH, "Default constructor takes 0 args", call)
                                }
                            }
                            
                            // 3. Check if all members are initialized
                            for (decl in classDecl.body.decls) {
                                if (let Some(varDecl) <- (decl as VarDecl)) {
                                    if (instance.getField(varDecl.identifier.value).isNone()) {
                                         throw CjcjRuntimeErrorWithLocation(ErrorCode.MEMBER_NOT_INITIALIZED_AFTER_INIT, "Member ${varDecl.identifier.value} not initialized", classDecl)
                                    }
                                }
                            }
                        }
                        
                        return objVal
                    case _ => throw CjcjRuntimeErrorWithLocation(ErrorCode.CALLEE_NOT_FUNCTION, "Cannot call type ${ty}", call)
                }
            case _ => throw CjcjRuntimeErrorWithLocation(
                ErrorCode.CALLEE_NOT_FUNCTION,
                "Callee `${call.callee.prettyPrint()}` is not a function, but ${callee}.",
                call
            )
        }
    }

    public open override func visit(call: CallExpr): Value {
        evalCallExpr(call)
    }

    public open override func visit(ret: ReturnExpr): Value {
        throw ReturnEffect(ret, match (ret.expr) {
            case Some(expr) => expr.traverse(this)
            case None => Value.VUnit
        })
    }

    public open override func visit(jmp: JumpExpr): Value {
        match (jmp.keyword.kind) {
            case TokenKind.BREAK => throw BreakEffect(jmp)
            case TokenKind.CONTINUE => throw ContinueEffect(jmp)
            case _ => throw Exception("unknown jump Expression `${jmp.keyword}`")
        }
    }

    public open override func visit(decl: VarDecl): Value {
        let id = decl.identifier.value
        let ty: ?Type = match (decl.declType) {
            case Some(t) => TypeManager.typeNodeToType(t)
            case None => None
        }
        let value: ?Value = match (decl.initializer) {
            case Some(v) => v.traverse(this)
            case None => None
        }
        withLocation(decl) {
            => match (decl.keyword.kind) {
                case TokenKind.LET => context.declare(id: id, ty: ty, value: value, kind: DefKind.Let)
                case TokenKind.VAR => context.declare(id: id, ty: ty, value: value, kind: DefKind.Var)
                case _ => throw Exception("Unknown Variable Declaration Type `${decl.keyword.kind}`")
            }
        }
        Value.from(())
    }

    public open override func visit(_: FuncParam): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Function Paramters")
    }

    private func evalFuncDecl(decl: FuncDecl): Value {
        if (decl.block.isNone()) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_BODY,
                "Function `${decl.identifier.value}` has no body.", decl)
        }
        withLocation(decl) {
            => context.declare(
                id: decl.identifier.value,
                ty: None,
                value: Value.from(decl, context),
                kind: DefKind.Func
            )
        }
        Value.from(())
    }

    public open override func visit(decl: FuncDecl): Value {
        evalFuncDecl(decl)
    }

    public open override func visit(_: MainDecl): Value {
        Value.VUnit
    }

    private func evalClassDecl(decl: ClassDecl): Value {
        let className = decl.identifier.value
        let classType = TypeManager.INSTANCE.getTClass(className)
        classType.decl = Some(decl)
        
        // Register class in context
        context.declare(
            id: className,
            ty: None, // Type is inferred/known
            value: Value.VMetaType(classType),
            kind: DefKind.Let
        )
        Value.VUnit
    }

    public open override func visit(decl: ClassDecl): Value {
        evalClassDecl(decl)
    }

    public open override func visit(_: Body): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Body")
    }

    public open override func visit(arg: Argument): Value {
        arg.expr.traverse(this)
    }

    public open override func visit(_: TypeNode): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Type Node")
    }

    public open override func visit(_: PrimitiveType): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Primitive Types")
    }

    public open override func visit(_: RefType): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Reference Type")
    }

    public open override func visit(_: VariableReference): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Variable Reference (ASG)")
    }

    public open override func visit(_: FuncReference): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Function Reference (ASG)")
    }

    public open override func visit(_: ClassReference): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Class Reference (ASG)")
    }

    public open override func visit(_: VarDeclWithRef): Value {
        throw UnsupportedException(
            "Unimplemented method for Visitor : Variable Declaration with" + "References Stored (ASG)")
    }

    public open override func visit(decl: FuncDeclWithRef): Value {
        evalFuncDecl(decl)
    }

    public open override func visit(decl: MainDeclWithRef): Value {
        Value.VUnit
    }

    public open override func visit(decl: ClassDeclWithRef): Value {
        evalClassDecl(decl)
    }

    private func evalMemberAccess(expr: MemberAccess): Value {
        let baseVal = expr.baseExpr.traverse(this)
        let memberName = expr.field.value
        
        match (baseVal) {
            case VObject(instance) =>
                // 1. Check fields
                if (let Some(val) <- instance.getField(memberName)) {
                    return val
                }
                // 2. Check methods
                if (let Some(classDecl) <- instance.classType.decl) {
                    // Find function declaration in class body
                    for (decl in classDecl.body.decls) {
                        if (let Some(funcDecl) <- (decl as FuncDecl)) {
                            if (funcDecl.identifier.value == memberName) {
                                // Found method. Return bound function.
                                // We need to inject 'this' into the context.
                                let methodContext = Context(context, ContextLevel.Main) 
                                methodContext.declare(id: "this", ty: Some(instance.classType), value: Some(baseVal), kind: DefKind.Let)
                                return Value.from(funcDecl, methodContext)
                            }
                        }
                    }
                }
                throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Member ${memberName} not found in ${instance.classType.className}", expr)
                
            case VMetaType(ty) =>
                match (ty) {
                    case o: TOption =>
                        if (memberName == "Some") {
                            // Return a constructor function for Option.Some
                            return Value.VFunc(FuncValue.BuiltIn("Some", { args =>
                                if (args.size != 1) { throw Exception("Option.Some takes 1 argument") }
                                Value.VOption(Some(args[0]), o.inner)
                            }))
                        } else if (memberName == "None") {
                            return Value.VOption(None, o.inner)
                        }
                    case _ => ()
                }
                
            case VOption(optVal, innerTy) =>
                if (memberName == "isSome") {
                    // isSome is a property or method? Spec says "vaL.isSome() 返回 true". So it's a method.
                    // But wait, "vaL.isSome()". So accessing "isSome" returns a function.
                    return Value.VFunc(FuncValue.BuiltIn("isSome", { args =>
                        Value.from(optVal.isSome())
                    }))
                } else if (memberName == "isNone") {
                    return Value.VFunc(FuncValue.BuiltIn("isNone", { args =>
                        Value.from(optVal.isNone())
                    }))
                } else if (memberName == "getOrThrow") {
                    return Value.VFunc(FuncValue.BuiltIn("getOrThrow", { args =>
                        if (let Some(v) <- optVal) {
                            v
                        } else {
                            throw CjcjRuntimeErrorWithLocation(ErrorCode.OPTION_IS_NONE, "Option is None", expr)
                        }
                    }))
                }
                
            case _ => ()
        }
        throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Member access failed on ${baseVal}", expr)
    }

    public open override func visit(expr: MemberAccess): Value {
        evalMemberAccess(expr)
    }

    public open override func visit(_: PrimitiveTypeExpr): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Primitive type expression")
    }

    public open override func visit(_: RefExprWithRef): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Reference expression with reference")
    }

    public open override func visit(expr: ThisSuperExpr): Value {
        if (let val <- context.get("this")) {
            return val
        }
        throw CjcjRuntimeErrorWithLocation(ErrorCode.INTERNAL_ERROR, "'this' not found in context", expr)
    }

    public open override func visit(_: ThisSuperReference): Value {
        throw UnsupportedException("Unimplemented method for Visitor : This Super reference")
    }

    public open override func visit(call: CallExprWithRef): Value {
        evalCallExpr(call)
    }

    public open override func visit(expr: MemberAccessWithRef): Value {
        evalMemberAccess(expr)
    }

    public open override func visit(_: InterfaceDecl): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Interface Declaration")
    }

    public open override func visit(_: InterfaceDeclWithRef): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Interface Declaration with reference")
    }

    public open override func visit(_: InterfaceReference): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Interface Reference")
    }
}
