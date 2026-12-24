import CoreGraphics
@testable import DesignSystem
import SwiftUI
import Testing
import UIKit

/// The ceiling a wash is held under: no channel over it, and the hue it had.
@MainActor
struct BrightnessCeilingTests {
    /// Radio Swiss Jazz's yellow, the logo that gave an olive stage.
    private static let swissJazzYellow = ArtworkRGB(red: 0xF7 / 255.0, green: 0xB2 / 255.0, blue: 0x22 / 255.0)

    @Test
    func `a yellow brought under the ceiling is still that yellow`() {
        let held = BrightnessCeiling.held(Self.swissJazzYellow, under: 0.45)

        #expect(abs(held.peak - 0.45) < 0.000_001)
        #expect(abs(hue(of: held) - hue(of: Self.swissJazzYellow)) < 0.01)
        #expect(abs(saturation(of: held) - saturation(of: Self.swissJazzYellow)) < 0.000_001)
        // What clamping each channel by itself did: 41 degrees became 57.
        let clamped = ArtworkRGB(
            red: min(0.45, Self.swissJazzYellow.red),
            green: min(0.45, Self.swissJazzYellow.green),
            blue: min(0.45, Self.swissJazzYellow.blue),
        )
        #expect(hue(of: clamped) - hue(of: Self.swissJazzYellow) > 15)
    }

    @Test
    func `a colour already under the ceiling is left alone`() {
        let navy = ArtworkRGB(red: 0.08, green: 0.12, blue: 0.31)
        #expect(BrightnessCeiling.held(navy, under: 0.45) == navy)
        let black = ArtworkRGB(red: 0, green: 0, blue: 0)
        #expect(BrightnessCeiling.held(black, under: 0.45) == black)
    }

    @Test
    func `white comes down to a grey at the ceiling`() {
        let held = BrightnessCeiling.held(ArtworkRGB(red: 1, green: 1, blue: 1), under: 0.45)
        #expect(abs(held.red - 0.45) < 0.000_001)
        #expect(held.red == held.green && held.green == held.blue)
    }

    @Test
    func `no colour keeps a channel over the ceiling`() {
        let steps = stride(from: 0.0, through: 1.0, by: 0.125)
        for red in steps {
            for green in steps {
                for blue in steps {
                    let held = BrightnessCeiling.held(ArtworkRGB(red: red, green: green, blue: blue), under: 0.6)
                    #expect(held.peak <= 0.6 + 0.000_001)
                }
            }
        }
    }

    @Test
    func `a palette colour is held as its components are`() {
        let held = BrightnessCeiling.held(Color(hue: 0.114, saturation: 0.86, brightness: 0.97), under: 0.45)
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        UIColor(held).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)

        #expect(abs(brightness - 0.45) < 0.005)
        #expect(abs(hue - 0.114) < 0.005)
        #expect(abs(saturation - 0.86) < 0.005)
    }

    @Test
    func `every pixel of a held wash is under the ceiling, and a yellow one is still yellow`() throws {
        // Yellow with a white band, as a logo with lettering is.
        let source = try #require(makeImage(width: 600, height: 600) { context in
            context.setFillColor(UIColor(red: 0xF7 / 255.0, green: 0xB2 / 255.0, blue: 0x22 / 255.0, alpha: 1).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
            context.setFillColor(UIColor.white.cgColor)
            context.fill(CGRect(x: 0, y: 250, width: 600, height: 100))
        })
        let wash = try #require(BrightnessCeiling.wash(from: source, under: 0.6))
        let pixels = try #require(rgbaBytes(of: wash))

        #expect(max(wash.width, wash.height) == BrightnessCeiling.washMaxPixels)
        // Rounded down when written, so nothing is over the ceiling's own byte.
        let limit = UInt8((0.6 * 255).rounded(.down))
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            #expect(pixels[offset] <= limit && pixels[offset + 1] <= limit && pixels[offset + 2] <= limit)
        }
        // The top-left pixel is plain yellow. Saturated first, as the wash
        // always was, which moves this yellow a few degrees towards orange.
        let corner = ArtworkRGB(
            red: Double(pixels[0]) / 255,
            green: Double(pixels[1]) / 255,
            blue: Double(pixels[2]) / 255,
        )
        let saturated = BrightnessCeiling.saturated(Self.swissJazzYellow, by: BrightnessCeiling.washSaturation)
        #expect(abs(corner.peak - 0.6) < 0.01)
        #expect(abs(hue(of: corner) - hue(of: saturated)) < 1.5)
    }

    @Test
    func `a transparent pixel stays transparent`() throws {
        let source = try #require(makeImage(width: 600, height: 600) { context in
            context.setFillColor(UIColor.white.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 600))
        })
        let wash = try #require(BrightnessCeiling.wash(from: source, under: 0.45))
        let pixels = try #require(rgbaBytes(of: wash))
        let lastPixel = pixels.count - 4

        #expect(pixels[3] == 255)
        #expect(pixels[lastPixel + 3] == 0)
        #expect(pixels[lastPixel] == 0 && pixels[lastPixel + 1] == 0 && pixels[lastPixel + 2] == 0)
    }

    // MARK: - Helpers

    private func hue(of color: ArtworkRGB) -> Double {
        var hue: CGFloat = 0
        uiColor(color).getHue(&hue, saturation: nil, brightness: nil, alpha: nil)
        return Double(hue) * 360
    }

    private func saturation(of color: ArtworkRGB) -> Double {
        var saturation: CGFloat = 0
        uiColor(color).getHue(nil, saturation: &saturation, brightness: nil, alpha: nil)
        return Double(saturation)
    }

    private func uiColor(_ color: ArtworkRGB) -> UIColor {
        UIColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
    }

    private func makeImage(width: Int, height: Int, draw: (CGContext) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
              )
        else { return nil }
        draw(context)
        return context.makeImage()
    }

    /// The image's pixels as premultiplied sRGB RGBA, top row first.
    private func rgbaBytes(of image: CGImage) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: buffer.baseAddress,
                      width: image.width,
                      height: image.height,
                      bitsPerComponent: 8,
                      bytesPerRow: image.width * 4,
                      space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
                  )
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        return drawn ? pixels : nil
    }
}
