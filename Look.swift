import CoreImage
import CoreImage.CIFilterBuiltins

enum ColorFilter: String, CaseIterable, Identifiable {
    case neutral = "Neutral", orange = "Orange", red = "Red", green = "Green"
    var id: Self { self }
    var mix: CIVector {
        switch self {
        case .neutral: return CIVector(x: 0.30, y: 0.59, z: 0.11, w: 0)
        case .orange:  return CIVector(x: 0.55, y: 0.40, z: 0.05, w: 0)
        case .red:     return CIVector(x: 0.70, y: 0.25, z: 0.05, w: 0)
        case .green:   return CIVector(x: 0.20, y: 0.70, z: 0.10, w: 0)
        }
    }
}

enum Crop: String, CaseIterable, Identifiable {
    case full = "3:4", square = "1:1", portrait = "4:5", classic = "2:3", tall = "9:16"
    var id: Self { self }
    var ratio: CGFloat {   // width / height
        switch self {
        case .full: return 3.0 / 4
        case .square: return 1
        case .portrait: return 4.0 / 5
        case .classic: return 2.0 / 3
        case .tall: return 9.0 / 16
        }
    }
}

enum Blend: String, CaseIterable, Identifiable {
    case average = "Average", screen = "Screen"
    var id: Self { self }
}

struct Look {
    var filter = ColorFilter.neutral
    var crop = Crop.full
    var blend = Blend.average
    var contrast: Float = 1
    var shadows: Float = 0
    var highlights: Float = 1

    func apply(to input: CIImage) -> CIImage {
        let e = input.extent
        var w = e.width, h = e.height
        if w / h > crop.ratio { w = h * crop.ratio } else { h = w / crop.ratio }
        let rect = CGRect(x: e.midX - w / 2, y: e.midY - h / 2, width: w, height: h).integral
        let image = input.cropped(to: rect)
            .transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))

        let mono = CIFilter.colorMatrix()
        mono.inputImage = image
        mono.rVector = filter.mix
        mono.gVector = filter.mix
        mono.bVector = filter.mix

        let tone = CIFilter.highlightShadowAdjust()
        tone.inputImage = mono.outputImage
        tone.shadowAmount = shadows
        tone.highlightAmount = highlights

        let color = CIFilter.colorControls()
        color.inputImage = tone.outputImage
        color.contrast = contrast
        return (color.outputImage ?? image).cropped(to: image.extent)
    }

    func combine(_ first: CIImage, _ second: CIImage) -> CIImage {
        let a = first.transformed(by: CGAffineTransform(
            scaleX: second.extent.width / first.extent.width,
            y: second.extent.height / first.extent.height))
        let out: CIImage?
        switch blend {
        case .average:
            let f = CIFilter.dissolveTransition()
            f.inputImage = a
            f.targetImage = second
            f.time = 0.5
            out = f.outputImage
        case .screen:
            let f = CIFilter.screenBlendMode()
            f.inputImage = a
            f.backgroundImage = second
            out = f.outputImage
        }
        return (out ?? second).cropped(to: second.extent)
    }
}
