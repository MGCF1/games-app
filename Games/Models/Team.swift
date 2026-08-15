import Foundation

struct Team: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var score: Int = 0

    init(id: UUID = UUID(), name: String, score: Int = 0) {
        self.id = id
        self.name = name
        self.score = score
    }
}
