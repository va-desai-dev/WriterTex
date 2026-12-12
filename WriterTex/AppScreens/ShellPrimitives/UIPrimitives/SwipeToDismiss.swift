import SwiftUI
import AppKit


struct MacOSDismissActionModifier: ViewModifier {
    let onDismiss: () -> Void

    @State private var dragOffset: CGFloat = 0
    @State private var isHovering = false
    @State private var isSwiping = false
    @State private var eventMonitor: Any?

    private let dismissThreshold: CGFloat = 120
    private let offscreenWidth: CGFloat = 400

    func body(content: Content) -> some View {
        content
            .offset(x: max(0, dragOffset))
            .opacity(max(0.1, 1.0 - Double(max(0, dragOffset) / dismissThreshold)))
            .onHover { hovering in
                isHovering = hovering
            }
            // Click-and-drag support for mouse users
            .gesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { value in
                        dragOffset = value.translation.width
                    }
                    .onEnded { value in
                        if value.translation.width > dismissThreshold || value.predictedEndTranslation.width > dismissThreshold {
                            completeDismiss()
                        } else {
                            snapBack()
                        }
                    }
            )
            .onAppear {
                setupNativeSwipeMonitor()
            }
            .onDisappear {
                if let monitor = eventMonitor {
                    NSEvent.removeMonitor(monitor)
                    eventMonitor = nil
                }
            }
    }

    private func setupNativeSwipeMonitor() {
        guard eventMonitor == nil else { return }

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            // Consume remaining events once a swipe is active
            if isSwiping { return nil }

            // Wait until fingers actually move horizontally (.changed) while hovering
            guard isHovering,
                  event.phase == .changed,
                  abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY),
                  abs(event.scrollingDeltaX) > 1
            else {
                return event
            }


            let isSwipingLeft = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX > 0 : event.scrollingDeltaX < 0

            guard isSwipingLeft else { return event }

            isSwiping = true

            // Native Notification Center / Safari fluid swipe tracker
            event.trackSwipeEvent(
                options: [.lockDirection, .clampGestureAmount],
                dampenAmountThresholdMin: -1,
                max: 1
            ) { gestureAmount, phase, isComplete, _ in
                let progress = abs(gestureAmount)

                switch phase {
                case .began, .changed:
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        dragOffset = progress * dismissThreshold * 1.5
                    }

                case .ended:
                        if progress >= 0.35 {
                        completeDismiss()
                    } else {
                        snapBack()
                    }

                case .cancelled:
                    snapBack()

                default:
                    break
                }

                if isComplete {
                    isSwiping = false
                }
            }

            return nil
        }
    }

    private func completeDismiss() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            dragOffset = offscreenWidth
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            onDismiss()
        }
    }

    private func snapBack() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            dragOffset = 0
        }
    }
}



extension View {
    /// Slides the view offscreen when swiped right, then calls `onDismiss` so the owner can remove it.
    func macOSSwipeToDismiss(onDismiss: @escaping () -> Void) -> some View {
        self.modifier(MacOSDismissActionModifier(onDismiss: onDismiss))
    }
}
