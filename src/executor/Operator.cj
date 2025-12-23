package cjcj.executor

public func opAdd(x: Value, y: Value): Value {
    match ((x, y)) {
        case (VInteger(a), VInteger(b)) => Value.from(a + b)
        case (VString(a), VString(b)) => Value.from(a + b)
        case _ => throw CjcjRuntimeError(ErrorCode.ADD_TYPE_MISMATCH, "Can't add: left = ${x}, right = ${y}")
    }
}

public func opSub(x: Value, y: Value): Value {
    match ((x, y)) {
        case (VInteger(a), VInteger(b)) => Value.from(a - b)
        case _ => throw CjcjRuntimeError(ErrorCode.SUB_TYPE_MISMATCH, "Can't sub: left = ${x}, right = ${y}")
    }
}

public func opMul(x: Value, y: Value): Value {
    func repeat(times: Int64, s: String): String {
        var result = ""
        for (i in 1..=times) {
            result += s
        }
        result
    }

    match ((x, y)) {
        case (VInteger(a), VInteger(b)) => Value.from(a * b)
        case (VString(a), VInteger(b)) => Value.from(repeat(b, a))
        case (VInteger(a), VString(b)) => Value.from(repeat(a, b))
        case _ => throw CjcjRuntimeError(ErrorCode.MUL_TYPE_MISMATCH, "Can't multiply: left = ${x}, right = ${y}")
    }
}

public func opDiv(x: Value, y: Value): Value {
    match ((x, y)) {
        case (VInteger(a), VInteger(b)) =>
            if (b == 0) {
                throw CjcjRuntimeError(ErrorCode.DIV_BY_ZERO, "Division by zero: left = ${x}, right = ${y}")
            } else {
                Value.from(a / b)
            }
        case _ => throw CjcjRuntimeError(ErrorCode.DIV_TYPE_MISMATCH,
            "Can't divide these two values: left = ${x}, right = ${y}")
    }
}

public func opMod(x: Value, y: Value): Value {
    match ((x, y)) {
        case (VInteger(a), VInteger(b)) =>
            if (b == 0) {
                throw CjcjRuntimeError(ErrorCode.MOD_BY_ZERO, "Modulus by zero: left = ${x}, right = ${y}")
            } else {
                Value.from(a % b)
            }
        case _ => throw CjcjRuntimeError(ErrorCode.MOD_TYPE_MISMATCH,
            "Can't mod these two values: left = ${x}, right = ${y}")
    }
}

public func opEqual(x: Value, y: Value): Value {
    match ((x, y)) {
        case (VInteger(a), VInteger(b)) => Value.from(a == b)
        case (VString(a), VString(b)) => Value.from(a == b)
        case (VBoolean(a), VBoolean(b)) => Value.from(a == b)
        case (VUnit, VUnit) => Value.from(true)
        case _ => throw CjcjRuntimeError(ErrorCode.EQ_TYPE_MISMATCH,
            "Can't compare these two values for equality: left = ${x}, right = ${y}")
    }
}

public func opNotEq(x: Value, y: Value): Value {
    match ((x, y)) {
        case (VInteger(a), VInteger(b)) => Value.from(a != b)
        case (VString(a), VString(b)) => Value.from(a != b)
        case (VBoolean(a), VBoolean(b)) => Value.from(a != b)
        case (VUnit, VUnit) => Value.from(false)
        case _ => throw CjcjRuntimeError(ErrorCode.NEQ_TYPE_MISMATCH,
            "Can't compare these two values for inequality: left = ${x}, right = ${y}")
    }
}

public func opLt(x: Value, y: Value): Value {
    match ((x, y)) {
        case (VInteger(a), VInteger(b)) => Value.from(a < b)
        case (VString(a), VString(b)) => Value.from(a < b)
        case _ => throw CjcjRuntimeError(ErrorCode.CMP_TYPE_MISMATCH,
            "Can't `<` these two values left = ${x}, right = ${y}")
    }
}

public func opLe(x: Value, y: Value): Value {
    match ((x, y)) {
        case (VInteger(a), VInteger(b)) => Value.from(a <= b)
        case (VString(a), VString(b)) => Value.from(a <= b)
        case _ => throw CjcjRuntimeError(ErrorCode.CMP_TYPE_MISMATCH,
            "Can't `<=` these two values left = ${x}, right = ${y}")
    }
}

public func opGt(x: Value, y: Value): Value {
    match ((x, y)) {
        case (VInteger(a), VInteger(b)) => Value.from(a > b)
        case (VString(a), VString(b)) => Value.from(a > b)
        case _ => throw CjcjRuntimeError(ErrorCode.CMP_TYPE_MISMATCH,
            "Can't `>` these two values left = ${x}, right = ${y}")
    }
}

public func opGe(x: Value, y: Value): Value {
    match ((x, y)) {
        case (VInteger(a), VInteger(b)) => Value.from(a >= b)
        case (VString(a), VString(b)) => Value.from(a >= b)
        case _ => throw CjcjRuntimeError(ErrorCode.CMP_TYPE_MISMATCH,
            "Can't `>=` these two values left = ${x}, right = ${y}")
    }
}

public func opExp(x: Value, y: Value): Value {
    match ((x, y)) {
        case (VInteger(a), VInteger(b)) =>
            if (b < 0) {
                throw CjcjRuntimeError(ErrorCode.EXP_NEGATIVE_POWER, "Negative exponent: base = ${x}, exponent = ${y}")
            } else {
                Value.from(a ** UInt64(b))
            }
        case _ => throw CjcjRuntimeError(ErrorCode.EXP_TYPE_MISMATCH,
            "Can't exponentiate these two values: left = ${x}, right = ${y}")
    }
}

public func opNot(x: Value): Value {
    match (x) {
        case VBoolean(a) => Value.from(!a)
        case _ => throw CjcjRuntimeError(ErrorCode.NOT_TYPE_MISMATCH, "Can't apply NOT operator to value: ${x}")
    }
}

public func opNeg(x: Value): Value {
    match (x) {
        case VInteger(a) => try {
            Value.from(-a)
        } catch (e: OverflowException) {
            throw CjcjRuntimeError(ErrorCode.NEG_OVERFLOW, "overflow neg: value = ${x}")
        }
        case _ => throw CjcjRuntimeError(ErrorCode.NEG_TYPE_MISMATCH, "Can't apply NEGATIVE operator to value: ${x}")
    }
}
