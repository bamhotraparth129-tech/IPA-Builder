import SwiftUI
import SceneKit
import UIKit
import AVFoundation
import MultipeerConnectivity

// MARK: - SceneKit View Bridge

struct VoxelSceneView: UIViewRepresentable {
    @ObservedObject var controller: VoxelWorldController

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = controller.scene
        controller.activeSceneView = view
        view.pointOfView = controller.cameraNode
        // The game loop is driven by the coordinator's main-thread display link.
        // Do not attach the ObservableObject controller as a SceneKit delegate.
        view.delegate = nil
        view.isPlaying = true
        view.loops = true
        view.preferredFramesPerSecond = 60
        view.antialiasingMode = .none
        view.rendersContinuously = true
        view.backgroundColor = UIColor(red: 0.53, green: 0.78, blue: 0.98, alpha: 1.0)

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.require(toFail: pan)
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)

        context.coordinator.scnView = view
        context.coordinator.startDisplayLink()
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        uiView.pointOfView = controller.cameraNode
    }

    static func dismantleUIView(_ uiView: SCNView, coordinator: Coordinator) {
        uiView.isPlaying = false
        uiView.delegate = nil
        coordinator.stopDisplayLink()
        if coordinator.controller.activeSceneView === uiView {
            coordinator.controller.activeSceneView = nil
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let controller: VoxelWorldController
        weak var scnView: SCNView?
        private var lastPanPoint: CGPoint?
        private var displayLink: CADisplayLink?

        init(controller: VoxelWorldController) { self.controller = controller }

        func startDisplayLink() {
            guard displayLink == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(tickGameLoop(_:)))
            link.preferredFramesPerSecond = 60
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        func stopDisplayLink() {
            displayLink?.invalidate()
            displayLink = nil
            controller.setMoveInput(forward: 0, strafe: 0)
        }

        @objc private func tickGameLoop(_ link: CADisplayLink) {
            controller.updateGameFrame(atTime: link.timestamp)
        }

        // The SceneKit view sits underneath the SwiftUI HUD. Explicitly reject
        // touches in HUD zones so camera-look and world-tap recognizers cannot
        // steal movement, hotbar, category-strip, or action-button touches.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = gestureRecognizer.view else { return true }
            let point = touch.location(in: view)
            let width = max(view.bounds.width, 1)
            let height = max(view.bounds.height, 1)
            let x = point.x / width
            let y = point.y / height

            // Keep exclusions tight to the actual controls so most of the
            // screen swipes rotate the camera instead of dragging HUD
            // scroll areas (which made the whole button UI slide around).
            let topHUD = y < 0.20
            let bottomHUD = y > 0.80
            let leftMovementPad = x < 0.35 && y > 0.56
            // Match the actual right-hand control column near the screen edge.
            let rightActionPad = x > 0.84 && y > 0.28
            return !(topHUD || bottomHUD || leftMovementPad || rightActionPad)
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            let loc = gesture.location(in: gesture.view)
            switch gesture.state {
            case .began: lastPanPoint = loc
            case .changed:
                if let prev = lastPanPoint {
                    controller.lookDelta(deltaX: Float(loc.x - prev.x), deltaY: Float(loc.y - prev.y))
                }
                lastPanPoint = loc
            default: lastPanPoint = nil
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = scnView else { return }
            controller.handleTap(at: gesture.location(in: view), in: view)
        }
    }
}

