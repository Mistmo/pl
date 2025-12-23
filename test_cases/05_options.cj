main() {
    let x: Option<Int64> = Option<Int64>.Some(42)
    let y: Option<Int64> = Option<Int64>.None
    
    if (x.isSome()) {
        println(x.getOrThrow())
    }
    
    if (y.isNone()) {
        println("y is None")
    }
    
    // y.getOrThrow() // Should crash
}
