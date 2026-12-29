import Combine
import Foundation

final class AgeConfirmationStore: ObservableObject {
    @Published private(set) var isConfirmed: Bool
    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "adult-confirmed") {
        self.defaults = defaults
        self.key = key
        self.isConfirmed = defaults.bool(forKey: key)
    }

    func confirm() {
        defaults.set(true, forKey: key)
        isConfirmed = true
    }
}
