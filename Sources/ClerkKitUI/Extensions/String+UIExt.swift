//
//  String+UIExt.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import Foundation
import PhoneNumberKit

extension String {
  /// Looks `key` up in ClerkKitUI's strings in `locale`'s language, the way SwiftUI `Text` does.
  ///
  /// `String(localized:bundle:locale:)` uses `locale` only to format interpolated values, and picks the
  /// app's language. When an app overrides the environment locale, it disagrees with the text on screen.
  init(localizedInClerkUI key: String.LocalizationValue, locale: Locale) {
    var resource = LocalizedStringResource(key, bundle: .atURL(Bundle.module.bundleURL))
    resource.locale = locale
    self.init(localized: resource)
  }

  @MainActor
  var formattedAsPhoneNumberIfPossible: String {
    let partialFormatter = PartialFormatter(utility: .shared, withPrefix: true)
    return partialFormatter.formatPartial(self).nonBreaking
  }

  /// Strict phone number validation using PhoneNumberKit.
  @MainActor
  var isPhoneNumber: Bool {
    PhoneNumberUtility.shared.isValidPhoneNumber(self)
  }

  /// Loose phone number detection using NSDataDetector.
  var looksLikePhoneNumber: Bool {
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue) else {
      return false
    }
    let range = NSRange(startIndex..., in: self)
    let matches = detector.matches(in: self, options: [], range: range)
    return matches.count == 1 && matches.first?.range == range
  }

  func insertion(replacing oldValue: String) -> Substring {
    let old = Array(oldValue)
    let new = Array(self)
    var prefix = 0
    while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] {
      prefix += 1
    }
    var suffix = 0
    while suffix < old.count - prefix, suffix < new.count - prefix,
          old[old.count - 1 - suffix] == new[new.count - 1 - suffix]
    {
      suffix += 1
    }
    return dropFirst(prefix).dropLast(suffix)
  }
}

#endif
