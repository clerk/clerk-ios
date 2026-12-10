//
//  EmailProviderInbox.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import Foundation

enum EmailProviderInbox {
  static func url(forEmailAddress emailAddress: String?) -> URL? {
    guard let emailAddress, let atIndex = emailAddress.lastIndex(of: "@") else {
      return nil
    }

    let domain = emailAddress[emailAddress.index(after: atIndex)...].lowercased()
    let scheme: String? = switch domain {
    case "gmail.com", "googlemail.com":
      "googlegmail"
    case "outlook.com", "hotmail.com", "live.com", "msn.com":
      "ms-outlook"
    default:
      nil
    }

    return scheme.flatMap { URL(string: "\($0)://") }
  }
}

#endif
