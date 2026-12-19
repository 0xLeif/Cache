/// Internal marker for values stored as an `Optional` inside an `Any`-typed cache.
///
/// `Dictionary.get(_:as:)` uses an existential cast to detect stored optionals
/// without `Mirror` reflection, which cost ~2.5µs per read and dominated every
/// cache hit. Only `Optional` conforms, so the cast fails for every other
/// dynamic type and readers stay on the direct-cast fast path.
protocol _OptionalUnwrapMarker {
    var isEmptyOptional: Bool { get }
    var unwrappedAny: Any? { get }
}

extension Optional: _OptionalUnwrapMarker {
    var isEmptyOptional: Bool {
        switch self {
        case .some: return false
        case .none: return true
        }
    }

    var unwrappedAny: Any? {
        switch self {
        case .some(let value): return value
        case .none: return nil
        }
    }
}

extension Dictionary: Cacheable {
    /// Initializes the Dictionary instance with an optional dictionary of key-value pairs.
    ///
    /// - Parameter initialValues: the dictionary of key-value pairs (if any) to initialize the cache.
    public init(initialValues: [Key: Value]) {
        self = initialValues
    }

    /**
    Attempts to retrieve the value for the given key, casting it to the specified type.

    - Parameters:
       - key: The key to retrieve the value for.
       - as: The type to cast the retrieved value to.
    - Returns: The casted value for the given key, or `nil` if the key doesn't exist or the cast fails.
    */
    public func get<Item>(_ key: Key, as: Item.Type = Item.self) -> Item? {
        guard let rawValue = self[key] else {
            return nil
        }

        // Fast path: when the stored value is not an `Optional` at runtime the
        // conditional cast below is already the final answer. The existential
        // cast costs ~100ns and fails for every non-`Optional` dynamic type;
        // the `Mirror` reflection it replaces cost ~2.5µs per read.
        //
        // When the stored value *is* an `Optional`, the historical semantics
        // apply: `.none` reads as missing and `.some` is unwrapped one level
        // before the cast to `Item`.
        if let optionalValue = rawValue as? any _OptionalUnwrapMarker {
            if optionalValue.isEmptyOptional {
                return nil
            }

            return optionalValue.unwrappedAny as? Item
        }

        // Unwrap the optional value first. Casting `Optional<Any>` (or `Optional<Value>`)
        // directly to a collection type (e.g. `[T]`) can abort on Linux/WASI with
        // `swift_dynamicCastFailure` / `_arrayForceCast`. Unwrapping first takes the
        // concrete `Value` → `Item` path instead.
        guard let value = rawValue as? Item else {
            return nil
        }

        return value
    }

    /**
     Attempts to retrieve the value for the given key without casting it to a specific type.

     - Parameters:
        - key: The key to retrieve the value for.
     - Returns: The value for the given key, or `nil` if the key doesn't exist.
     */
    public func get(_ key: Key) -> Value? {
        get(key, as: Value.self)
    }

    /**
     Retrieves the value for the given key, casting it to the specified type, or throws an error if the key is missing or the cast fails.

     - Parameters:
        - key: The key to retrieve the value for.
        - as: The type to cast the retrieved value to.
     - Returns: The casted value for the given key.
     - Throws: A `MissingRequiredKeysError` if the key is missing, or an `InvalidTypeError` if the value couldn't be casted to the specified type.
     */
    public func resolve<Item>(_ key: Key, as: Item.Type = Item.self) throws -> Item {
        guard contains(key) else {
            throw MissingRequiredKeysError(keys: [key])
        }

        guard let value: Item = get(key) else {
            throw InvalidTypeError(
                expectedType: Item.self,
                actualType: type(of: get(key))
            )
        }

        return value
    }

    /**
     Retrieves the value for the given key, or throws an error if the key is missing.

     - Parameters:
        - key: The key to retrieve the value for.
     - Returns: The value for the given key.
     - Throws: A `MissingRequiredKeysError` if the key is missing.
     */
    public func resolve(_ key: Key) throws -> Value {
        try resolve(key, as: Value.self)
    }

    /**
     Sets the value for the given key in the dictionary.

     - Parameters:
        - value: The value to set.
        - forKey: The key to associate with the value.
     */
    public mutating func set(value: Value, forKey key: Key) {
        self[key] = value
    }

    /**
    Removes the value for the given key from the dictionary.

    - Parameters:
       - key: The key to remove the value for.
    */
    public mutating func remove(_ key: Key) {
        self[key] = nil
    }

    /**
     Checks if the dictionary contains a value for the given key.

     - Parameters:
        - key: The key to check for.
     - Returns: `true` if the dictionary contains the key, otherwise `false`.
     */
    public func contains(_ key: Key) -> Bool {
        self[key] != nil
    }

    /**
     Checks if the dictionary contains all of the required keys.

     - Parameters:
        - keys: The set of keys to check the dictionary for.
     - Returns: The dictionary instance.
     - Throws: A `MissingRequiredKeysError` if one or more of the required keys are missing.
     */
    @discardableResult
    public func require(keys: Set<Key>) throws -> Self {
        let missingKeys = keys
            .filter { contains($0) == false }

        guard missingKeys.isEmpty else {
            throw MissingRequiredKeysError(keys: missingKeys)
        }

        return self
    }

    /**
     Checks if the dictionary contains the required key.

     - Parameters:
        - key: The key to check the dictionary for.
     - Returns: The dictionary instance.
     - Throws: A `MissingRequiredKeysError` if the required key is missing.
     */
    @discardableResult
    public func require(_ key: Key) throws -> Self {
        try require(keys: [key])
    }

    /**
     Filters the dictionary by returning values of a specific type.

     - Parameters:
        - ofType: The type to filter the dictionary by.
     - Returns: A new dictionary containing only values of the specified type.
     */
    public func values<Item>(
        ofType: Item.Type = Item.self
    ) -> [Key: Item] {
        compactMapValues { $0 as? Item }
    }

    /**
     Returns a new dictionary containing the keys and values resulting from applying the given transformation to each element in the original dictionary.

     - Parameters:
       - transform: A closure that takes a key-value pair from the dictionary as its argument and returns a tuple containing a new key and a new value. The returned tuple must have two elements of the same type as the expected output for this method.

     - Returns: A new dictionary containing the transformed keys and values.
     */
    public func mapDictionary<NewKey: Hashable, NewValue>(
        _ transform: @escaping (Key, Value) throws -> (NewKey, NewValue)
    ) rethrows -> [NewKey: NewValue] {
        try compactMapDictionary(transform)
    }

    /**
     Returns a new dictionary containing only the key-value pairs that have non-nil values resulting from applying the given transformation to each element in the original dictionary.

     - Parameters:
       - transform: A closure that takes a key-value pair from the dictionary as its argument and returns an optional tuple containing a new key and a new value. Each non-nil key-value pair will be included in the returned dictionary.

     - Returns: A new dictionary containing the non-nil transformed keys and values.
     */
    public func compactMapDictionary<NewKey: Hashable, NewValue>(
        _ transform: @escaping (Key, Value) throws -> (NewKey, NewValue)?
    ) rethrows -> [NewKey: NewValue] {
        var dictionary: [NewKey: NewValue] = [:]

        for (key, value) in self {
            if let (newKey, newValue) = try transform(key, value) {
                dictionary[newKey] = newValue
            }
        }

        return dictionary
    }

    /**
     Returns a new dictionary whose keys consist of the keys in the original dictionary transformed by the given closure.

     - Parameters:
       - transform: A closure that takes a key from the dictionary as its argument and returns a new key. The returned key must be of the same type as the expected output for this method.

     - Returns: A new dictionary containing the transformed keys and the original values.
     */
    public func mapKeys<NewKey: Hashable>(
        _ transform: @escaping (Key) throws -> NewKey
    ) rethrows -> [NewKey: Value] {
        try compactMapKeys(transform)
    }

    /**
     Returns a new dictionary whose keys consist of the non-nil results of transforming the keys in the original dictionary by the given closure.

     - Parameters:
       - transform: A closure that takes a key from the dictionary as its argument and returns an optional new key. Each non-nil key will be included in the returned dictionary. The returned key must be of the same type as the expected output for this method.

     - Returns: A new dictionary containing the non-nil transformed keys and the original values.
     */
    public func compactMapKeys<NewKey: Hashable>(
        _ transform: @escaping (Key) throws -> NewKey?
    ) rethrows -> [NewKey: Value] {
        try compactMapDictionary { key, value in
            guard let newKey = try transform(key) else { return nil }

            return (newKey, value)
        }
    }
}
