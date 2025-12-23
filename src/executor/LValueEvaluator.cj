package cjcj.executor

import cjcj.visitor.*

class LValue {
    LValue(public let record!: String) {}
}

class LValueEvaluator <: Visitor<LValue> {
    public override func visit(ref: RefExpr): LValue {
        LValue(record: ref.identifier.value)
    }
}
