package cjcj.executor

func builtin_println(args: Array<Value>): Value {
    if (args.size != 1) {
        throw CjcjRuntimeError(ErrorCode.CALL_ARG_COUNT_MISMATCH, "println expects exactly 1 argument.")
    }
    println(args[0].toPrintedString())
    Value.from(())
}
