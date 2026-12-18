import Foundation

private final class FeedbackCanvas: WindowSurface {
    let bounds = CGRect(x:20,y:40,width:400,height:300)
    var gestureFailure: String?
    var clicks = [Int]()
    func hit(_ point: CGPoint) -> Int? { bounds.contains(point) ? 1 : nil }
    func same(_ a: Int, _ b: Int) -> Bool { a == b }
    func kind(_ element: Int) -> WidgetKind { .canvas }
    func press(_ element: Int) -> Bool { false }
    func select(_ element: Int, from: CGPoint, to: CGPoint, caret:TextCaret) -> Bool { false }
    func edit(_ element: Int, input: WindowInput, caret:TextCaret) -> Bool { false }
    func adjust(_ element: Int, to point: CGPoint) -> Bool { false }
    func scroll(_ element: Int, at: CGPoint, amount: Int) -> Bool { gestureFailure == nil }
    func gesture(_ element: Int, points: [CGPoint], clicks: Int) -> Bool {
        self.clicks.append(clicks)
        return gestureFailure == nil
    }
}

func gestureFeedbackChecks() {
    let surface = FeedbackCanvas()
    let controller = WindowInteraction<FeedbackCanvas>()
    let p = CGPoint(x:0.5,y:0.5)
    func send(_ input: WindowInput) -> String? { controller.apply(input,by:1,to:surface) }
    func click(_ failure: String? = nil) -> String? {
        surface.gestureFailure = failure
        return send(.down(p)) ?? send(.up(p))
    }

    let denied = click("This point is covered.")
    let retry = click()
    let deniedDouble = click("The window lost focus.")
    let next = click()
    require(denied == "This point is covered." && deniedDouble == "The window lost focus.",
            "Canvas clicks report the specific host refusal")
    require(retry == nil && next == nil && surface.clicks == [1,1,2,1],
            "A rejected click cannot turn a retry into a double-click")
    require(send(.down(p)) == nil && send(.reset) == nil && send(.up(p)) == nil && surface.clicks.count == 4,
            "Reset cancels a pending canvas click")
    require(click() == nil && surface.clicks.last == 1,"Reset clears the previous tap")

    surface.gestureFailure = "Scrolling needs focus."
    require(send(.wheel(p,1)) == "Scrolling needs focus.","Scroll reports the specific host refusal")
    surface.gestureFailure = nil
    require(send(.wheel(p,-1)) == nil,"Successful scrolling clears feedback")
}
