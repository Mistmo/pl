package cjcj.executor

import cjcj.visitor.{Program, VarDecl, FuncDecl, MainDecl, ClassDecl}
import std.collection.*
import std.deriving.*

public enum DefKind {
    | Let
    | LetWithInit  // Let with initializer - cannot be reassigned
    | Var
    | Func
    | Param
}

class ContextRecord {
    ContextRecord(
        public let defKind: DefKind,
        public let level: ContextLevel,
        public let ty: Type,
        public var value: ?Value
    ) {}

    public prop mutable: Bool {
        get() {
            match (defKind) {
                case DefKind.Var => true
                case _ => false
            }
        }
    }
    
    public prop canAssign: Bool {
        get() {
            match (defKind) {
                case DefKind.Var => true
                case DefKind.Let => true  // Let without initializer can be assigned once
                case _ => false
            }
        }
    }
}

@Derive[Equatable]
public enum ContextLevel {
    | Global
    | Main
    | Func(FuncDeclWithContext)
}

public class Context {
    private let variables = HashMap<String, ContextRecord>()
    private let visibleParentVars: HashSet<String>
    private let parent: ?Context
    public let level: ContextLevel

    init() {
        parent = None
        level = Global
        visibleParentVars = HashSet()
    }

    init(parent: Context, level: ContextLevel) {
        this.parent = Some(parent)
        this.level = level
        this.visibleParentVars = HashSet()
        this.visibleParentVars.add(all: parent.variables.keys())
    }

    init(declWithCtxt: FuncDeclWithContext) {
        this.parent = Some(declWithCtxt.context)
        this.level = Func(declWithCtxt)
        this.visibleParentVars = declWithCtxt.visibleParentVars
    }

    public func declare(id!: String, ty!: ?Type, value!: ?Value, kind!: DefKind): Unit {
        if (variables.contains(id)) {
            throw CjcjRuntimeError(ErrorCode.DUPLICATED_DEF, "Variable `${id}` is already declared.")
        }
        let ty_ = match ((ty, value)) {
            case (Some(t), Some(v)) =>
                if (t != v.ty) {
                    throw CjcjRuntimeError(if (let DefKind.Param <- kind) {
                        ErrorCode.CALL_ARG_TYPE_MISMATCH
                    } else {
                        ErrorCode.DEF_TYPE_MISMATCH
                    }, "Cannot assign value of type `${v.ty}` to variable `${id}` of type `${t}`.")
                } else {
                    t
                }
            case (Some(t), None) => t
            case (None, Some(v)) => v.ty
            case (None, None) => throw Exception("Unreachable: Parser should ensure type or initializer is provided.")
        }
        variables.add(id, ContextRecord(kind, level, ty_, value))
    }

    private func getRecordFromParent(id: String): ?ContextRecord {
        if (let Some(p) <- parent) {
            if (visibleParentVars.contains(id)) {
                Some(p.variables.get(id).getOrThrow()) // assert variable exists
            } else if (p.level == ContextLevel.Global) {
                p.getRecord(id)
            } else {
                p.getRecordFromParent(id)
            }
        } else {
            None
        }
    }

    private func getRecord(id: String): ?ContextRecord {
        if (let Some(record) <- variables.get(id)) {
            Some(record)
        } else if (let Some(record) <- getRecordFromParent(id)) {
            if (record.level != ContextLevel.Global && record.level != level && record.mutable) {
                throw CjcjRuntimeError(
                    ErrorCode.FUNC_USE_MUTABLE_NONLOCAL,
                    "Cannot access mutable nonlocal variable `${id}` in nested function."
                )
            }
            Some(record)
        } else {
            None
        }
    }

    public func getType(id: String): Type {
        getRecord(id).getOrThrow {
            CjcjRuntimeError(ErrorCode.UNDEFINED_VAR, "Variable `${id}` is not declared.")
        }.ty
    }

    public func tryGetType(id: String): ?Type {
        if (let Some(record) <- getRecord(id)) {
            Some(record.ty)
        } else {
            None
        }
    }

    public func tryGetDefKind(id: String): ?DefKind {
        if (let Some(record) <- getRecord(id)) {
            Some(record.defKind)
        } else {
            None
        }
    }

    public func get(id: String): Value {
        getRecord(id).getOrThrow {
            CjcjRuntimeError(ErrorCode.UNDEFINED_VAR, "Variable `${id}` is not declared.")
        }.value.getOrThrow {
            CjcjRuntimeError(ErrorCode.UNINITIALIZED_VAR, "Variable `${id}` is uninitialized.")
        }
    }

    public func isMutable(id: String): Bool {
        let record = getRecord(id).getOrThrow {
            CjcjRuntimeError(ErrorCode.UNDEFINED_VAR, "Variable `${id}` is not declared.")
        }
        record.mutable
    }

    public func set(id: String, value: Value): Unit {
        let record = getRecord(id).getOrThrow {
            CjcjRuntimeError(ErrorCode.UNDEFINED_VAR, "Variable `${id}` is not declared.")
        }
        if (!record.mutable && record.value.isSome()) {
            throw CjcjRuntimeError(ErrorCode.ASSIGN_IMMUT_VAR, "Variable `${id}` is immutable and cannot be reassigned.")
        }
        if (record.ty != value.ty) {
            throw CjcjRuntimeError(ErrorCode.ASSIGN_TYPE_MISMATCH,
                "Cannot assign value of type `${value.ty}` to variable `${id}` of type `${record.ty}`.")
        }
        record.value = value
    }

    func getVisibleLocalVars(): HashSet<String> {
        let vars = HashSet<String>()
        vars.add(all: variables.keys())
        return vars
    }
}

public func declareBuiltInFunction(
    context: Context,
    name: String,
    fn: (Array<Value>) -> Value
): Unit {
    context.declare(
        id: name,
        ty: None,
        value: Value.VFunc(FuncValue.BuiltIn(name, fn)),
        kind: DefKind.Func
    )
}

func collectTopLevelContext(program: Program): (Context, MainDecl) {
    let context = Context()

    declareBuiltInFunction(context, "println", builtin_println)

    let mainDecl: Box<?MainDecl> = Box(None)
    let varDecls: ArrayList<VarDecl> = ArrayList()
    let globalEval = Evaluator(context)
    for (decl in program.decls) {
        if (let Some(varDecl) <- (decl as VarDecl)) {
            varDecls.add(varDecl)
        } else if (let Some(funcDecl) <- (decl as FuncDecl)) {
            globalEval.visit(funcDecl)
        } else if (let Some(classDecl) <- (decl as ClassDecl)) {
            globalEval.visit(classDecl)
        } else if (let Some(mainDecl_) <- (decl as MainDecl)) {
            mainDecl.value = mainDecl_
        }
    }
    for (decl in varDecls) {
        if (decl.initializer.isNone()) {
            throw CjcjRuntimeErrorWithLocation(
                ErrorCode.GLOBAL_NO_INITIALIZER,
                "Global variable `${decl.identifier.value}` must have an initializer.",
                decl
            )
        }
        globalEval.visit(decl)
    }
    return (context, mainDecl.value.getOrThrow {
            UnsupportedException("No main declaration found in program.")
        })
}
