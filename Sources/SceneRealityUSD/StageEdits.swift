import SceneUSDKit
import Synchronization

/// Whether a stage was edited since it was last asked, by whichever thread, for as long as this is kept.
final class StageEdits {

    private final class Flag: Sendable {
        let isEdited = Atomic(false)
    }

    private let flag: Flag
    private let observation: USDStage.ObservationToken

    init(of stage: USDStage) {
        let flag = Flag()
        self.flag = flag
        observation = stage.addObserver(for: USDStage.ObjectsDidChange.self) { _ in flag.isEdited.store(true, ordering: .releasing) }
    }

    func take() -> Bool { flag.isEdited.exchange(false, ordering: .acquiringAndReleasing) }
}
