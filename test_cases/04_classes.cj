class Point {
    var x: Int64 = 0
    var y: Int64 = 0
    
    init(x: Int64, y: Int64) {
        this.x = x
        this.y = y
    }
    
    func printPos() {
        println(x)
        println(y)
    }
    
    func move(dx: Int64, dy: Int64) {
        this.x = this.x + dx
        this.y = this.y + dy
    }
}

main() {
    let p = Point(10, 20)
    p.printPos()
    p.move(5, 5)
    p.printPos()
}
