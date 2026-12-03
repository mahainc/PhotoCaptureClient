import CoreGraphics

extension CGSize {
    /// The largest rectangle `widthToHeight` times as wide as it is tall that fits in this size, centred.
    func centredRect(widthToHeight: Double) -> CGRect {
        let isWiderThanShape = width / height > widthToHeight
        let fitted =
            isWiderThanShape
            ? CGSize(width: height * widthToHeight, height: height)
            : CGSize(width: width, height: width / widthToHeight)
        let origin = CGPoint(x: (width - fitted.width) / 2, y: (height - fitted.height) / 2)
        return CGRect(origin: origin, size: fitted)
    }

    /// The width-to-height of a shape `longToShort` long held the way this size is: lying down when it is
    /// at least as wide as tall, standing up otherwise.
    func widthToHeight(holding longToShort: Double) -> Double {
        width >= height ? longToShort : 1 / longToShort
    }
}
