import SwiftUI

/// Moves a question from the input, where it was typed, to its place in the chat.
struct Flight: ViewModifier, Animatable {
    /// The space between a bubble's edge and its text.
    static let bubblePadding = CGSize(width: 12, height: 7)

    /// 0 is at the input, and 1 is in the chat.
    var progress = 1.0
    /// Where the text was, measured from the bottom left of the box, because the top moves up during the flight.
    var start = CGPoint.zero
    /// How much bigger the text was there.
    var startScale = 1.0

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.visualEffect { [progress, start, startScale] bubble, geometry in
            // The place in the chat is read again for each frame, because the chat may be scrolling to it.
            let place = geometry.frame(in: .named(BoxView.space)).origin
            let boxHeight = geometry.bounds(of: .named(BoxView.space))?.height ?? 0
            let remaining = 1 - progress
            return bubble
                .scaleEffect(1 + (startScale - 1) * remaining, anchor: .topLeading)
                .offset(
                    x: (start.x - Self.bubblePadding.width * startScale - place.x) * remaining,
                    y: (boxHeight + start.y - Self.bubblePadding.height * startScale - place.y) * remaining
                )
        }
    }
}

extension View {
    /// For what would be in the way of a flying question. It leaves at once and comes back as the question lands.
    func followsFlight(_ flight: Flight) -> some View {
        animation(flight.progress == 0 ? nil : Motion.fading.delay(Motion.scroll - Motion.fade), value: flight.progress)
    }
}

/// Turns a question into glass on its way, and back into a plain bubble as it lands.
struct FlightGlass: ViewModifier, Animatable {
    var animatableData: Double

    func body(content: Content) -> some View {
        content.background {
            if animatableData < FlightRoom.end {
                Color.clear
                    .glassEffect(.regular, in: .rect(cornerRadius: 15))
                    // Nothing at the start, because the question is still text in the input.
                    .opacity(max(0, 4 * animatableData * (1 - animatableData)))
            }
        }
    }
}

/// Lets a flying question be seen outside the chat's scroll view. Only during the flight, or hidden text
/// below the input would react to the mouse.
struct FlightRoom: ViewModifier, Animatable {
    /// A spring passes 1 and comes back, so the flight counts as over slightly earlier.
    static let end = 0.99
    var animatableData: Double

    func body(content: Content) -> some View { content.scrollClipDisabled(animatableData < Self.end) }
}

/// Does the same for the chat's mask, because a question starts over the input, below the chat. The edge jumps,
/// because an animated mask lags behind a growing box and cuts the question.
struct MaskRoom: ViewModifier, Animatable {
    var animatableData: Double
    let height: CGFloat

    func body(content: Content) -> some View { content.padding(.bottom, animatableData < FlightRoom.end ? -height : 0) }
}

/// Keeps the input's prompt from showing through a question that starts on top of it. Typed text always shows.
struct PromptFade: ViewModifier, Animatable {
    var animatableData: Double
    let isEmpty: Bool

    func body(content: Content) -> some View { content.opacity(isEmpty ? animatableData : 1) }
}
