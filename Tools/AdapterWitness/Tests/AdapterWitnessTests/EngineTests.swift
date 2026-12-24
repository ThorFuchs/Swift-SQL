import AdapterWitness
import Testing

/// Prints the engine so that Tools/qualify_platforms.py can record it.
@Test
func reportsTheEngine() async throws {
    let engine = try await Engine.current()
    #expect(!engine.version.isEmpty && !engine.compileOptions.isEmpty)
    print("SQLITE-ENGINE \(engine.version) | \(engine.sourceID) | \(engine.compileOptions.joined(separator: " "))")
}
