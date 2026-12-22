import Foundation

/// The workspace names for every set with a given number of displays, as the user's window manager setup
/// states them: `deskhand://workspaces?count=3&1=L1,L2,L3&2=C1,C2,C3&3=R1,R2,R3` (the keys are the
/// displays from the left, 1-based). The names go with the position, not with the monitor: whichever display
/// stands on the left has the L workspaces. AeroSpace itself only lists workspaces that exist at the moment, and
/// right after the displays change those still carry the previous set's names, so the names cannot be
/// learned reliably by watching; the helper script that defines them says them instead.
public struct WorkspaceScheme: Codable, Equatable, Sendable {
    public var displayCount: Int
    /// `names[i]` for the i-th display from the left.
    public var names: [[String]]

    public init(displayCount: Int, names: [[String]]) {
        self.displayCount = displayCount
        self.names = names
    }

    public init?(url: URL) {
        guard url.host == "workspaces",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let count = items.first(where: { $0.name == "count" })?.value.flatMap(Int.init),
              (1...16).contains(count) else { return nil }
        var names = Array(repeating: [String](), count: count)
        for item in items {
            guard let index = Int(item.name), (1...count).contains(index), let value = item.value else { continue }
            names[index - 1] = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        guard names.contains(where: { !$0.isEmpty }) else { return nil }
        self.init(displayCount: count, names: names)
    }
}
