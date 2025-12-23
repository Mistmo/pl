package cjcj.executor

import cjcj.visitor.FuncDecl
import std.collection.HashSet
import std.collection.HashMap
import std.deriving.Derive

// Internally canonicalized
public class FuncDeclWithContext <: ToString & Equatable<FuncDeclWithContext> {
    public let visibleParentVars: HashSet<String>
    public let ty: TFunction

    FuncDeclWithContext(
        public let decl: FuncDecl,
        public let context: Context
    ) {
        visibleParentVars = context.getVisibleLocalVars()
        visibleParentVars.add(decl.identifier.value) // Add current func name for recursion
        ty = TypeManager.funcDeclToType(decl)
    }

    public func toString(): String {
        "<Function ${decl.identifier.value}(${decl.params.iterator().map({it => it.identifier.value}).reduce({a, b => a + ", " + b})}) at ${getPosition(decl).toString()}>"
    }

    public operator func ==(other: FuncDeclWithContext): Bool {
        refEq(this, other)
    }
}

public enum FuncValue <: ToString {
    | Normal(FuncDeclWithContext)
    | BuiltIn(String, (Array<Value>) -> Value)

    public func toString(): String {
        match (this) {
            case Normal(decl) => decl.toString()
            case BuiltIn(name, _) => "<Built-in Function ${name}>"
        }
    }
}

public class ClassInstance <: ToString {
    public let fields = HashMap<String, Value>()
    public let classType: TClass
    
    public init(classType: TClass) {
        this.classType = classType
    }
    
    public func getField(name: String): ?Value {
        fields.get(name)
    }
    
    public func setField(name: String, value: Value): Unit {
        fields.add(name, value)
    }

    public func toString(): String {
        "Instance of ${classType.className}"
    }
}

@Derive[ToString]
public enum Value {
    | VInteger(Int64)
    | VString(String)
    | VBoolean(Bool)
    | VUnit
    | VFunc(FuncValue)
    | VOption(?Value, Type) // Value and the inner type T of Option<T>
    | VObject(ClassInstance)
    | VMetaType(Type) // For passing types like 'Option' or 'MyClass'

    public func toValueString(): String {
        match (this) {
            case VInteger(i) => return i.toString()
            case VString(s) => return "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"") + "\""
            case VBoolean(b) => return b.toString()
            case VUnit => return "()"
            case VFunc(f) => return f.toString()
            case VOption(Some(v), _) => "Some(${v.toValueString()})"
            case VOption(None, _) => "None"
            case VObject(obj) => "Object<${obj.classType.className}>"
            case VMetaType(t) => "Type<${t}>"
        }
    }

    public func toPrintedString(): String {
        match (this) {
            case VInteger(i) => return i.toString()
            case VString(s) => return s
            case VBoolean(b) => return b.toString()
            case VUnit => return "()"
            case VFunc(f) => return f.toString()
            case VOption(Some(v), _) => "Some(${v.toPrintedString()})"
            case VOption(None, _) => "None"
            case VObject(obj) => "Object<${obj.classType.className}>"
            case VMetaType(t) => t.toString()
        }
    }

    static func from(v: Int64): Value {
        VInteger(v)
    }
    static func from(v: String): Value {
        VString(v)
    }
    static func from(v: Bool): Value {
        VBoolean(v)
    }
    static func from(_: Unit): Value {
        VUnit
    }
    static func from(f: FuncDecl, ctx: Context): Value {
        VFunc(FuncValue.Normal(FuncDeclWithContext(f, ctx)))
    }

    public func castBooleanOrThrow(exp: () -> Exception): Bool {
        match (this) {
            case VBoolean(b) => return b
            case _ => throw exp()
        }
    }

    public prop ty: Type {
        get() {
            match (this) {
                case VInteger(_) => TypeManager.TInt64
                case VString(_) => TypeManager.TString
                case VBoolean(_) => TypeManager.TBool
                case VUnit => TypeManager.TUnit
                case VFunc(FuncValue.Normal(declWithCtx)) => declWithCtx.ty
                // Built-in functions cannot be used first-class, so it does not need a proper type.
                case VFunc(FuncValue.BuiltIn(_, _)) => TypeManager.INVALID
                case VOption(_, innerTy) => TypeManager.INSTANCE.getTOption(innerTy)
                case VObject(obj) => obj.classType
                case VMetaType(t) => TypeManager.INSTANCE.getTMetaType(t)
            }
        }
    }
}
