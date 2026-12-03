import RealityKit
import SwiftUI
import simd

struct AvatarRotationDemoView: View {
    fileprivate static let background = Color(red: 0.97, green: 0.94, blue: 0.91)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isDragging = false
    @State private var scene = AvatarRotationScene()

    var body: some View {
        GeometryReader { geometry in
            let side = max(0, min(440, geometry.size.width - 32, geometry.size.height - 64))

            VStack(spacing: 12) {
                ZStack {
                    Self.background
                    stage.allowsHitTesting(false)
                }
                .frame(width: side, height: side)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 3)
                        .updating($isDragging) { _, dragging, _ in dragging = true }
                        .onChanged { scene.turn(horizontalTravel: $0.translation.width) }
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("坐在地毯上的 3D 角色")
                .accessibilityAction(named: Text("向左转")) { scene.setYaw(-AvatarRotationScene.maximumYaw) }
                .accessibilityAction(named: Text("向右转")) { scene.setYaw(AvatarRotationScene.maximumYaw) }
                .accessibilityAction(named: Text("回正")) { scene.faceForward(animated: !reduceMotion) }

                Text("左右拖动角色，松手回正")
                    .font(.subheadline)
                    .foregroundStyle(Color(red: 0.36, green: 0.29, blue: 0.25))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Self.background.ignoresSafeArea())
        .onChange(of: isDragging) {
            if !isDragging { scene.faceForward(animated: !reduceMotion) }
        }
    }

    @ViewBuilder
    private var stage: some View {
        #if os(iOS)
        AvatarRotationARView(scene: scene)
        #elseif os(visionOS)
        RealityView { content in
            scene.stage.scale = SIMD3(repeating: 0.25)
            scene.stage.position.y = -0.13
            content.add(scene.stage)
        }
        #else
        RealityView { content in
            content.camera = .virtual
            content.add(scene.stage)
            content.add(scene.camera)
        }
        #endif
    }
}

#if os(iOS)
private struct AvatarRotationARView: UIViewRepresentable {
    let scene: AvatarRotationScene

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(UIColor(AvatarRotationDemoView.background))

        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(scene.stage)
        anchor.addChild(scene.camera)
        view.scene.addAnchor(anchor)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {}
}
#endif

private final class AvatarRotationScene {
    static let maximumYaw = Float.pi / 9

    let stage = Entity()
    let camera = PerspectiveCamera()

    private let character = Entity()
    private let sphere = MeshResource.generateSphere(radius: 0.5)
    private var dragStartYaw: Float?
    private var returnAnimation: AnimationPlaybackController?

    init() {
        camera.camera.fieldOfViewInDegrees = 36
        camera.look(at: [0, 0.53, 0], from: [0, 0.95, 2.75], relativeTo: nil)

        addRug()
        stage.addChild(character)
        addSeatedFigure()
        addLight(from: [1.4, 2.5, 2.2], intensity: 1750)
        addLight(from: [-1.6, 1.1, 0.9], intensity: 530)
    }

    func turn(horizontalTravel: CGFloat) {
        if dragStartYaw == nil {
            let orientation = character.orientation
            let y = orientation.imag.y
            dragStartYaw = atan2(2 * orientation.real * y, 1 - 2 * y * y)
        }
        setYaw((dragStartYaw ?? 0) + Float(horizontalTravel) * 0.005)
    }

    func setYaw(_ angle: Float) {
        returnAnimation?.stop()
        returnAnimation = nil
        let yaw = min(Self.maximumYaw, max(-Self.maximumYaw, angle))
        character.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
    }

    func faceForward(animated: Bool) {
        dragStartYaw = nil
        returnAnimation?.stop()
        if animated {
            returnAnimation = character.move(to: .identity, relativeTo: stage, duration: 0.32, timingFunction: .easeOut)
        } else {
            setYaw(0)
        }
    }

    private func addRug() {
        stage.addChild(ellipsoid([1.32, 0.035, 0.87], at: [0, 0.02, 0], using: matte(0.81, 0.70, 0.56)))
        stage.addChild(ellipsoid([0.76, 0.012, 0.52], at: [0, 0.042, 0.025], using: matte(0.73, 0.61, 0.48)))
    }

    private func addSeatedFigure() {
        let skin = matte(0.88, 0.65, 0.49)
        let warmSkin = matte(0.82, 0.54, 0.43)
        let sweater = matte(0.69, 0.31, 0.21)
        let trim = matte(0.60, 0.24, 0.16)
        let trousers = matte(0.28, 0.23, 0.21)
        let socks = matte(0.93, 0.86, 0.74)
        let hair = matte(0.29, 0.16, 0.11)
        let eyes = matte(0.13, 0.08, 0.06)

        character.addChild(ellipsoid([0.49, 0.49, 0.33], at: [0, 0.41, 0], using: sweater))
        character.addChild(ellipsoid([0.44, 0.11, 0.31], at: [0, 0.23, 0.01], using: trim))
        character.addChild(ellipsoid([0.20, 0.095, 0.19], at: [0, 0.63, 0.02], using: trim))
        character.addChild(ellipsoid([0.13, 0.14, 0.13], at: [0, 0.66, 0.024], using: skin))

        for side: Float in [-1, 1] {
            let bentLeg = ellipsoid([0.46, 0.22, 0.29], at: [side * 0.18, 0.16, 0.10], using: trousers)
            bentLeg.orientation = simd_quatf(angle: side * 0.39, axis: [0, 1, 0])
            character.addChild(bentLeg)

            let sock = ellipsoid([0.20, 0.10, 0.15], at: [side * 0.125, 0.105, 0.285], using: socks)
            sock.orientation = simd_quatf(angle: -side * 0.25, axis: [0, 1, 0])
            character.addChild(sock)

            character.addChild(sleeve(from: [side * 0.19, 0.54, 0.006],
                                       to: [side * 0.249, 0.34, 0.095], width: 0.16, using: sweater))
            character.addChild(sleeve(from: [side * 0.245, 0.35, 0.10],
                                       to: [side * 0.083, 0.261, 0.237], width: 0.14, using: sweater))
            character.addChild(ellipsoid([0.114, 0.074, 0.105], at: [side * 0.064, 0.257, 0.251], using: skin))
        }

        character.addChild(ellipsoid([0.464, 0.472, 0.411], at: [0, 0.847, 0.012], using: skin))
        character.addChild(ellipsoid([0.48, 0.348, 0.426], at: [0, 0.945, -0.055], using: hair))
        character.addChild(ellipsoid([0.26, 0.12, 0.144], at: [-0.082, 1.018, 0.107], using: hair))
        character.addChild(ellipsoid([0.237, 0.152, 0.164], at: [0.086, 1.021, 0.092], using: hair))

        for side: Float in [-1, 1] {
            character.addChild(ellipsoid([0.077, 0.112, 0.071], at: [side * 0.218, 0.847, 0.008], using: skin))
            character.addChild(ellipsoid([0.045, 0.061, 0.027], at: [side * 0.084, 0.87, 0.195], using: eyes))
            character.addChild(ellipsoid([0.066, 0.025, 0.05], at: [side * 0.088, 0.923, 0.174], using: hair))
            let cheek = ellipsoid([0.069, 0.039, 0.021], at: [side * 0.137, 0.812, 0.173], using: warmSkin)
            cheek.orientation = simd_quatf(angle: side * 0.41, axis: [0, 1, 0])
            character.addChild(cheek)
        }
        character.addChild(ellipsoid([0.074, 0.056, 0.067], at: [0, 0.827, 0.212], using: skin))
        character.addChild(ellipsoid([0.066, 0.018, 0.014], at: [0, 0.771, 0.207], using: matte(0.51, 0.25, 0.20)))
    }

    private func sleeve(from: SIMD3<Float>, to: SIMD3<Float>, width: Float, using material: SimpleMaterial) -> ModelEntity {
        let direction = to - from
        let sleeve = ellipsoid([width, simd_length(direction) + width * 0.6, width], at: (from + to) / 2, using: material)
        sleeve.orientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(direction))
        return sleeve
    }

    private func ellipsoid(_ scale: SIMD3<Float>, at position: SIMD3<Float>, using material: SimpleMaterial) -> ModelEntity {
        let entity = ModelEntity(mesh: sphere, materials: [material])
        entity.position = position
        entity.scale = scale
        return entity
    }

    private func matte(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> SimpleMaterial {
        SimpleMaterial(color: .init(red: red, green: green, blue: blue, alpha: 1), roughness: 0.8, isMetallic: false)
    }

    private func addLight(from position: SIMD3<Float>, intensity: Float) {
        let light = DirectionalLight()
        light.light.intensity = intensity
        light.look(at: [0, 0.42, 0], from: position, relativeTo: nil)
        stage.addChild(light)
    }
}
