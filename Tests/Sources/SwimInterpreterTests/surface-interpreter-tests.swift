import Surface
import SwimInterpreter
import TestFlows

private func keys(
    _ text: String
) -> [SurfaceInput] {
    text.map { .key(.char(String($0))) }
}

/// Feeds inputs through Swim, then the standard table, into a text state, as a
/// vim-keyed field does.
private func type(
    _ inputs: [SurfaceInput],
    into state: inout SurfaceTextInput.State,
    chain: inout SurfaceBinding.Chain
) {
    for input in inputs {
        guard case .intents(let intents) = chain.interpret(input, in: .text, at: 0) else {
            continue
        }
        for case .edit(let edit) in intents {
            state.apply(edit)
        }
    }
}

enum SurfaceInterpreterTests {
    static let suite = TestSuite("swim as a surface interpreter") {
        Test("counted motions in a list, other keys pass through") { _ in
            var swim = SwimSurfaceInterpreter()
            try Expect.equal(swim.interpret(.key(.char("5")), in: .items, at: 0), .pending(display: "5"), "count")
            try Expect.equal(swim.interpret(.key(.char("j")), in: .items, at: 0), .intent(.navigate(.vertical(5))), "5j")
            try Expect.equal(swim.interpret(.key(.char("G")), in: .items, at: 0), .intent(.navigate(.last)), "G")
            _ = swim.interpret(.key(.char("1")), in: .items, at: 0)
            _ = swim.interpret(.key(.char("2")), in: .items, at: 0)
            try Expect.equal(swim.interpret(.key(.char("G")), in: .items, at: 0), .intent(.navigate(.position(11))), "12G")
            _ = swim.interpret(.key(.char("g")), in: .items, at: 0)
            try Expect.equal(swim.interpret(.key(.char("g")), in: .items, at: 0), .intent(.navigate(.first)), "gg")
            try Expect.equal(swim.interpret(.key(.char("y")), in: .confirmation, at: 0), .passthrough, "y stays the element's")
            try Expect.equal(swim.interpret(.key(.enter), in: .items, at: 0), .passthrough, "enter passes")
        }

        Test("a chain puts vim before the standard table") { _ in
            var chain = SurfaceBinding.Chain([SwimSurfaceInterpreter(), SurfaceBinding.Table.standard])
            try Expect.equal(chain.interpret(.key(.char("y")), in: .confirmation, at: 0), .intent(.answer(.confirmation(true))), "y answers")
            try Expect.equal(chain.interpret(.key(.char("3")), in: .items, at: 0), .pending(display: "3"), "count held")
            try Expect.equal(chain.interpret(.key(.char("k")), in: .items, at: 0), .intent(.navigate(.vertical(-3))), "3k")
        }

        Test("modal editing in a text input") { _ in
            var chain = SurfaceBinding.Chain([SwimSurfaceInterpreter(), SurfaceBinding.Table.standard])
            var state = SurfaceTextInput.State()
            type(keys("alpha beta gamma"), into: &state, chain: &chain)
            try Expect.equal(state.text, "alpha beta gamma", "insert mode types")

            type([.key(.escape)] + keys("0w"), into: &state, chain: &chain)
            try Expect.equal(state.cursorOffset, 6, "0 then w")
            type(keys("dw"), into: &state, chain: &chain)
            try Expect.equal(state.text, "alpha gamma", "dw")
            type(keys("q"), into: &state, chain: &chain)
            try Expect.equal(state.text, "alpha gamma", "normal mode never types")
            type(keys("D"), into: &state, chain: &chain)
            try Expect.equal(state.text, "alpha ", "D")
            type(keys("A") + keys("delta"), into: &state, chain: &chain)
            try Expect.equal(state.text, "alpha delta", "A appends in insert mode")
            type([.key(.escape)] + keys("cc") + keys("new"), into: &state, chain: &chain)
            try Expect.equal(state.text, "new", "cc changes the line")
        }

        Test("j and k move between form fields in normal mode") { _ in
            var swim = SwimSurfaceInterpreter(textMode: .normal)
            try Expect.equal(swim.interpret(.key(.char("j")), in: .text, at: 0), .intent(.navigate(.vertical(1))), "next field")
            try Expect.equal(swim.interpret(.key(.escape), in: .text, at: 0), .passthrough, "escape in normal mode reaches the element")
        }
    }
}
