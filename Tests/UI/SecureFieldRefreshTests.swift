#if os(iOS) || os(macOS)

@testable import ClerkKitUI
import Testing

struct SecureFieldRefreshTests {
  private let generatedPassword = "sahziv-8rufno-wyvqyR"

  @Test
  func autoFilledTextSwapsAnUnfocusedField() {
    var refresh = SecureFieldRefresh()

    refresh.textChanged(from: "", to: generatedPassword)
    refresh.refreshIfNeeded(isFocused: false)

    #expect(refresh.isSwapped)
  }

  @Test
  func autoFilledTextWaitsUntilTheFieldLosesFocus() {
    var refresh = SecureFieldRefresh()

    refresh.textChanged(from: "", to: generatedPassword)
    refresh.refreshIfNeeded(isFocused: true)
    #expect(!refresh.isSwapped)

    refresh.refreshIfNeeded(isFocused: false)
    #expect(refresh.isSwapped)
  }

  @Test
  func typingOneCharacterAtATimeNeverSwaps() {
    var refresh = SecureFieldRefresh()
    var text = ""

    for character in "hunter22" {
      let next = text + String(character)
      refresh.textChanged(from: text, to: next)
      refresh.refreshIfNeeded(isFocused: true)
      text = next
    }
    refresh.textChanged(from: text, to: String(text.dropLast()))
    refresh.refreshIfNeeded(isFocused: false)

    #expect(!refresh.isSwapped)
  }

  @Test
  func oneAutoFillSwapsOnce() {
    var refresh = SecureFieldRefresh()

    refresh.textChanged(from: "", to: generatedPassword)
    refresh.refreshIfNeeded(isFocused: false)
    refresh.finishRefresh()
    refresh.refreshIfNeeded(isFocused: false)

    #expect(!refresh.isSwapped)
  }

  @Test
  func focusingTheFieldEndsTheSwap() {
    var refresh = SecureFieldRefresh()
    refresh.textChanged(from: "", to: generatedPassword)
    refresh.refreshIfNeeded(isFocused: false)

    refresh.refreshIfNeeded(isFocused: true)

    #expect(refresh.displayedText(generatedPassword) == generatedPassword)
  }

  @Test
  func swappedTextDiffersButKeepsItsLength() {
    var refresh = SecureFieldRefresh()
    refresh.textChanged(from: "", to: generatedPassword)
    refresh.refreshIfNeeded(isFocused: false)

    let shown = refresh.displayedText(generatedPassword)

    #expect(shown != generatedPassword)
    #expect(shown.count == generatedPassword.count)
    #expect(refresh.displayedText("passworda") == "passwordb")
  }

  @Test
  func finishedRefreshShowsTheRealText() {
    var refresh = SecureFieldRefresh()
    refresh.textChanged(from: "", to: generatedPassword)
    refresh.refreshIfNeeded(isFocused: false)

    refresh.finishRefresh()

    #expect(refresh.displayedText(generatedPassword) == generatedPassword)
  }
}

#endif
