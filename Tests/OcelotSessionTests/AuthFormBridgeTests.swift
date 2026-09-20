import COpenConnect
import OcelotKit
import XCTest
@testable import OcelotSession

/// Exercises the bridge against real `oc_auth_form` structures.
///
/// These replace the old tests that fed fake text to a stderr parser. The form
/// is now the actual interface, so the tests build one the way libopenconnect
/// would and check what the user ends up being asked.
final class AuthFormBridgeTests: XCTestCase {
    /// Keeps the C strings alive for the duration of a test.
    private final class FormBuilder {
        private var strings: [UnsafeMutablePointer<CChar>] = []
        private var options: [UnsafeMutablePointer<oc_form_opt>] = []
        private var selects: [UnsafeMutablePointer<oc_form_opt_select>] = []
        private var choiceArrays: [UnsafeMutablePointer<UnsafeMutablePointer<oc_choice>?>] = []
        private var choices: [UnsafeMutablePointer<oc_choice>] = []
        let form: UnsafeMutablePointer<oc_auth_form>

        init(banner: String? = nil, message: String? = nil, error: String? = nil) {
            form = .allocate(capacity: 1)
            form.initialize(to: oc_auth_form())
            form.pointee.banner = banner.map { dup($0) }
            form.pointee.message = message.map { dup($0) }
            form.pointee.error = error.map { dup($0) }
        }

        private func dup(_ value: String) -> UnsafeMutablePointer<CChar> {
            let pointer = strdup(value)!
            strings.append(pointer)
            return pointer
        }

        @discardableResult
        func addOption(type: Int32, name: String, label: String) -> UnsafeMutablePointer<oc_form_opt> {
            let opt = UnsafeMutablePointer<oc_form_opt>.allocate(capacity: 1)
            opt.initialize(to: oc_form_opt())
            opt.pointee.type = type
            opt.pointee.name = dup(name)
            opt.pointee.label = dup(label)
            append(opt)
            options.append(opt)
            return opt
        }

        func addSelect(name: String, label: String, choices labels: [(String, String)]) {
            let select = UnsafeMutablePointer<oc_form_opt_select>.allocate(capacity: 1)
            select.initialize(to: oc_form_opt_select())
            select.pointee.form.type = Int32(OC_FORM_OPT_SELECT)
            select.pointee.form.name = dup(name)
            select.pointee.form.label = dup(label)

            let array = UnsafeMutablePointer<UnsafeMutablePointer<oc_choice>?>
                .allocate(capacity: labels.count)
            for (index, pair) in labels.enumerated() {
                let choice = UnsafeMutablePointer<oc_choice>.allocate(capacity: 1)
                choice.initialize(to: oc_choice())
                choice.pointee.name = dup(pair.0)
                choice.pointee.label = dup(pair.1)
                array[index] = choice
                choices.append(choice)
            }
            select.pointee.nr_choices = Int32(labels.count)
            select.pointee.choices = array
            choiceArrays.append(array)
            selects.append(select)

            let asOpt = UnsafeMutableRawPointer(select)
                .assumingMemoryBound(to: oc_form_opt.self)
            append(asOpt)
        }

        private func append(_ opt: UnsafeMutablePointer<oc_form_opt>) {
            if form.pointee.opts == nil {
                form.pointee.opts = opt
                return
            }
            var last = form.pointee.opts
            while last?.pointee.next != nil { last = last?.pointee.next }
            last?.pointee.next = opt
        }

        /// Reads back what the bridge wrote into an option.
        func value(of opt: UnsafeMutablePointer<oc_form_opt>) -> String? {
            opt.pointee._value.map { String(cString: $0) }
        }

        deinit {
            strings.forEach { free($0) }
            options.forEach { $0.deallocate() }
            selects.forEach { $0.deallocate() }
            choiceArrays.forEach { $0.deallocate() }
            choices.forEach { $0.deallocate() }
            form.deallocate()
        }
    }

    // MARK: - Server text

    func testServerTextIsCollectedInOpenconnectsOrder() {
        let builder = FormBuilder(banner: "Welcome! One session per user.",
                                  message: "Enter your code.",
                                  error: "Login failed: code expired.")
        builder.addOption(type: Int32(OC_FORM_OPT_PASSWORD), name: "code", label: "Code:")

        let plan = AuthFormBridge.plan(form: builder.form) { _ in nil }

        XCTAssertEqual(plan.context, ["Welcome! One session per user.",
                                      "Login failed: code expired.",
                                      "Enter your code."],
                       "banner, then error, then message — as the CLI prints them")
        XCTAssertEqual(plan.questions.first?.prompt.context, plan.context,
                       "the question carries the server's text with it")
    }

    // MARK: - Types come from the form, not from guesswork

    func testPasswordFieldIsSecretRegardlessOfWording() {
        let builder = FormBuilder()
        // A label that no keyword list would have classified as a secret.
        builder.addOption(type: Int32(OC_FORM_OPT_PASSWORD), name: "f", label: "Password1")

        let plan = AuthFormBridge.plan(form: builder.form) { _ in nil }
        XCTAssertEqual(plan.questions.count, 1)
        XCTAssertEqual(plan.questions[0].prompt.kind, .secret)
        XCTAssertEqual(plan.questions[0].prompt.label, "Password1")
    }

    func testTextFieldIsNotMasked() {
        let builder = FormBuilder()
        builder.addOption(type: Int32(OC_FORM_OPT_TEXT), name: "answer", label: "Answer:")

        let plan = AuthFormBridge.plan(form: builder.form) { _ in nil }
        XCTAssertEqual(plan.questions[0].prompt.kind, .text,
                       "the form says text, so it is text")
    }

    // MARK: - Pre-filling

    func testKnownValuesAreFilledWithoutAsking() {
        let builder = FormBuilder()
        let user = builder.addOption(type: Int32(OC_FORM_OPT_TEXT),
                                     name: "username", label: "Username:")
        let password = builder.addOption(type: Int32(OC_FORM_OPT_PASSWORD),
                                         name: "password", label: "Password:")

        let plan = AuthFormBridge.plan(form: builder.form) { option in
            if option.looksLikeUsername { return "eduard" }
            if option.isPassword { return "hunter2" }
            return nil
        }

        XCTAssertTrue(plan.questions.isEmpty, "nothing left to ask")
        XCTAssertEqual(builder.value(of: user), "eduard")
        XCTAssertEqual(builder.value(of: password), "hunter2")
    }

    func testIgnoredOptionsAreLeftAlone() {
        let builder = FormBuilder()
        let opt = builder.addOption(type: Int32(OC_FORM_OPT_TEXT), name: "x", label: "X:")
        opt.pointee.flags = UInt32(OC_FORM_OPT_IGNORE)

        let plan = AuthFormBridge.plan(form: builder.form) { _ in "should not be used" }
        XCTAssertTrue(plan.questions.isEmpty)
        XCTAssertNil(builder.value(of: opt), "an ignored field must not be filled")
    }

    // MARK: - Selects

    func testSelectOffersLabelsAndStoresNames() {
        let builder = FormBuilder()
        builder.addSelect(name: "group_list", label: "GROUP:",
                          choices: [("staff-vpn", "Staff"), ("guest-vpn", "Guests")])

        let plan = AuthFormBridge.plan(form: builder.form) { _ in nil }
        XCTAssertEqual(plan.questions.count, 1)
        XCTAssertEqual(plan.questions[0].prompt.kind, .choice)
        XCTAssertEqual(plan.questions[0].prompt.choices, ["Staff", "Guests"])

        AuthFormBridge.apply(answer: "Guests", to: plan.questions[0], in: builder.form)
        guard let opt = ocelot_form_opt_at(builder.form, 0) else {
            return XCTFail("no option")
        }
        XCTAssertEqual(builder.value(of: opt), "guest-vpn",
                       "the server wants the choice's name, not its label")
    }

    func testSingleChoiceSelectIsNotAsked() {
        let builder = FormBuilder()
        builder.addSelect(name: "group_list", label: "GROUP:",
                          choices: [("only-vpn", "The only one")])

        let plan = AuthFormBridge.plan(form: builder.form) { _ in nil }
        XCTAssertTrue(plan.questions.isEmpty, "no point asking about one option")
        guard let opt = ocelot_form_opt_at(builder.form, 0) else {
            return XCTFail("no option")
        }
        XCTAssertEqual(builder.value(of: opt), "only-vpn")
    }

    func testConfiguredAuthgroupIsAppliedByNameOrLabel() {
        for configured in ["staff-vpn", "Staff"] {
            let builder = FormBuilder()
            builder.addSelect(name: "group_list", label: "GROUP:",
                              choices: [("staff-vpn", "Staff"), ("guest-vpn", "Guests")])

            let plan = AuthFormBridge.plan(form: builder.form) { option in
                option.type == Int(OC_FORM_OPT_SELECT) ? configured : nil
            }
            XCTAssertTrue(plan.questions.isEmpty, "configured as \(configured)")
            guard let opt = ocelot_form_opt_at(builder.form, 0) else {
                return XCTFail("no option")
            }
            XCTAssertEqual(builder.value(of: opt), "staff-vpn")
        }
    }

    // MARK: - Multi-field forms

    func testOnlyTheUnknownFieldsAreAsked() {
        let builder = FormBuilder(message: "Two factors, please.")
        builder.addOption(type: Int32(OC_FORM_OPT_TEXT), name: "username", label: "User:")
        builder.addOption(type: Int32(OC_FORM_OPT_PASSWORD), name: "password", label: "Pass:")
        builder.addOption(type: Int32(OC_FORM_OPT_PASSWORD), name: "otp", label: "Token:")

        var suppliedPassword = false
        let plan = AuthFormBridge.plan(form: builder.form) { option in
            if option.looksLikeUsername { return "eduard" }
            if option.isPassword && !suppliedPassword {
                suppliedPassword = true
                return "hunter2"
            }
            return nil
        }

        XCTAssertEqual(plan.questions.count, 1, "only the second factor remains")
        XCTAssertEqual(plan.questions[0].prompt.label, "Token:")
        XCTAssertEqual(plan.questions[0].optionIndex, 2)
    }

    func testEmptyFormIsReported() {
        let builder = FormBuilder(message: "Please wait…")
        let plan = AuthFormBridge.plan(form: builder.form) { _ in nil }
        XCTAssertTrue(plan.isEmpty)
        XCTAssertTrue(plan.questions.isEmpty)
        XCTAssertEqual(plan.context, ["Please wait…"])
    }

    // MARK: - The linked library

    func testLibraryIsLinkedAndReportsItself() {
        XCTAssertTrue(OpenConnectLibrary.version.hasPrefix("v"),
                      "got \(OpenConnectLibrary.version)")
        XCTAssertTrue(OpenConnectLibrary.supportedProtocols.contains("anyconnect"),
                      "got \(OpenConnectLibrary.supportedProtocols)")
    }
}
