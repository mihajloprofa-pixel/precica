import CoreGraphics

/// Where the wheel opens when the notch panel is open too.
enum WheelPlacement {
    /// The visible wheel with its label, around its centre.
    private static let reach = CGSize(width: 148, height: 178)

    /// The point nearest `location` where the wheel stays on `screen` and
    /// clear of `panel`; just on screen when there's no such place.
    static func centre(near location: CGPoint, clearOf panel: CGRect, on screen: CGRect) -> CGPoint {
        let room = screen.insetBy(dx: reach.width, dy: reach.height)
        guard room.width > 0, room.height > 0 else { return location }
        func inside(_ point: CGPoint) -> CGPoint {
            CGPoint(x: min(max(point.x, room.minX), room.maxX), y: min(max(point.y, room.minY), room.maxY))
        }
        let start = inside(location)
        let blocked = panel.insetBy(dx: -reach.width, dy: -reach.height)
        guard blocked.contains(start) else { return start }
        let below = CGPoint(x: start.x, y: blocked.minY)
        let left = CGPoint(x: blocked.minX, y: start.y)
        let right = CGPoint(x: blocked.maxX, y: start.y)
        return [below, left, right].filter { inside($0) == $0 }
            .min { hypot($0.x - start.x, $0.y - start.y) < hypot($1.x - start.x, $1.y - start.y) } ?? start
    }
}
