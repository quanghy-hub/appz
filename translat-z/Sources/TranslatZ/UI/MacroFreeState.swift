import Combine
import SwiftUI

private final class MacroFreeStateBox<Value>: ObservableObject {
    var value: Value {
        willSet {
            objectWillChange.send()
        }
    }

    init(_ value: Value) {
        self.value = value
    }
}

@MainActor
@propertyWrapper
struct MacroFreeState<Value>: DynamicProperty {
    @ObservedObject private var box: MacroFreeStateBox<Value>

    init(wrappedValue: Value) {
        box = MacroFreeStateBox(wrappedValue)
    }

    var wrappedValue: Value {
        get {
            box.value
        }
        nonmutating set {
            box.value = newValue
        }
    }

    var projectedValue: Binding<Value> {
        Binding(
            get: { box.value },
            set: { box.value = $0 }
        )
    }
}
