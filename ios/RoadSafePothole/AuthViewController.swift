import UIKit

final class AuthViewController: UIViewController, UITextFieldDelegate {
    private let iconBadge = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let modeControl = UISegmentedControl(items: ["Masuk", "Daftar"])
    private let namaField = UITextField()
    private let emailField = UITextField()
    private let passwordField = UITextField()
    private let submitButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let errorLabel = UILabel()

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light
        view.backgroundColor = .systemGroupedBackground
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard)))

        let iconCfg = UIImage.SymbolConfiguration(pointSize: 32, weight: .semibold)
        iconBadge.image = UIImage(systemName: "mappin.and.ellipse", withConfiguration: iconCfg)
        iconBadge.tintColor = .systemBlue
        iconBadge.contentMode = .scaleAspectFit
        iconBadge.heightAnchor.constraint(equalToConstant: 44).isActive = true

        titleLabel.text = "RoadSafe"
        titleLabel.font = .systemFont(ofSize: 30, weight: .bold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center

        subtitleLabel.text = "Deteksi lubang jalan secara realtime"
        subtitleLabel.font = .systemFont(ofSize: 15, weight: .regular)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.textAlignment = .center

        modeControl.selectedSegmentIndex = 0
        modeControl.selectedSegmentTintColor = .white
        modeControl.setTitleTextAttributes([.foregroundColor: UIColor.systemBlue, .font: UIFont.systemFont(ofSize: 14, weight: .semibold)], for: .selected)
        modeControl.setTitleTextAttributes([.foregroundColor: UIColor.secondaryLabel, .font: UIFont.systemFont(ofSize: 14, weight: .medium)], for: .normal)
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)

        styleField(namaField, placeholder: "Nama lengkap", keyboard: .default, secure: false, returnKey: .next, contentType: .name)
        styleField(emailField, placeholder: "Email", keyboard: .emailAddress, secure: false, returnKey: .next, contentType: .emailAddress)
        styleField(passwordField, placeholder: "Password", keyboard: .default, secure: true, returnKey: .done, contentType: .password)
        namaField.isHidden = true

        var btnCfg = UIButton.Configuration.filled()
        btnCfg.baseBackgroundColor = .systemBlue
        btnCfg.baseForegroundColor = .white
        btnCfg.cornerStyle = .large
        btnCfg.attributedTitle = AttributedString(
            "Masuk",
            attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 16, weight: .semibold)])
        )
        submitButton.configuration = btnCfg
        submitButton.heightAnchor.constraint(equalToConstant: 50).isActive = true
        submitButton.addTarget(self, action: #selector(submitTapped), for: .touchUpInside)

        spinner.color = .systemBlue
        spinner.hidesWhenStopped = true

        errorLabel.textColor = .systemRed
        errorLabel.font = .systemFont(ofSize: 13, weight: .medium)
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center

        let card = UIView()
        card.backgroundColor = .white
        card.layer.cornerRadius = 16
        card.layer.borderWidth = 0.5
        card.layer.borderColor = UIColor.separator.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        let formStack = UIStackView(arrangedSubviews: [
            modeControl, namaField, emailField, passwordField, submitButton, spinner, errorLabel
        ])
        formStack.axis = .vertical
        formStack.spacing = 12
        formStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(formStack)

        let headerStack = UIStackView(arrangedSubviews: [iconBadge, titleLabel, subtitleLabel])
        headerStack.axis = .vertical
        headerStack.spacing = 6

        let rootStack = UIStackView(arrangedSubviews: [headerStack, card])
        rootStack.axis = .vertical
        rootStack.spacing = 24
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rootStack)

        NSLayoutConstraint.activate([
            formStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            formStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18),
            formStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            formStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),

            rootStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            rootStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            rootStack.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -36)
        ])
    }

    private func styleField(
        _ tf: UITextField,
        placeholder: String,
        keyboard: UIKeyboardType,
        secure: Bool,
        returnKey: UIReturnKeyType,
        contentType: UITextContentType
    ) {
        tf.placeholder = placeholder
        tf.textColor = .label
        tf.backgroundColor = .secondarySystemBackground
        tf.layer.cornerRadius = 10
        tf.keyboardType = keyboard
        tf.returnKeyType = returnKey
        tf.textContentType = contentType
        tf.delegate = self
        tf.autocapitalizationType = keyboard == .emailAddress ? .none : .words
        tf.autocorrectionType = .no
        tf.isSecureTextEntry = secure
        tf.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 46))
        tf.leftViewMode = .always
        tf.heightAnchor.constraint(equalToConstant: 46).isActive = true
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === namaField {
            emailField.becomeFirstResponder()
        } else if textField === emailField {
            passwordField.becomeFirstResponder()
        } else {
            submitTapped()
        }
        return true
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    @objc private func modeChanged() {
        let isRegister = modeControl.selectedSegmentIndex == 1
        namaField.isHidden = !isRegister
        var cfg = submitButton.configuration
        cfg?.attributedTitle = AttributedString(
            isRegister ? "Daftar" : "Masuk",
            attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 16, weight: .semibold)])
        )
        submitButton.configuration = cfg
        errorLabel.text = nil
    }

    @objc private func submitTapped() {
        dismissKeyboard()
        let isRegister = modeControl.selectedSegmentIndex == 1
        let nama = (namaField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let email = (emailField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let password = passwordField.text ?? ""

        if (isRegister && nama.isEmpty) || email.isEmpty || password.isEmpty {
            errorLabel.text = "Lengkapi semua kolom terlebih dahulu."
            return
        }

        setLoading(true)
        let onDone: (Result<String, Error>) -> Void = { [weak self] result in
            guard let self = self else { return }
            self.setLoading(false)
            switch result {
            case .success:
                self.view.window?.rootViewController = MainTabBarController()
            case .failure(let err):
                self.errorLabel.text = err.localizedDescription
            }
        }

        if isRegister {
            AuthStore.register(nama: nama, email: email, password: password, completion: onDone)
        } else {
            AuthStore.login(email: email, password: password, completion: onDone)
        }
    }

    private func setLoading(_ loading: Bool) {
        submitButton.isEnabled = !loading
        modeControl.isEnabled = !loading
        errorLabel.text = nil
        if loading { spinner.startAnimating() } else { spinner.stopAnimating() }
    }
}
