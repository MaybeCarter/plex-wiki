/// Something in the source the script could build but probably didn't mean,
/// like a block that's never closed.
struct BuildWarning: Decodable, Hashable, Identifiable, Sendable {
    let line: Int
    let message: String

    var id: Self { self }
}
