package cjcj.executor

import cjcj.visitor.*


public class Executor {
    private func lab2Funcs(program: Program): Int64 {
        try {
            // First perform type check
            let checkContext = Context()
            declareBuiltInFunction(checkContext, "println", builtin_println)
            let checker = TypeChecker(checkContext)
            checker.check(program)
            
            // Then execute
            let (context, mainDecl) = collectTopLevelContext(program)
            let evaluator = Evaluator(Context(context, ContextLevel.Main))
            let val = evaluator.evalBody(mainDecl.block, mainDecl, None)
            println(val.toValueString())
            0
        } catch (e: CjcjRuntimeErrorWithLocation) {
            eprintln(e)
            1
        } catch (e: Exception) {
            eprintln("!!!unhandled exception!!!")
            eprintln(e.toString())
            e.printStackTrace()
            1
        }
    }

    public func execute(program: Program): Int64 {
        lab2Funcs(program)
    }

    public func typeCheck(program: Program): Int64 {
        try {
            let context = Context()
            declareBuiltInFunction(context, "println", builtin_println)
            let checker = TypeChecker(context)
            checker.check(program)
            0
        } catch (e: CjcjRuntimeErrorWithLocation) {
            eprintln(e)
            1
        } catch (e: Exception) {
            // This is not expected to happen. There should be no exceptions falling into this branch at the time of the last commit.
            eprintln("\n\n!!! unhandled exception !!!")
            eprintln(e.toString())
            e.printStackTrace()
            1
        }
    }
}
