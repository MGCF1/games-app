import Foundation
import GroupActivities

struct WavelengthGroupActivity: GroupActivity {
    static let activityIdentifier = "com.mgcf1.games.wavelength"

    var metadata: GroupActivityMetadata {
        var metadata = GroupActivityMetadata()
        metadata.title = "Wavelength"
        metadata.subtitle = "Guess the hidden target together"
        metadata.type = .generic
        return metadata
    }
}
