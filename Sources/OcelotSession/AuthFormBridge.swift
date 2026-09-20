import COpenConnect
import Foundation
import OcelotKit

/// Turns libopenconnect's `oc_auth_form` into something the UI can show, and
/// writes the answers back into the form.
///
/// This replaces the old approach of reading openconnect's stderr and guessing:
/// the form carries the server's banner, message and error as separate fields,
/// and every input declares its own type, so nothing has to be inferred from
/// wording or from whether a line ended in a colon.
enum AuthFormBridge {
    /// One input that needs a value from the user.
    struct Question {
        /// Index of the option within the form, used to write the answer back.
        let optionIndex: Int
        let prompt: PromptRequest
        /// For a select, maps the label shown to the value openconnect expects.
        let choiceValues: [String: String]
    }

    struct Plan {
        /// Text the server sent with this form, in the order openconnect prints
        /// it: banner, then error, then message.
        var context: [String]
        var questions: [Question]
        /// True when the form had no inputs at all; openconnect uses a run of
        /// these to detect a login loop.
        var isEmpty: Bool
    }

    /// Decides what still needs asking, after applying what the profile knows.
    ///
    /// `fillText` is consulted first for text-like fields (username, and the
    /// saved password): returning a value means the user is not asked.
    static func plan(form: UnsafeMutablePointer<oc_auth_form>,
                     fill: (_ option: OptionInfo) -> String?) -> Plan {
        var context: [String] = []
        for field in [form.pointee.banner, form.pointee.error, form.pointee.message] {
            if let field, let text = String(validatingUTF8: field), !text.isEmpty {
                context.append(text)
            }
        }

        var questions: [Question] = []
        let count = Int(ocelot_form_opt_count(form))

        for index in 0..<count {
            guard let opt = ocelot_form_opt_at(form, Int32(index)) else { continue }
            // The server can mark fields it does not want us to touch.
            if opt.pointee.flags & UInt32(OC_FORM_OPT_IGNORE) != 0 { continue }

            let info = OptionInfo(opt: opt)
            switch info.type {
            case Int(OC_FORM_OPT_TEXT), Int(OC_FORM_OPT_PASSWORD):
                if let value = fill(info) {
                    openconnect_set_option_value(opt, value)
                    continue
                }
                questions.append(Question(
                    optionIndex: index,
                    prompt: PromptRequest(
                        id: UUID().uuidString,
                        label: info.label,
                        kind: info.type == Int(OC_FORM_OPT_PASSWORD) ? .secret : .text,
                        context: context),
                    choiceValues: [:]))

            case Int(OC_FORM_OPT_SELECT):
                let select = ocelot_as_select(opt)
                var labels: [String] = []
                var values: [String: String] = [:]
                for choiceIndex in 0..<Int(select?.pointee.nr_choices ?? 0) {
                    guard let choice = select?.pointee.choices?[choiceIndex] else { continue }
                    let name = choice.pointee.name.map { String(cString: $0) } ?? ""
                    let label = choice.pointee.label.map { String(cString: $0) } ?? name
                    labels.append(label)
                    values[label] = name
                }
                // A pre-configured group, or a list with one option, needs no
                // question.
                if let value = fill(info),
                   let match = values.first(where: { $0.key == value || $0.value == value }) {
                    openconnect_set_option_value(opt, match.value)
                    continue
                }
                if labels.count == 1, let only = labels.first {
                    openconnect_set_option_value(opt, values[only] ?? only)
                    continue
                }
                questions.append(Question(
                    optionIndex: index,
                    prompt: PromptRequest(id: UUID().uuidString,
                                          label: info.label,
                                          kind: .choice,
                                          choices: labels,
                                          context: context),
                    choiceValues: values))

            case Int(OC_FORM_OPT_HIDDEN):
                if let value = fill(info) {
                    openconnect_set_option_value(opt, value)
                }

            default:
                // OC_FORM_OPT_TOKEN is filled by the library itself.
                break
            }
        }

        return Plan(context: context, questions: questions, isEmpty: count == 0)
    }

    /// Writes one answer back into the form.
    static func apply(answer: String, to question: Question,
                      in form: UnsafeMutablePointer<oc_auth_form>) {
        guard let opt = ocelot_form_opt_at(form, Int32(question.optionIndex)) else { return }
        // A select's value is the choice's name, not the label the user saw.
        let value = question.choiceValues[answer] ?? answer
        openconnect_set_option_value(opt, value)
    }

    /// The parts of an option the fill closure needs to recognise it.
    struct OptionInfo {
        let type: Int
        let name: String
        let label: String

        init(opt: UnsafeMutablePointer<oc_form_opt>) {
            type = Int(opt.pointee.type)
            name = opt.pointee.name.map { String(cString: $0) } ?? ""
            label = opt.pointee.label.map { String(cString: $0) }?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }

        /// openconnect's own heuristic for "this is the username field".
        var looksLikeUsername: Bool {
            let lower = name.lowercased()
            return lower.hasPrefix("user") || lower.hasPrefix("uname")
        }

        var isPassword: Bool { type == Int(OC_FORM_OPT_PASSWORD) }
    }
}
