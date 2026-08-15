import Foundation
import GroupActivities
import Combine

/// Bridges a `GameViewModel` to a live `GroupSession<WavelengthGroupActivity>`,
/// broadcasting locally originated game actions and folding incoming messages
/// from other participants back into the shared view model.
@MainActor
final class SharePlayCoordinator: ObservableObject {
    @Published var isSessionActive = false
    @Published var participantCount = 0
    @Published private(set) var localParticipantID: String?

    private weak var gameViewModel: GameViewModel?
    private var groupSession: GroupSession<WavelengthGroupActivity>?
    private var messenger: GroupSessionMessenger?
    private var tasks: [Task<Void, Never>] = []
    private var subscriptions = Set<AnyCancellable>()

    func attach(to viewModel: GameViewModel) {
        gameViewModel = viewModel
        viewModel.mode = .sharePlay
        viewModel.broadcast = { [weak self] message in
            self?.send(message)
        }
    }

    /// Begins watching for sessions of our activity, whether created locally via
    /// `startSharing()` or joined from another participant's share sheet / FaceTime tile.
    func observeSessions() {
        let task = Task { [weak self] in
            for await session in WavelengthGroupActivity.sessions() {
                self?.configure(session: session)
            }
        }
        tasks.append(task)
    }

    func startSharing() {
        Task {
            do {
                _ = try await WavelengthGroupActivity().activate()
            } catch {
                print("Wavelength: failed to activate SharePlay activity: \(error)")
            }
        }
    }

    private func configure(session: GroupSession<WavelengthGroupActivity>) {
        groupSession = session
        let messenger = GroupSessionMessenger(session: session)
        self.messenger = messenger
        localParticipantID = session.localParticipant.id.uuidString

        session.$activeParticipants
            .receive(on: DispatchQueue.main)
            .sink { [weak self] participants in
                self?.participantCount = participants.count
            }
            .store(in: &subscriptions)

        session.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                if case .invalidated = state {
                    self?.tearDown()
                }
            }
            .store(in: &subscriptions)

        let messageTask = Task { [weak self] in
            guard let self else { return }
            for await (message, _) in messenger.messages(of: GameMessage.self) {
                await MainActor.run {
                    self.gameViewModel?.apply(remote: message)
                }
            }
        }
        tasks.append(messageTask)

        isSessionActive = true
        session.join()
    }

    private func send(_ message: GameMessage) {
        guard let messenger else { return }
        Task {
            do {
                try await messenger.send(message)
            } catch {
                print("Wavelength: failed to send message: \(error)")
            }
        }
    }

    private func tearDown() {
        isSessionActive = false
        participantCount = 0
        groupSession = nil
        messenger = nil
        subscriptions.removeAll()
        for task in tasks { task.cancel() }
        tasks.removeAll()
    }
}
