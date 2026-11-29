import Surface

/// Vim keys for Surface elements. In lists, confirmations and documents it reads
/// counted motions only (`5j`, `gg`, `G`, `12G`) and passes every other key
/// through, so an element's own keys (`y`, `q`, Enter) keep working. In text
/// inputs it is modal: fields start in insert mode and type as usual; Escape
/// enters normal mode, where motions move the caret, `i a I A o O` return to
/// insert mode and `dd cc D C dw cw s` edit. Put it before
/// `SurfaceBinding.Table` in a `SurfaceBinding.Chain`.
public struct SwimSurfaceInterpreter:
    SurfaceInterpreter
{
    public private(set) var commands: CommandInterpreter
    /// The mode text inputs are in.
    public private(set) var textMode: Mode
    private let initialTextMode: Mode

    public init(
        timing: CommandTiming = .init(),
        textMode: Mode = .insert
    ) {
        self.commands = CommandInterpreter(timing: timing)
        self.textMode = textMode
        self.initialTextMode = textMode
    }

    public mutating func interpret(
        _ input: SurfaceInput,
        in context: SurfaceContext,
        at time: UInt64
    ) -> SurfaceInterpretation {
        guard let stroke = input.stroke else {
            // A paste types in insert mode and is dropped in normal mode.
            return context == .text && textMode == .normal ? .consumed : .passthrough
        }
        switch context {
        case .text:
            return text(stroke.chord, at: time)

        case .items, .confirmation, .document:
            return browse(stroke.chord, at: time)
        }
    }

    public mutating func reset() {
        commands.reset()
        textMode = initialTextMode
    }

    /// The typed prefix of a pending sequence, such as `3`, `d`, `2d3` or `g`.
    public var pendingDisplay: String? {
        let state = commands.state
        guard state.isPending else {
            return nil
        }
        var display = state.count.map(String.init) ?? ""
        if let pendingOperator = state.pendingOperator {
            display += Self.symbol(pendingOperator)
        }
        display += state.targetCount.map(String.init) ?? ""
        if state.pendingPrefix == .g {
            display += "g"
        }
        if state.pendingReplacementCount != nil {
            display += "r"
        }
        return display
    }

    // MARK: Browsing

    private mutating func browse(
        _ key: SurfaceInput.Key,
        at time: UInt64
    ) -> SurfaceInterpretation {
        let pending = commands.state.isPending
        guard Self.isMotionKey(key) || (pending && (Self.isArrow(key) || key == .escape)) else {
            if pending {
                commands.reset()
            }
            return .passthrough
        }

        let explicitCount = commands.state.count
        switch commands.handle(key, atNanoseconds: time) {
        case .pending:
            return .pending(display: pendingDisplay)

        case .command(.motion(let motion, let count)):
            guard let navigation = Self.navigation(motion, count: count, explicitCount: explicitCount) else {
                return .consumed
            }
            return .intent(.navigate(navigation))

        case .command:
            return .consumed

        case .cancelled:
            return .consumed

        case .unhandled:
            return .passthrough
        }
    }

    private static func navigation(
        _ motion: Motion,
        count: Int,
        explicitCount: Int?
    ) -> SurfaceIntent.Navigation? {
        switch motion {
        case .up:
            return .vertical(-count)
        case .down:
            return .vertical(count)
        case .left:
            return .horizontal(-count)
        case .right:
            return .horizontal(count)
        case .pageUp:
            return .page(-count)
        case .pageDown:
            return .page(count)
        case .documentStart:
            return explicitCount.map { .position($0 - 1) } ?? .first
        case .documentEnd:
            return explicitCount.map { .position($0 - 1) } ?? .last
        case .lineStart, .lineEnd, .wordForward, .wordBackward, .wordEnd:
            return nil
        }
    }

    /// Keys that start or continue a motion outside an editor.
    private static func isMotionKey(
        _ key: SurfaceInput.Key
    ) -> Bool {
        guard case .char(let character) = key else {
            return false
        }
        return ["h", "j", "k", "l", "g", "G"].contains(character)
            || (character.count == 1 && character.first?.isNumber == true)
    }

    private static func isArrow(
        _ key: SurfaceInput.Key
    ) -> Bool {
        switch key {
        case .up, .down, .left, .right, .pageUp, .pageDown, .home, .end:
            return true
        default:
            return false
        }
    }

    // MARK: Text

    private mutating func text(
        _ key: SurfaceInput.Key,
        at time: UInt64
    ) -> SurfaceInterpretation {
        switch textMode {
        case .insert, .replace, .visual:
            guard key == .escape else {
                return .passthrough
            }
            textMode = .normal
            return .intent(.edit(.moveLeft))

        case .normal:
            return normal(key, at: time)
        }
    }

    private mutating func normal(
        _ key: SurfaceInput.Key,
        at time: UInt64
    ) -> SurfaceInterpretation {
        if !commands.state.isPending, case .char(let character) = key {
            switch character {
            case "i":
                textMode = .insert
                return .consumed
            case "a":
                textMode = .insert
                return .intent(.edit(.moveRight))
            case "x":
                return .intent(.edit(.deleteForward))
            default:
                break
            }
        }

        switch commands.handle(key, atNanoseconds: time) {
        case .pending:
            return .pending(display: pendingDisplay)

        case .cancelled:
            return .consumed

        case .unhandled:
            // Normal mode never types: printable keys are swallowed, the
            // rest (Enter, Tab, Escape, control keys) go to the element.
            switch key {
            case .char, .space:
                return .consumed
            default:
                return .passthrough
            }

        case .command(let command):
            return intents(for: command)
        }
    }

    private mutating func intents(
        for command: Command
    ) -> SurfaceInterpretation {
        func repeated(_ edit: SurfaceIntent.TextEdit, _ count: Int) -> [SurfaceIntent] {
            Array(repeating: .edit(edit), count: max(1, count))
        }

        switch command {
        case .motion(let motion, let count):
            switch motion {
            case .left: return .intents(repeated(.moveLeft, count))
            case .right: return .intents(repeated(.moveRight, count))
            case .wordForward, .wordEnd: return .intents(repeated(.moveWordForward, count))
            case .wordBackward: return .intents(repeated(.moveWordBackward, count))
            case .lineStart, .documentStart: return .intent(.edit(.moveToStart))
            case .lineEnd, .documentEnd: return .intent(.edit(.moveToEnd))
            // In a form, j and k move between fields.
            case .up, .pageUp: return .intent(.navigate(.vertical(-count)))
            case .down, .pageDown: return .intent(.navigate(.vertical(count)))
            }

        case .operate(let operation, let target):
            let edits: [SurfaceIntent]
            switch target {
            case .line:
                edits = [.edit(.clear)]
            case .motion(.lineEnd, _):
                edits = [.edit(.deleteToEnd)]
            case .motion(.wordForward, let count), .motion(.wordEnd, let count):
                edits = repeated(.deleteWordForward, count)
            case .characters(let count):
                edits = repeated(.deleteForward, count)
            case .motion:
                return .consumed
            }
            switch operation {
            case .delete:
                return .intents(edits)
            case .change:
                textMode = .insert
                return .intents(edits)
            case .yank, .shiftLeft, .shiftRight:
                return .consumed
            }

        case .edit(let edit):
            textMode = .insert
            switch edit {
            case .insertAtFirstNonWhitespace:
                return .intent(.edit(.moveToStart))
            case .appendAtLineEnd:
                return .intent(.edit(.moveToEnd))
            case .openLineBelow:
                return .intents([.edit(.moveToEnd), .edit(.insert("\n"))])
            case .openLineAbove:
                return .intents([.edit(.moveToStart), .edit(.insert("\n")), .edit(.moveLeft)])
            case .enterReplaceMode:
                return .consumed
            }

        case .paste, .replaceCharacters, .joinLines, .toggleCase:
            // These need registers and a line model a text input does not have.
            return .consumed
        }
    }

    private static func symbol(
        _ operation: Operator
    ) -> String {
        switch operation {
        case .delete: "d"
        case .yank: "y"
        case .change: "c"
        case .shiftLeft: "<"
        case .shiftRight: ">"
        }
    }
}
