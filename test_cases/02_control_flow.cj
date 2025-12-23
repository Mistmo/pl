main() {
    var i = 0
    while (i < 5) {
        if (i == 2) {
            i = i + 1
            continue
        }
        println(i)
        i = i + 1
    }
    
    if (true) {
        println("True branch")
    } else {
        println("False branch")
    }
}
