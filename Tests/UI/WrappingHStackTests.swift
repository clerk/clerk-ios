#if os(iOS) || os(macOS)

@testable import ClerkKitUI
import SwiftUI
import Testing

@MainActor
struct WrappingHStackTests {
  @Test
  func aSubviewWiderThanTheRowIsGivenTheRowWidth() {
    let size = fittingSize(width: 200) {
      Color.clear.frame(idealWidth: 400, idealHeight: 20)
    }

    #expect(size.width == 200)
    #expect(size.height == 20)
  }

  @Test
  func textWiderThanTheRowWrapsInsteadOfWideningTheRow() {
    let size = fittingSize(width: 200) {
      Text(String(repeating: "wide ", count: 40))
    }

    #expect(size.width <= 200)
    #expect(size.height > fittingSize(width: 200) { Text("wide") }.height)
  }

  @Test
  func subviewsThatFitKeepTheirWidthAndWrapOntoNewRows() {
    let size = fittingSize(width: 200) {
      Color.clear.frame(width: 120, height: 20)
      Color.clear.frame(width: 120, height: 20)
    }

    #expect(size.width == 120)
    #expect(size.height == 48)
  }

  private func fittingSize(width: CGFloat, @ViewBuilder content: () -> some View) -> CGSize {
    let renderer = ImageRenderer(content: WrappingHStack(alignment: .leading).callAsFunction(content))
    renderer.proposedSize = ProposedViewSize(width: width, height: nil)
    var size = CGSize.zero
    renderer.render { renderedSize, _ in
      size = renderedSize
    }
    return size
  }
}

#endif
