// Resume o registro de tempos das ferramentas do Fox.
// Uso: swift scripts/resumo-tempos.swift <arquivo> <hora-inicial-ISO> <hora-final-ISO>
// Cada linha do registro: data ISO 8601, ferramenta, segundos e `ok`/`erro`, separados por tabulação.
// As olhadas são screenshot, zoom e changes. Mantém a regra de Sources/MaosCore/ToolTiming.swift.
import Foundation

let lookTools: Set<String> = ["screenshot", "zoom", "changes"]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func parseDate(_ text: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    return formatter.date(from: text)
}

let args = CommandLine.arguments
guard args.count == 4 else {
    fail("uso: swift scripts/resumo-tempos.swift <arquivo> <hora-inicial-ISO> <hora-final-ISO>")
}
let path = args[1]
guard let start = parseDate(args[2]) else { fail("hora inicial inválida: \(args[2])") }
guard let end = parseDate(args[3]) else { fail("hora final inválida: \(args[3])") }
guard FileManager.default.fileExists(atPath: path) else {
    fail("arquivo não encontrado: \(path)")
}
guard let data = FileManager.default.contents(atPath: path) else {
    fail("não consegui ler: \(path)")
}
let log = String(decoding: data, as: UTF8.self)

var calls = 0
var looks = 0
var seconds = 0.0
var byTool: [String: Int] = [:]
var first: Date?
var last: Date?

for raw in log.split(separator: "\n") {
    let fields = raw.split(separator: "\t", omittingEmptySubsequences: false)
    guard fields.count == 4,
          let when = parseDate(String(fields[0])),
          let secs = Double(fields[2]) else { continue }
    guard when >= start && when <= end else { continue }
    let tool = String(fields[1])
    calls += 1
    seconds += secs
    byTool[tool, default: 0] += 1
    if lookTools.contains(tool) { looks += 1 }
    if first == nil || when < first! { first = when }
    if last == nil || when > last! { last = when }
}

let wall = (first != nil && last != nil) ? last!.timeIntervalSince(first!) : 0

func fmt(_ value: Double) -> String { String(format: "%.3f", value) }

print("chamadas: \(calls)")
print("olhadas: \(looks)")
print("tempo de parede: \(fmt(wall)) s")
print("soma das durações: \(fmt(seconds)) s")
print("por ferramenta:")
for tool in byTool.keys.sorted() {
    print("  \(tool): \(byTool[tool]!)")
}
