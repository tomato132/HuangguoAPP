import AVFoundation
import AVKit
import UIKit

@MainActor
final class NativePlayerViewController: AVPlayerViewController {
    private let repository: SiteRepository
    private let store: AppStore
    private let payload: JSONObject
    private let isFeed: Bool
    private var currentIndex: Int
    private var feedItems: JSONArray = []
    private var currentItem: JSONObject = [:]
    private var episodes: JSONArray = []
    private var currentEpisode = 1
    private var currentInfo: JSONObject = [:]
    private var sourceTask: Task<Void, Never>?
    private var progressTimer: Timer?
    private var lastSave = Date.distantPast
    private var playbackSpeed: Float = 1
    private var wasPlayingBeforeBackground = false

    private let loading = UIActivityIndicatorView(style: .large)
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let speedButton = UIButton(type: .system)
    private let episodeButton = UIButton(type: .system)
    private let bookmarkButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)

    init(repository: SiteRepository, store: AppStore, payload: JSONObject, isFeed: Bool, startIndex: Int) {
        self.repository = repository
        self.store = store
        self.payload = payload
        self.isFeed = isFeed
        self.currentIndex = max(0, startIndex)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        showsPlaybackControls = true
        entersFullScreenWhenPlaybackBegins = false
        exitsFullScreenWhenPlaybackEnds = false
        setupOverlay()
        setupLifecycle()
        if isFeed {
            feedItems = JSONSupport.array(payload["items"])
            if currentIndex >= feedItems.count { currentIndex = 0 }
            currentItem = JSONSupport.object(feedItems.indices.contains(currentIndex) ? feedItems[currentIndex] : nil)
        } else {
            currentItem = JSONSupport.object(payload["item"])
            episodes = JSONSupport.array(payload["episodes"])
            if episodes.isEmpty { episodes = JSONSupport.array(JSONSupport.object(payload["detail"])["episodes"]) }
            currentEpisode = max(1, JSONSupport.int(payload["episode"], default: 1))
        }
        episodeButton.isHidden = episodes.isEmpty
        updateBookmark()
        loadCurrent()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.saveProgressIfNeeded()
            }
        }
    }

    private func setupOverlay() {
        loading.color = .white
        loading.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(loading)
        NSLayoutConstraint.activate([
            loading.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loading.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        loading.startAnimating()

        titleLabel.textColor = .white
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.numberOfLines = 2
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.accessibilityLabel = "关闭播放"
        closeButton.addTarget(self, action: #selector(close), for: .touchUpInside)
        speedButton.setTitle("1.0×", for: .normal)
        speedButton.addTarget(self, action: #selector(chooseSpeed), for: .touchUpInside)
        episodeButton.setTitle("选集", for: .normal)
        episodeButton.addTarget(self, action: #selector(chooseEpisode), for: .touchUpInside)
        bookmarkButton.addTarget(self, action: #selector(toggleBookmark), for: .touchUpInside)

        let buttons = [closeButton, speedButton, episodeButton, bookmarkButton]
        for button in buttons {
            button.tintColor = .white
            button.titleLabel?.font = .preferredFont(forTextStyle: .headline)
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
            button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        }
        let top = UIStackView(arrangedSubviews: [closeButton, titleLabel, speedButton, episodeButton, bookmarkButton])
        top.axis = .horizontal
        top.alignment = .center
        top.spacing = 6
        top.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)
        NSLayoutConstraint.activate([
            top.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            top.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            top.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            top.heightAnchor.constraint(equalToConstant: 48)
        ])

        messageLabel.textColor = .white
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.font = .preferredFont(forTextStyle: .body)
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(messageLabel)
        NSLayoutConstraint.activate([
            messageLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            messageLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 28),
            messageLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -28)
        ])

        if isFeed {
            let up = UISwipeGestureRecognizer(target: self, action: #selector(nextItem))
            up.direction = .up
            let down = UISwipeGestureRecognizer(target: self, action: #selector(previousItem))
            down.direction = .down
            view.addGestureRecognizer(up)
            view.addGestureRecognizer(down)
        }
    }

    private func setupLifecycle() {
        NotificationCenter.default.addObserver(self, selector: #selector(playbackEnded(_:)),
                                               name: .AVPlayerItemDidPlayToEndTime, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(playbackFailed(_:)),
                                               name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(background), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(foreground), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    private func loadCurrent() {
        let id = JSONSupport.string(currentItem["id"])
        guard !id.isEmpty else {
            messageLabel.text = "没有影片信息"
            return
        }
        let episodeURL = episodeURLForCurrent()
        sourceTask?.cancel()
        loading.startAnimating()
        messageLabel.text = ""
        titleLabel.text = JSONSupport.string(currentItem["title"])
        sourceTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await self.repository.execute(action: "episode", args: [
                    "id": id, "episode": self.currentEpisode, "url": episodeURL
                ]) as! JSONObject
                if Task.isCancelled { return }
                self.currentInfo = result
                self.play(result)
            } catch {
                if Task.isCancelled { return }
                self.loading.stopAnimating()
                self.messageLabel.text = error.localizedDescription
            }
        }
    }

    private func episodeURLForCurrent() -> String {
        for case let episode as JSONObject in episodes {
            if JSONSupport.int(episode["number"]) == currentEpisode { return JSONSupport.string(episode["url"]) }
        }
        return ""
    }

    private func play(_ info: JSONObject) {
        guard let url = URL(string: JSONSupport.string(info["source"])) else {
            messageLabel.text = "播放地址无效"
            return
        }
        var headers = repository.profile.headers()
        if let origin = JSONSupport.string(info["origin"]).nilIfEmpty { headers["Referer"] = origin }
        let authKey = JSONSupport.string(info["cdnAuthKey"])
        let authValue = JSONSupport.string(info["cdnAuthValue"])
        if !authKey.isEmpty && !authValue.isEmpty { headers[authKey] = authValue }
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        player = AVPlayer(playerItem: item)
        player?.defaultRate = playbackSpeed
        player?.playImmediately(atRate: playbackSpeed)
        loading.stopAnimating()
        titleLabel.text = JSONSupport.string(info["title"], default: JSONSupport.string(currentItem["title"]))
        restoreProgress()
        updateBookmark()
    }

    private func restoreProgress() {
        let id = JSONSupport.string(currentItem["id"])
        guard let saved = store.getProgress(id: id, episode: currentEpisode),
              !JSONSupport.bool(saved["completed"]) else { return }
        let milliseconds = JSONSupport.int(saved["position"])
        guard milliseconds > 5000 else { return }
        player?.seek(to: CMTime(value: CMTimeValue(milliseconds), timescale: 1000))
    }

    private func saveProgressIfNeeded(force: Bool = false) {
        guard let player, let durationValue = player.currentItem?.duration else { return }
        let duration = CMTimeGetSeconds(durationValue)
        let position = CMTimeGetSeconds(player.currentTime())
        guard duration.isFinite, duration > 0, position.isFinite else { return }
        if !force && Date().timeIntervalSince(lastSave) < 5 { return }
        lastSave = Date()
        let completed = position >= duration * 0.97
        var input = currentItem
        input["episode"] = currentEpisode
        input["position"] = Int(position * 1000)
        input["duration"] = Int(duration * 1000)
        input["completed"] = completed
        if !JSONSupport.string(currentInfo["title"]).isEmpty { input["title"] = currentInfo["title"] }
        try? store.recordProgress(input)
    }

    private func updateBookmark() {
        let saved = store.hasBookmark(JSONSupport.string(currentItem["id"]))
        bookmarkButton.setImage(UIImage(systemName: saved ? "heart.fill" : "heart"), for: .normal)
        bookmarkButton.accessibilityLabel = saved ? "取消收藏" : "收藏"
    }

    @objc private func toggleBookmark() {
        _ = try? store.toggleBookmark(currentItem)
        updateBookmark()
    }

    @objc private func chooseSpeed() {
        let alert = UIAlertController(title: "播放速度", message: nil, preferredStyle: .actionSheet)
        for value in [0.75, 1.0, 1.25, 1.5, 2.0] {
            alert.addAction(UIAlertAction(title: "\(value)×", style: .default) { [weak self] _ in
                guard let self else { return }
                self.playbackSpeed = Float(value)
                self.speedButton.setTitle("\(value)×", for: .normal)
                self.player?.defaultRate = self.playbackSpeed
                if self.player?.timeControlStatus == .playing { self.player?.rate = self.playbackSpeed }
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func chooseEpisode() {
        let alert = UIAlertController(title: "选择剧集", message: nil, preferredStyle: .actionSheet)
        for case let episode as JSONObject in episodes {
            let number = JSONSupport.int(episode["number"])
            alert.addAction(UIAlertAction(title: "第 \(number) 集", style: .default) { [weak self] _ in
                guard let self else { return }
                self.saveProgressIfNeeded(force: true)
                self.currentEpisode = number
                self.loadCurrent()
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func nextItem() {
        saveProgressIfNeeded(force: true)
        if isFeed {
            guard currentIndex + 1 < feedItems.count else { return }
            currentIndex += 1
            currentItem = JSONSupport.object(feedItems[currentIndex])
            currentEpisode = 1
            updateBookmark()
            loadCurrent()
        } else {
            currentEpisode += 1
            loadCurrent()
        }
    }

    @objc private func previousItem() {
        guard isFeed, currentIndex > 0 else { return }
        saveProgressIfNeeded(force: true)
        currentIndex -= 1
        currentItem = JSONSupport.object(feedItems[currentIndex])
        currentEpisode = 1
        updateBookmark()
        loadCurrent()
    }

    @objc private func playbackEnded(_ notification: Notification) {
        saveProgressIfNeeded(force: true)
        if isFeed && currentIndex + 1 < feedItems.count { nextItem() }
    }

    @objc private func playbackFailed(_ notification: Notification) {
        messageLabel.text = "播放失败，请重试或切换剧集"
        loading.stopAnimating()
    }

    @objc private func background() {
        wasPlayingBeforeBackground = player?.timeControlStatus == .playing
        player?.pause()
        saveProgressIfNeeded(force: true)
    }

    @objc private func foreground() {
        if wasPlayingBeforeBackground { player?.playImmediately(atRate: playbackSpeed) }
    }

    @objc private func close() {
        saveProgressIfNeeded(force: true)
        dismiss(animated: true)
    }

    deinit {
        sourceTask?.cancel()
        progressTimer?.invalidate()
        player?.pause()
        NotificationCenter.default.removeObserver(self)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
