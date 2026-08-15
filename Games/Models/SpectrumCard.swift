import Foundation

struct SpectrumCard: Identifiable, Codable, Hashable {
    let id: UUID
    let left: String
    let right: String

    init(id: UUID = UUID(), left: String, right: String) {
        self.id = id
        self.left = left
        self.right = right
    }
}

enum SpectrumDeck {
    static let allCards: [SpectrumCard] = [
        SpectrumCard(left: "Hot", right: "Cold"),
        SpectrumCard(left: "Good", right: "Evil"),
        SpectrumCard(left: "Fast", right: "Slow"),
        SpectrumCard(left: "Loud", right: "Quiet"),
        SpectrumCard(left: "Ancient", right: "Modern"),
        SpectrumCard(left: "Beautiful", right: "Ugly"),
        SpectrumCard(left: "Safe", right: "Dangerous"),
        SpectrumCard(left: "Realistic", right: "Fantastical"),
        SpectrumCard(left: "Overrated", right: "Underrated"),
        SpectrumCard(left: "Funny", right: "Serious"),
        SpectrumCard(left: "Simple", right: "Complex"),
        SpectrumCard(left: "Natural", right: "Artificial"),
        SpectrumCard(left: "Cheap", right: "Expensive"),
        SpectrumCard(left: "Common", right: "Rare"),
        SpectrumCard(left: "Famous", right: "Unknown"),
        SpectrumCard(left: "Trustworthy", right: "Suspicious"),
        SpectrumCard(left: "Healthy", right: "Unhealthy"),
        SpectrumCard(left: "Relaxing", right: "Stressful"),
        SpectrumCard(left: "Masculine", right: "Feminine"),
        SpectrumCard(left: "Urban", right: "Rural"),
        SpectrumCard(left: "Literal", right: "Metaphorical"),
        SpectrumCard(left: "Optimistic", right: "Pessimistic"),
        SpectrumCard(left: "Voluntary", right: "Mandatory"),
        SpectrumCard(left: "Formal", right: "Casual"),
        SpectrumCard(left: "Powerful", right: "Weak"),
        SpectrumCard(left: "Tasty", right: "Disgusting"),
        SpectrumCard(left: "Logical", right: "Emotional"),
        SpectrumCard(left: "Big", right: "Small"),
        SpectrumCard(left: "New", right: "Old"),
        SpectrumCard(left: "Legal", right: "Illegal"),
        SpectrumCard(left: "Useful", right: "Useless"),
        SpectrumCard(left: "Public", right: "Private"),
        SpectrumCard(left: "Brave", right: "Cowardly"),
        SpectrumCard(left: "Smart", right: "Dumb"),
        SpectrumCard(left: "Boring", right: "Exciting"),
        SpectrumCard(left: "Clean", right: "Dirty"),
        SpectrumCard(left: "Lucky", right: "Unlucky"),
        SpectrumCard(left: "Moral", right: "Immoral"),
        SpectrumCard(left: "Humble", right: "Arrogant")
    ]

    static func randomCard(excluding used: Set<UUID>) -> SpectrumCard {
        let available = allCards.filter { !used.contains($0.id) }
        return (available.isEmpty ? allCards : available).randomElement()!
    }
}
