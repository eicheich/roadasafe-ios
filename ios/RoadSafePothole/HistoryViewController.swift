import UIKit

final class HistoryViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let scopeControl = UISegmentedControl(items: ["Perangkat Ini", "Semua Perangkat"])
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let refreshControl = UIRefreshControl()
    private let emptyLabel = UILabel()

    private var reports: [ReportItem] = []
    private var userDeviceIds: Set<String> = [AuthStore.deviceId]

    private static let thumbCache = NSCache<NSString, UIImage>()
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let displayDate: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d MMM, HH:mm"
        return f
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light
        title = "Riwayat"
        view.backgroundColor = .systemGroupedBackground

        scopeControl.selectedSegmentIndex = 0
        scopeControl.addTarget(self, action: #selector(scopeChanged), for: .valueChanged)
        scopeControl.translatesAutoresizingMaskIntoConstraints = false

        tableView.backgroundColor = .systemGroupedBackground
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 86
        tableView.register(ReportCell.self, forCellReuseIdentifier: ReportCell.reuseId)
        tableView.translatesAutoresizingMaskIntoConstraints = false

        refreshControl.tintColor = .systemBlue
        refreshControl.addTarget(self, action: #selector(reloadData), for: .valueChanged)
        tableView.refreshControl = refreshControl

        emptyLabel.text = "Belum ada laporan dari perangkat ini.\nTarik ke bawah untuk memuat ulang."
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.font = .systemFont(ofSize: 15)
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        tableView.backgroundView = emptyLabel

        view.addSubview(scopeControl)
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            scopeControl.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            scopeControl.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            scopeControl.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),

            tableView.topAnchor.constraint(equalTo: scopeControl.bottomAnchor, constant: 8),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadData()
    }

    @objc private func scopeChanged() {
        reloadData()
    }

    @objc private func reloadData() {
        if !refreshControl.isRefreshing {
            refreshControl.beginRefreshing()
        }
        if scopeControl.selectedSegmentIndex == 0 {
            AuthStore.fetchReports(deviceId: AuthStore.deviceId, limit: 50) { [weak self] result in
                self?.handleReportsResult(result, filterByUserDevices: false)
            }
        } else {
            AuthStore.fetchDevices { [weak self] devRes in
                guard let self = self else { return }
                if case .success(let devices) = devRes, !devices.isEmpty {
                    self.userDeviceIds = Set(devices.map { $0.id })
                    self.userDeviceIds.insert(AuthStore.deviceId)
                }
                AuthStore.fetchReports(deviceId: nil, limit: 100) { [weak self] repRes in
                    self?.handleReportsResult(repRes, filterByUserDevices: true)
                }
            }
        }
    }

    private func handleReportsResult(_ result: Result<[ReportItem], Error>, filterByUserDevices: Bool) {
        refreshControl.endRefreshing()
        switch result {
        case .success(let items):
            if filterByUserDevices {
                reports = items.filter { item in
                    guard let did = item.device_id else { return false }
                    return userDeviceIds.contains(did)
                }
            } else {
                reports = items
            }
            emptyLabel.text = "Belum ada laporan.\nTarik ke bawah untuk memuat ulang."
            emptyLabel.isHidden = !reports.isEmpty
            tableView.reloadData()
        case .failure(let err):
            emptyLabel.text = "Gagal memuat riwayat:\n\(err.localizedDescription)"
            emptyLabel.isHidden = !reports.isEmpty
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        reports.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: ReportCell.reuseId, for: indexPath) as? ReportCell else {
            return UITableViewCell()
        }
        let item = reports[indexPath.row]
        let dateStr = formatDate(item.waktu)
        cell.configure(with: item, formattedDate: dateStr, cache: Self.thumbCache)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
    }

    private func formatDate(_ raw: String?) -> String {
        guard let raw = raw else { return "-" }
        if let d = Self.isoFrac.date(from: raw) ?? Self.isoPlain.date(from: raw) {
            return Self.displayDate.string(from: d)
        }
        return String(raw.prefix(16))
    }
}

private final class ReportCell: UITableViewCell {
    static let reuseId = "ReportCell"

    private let thumbView = UIImageView()
    private let titleLabel = UILabel()
    private let metaLabel = UILabel()
    private let badgeLabel = UILabel()
    private var representedUrl: String?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        thumbView.contentMode = .scaleAspectFill
        thumbView.clipsToBounds = true
        thumbView.layer.cornerRadius = 10
        thumbView.backgroundColor = .secondarySystemBackground
        thumbView.tintColor = .systemGray3
        thumbView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 1

        metaLabel.font = .systemFont(ofSize: 13)
        metaLabel.textColor = .secondaryLabel
        metaLabel.numberOfLines = 1

        badgeLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        badgeLabel.textColor = .systemBlue
        badgeLabel.numberOfLines = 1

        let textStack = UIStackView(arrangedSubviews: [titleLabel, metaLabel, badgeLabel])
        textStack.axis = .vertical
        textStack.spacing = 3
        textStack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(thumbView)
        contentView.addSubview(textStack)

        NSLayoutConstraint.activate([
            thumbView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            thumbView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            thumbView.widthAnchor.constraint(equalToConstant: 60),
            thumbView.heightAnchor.constraint(equalToConstant: 60),
            thumbView.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 10),
            thumbView.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -10),

            textStack.leadingAnchor.constraint(equalTo: thumbView.trailingAnchor, constant: 12),
            textStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            textStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            textStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        representedUrl = nil
        thumbView.image = UIImage(systemName: "photo")
        thumbView.contentMode = .center
    }

    func configure(with item: ReportItem, formattedDate: String, cache: NSCache<NSString, UIImage>) {
        let road = item.lokasi_jalan?.isEmpty == false ? item.lokasi_jalan! : (item.tipe_kerusakan ?? "Lubang Jalan")
        titleLabel.text = road

        let code = item.kode_laporan ?? "#\(item.id)"
        let confPct = Int((item.confidence ?? 0) * 100)
        metaLabel.text = "\(code) • \(formattedDate) • \(confPct)%"

        let kat = item.kategori ?? "-"
        let status = item.status ?? "Pending"
        let skor = item.skor.map { String(format: "%.0f", $0) } ?? "-"
        badgeLabel.text = "\(kat) (Skor \(skor)) • \(status)"
        badgeLabel.textColor = kat.lowercased().contains("high") || kat.lowercased().contains("tinggi")
            ? .systemRed
            : .systemBlue

        thumbView.image = UIImage(systemName: "photo")
        thumbView.contentMode = .center

        guard let rawPath = item.gambar_path, !rawPath.isEmpty else { return }
        let fullUrlStr = rawPath.hasPrefix("http") ? rawPath : "\(AuthStore.baseURL)/\(rawPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")))"
        representedUrl = fullUrlStr

        if let cached = cache.object(forKey: fullUrlStr as NSString) {
            thumbView.image = cached
            thumbView.contentMode = .scaleAspectFill
            return
        }

        guard let url = URL(string: fullUrlStr) else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let img = UIImage(data: data) else { return }
            cache.setObject(img, forKey: fullUrlStr as NSString)
            DispatchQueue.main.async {
                guard let self = self, self.representedUrl == fullUrlStr else { return }
                self.thumbView.image = img
                self.thumbView.contentMode = .scaleAspectFill
            }
        }.resume()
    }
}
