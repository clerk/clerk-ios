#if os(iOS) || os(macOS)

@testable import ClerkKitUI
import Testing

struct OTPFieldCodeTests {
  @Test(arguments: [
    ("424242", "424242"),
    (" 424242", "424242"),
    ("\n424242", "424242"),
    ("424242 ", "424242"),
    ("424242\n", "424242"),
    ("424 242", "424242"),
    ("424-242", "424242"),
    ("Your code is 424242.", "424242"),
    ("4242424", "424242"),
    ("4242", "4242"),
    ("", ""),
  ])
  func keepsOnlyTheLeadingDigits(text: String, expectedCode: String) {
    #expect(OTPField.code(from: text, numberOfInputs: 6) == expectedCode)
  }

  @Test
  func dropsDigitsOutsideASCII() {
    #expect(OTPField.code(from: "４２４２４２", numberOfInputs: 6) == "")
    #expect(OTPField.code(from: "42٤242", numberOfInputs: 6) == "42242")
  }
}

#endif
