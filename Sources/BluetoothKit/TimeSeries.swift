import Foundation

/// Messreihe mit begrenzter Länge für die Diagramme. nil bedeutet: kein Messwert,
/// die Linie wird dort unterbrochen.
public struct TimeSeries: Sendable {
    public struct Point: Equatable, Sendable {
        public let time: Date
        public let value: Double?
        public init(time: Date, value: Double?) { self.time = time; self.value = value }
    }

    public let capacity: Int
    public private(set) var points: [Point] = []

    public init(capacity: Int = 600) { self.capacity = max(1, capacity) }

    public mutating func append(_ value: Double?, at time: Date = Date()) {
        points.append(Point(time: time, value: value))
        if points.count > capacity { points.removeFirst(points.count - capacity) }
    }

    public mutating func removeAll() { points.removeAll() }

    public func points(since start: Date) -> [Point] { points.filter { $0.time >= start } }

    private var values: [Double] { points.compactMap(\.value) }
    public var last: Double? { points.last?.value }
    public var minimum: Double? { values.min() }
    public var maximum: Double? { values.max() }
    public var average: Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }
}
