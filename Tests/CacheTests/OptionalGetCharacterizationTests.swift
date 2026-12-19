import XCTest

/// Characterization tests pinning `Dictionary.get(_:as:)` behavior around stored
/// Optional values. Written to capture CURRENT semantics before the non-optional
/// fast path lands, so any behavior change is deliberate and visible.
final class OptionalGetCharacterizationTests: XCTestCase {
    private struct Point: Codable, Equatable {
        let x: Int
    }

    // MARK: - Concrete Item

    func testConcreteValueConcreteItem() {
        let point = Point(x: 1)
        let dict: [String: Any] = ["k": point as Any]
        XCTAssertEqual(dict.get("k", as: Point.self), point)
    }

    func testStoredSomeConcreteItem() {
        let point = Point(x: 1)
        let dict: [String: Any] = ["k": Optional<Point>.some(point) as Any]
        XCTAssertEqual(dict.get("k", as: Point.self), point)
    }

    func testStoredNoneConcreteItem() {
        let dict: [String: Any] = ["k": Optional<Point>.none as Any]
        XCTAssertNil(dict.get("k", as: Point.self))
    }

    func testStoredSomeArrayConcreteItem() {
        // Closest shape to the Linux/WASI collection-cast abort (AppState#151).
        let points = [Point(x: 1), Point(x: 2)]
        let dict: [String: Any] = ["k": Optional<[Point]>.some(points) as Any]
        XCTAssertEqual(dict.get("k", as: [Point].self), points)
    }

    func testStoredNoneArrayConcreteItem() {
        let dict: [String: Any] = ["k": Optional<[Point]>.none as Any]
        XCTAssertNil(dict.get("k", as: [Point].self))
    }

    // MARK: - Optional Item

    func testConcreteValueOptionalItem() {
        let point = Point(x: 1)
        let dict: [String: Any] = ["k": point as Any]
        let result: Point?? = dict.get("k", as: Optional<Point>.self)
        XCTAssertEqual(result ?? nil, point)
    }

    func testStoredSomeOptionalItem() {
        let point = Point(x: 1)
        let dict: [String: Any] = ["k": Optional<Point>.some(point) as Any]
        let result: Point?? = dict.get("k", as: Optional<Point>.self)
        XCTAssertEqual(result ?? nil, point)
    }

    func testStoredNoneOptionalItem() {
        let dict: [String: Any] = ["k": Optional<Point>.none as Any]
        let result: Point?? = dict.get("k", as: Optional<Point>.self)
        XCTAssertNil(result ?? nil)
    }

    // MARK: - Untyped read (Item == Value == Any)

    func testUntypedGetConcreteValue() {
        let point = Point(x: 1)
        let dict: [String: Any] = ["k": point as Any]
        let result: Any? = dict.get("k")
        XCTAssertTrue(result is Point)
    }

    func testUntypedGetStoredSome() {
        let point = Point(x: 1)
        let dict: [String: Any] = ["k": Optional<Point>.some(point) as Any]
        let result: Any? = dict.get("k")
        // Characterizes current behavior for a stored Optional read untyped.
        XCTAssertTrue(result is Point, "expected unwrapped Point, got \(String(describing: result))")
    }

    func testUntypedGetStoredNone() {
        let dict: [String: Any] = ["k": Optional<Point>.none as Any]
        let result: Any? = dict.get("k")
        XCTAssertNil(result)
    }

    // MARK: - Missing key

    func testMissingKey() {
        let dict: [String: Any] = [:]
        XCTAssertNil(dict.get("k", as: Point.self))
        XCTAssertNil(dict.get("k"))
    }
}