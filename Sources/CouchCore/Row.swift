/// Keeps windows in a steady left-to-right order.
///
/// macOS gives each Ghostty tab its own window ID, so a window's ID changes when its tab does.
/// A new ID from the same process at the same place is treated as the same window.
public struct WindowOrder {
    public struct Window: Equatable {
        public var id: UInt32, pid: Int32, frame: [Int]
        public init(id: UInt32, pid: Int32, frame: [Int]) { self.id = id; self.pid = pid; self.frame = frame }
    }
    private struct Slot { var ids: Set<UInt32>; var last: Window }
    private var slots: [Slot] = []
    public init() {}

    /// Indexes into `windows`, in steady order.
    public mutating func sort(_ windows: [Window]) -> [Int] {
        var slotOf: [Int: Int] = [:]
        for (i, w) in windows.enumerated() {
            if let s = slots.firstIndex(where: { $0.ids.contains(w.id) }), !slotOf.values.contains(s) { slotOf[i] = s }
        }
        for (i, w) in windows.enumerated().sorted(by: { $0.element.id < $1.element.id }) where slotOf[i] == nil {
            let free = slots.indices.filter { s in !slotOf.values.contains(s) && slots[s].last.pid == w.pid }
            if let s = free.first(where: { slots[$0].last.frame == w.frame }) ?? (free.count == 1 ? free[0] : nil) { slotOf[i] = s }
            else { slots.append(Slot(ids: [], last: w)); slotOf[i] = slots.count - 1 }
        }
        for (i, s) in slotOf { slots[s].ids.insert(windows[i].id); slots[s].last = windows[i] }
        let result = windows.indices.sorted { slotOf[$0]! < slotOf[$1]! }
        let live = Set(slotOf.values)
        slots = slots.enumerated().filter { live.contains($0.offset) }.map(\.element)
        return result
    }
}

public enum Row {
    /// The neighbour of `current`, or nil when stepping off the end.
    public static func next(_ current: Int, _ step: Int, count: Int) -> Int? {
        let n = current + step
        return (0..<count).contains(n) ? n : nil
    }
}
