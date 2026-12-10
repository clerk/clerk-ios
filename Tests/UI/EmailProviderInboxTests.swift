#if os(iOS) || os(macOS)

@testable import ClerkKitUI
import Foundation
import Testing

@MainActor
struct EmailProviderInboxTests {
  @Test(arguments: [
    ("sam@gmail.com", "googlegmail://"),
    ("sam@googlemail.com", "googlegmail://"),
    ("sam@outlook.com", "ms-outlook://"),
    ("sam@hotmail.com", "ms-outlook://"),
    ("sam@live.com", "ms-outlook://"),
    ("sam@msn.com", "ms-outlook://"),
    ("Sam@GMail.COM", "googlegmail://"),
  ])
  func opensTheInboxOfTheAddressProvider(emailAddress: String, expectedURL: String) {
    #expect(EmailProviderInbox.url(forEmailAddress: emailAddress) == URL(string: expectedURL))
  }

  @Test(arguments: [
    "sam@company.com",
    "sam@aol.com",
    "sam@icloud.com",
    "sam@me.com",
    "sam@mac.com",
    "sam@mail.gmail.com",
    "sam@gmail.com.example.com",
    "sam@hotmail.co.uk",
    "gmail.com",
    "",
  ])
  func opensNoProviderInboxForOtherAddresses(emailAddress: String) {
    #expect(EmailProviderInbox.url(forEmailAddress: emailAddress) == nil)
  }

  @Test
  func opensNoProviderInboxWithoutAnAddress() {
    #expect(EmailProviderInbox.url(forEmailAddress: nil) == nil)
  }
}

#endif
