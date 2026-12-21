import CoreGraphics

extension CGFloat {
	internal var appIconCornerRadius: CGFloat {
		if #available(iOS 26, *) {
			return self * 0.2677
		}
		return self * 0.2337
	}
}
