package cjcj.executor

import cjcj.visitor.*
import cjcj.scanner.TokenKind
import std.collection.{ArrayList, HashMap}


// `Type`s are canonicalized by `TypeManager`
public abstract class Type <: ToString & Equatable<Type> & Hashable {
    // Type name cache
    protected var name: ?String = None

    // `id` is only for hash code computation and should be unique for each Type instance
    Type(private let id: Int64) {
    }

    init(id: Int64, name: String) {
        this.id = id
        this.name = name
    }

    public operator func ==(other: Type): Bool {
        refEq(this, other)
    }

    public func hashCode(): Int64 {
        id
    }

    protected func getName(): String

    public func toString(): String {
        if (let Some(n) <- name) {
            n
        } else {
            let n = getName()
            name = Some(n)
            n
        }
    }
}

public enum BasicTypeKind {
    | TInvalid
    | TInt64
    | TString
    | TBool
    | TUnit
    | TNothing

    public func getId(): Int64 {
        match (this) {
            case TInvalid => 0
            case TInt64 => 1
            case TString => 2
            case TBool => 3
            case TUnit => 4
            case TNothing => 5
        }
    }

    public func toString(): String {
        match (this) {
            case TInvalid => "Invalid"
            case TInt64 => "Int64"
            case TString => "String"
            case TBool => "Bool"
            case TUnit => "Unit"
            case TNothing => "Nothing"
        }
    }
}

public class TBasic <: Type {
    TBasic(public let kind: BasicTypeKind) {
        super(kind.getId(), kind.toString())
    }

    protected func getName(): String {
        throw Exception("Unreachable")
    }
}

public struct FunctionTypeDesc <: Equatable<FunctionTypeDesc> & Hashable {
    FunctionTypeDesc(let paramTypes: ArrayList<Type>, let returnType: Type) {}

    public operator func ==(other: FunctionTypeDesc): Bool {
        paramTypes == other.paramTypes && returnType == other.returnType
    }

    @OverflowWrapping
    public func hashCode(): Int64 {
        var hash: Int64 = paramTypes.size
        for (ty in paramTypes) {
            hash = hash * 31 + ty.hashCode()
        }
        hash = hash * 31 + returnType.hashCode()
        hash
    }

    public func toString(): String {
        "(${paramTypes.iterator().map {t => t.toString()}.reduce {a, b => a + ", " + b}.getOrDefault {=> ""}}) -> ${returnType.toString()}"
    }
}

public class TFunction <: Type {
    TFunction(id: Int64, let desc: FunctionTypeDesc) {
        super(id)
    }

    public prop paramTypes: ArrayList<Type> {
        get() {
            desc.paramTypes
        }
    }

    public prop returnType: Type {
        get() {
            desc.returnType
        }
    }

    protected func getName(): String {
        desc.toString()
    }
}

public class TOption <: Type {
    TOption(id: Int64, public let inner: Type) {
        super(id)
    }

    protected func getName(): String {
        "Option<${inner.toString()}>"
    }
}

public class TClass <: Type {
    // (Type, isMutable, hasInitializer)
    public let members = HashMap<String, (Type, Bool, Bool)>()
    public var decl: ?ClassDecl = None

    TClass(id: Int64, public let className: String) {
        super(id)
    }

    public func addMember(name: String, ty: Type, isMutable: Bool, hasInit: Bool): Unit {
        members.add(name, (ty, isMutable, hasInit))
    }
    
    // Backward compatibility overload
    public func addMember(name: String, ty: Type, isMutable: Bool): Unit {
        members.add(name, (ty, isMutable, true))
    }

    public func getMember(name: String): ?Type {
        if (let Some((ty, _, _)) <- members.get(name)) {
            Some(ty)
        } else {
            None
        }
    }
    
    public func getMemberInfo(name: String): ?(Type, Bool) {
        if (let Some((ty, isMutable, _)) <- members.get(name)) {
            Some((ty, isMutable))
        } else {
            None
        }
    }
    
    public func getMemberFullInfo(name: String): ?(Type, Bool, Bool) {
        members.get(name)
    }

    protected func getName(): String {
        className
    }
}

public class TMetaType <: Type {
    TMetaType(id: Int64, public let representedType: Type) {
        super(id)
    }

    protected func getName(): String {
        "Type<${representedType.toString()}>"
    }
}

public class TypeManager {
    public static let INSTANCE = TypeManager()

    public static let INVALID: Type = TBasic(BasicTypeKind.TInvalid)
    public static let TInt64: Type = TBasic(BasicTypeKind.TInt64)
    public static let TString: Type = TBasic(BasicTypeKind.TString)
    public static let TBool: Type = TBasic(BasicTypeKind.TBool)
    public static let TUnit: Type = TBasic(BasicTypeKind.TUnit)
    public static let TNothing: Type = TBasic(BasicTypeKind.TNothing)

    private var nextId: Int64 = 20 // Reserve small ids for basic types

    private let funcTypeCache = HashMap<FunctionTypeDesc, TFunction>()
    private let optionTypeCache = HashMap<Type, TOption>()
    private let classTypeCache = HashMap<String, TClass>()
    private let metaTypeCache = HashMap<Type, TMetaType>()

    public static func isSubtype(sub: Type, sup: Type): Bool {
        if (sub == sup) { return true }
        if (sub == TNothing) { return true }
        
        match (sup) {
            case o: TOption =>
                // T <: Option<T>
                if (sub == o.inner) { return true }
                // Option<Nothing> <: Option<T> ?
                // If sub is Option, check inner?
                match (sub) {
                    case subOpt: TOption =>
                        // Covariance: Option<S> <: Option<T> if S <: T
                        isSubtype(subOpt.inner, o.inner)
                    case _ => false
                }
            case _ => false
        }
    }

    public func getTFunction(paramTypes: ArrayList<Type>, returnType: Type): TFunction {
        let desc = FunctionTypeDesc(paramTypes, returnType)
        if (let Some(ty) <- funcTypeCache.get(desc)) {
            ty
        } else {
            let funcType = TFunction(nextId, desc)
            nextId += 1
            funcTypeCache.add(desc, funcType)
            funcType
        }
    }

    public func getTMetaType(representedType: Type): TMetaType {
        if (let Some(ty) <- metaTypeCache.get(representedType)) {
            ty
        } else {
            let metaType = TMetaType(nextId, representedType)
            nextId += 1
            metaTypeCache.add(representedType, metaType)
            metaType
        }
    }

    public func getTOption(inner: Type): TOption {
        if (let Some(ty) <- optionTypeCache.get(inner)) {
            ty
        } else {
            let optType = TOption(nextId, inner)
            nextId += 1
            optionTypeCache.add(inner, optType)
            optType
        }
    }

    public func getTClass(name: String): TClass {
        if (let Some(ty) <- classTypeCache.get(name)) {
            ty
        } else {
            let classType = TClass(nextId, name)
            nextId += 1
            classTypeCache.add(name, classType)
            classType
        }
    }

    public static func typeNodeToType(node: TypeNode): Type {
        node.traverse(TypeVisitor.INSTANCE)
    }

    public static func funcDeclToType(node: FuncDecl): TFunction {
        let paramTypes = ArrayList<Type>()
        for (param in node.params) {
            paramTypes.add(typeNodeToType(param.paramType))
        }
        if (let Some(returnType) <- node.declType && node.keyword.kind != TokenKind.INIT) {
            TypeManager.INSTANCE.getTFunction(paramTypes, typeNodeToType(returnType))
        } else if (node.keyword.kind == TokenKind.INIT) {
            // todo check this
                TypeManager.INSTANCE.getTFunction(paramTypes, TypeManager.TUnit)
            } else {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_RETURN_TYPE,
                "Function `${node.identifier.value}` is missing return type.", node)
        }
    }
}

private class TypeVisitor <: Visitor<Type> {
    static let INSTANCE = TypeVisitor()

    public override func visit(node: PrimitiveType): Type {
        match (node.typeName.value) {
            case "Int64" => TypeManager.TInt64
            case "Bool" => TypeManager.TBool
            case "Unit" => TypeManager.TUnit
            case _ => throw Exception("Unknown primitive type: ${node.typeName.value}")
        }
    }

    public override func visit(node: RefType): Type {
        if (node.typeName.value == "String") {
            TypeManager.TString
        } else if (node.typeName.value == "Option") {
            if (node.typeArguments.size != 1) {
                throw Exception("Option type must have exactly one type argument")
            }
            let inner = node.typeArguments[0].traverse(this)
            TypeManager.INSTANCE.getTOption(inner)
        } else {
            // Assume it is a class type 
            TypeManager.INSTANCE.getTClass(node.typeName.value)
        }
    }

    public override func visit(node: FuncType): Type {
        let paramTypes = ArrayList<Type>()
        for (paramType in node.paramTypes) {
            paramTypes.add(paramType.traverse(this))
        }
        let returnType = node.returnType.traverse(this)
        TypeManager.INSTANCE.getTFunction(paramTypes, returnType)
    }
}
