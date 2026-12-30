import Foundation

struct TapCounter: Equatable {
    private(set) var count: Int = 0

    mutating func increment() {
        count += 1
    }

    var buttonTitle: String {
        "Tapped \(count) times"
    }
}
