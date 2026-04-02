import Cocoa

final class FloatingPanel: NSPanel {
    private let waveformView = WaveformView()
    private let textLabel = NSTextField(labelWithString: "")
    private let containerView = NSVisualEffectView()
    private var textWidthConstraint: NSLayoutConstraint!

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 56),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )

        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true

        setupUI()
    }

    private func setupUI() {
        containerView.material = .hudWindow
        containerView.blendingMode = .behindWindow
        containerView.state = .active
        containerView.wantsLayer = true
        containerView.layer?.cornerRadius = 28
        containerView.layer?.masksToBounds = true

        contentView = containerView

        waveformView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(waveformView)

        textLabel.translatesAutoresizingMaskIntoConstraints = false
        textLabel.font = .systemFont(ofSize: 14, weight: .medium)
        textLabel.textColor = .labelColor
        textLabel.lineBreakMode = .byTruncatingTail
        textLabel.maximumNumberOfLines = 1
        textLabel.cell?.truncatesLastVisibleLine = true
        containerView.addSubview(textLabel)

        textWidthConstraint = textLabel.widthAnchor.constraint(equalToConstant: 160)
        textWidthConstraint.priority = .defaultHigh

        NSLayoutConstraint.activate([
            waveformView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 16),
            waveformView.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            waveformView.widthAnchor.constraint(equalToConstant: 44),
            waveformView.heightAnchor.constraint(equalToConstant: 32),

            textLabel.leadingAnchor.constraint(equalTo: waveformView.trailingAnchor, constant: 8),
            textLabel.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -16),
            textLabel.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),

            textWidthConstraint,
            textLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 160),
            textLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
        ])
    }

    func updateText(_ text: String) {
        textLabel.stringValue = text
        let intrinsicWidth = textLabel.intrinsicContentSize.width
        let targetWidth = min(max(intrinsicWidth, 160), 560)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            textWidthConstraint.animator().constant = targetWidth
        }
        let panelWidth = 16 + 44 + 8 + targetWidth + 16
        let frame = self.frame
        let newFrame = NSRect(
            x: frame.midX - panelWidth / 2,
            y: frame.origin.y,
            width: panelWidth,
            height: 56
        )
        setFrame(newFrame, display: true, animate: true)
    }

    func showProcessing() {
        textLabel.stringValue = "正在優化⋯"
        startBreathingAnimation()
    }

    private var rmsLogCounter = 0

    func updateRMS(_ rms: Float) {
        rmsLogCounter += 1
        if rmsLogCounter % 50 == 1 {
            debugLog("[VoiceInput] RMS: \(rms)")
        }
        waveformView.updateRMS(rms)
    }

    func showPanel() {
        guard let screen = currentScreen() else { return }
        let screenFrame = screen.visibleFrame
        let panelWidth: CGFloat = 240
        let x = screenFrame.midX - panelWidth / 2
        let y = screenFrame.origin.y + 80

        setFrame(NSRect(x: x, y: y, width: panelWidth, height: 56), display: true)
        alphaValue = 0
        setIsVisible(true)

        containerView.layer?.setAffineTransform(CGAffineTransform(scaleX: 0.8, y: 0.8))

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.5, 1.8, 0.6, 1.0)
            self.animator().alphaValue = 1.0
            self.containerView.layer?.setAffineTransform(.identity)
        }
    }

    func dismissPanel(completion: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.animator().alphaValue = 0
            self.containerView.layer?.setAffineTransform(CGAffineTransform(scaleX: 0.85, y: 0.85))
        }, completionHandler: { [weak self] in
            self?.orderOut(nil)
            self?.stopBreathingAnimation()
            self?.containerView.layer?.setAffineTransform(.identity)
            self?.waveformView.reset()
            completion?()
        })
    }

    private var breathingTimer: Timer?

    private func startBreathingAnimation() {
        var increasing = false
        breathingTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let alpha = self.textLabel.alphaValue
            if alpha <= 0.4 { increasing = true }
            if alpha >= 1.0 { increasing = false }
            self.textLabel.alphaValue = increasing ? alpha + 0.03 : alpha - 0.03
        }
    }

    private func stopBreathingAnimation() {
        breathingTimer?.invalidate()
        breathingTimer = nil
        textLabel.alphaValue = 1.0
    }

    private func currentScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) } ?? NSScreen.main
    }
}

// MARK: - WaveformView

final class WaveformView: NSView {
    private let barCount = 5
    private let barWidth: CGFloat = 4
    private let barSpacing: CGFloat = 4
    private let barCornerRadius: CGFloat = 2
    private let weights: [Float] = [0.5, 0.8, 1.0, 0.75, 0.55]
    private let minHeight: CGFloat = 4
    private let maxHeight: CGFloat = 32
    private let attackCoeff: Float = 0.4
    private let releaseCoeff: Float = 0.15

    private var barLayers: [CALayer] = []
    private var smoothedLevels: [Float] = [0, 0, 0, 0, 0]
    private var displayLink: CVDisplayLink?

    private var currentRMS: Float = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setupBars()
        startDisplayLink()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        stopDisplayLink()
    }

    private func setupBars() {
        let accentColor = NSColor.controlAccentColor.cgColor
        for _ in 0..<barCount {
            let layer = CALayer()
            layer.backgroundColor = accentColor
            layer.cornerRadius = barCornerRadius
            self.layer?.addSublayer(layer)
            barLayers.append(layer)
        }
    }

    func updateRMS(_ rms: Float) {
        currentRMS = rms
    }

    func reset() {
        currentRMS = 0
        smoothedLevels = [0, 0, 0, 0, 0]
        updateBarFrames()
    }

    private func startDisplayLink() {
        CVDisplayLinkCreateWithActiveCGDisplays(&displayLink)
        guard let displayLink = displayLink else { return }

        let callback: CVDisplayLinkOutputCallback = { _, _, _, _, _, userInfo -> CVReturn in
            guard let userInfo = userInfo else { return kCVReturnSuccess }
            let view = Unmanaged<WaveformView>.fromOpaque(userInfo).takeUnretainedValue()
            DispatchQueue.main.async { view.tick() }
            return kCVReturnSuccess
        }

        CVDisplayLinkSetOutputCallback(displayLink, callback, Unmanaged.passUnretained(self).toOpaque())
        CVDisplayLinkStart(displayLink)
    }

    private func stopDisplayLink() {
        guard let displayLink = displayLink else { return }
        CVDisplayLinkStop(displayLink)
        self.displayLink = nil
    }

    private func tick() {
        let rms = currentRMS
        for i in 0..<barCount {
            let target = rms * weights[i]
            let jitter = Float.random(in: -0.04...0.04)
            let targetWithJitter = max(0, target + target * jitter)

            let coeff = targetWithJitter > smoothedLevels[i] ? attackCoeff : releaseCoeff
            smoothedLevels[i] += coeff * (targetWithJitter - smoothedLevels[i])
        }
        updateBarFrames()
    }

    private func updateBarFrames() {
        let totalWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barSpacing
        let startX = (bounds.width - totalWidth) / 2

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<barCount {
            let normalized = CGFloat(min(smoothedLevels[i] * 5, 1.0))
            let height = minHeight + normalized * (maxHeight - minHeight)
            let x = startX + CGFloat(i) * (barWidth + barSpacing)
            let y = (bounds.height - height) / 2
            barLayers[i].frame = CGRect(x: x, y: y, width: barWidth, height: height)
        }
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        updateBarFrames()
    }
}
