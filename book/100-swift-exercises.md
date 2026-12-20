# 100 Swift Exercises

One exercise per day, progressing from Swift fundamentals through concurrency to a SwiftUI file-manager capstone. Each day should take 15–45 minutes: write the code, run it, then try one small variation on your own before moving to the next day.

---

## Week 1 — Swift Basics (Days 1–7)

### Day 1 — Hello, Swift
Print your name and today's date.
**Focus:** `print` and string interpolation.

### Day 2 — Variables and constants
Declare a `var` and a `let`, then attempt to reassign both. Observe what the compiler allows.
**Focus:** mutability.

### Day 3 — Basic types
Work with `Int`, `Double`, `String`, and `Bool`. Compare type inference against explicit type annotation.
**Focus:** type inference vs explicit annotation.

### Day 4 — Operators
Use arithmetic, comparison, and compound-assignment operators. Check operator precedence with parentheses.
**Focus:** operator precedence.

### Day 5 — Strings
Concatenate strings, write a multiline string, and use `count` and `uppercased()`.
**Focus:** string APIs.

### Day 6 — Type conversion
Convert between `Int` and `Double`, and use `Int("42")` to parse a string.
**Focus:** failable initializers returning optionals.

### Day 7 — Tuples
Group a person's name and age into a tuple, access values by index and by name, then decompose the tuple.
**Focus:** tuple decomposition.

---

## Week 2 — Control Flow (Days 8–14)

### Day 8 — if/else
Convert a numeric score into a letter grade.
**Focus:** boolean logic.

### Day 9 — switch
Match on a weekday and print a message for each case. Confirm exhaustiveness and that Swift does not fall through.
**Focus:** exhaustiveness, no fallthrough.

### Day 10 — switch with ranges
Categorize temperature into freezing / cold / warm / hot using ranged cases, and bind the matched value.
**Focus:** ranged cases and value binding.

### Day 11 — for-in loop
Iterate over `1...10` and compute the sum.
**Focus:** ranges.

### Day 12 — while loop
Write a countdown from 10 to liftoff. Contrast `while` with `repeat-while`.
**Focus:** `while` vs `repeat-while`.

### Day 13 — break/continue
Loop over numbers and skip the even ones with `continue`; stop early with `break`.
**Focus:** loop control.

### Day 14 — Challenge: FizzBuzz
Print FizzBuzz for 1 through 100.
**Focus:** combining conditionals and loops.

---

## Week 3 — Functions (Days 15–21)

### Day 15 — Function basics
Write `greet(name:) -> String`.
**Focus:** parameters and return values.

### Day 16 — Argument labels
Use distinct external and internal parameter names.
**Focus:** call-site clarity.

### Day 17 — Default parameters
Give `greet(name:greeting:)` a default greeting.
**Focus:** default argument values.

### Day 18 — Variadic parameters
Write `sum(numbers: Int...)`.
**Focus:** variadic arguments.

### Day 19 — In-out parameters
Swap two numbers in place using `inout` and `&`.
**Focus:** `inout` and `&`.

### Day 20 — Function types
Pass a function as a parameter to another function.
**Focus:** first-class functions.

### Day 21 — Nested functions
Define a helper function inside another function.
**Focus:** scope.

---

## Week 4 — Closures (Days 22–28)

### Day 22 — Closure basics
Write a closure that doubles a number.
**Focus:** `{ }` closure syntax.

### Day 23 — Closures as parameters
Write `apply(_ operation: (Int) -> Int)` and call it with a trailing closure.
**Focus:** trailing closures.

### Day 24 — Capturing values
Write a counter closure that remembers its count between calls.
**Focus:** capture semantics.

### Day 25 — @autoclosure
Write a lazy assertion helper using `@autoclosure`.
**Focus:** delayed evaluation.

### Day 26 — @escaping
Store a completion handler and invoke it later.
**Focus:** escaping closures.

### Day 27 — Closure expressions
Sort an array using shorthand closure arguments `$0`, `$1`.
**Focus:** shorthand arguments.

### Day 28 — Challenge: higher-order functions
Use `map`, `filter`, and `reduce` on an array of numbers.
**Focus:** higher-order functions.

---

## Week 5 — Structs (Days 29–35)

### Day 29 — Defining a struct
Define `struct Person` and use its memberwise initializer.
**Focus:** memberwise initializer.

### Day 30 — Methods
Add a `mutating` method to change a person's age.
**Focus:** `mutating`.

### Day 31 — Computed properties
Add an `isAdult` computed property based on age.
**Focus:** computed getters.

### Day 32 — Property observers
Add `willSet` and `didSet` observers to a score property.
**Focus:** observing changes.

### Day 33 — Static members
Add a shared instance count as a static member on the type.
**Focus:** type-level members.

### Day 34 — Access control
Mark some members `private` and others `internal`; verify access from outside the file/type.
**Focus:** encapsulation.

### Day 35 — Challenge: struct Book
Define `struct Book` with title, author, pages, and a computed `isLong` property.
**Focus:** struct design.

---

## Week 6 — Classes and Inheritance (Days 36–42)

### Day 36 — Class basics
Define `class Vehicle` and demonstrate reference semantics (two variables pointing to the same instance).
**Focus:** class vs struct.

### Day 37 — Initializers
Write `init` and `required init`; follow class initialization rules.
**Focus:** class initialization rules.

### Day 38 — Inheritance
Define `class Car: Vehicle` and `override` a method.
**Focus:** overriding.

### Day 39 — Polymorphism
Store vehicles in an array and use `is`/`as` for type checking and casting.
**Focus:** casting.

### Day 40 — Deinitializers
Add a `deinit` that logs when an object is torn down.
**Focus:** ARC lifecycle.

### Day 41 — Strong reference cycle
Create a parent/child pair that forms a retain cycle, then break it with `weak`.
**Focus:** memory management.

### Day 42 — Challenge: employee/manager hierarchy
Build an employee/manager class hierarchy with `weak` back-references.
**Focus:** class design.

---

## Week 7 — Enums (Days 43–49)

### Day 43 — Basic enum
Define `enum CompassPoint` with four cases.
**Focus:** cases.

### Day 44 — Raw values
Back an enum with `Int` raw values; use `rawValue` and failable `init?(rawValue:)`.
**Focus:** raw values.

### Day 45 — Associated values
Define `enum Barcode { case upc(Int, Int, Int, Int) }` and switch on it to extract the values.
**Focus:** associated data.

### Day 46 — Methods on enums
Add a `description()` method to an enum.
**Focus:** enum behavior.

### Day 47 — Recursive enums
Build an `indirect` arithmetic expression tree enum and evaluate it recursively.
**Focus:** recursion.

### Day 48 — switch with where clauses
Switch on enum cases with `where` clause guards.
**Focus:** pattern matching.

### Day 49 — Challenge: Result enum
Define `enum Result<T> { case success(T), failure(Error) }`.
**Focus:** generic enums.

---

## Week 8 — Protocols (Days 50–56)

### Day 50 — Protocol definition
Define `protocol Drawable { func draw() }`.
**Focus:** requirements.

### Day 51 — Conformance
Make a struct adopt `Drawable`.
**Focus:** adoption.

### Day 52 — Protocol inheritance
Define `protocol Named: Identifiable`.
**Focus:** protocol hierarchy.

### Day 53 — Protocol extensions
Provide a default method implementation in a protocol extension.
**Focus:** extensions.

### Day 54 — Associated types
Define `protocol Container { associatedtype Item }`.
**Focus:** generics in protocols.

### Day 55 — some vs any
Return `some View` / `some Equatable` versus using `any` existential.
**Focus:** opaque vs existential types.

### Day 56 — Challenge: printable collection
Create a protocol-oriented `printable` collection that holds mixed conforming types.
**Focus:** protocol-oriented programming.

---

## Week 9 — Generics (Days 57–63)

### Day 57 — Generic function
Write `swapTwoValues<T>(_:inout T, _:inout T)`.
**Focus:** type parameters.

### Day 58 — Generic struct
Write `struct Stack<Element>` with `push` and `pop`.
**Focus:** generic types.

### Day 59 — Type constraints
Constrain with `<T: Equatable>`.
**Focus:** constraints.

### Day 60 — Generic subscript
Add dictionary-like subscript access to a generic type.
**Focus:** subscripts.

### Day 61 — Opaque types
Return `some Equatable` from a function without exposing the concrete type.
**Focus:** `some`.

### Day 62 — any collections
Store `[any Shape]` holding multiple different shape types.
**Focus:** existential arrays.

### Day 63 — Challenge: generic search
Write generic `firstIndex<T: Equatable>(of:in:)`.
**Focus:** generic algorithms.

---

## Week 10 — Optionals and Error Handling (Days 64–70)

### Day 64 — Optional binding
Use `if let` and `guard let` to unwrap optionals safely.
**Focus:** safe unwrapping.

### Day 65 — Nil coalescing
Use `??` to provide fallback default values.
**Focus:** default values.

### Day 66 — Optional chaining
Write `user?.address?.city` for safe member access through optionals.
**Focus:** safe member access.

### Day 67 — guard
Use `guard` for early return on validation failure.
**Focus:** control flow.

### Day 68 — defer
Use `defer` to guarantee cleanup when a scope exits.
**Focus:** deferred execution.

### Day 69 — throws and do/catch
Throw and catch errors using a custom `LocalizedError`.
**Focus:** error handling.

### Day 70 — Challenge: throwing parser
Write `parseInt(_:) throws` that rejects non-numeric input.
**Focus:** throwing functions.

---

## Week 11 — Concurrency (Days 71–77)

### Day 71 — async/await
Fetch data with `async`/`await` and run two calls in parallel with `async let`.
**Focus:** structured concurrency.

### Day 72 — Task and Task.detached
Launch concurrent work with `Task` and `Task.detached`.
**Focus:** task creation.

### Day 73 — async let
Run two network calls in parallel and await both results.
**Focus:** child tasks.

### Day 74 — Task.sleep
Delay execution without blocking threads using `Task.sleep`.
**Focus:** timing.

### Day 75 — Actors
Define `actor Counter` with isolated state.
**Focus:** actor model.

### Day 76 — nonisolated
Read actor state without hopping isolation using `nonisolated`.
**Focus:** `nonisolated`.

### Day 77 — Sendable
Pass values safely across actor boundaries with `Sendable`.
**Focus:** data-race safety.

---

## Week 12 — Concurrency Practice (Days 78–84)

### Day 78 — Task groups
Use `withTaskGroup` to run N tasks and collect results as they finish.
**Focus:** task groups.

### Day 79 — Task priorities
Run high- and low-priority work within a task group.
**Focus:** task priority.

### Day 80 — Cooperative cancellation
Check `Task.isCancelled` and `Task.checkCancellation()` inside async work.
**Focus:** cancellation.

### Day 81 — @MainActor
Update UI state from a background task using `@MainActor`.
**Focus:** actor isolation.

### Day 82 — AsyncSequence
Iterate over a stream of values with `for await`.
**Focus:** async sequences.

### Day 83 — Throwing async
Handle errors and cancellation together in async functions.
**Focus:** errors + concurrency.

### Day 84 — Challenge: cancellable downloader
Write a concurrent downloader that supports cancellation mid-flight.
**Focus:** real-world concurrency.

---

## Week 13 — SwiftUI Basics (Days 85–91)

### Day 85 — Hello SwiftUI
Show `Text` inside a `ContentView` conforming to the `View` protocol.
**Focus:** the `View` protocol.

### Day 86 — some View
Return `some View` and chain view modifiers.
**Focus:** opaque types in SwiftUI.

### Day 87 — @State
Build a counter view that increments when tapped.
**Focus:** state ownership.

### Day 88 — @Binding
Let a child view toggle state owned by its parent.
**Focus:** binding.

### Day 89 — List
Display a scrollable list of items from an array.
**Focus:** `List`.

### Day 90 — ForEach
Generate views from data using `ForEach`.
**Focus:** `ForEach`.

### Day 91 — ObservableObject / @ObservedObject
Share a model across multiple views.
**Focus:** observation.

---

## Week 14 — SwiftUI Project Practice (Days 92–98)

### Day 92 — NavigationStack
Push a detail view when a list row is tapped.
**Focus:** navigation.

### Day 93 — Form
Build a settings screen with a toggle and a picker.
**Focus:** forms.

### Day 94 — @EnvironmentObject
Implement app-wide dark-mode theming through the environment.
**Focus:** environment.

### Day 95 — Local persistence
Persist user preferences with `@AppStorage`.
**Focus:** storage.

### Day 96 — File picker
Open a file using a file panel / picker.
**Focus:** file access.

### Day 97 — File list
List a folder's contents in a SwiftUI list using `FileManager`.
**Focus:** `FileManager`.

### Day 98 — Searchable
Add `.searchable` to filter a list of files.
**Focus:** search.

---

## Week 15 — Capstone Projects (Days 99–100)

### Day 99 — Mini file utility
Copy, rename, and delete files with confirmation dialogs.
**Focus:** `FileManager` + SwiftUI.

### Day 100 — Final project: file manager app
Build a simple file manager app (finder-inspired): list, search, rename, and delete files.
**Focus:** integrating everything.

---

Save this file at `xfinder/100-swift-exercises.md` and tick off each day as you complete it.