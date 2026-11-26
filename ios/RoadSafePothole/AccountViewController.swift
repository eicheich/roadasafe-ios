import UIKit

final class AccountViewController: UITableViewController {
    private var profile: UserProfile? = AuthStore.cachedProfile
    private var devices: [DeviceInfo] = []

    init() {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light
        title = "Akun"
        tableView.backgroundColor = .systemGroupedBackground
        tableView.register(ProfileHeaderCell.self, forCellReuseIdentifier: ProfileHeaderCell.reuseId)

        let rc = UIRefreshControl()
        rc.tintColor = .systemBlue
        rc.addTarget(self, action: #selector(reloadAccount), for: .valueChanged)
        refreshControl = rc
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadAccount()
    }

    @objc private func reloadAccount() {
        let group = DispatchGroup()
        group.enter()
        AuthStore.fetchMe { [weak self] res in
            if case .success(let me) = res {
                self?.profile = me
            }
            group.leave()
        }
        group.enter()
        AuthStore.fetchDevices { [weak self] res in
            if case .success(let list) = res {
                self?.devices = list
            }
            group.leave()
        }
        group.notify(queue: .main) { [weak self] in
            self?.refreshControl?.endRefreshing()
            self?.tableView.reloadData()
        }
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        3
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 1: return "Perangkat Terdaftar"
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 1
        case 1: return max(1, devices.count)
        default: return 1
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch indexPath.section {
        case 0:
            guard let cell = tableView.dequeueReusableCell(withIdentifier: ProfileHeaderCell.reuseId, for: indexPath) as? ProfileHeaderCell else {
                return UITableViewCell()
            }
            cell.configure(profile: profile)
            return cell

        case 1:
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            cell.selectionStyle = .none
            if devices.isEmpty {
                cell.textLabel?.text = UIDevice.current.model
                cell.detailTextLabel?.text = "Perangkat ini • \(String(AuthStore.deviceId.prefix(8)))..."
            } else {
                let dev = devices[indexPath.row]
                let isCurrent = dev.id == AuthStore.deviceId
                cell.textLabel?.text = (dev.model_perangkat ?? "Perangkat Mobile") + (isCurrent ? " (Perangkat ini)" : "")
                cell.detailTextLabel?.text = "ID: \(String(dev.id.prefix(12)))... • v\(dev.versi_app ?? "1.0")"
                cell.imageView?.image = UIImage(systemName: "iphone")
                cell.imageView?.tintColor = isCurrent ? .systemBlue : .systemGray
            }
            cell.detailTextLabel?.textColor = .secondaryLabel
            return cell

        default:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "Keluar"
            cell.textLabel?.textColor = .systemRed
            cell.textLabel?.textAlignment = .center
            cell.textLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
            return cell
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 2 {
            let alert = UIAlertController(
                title: "Keluar dari Akun",
                message: "Anda perlu masuk kembali untuk mengirim laporan.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "Batal", style: .cancel))
            alert.addAction(UIAlertAction(title: "Keluar", style: .destructive) { [weak self] _ in
                AuthStore.clearToken()
                self?.view.window?.rootViewController = AuthViewController()
            })
            present(alert, animated: true)
        }
    }
}

private final class ProfileHeaderCell: UITableViewCell {
    static let reuseId = "ProfileHeaderCell"

    private let avatarLabel = UILabel()
    private let nameLabel = UILabel()
    private let emailLabel = UILabel()
    private let roleLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        avatarLabel.backgroundColor = .systemBlue
        avatarLabel.textColor = .white
        avatarLabel.font = .systemFont(ofSize: 24, weight: .bold)
        avatarLabel.textAlignment = .center
        avatarLabel.layer.cornerRadius = 28
        avatarLabel.clipsToBounds = true
        avatarLabel.translatesAutoresizingMaskIntoConstraints = false

        nameLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        nameLabel.textColor = .label

        emailLabel.font = .systemFont(ofSize: 14)
        emailLabel.textColor = .secondaryLabel

        roleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        roleLabel.textColor = .systemBlue

        let stack = UIStackView(arrangedSubviews: [nameLabel, emailLabel, roleLabel])
        stack.axis = .vertical
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(avatarLabel)
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            avatarLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            avatarLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatarLabel.widthAnchor.constraint(equalToConstant: 56),
            avatarLabel.heightAnchor.constraint(equalToConstant: 56),
            avatarLabel.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 12),
            avatarLabel.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -12),

            stack.leadingAnchor.constraint(equalTo: avatarLabel.trailingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(profile: UserProfile?) {
        let nama = profile?.nama ?? "Memuat profil..."
        let initial = nama.first.map { String($0).uppercased() } ?? "R"
        avatarLabel.text = initial
        nameLabel.text = nama
        emailLabel.text = profile?.email ?? "-"
        roleLabel.text = (profile?.peran ?? "pelapor").capitalized
    }
}
