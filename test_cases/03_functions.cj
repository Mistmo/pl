func add(a: Int64, b: Int64): Int64 {
    return a + b
}

func fib(n: Int64): Int64 {
    if (n <= 1) {
        return n
    }
    return fib(n - 1) + fib(n - 2)
}

main() {
    println(add(5, 7))
    println(fib(10))
}
