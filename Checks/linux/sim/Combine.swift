// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// A small working Combine for the recorded exercise's session simulation (Checks/linux/session-sim.sh): @Published
// values that deliver to their subscribers — the new value, before it is stored, as Combine's do, and the current value
// on subscribing — and cancellables that stop on cancel or when released. Only what the session uses.
@_exported import Foundation

public protocol ObservableObject: AnyObject {}

@propertyWrapper public struct Published<Value> {
    final class Box {
        var value: Value
        var sinks: [(id: Int, send: (Value) -> Void)] = []
        var next = 0
        init(_ value: Value) { self.value = value }
    }
    let box: Box

    public init(wrappedValue: Value) { box = Box(wrappedValue) }

    public var wrappedValue: Value {
        get { box.value }
        nonmutating set {
            for s in box.sinks { s.send(newValue) }
            box.value = newValue
        }
    }

    public var projectedValue: Publisher { Publisher(box: box) }

    public struct Publisher {
        let box: Box
        public func sink(receiveValue: @escaping (Value) -> Void) -> AnyCancellable {
            box.next += 1
            let id = box.next
            box.sinks.append((id, receiveValue))
            receiveValue(box.value)
            return AnyCancellable { [weak box] in box?.sinks.removeAll { $0.id == id } }
        }
    }
}

public final class AnyCancellable: Hashable {
    private var action: (() -> Void)?
    public init(_ action: @escaping () -> Void = {}) { self.action = action }
    deinit { action?() }
    public func cancel() { action?(); action = nil }
    public func store(in set: inout Set<AnyCancellable>) { set.insert(self) }
    public static func == (a: AnyCancellable, b: AnyCancellable) -> Bool { a === b }
    public func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }
}
