import UIKit

final class AuthViewController: UIViewController, UITextFieldDelegate {
    private let titleLabel = UILabel()
    private let modeControl = UISegmentedControl(items: ["Login", "Register"])
    private let namaField = UITextField()
    private let emailField = UITextField()
    private let passwordField = UITextField()
    private let submitButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let errorLabel = UILabel()

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(white: 0.08, alpha: 1.0)
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard)))

        titleLabel.text = "RoadSafe"
        titleLabel.font = .boldSystemFont(ofSize: 28)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center

        modeControl.selectedSegmentIndex = 0
        modeControl.selectedSegmentTintColor = UIColor(red: 0.0, green: 0.78, blue: 0.4, alpha: 1.0)
        modeControl.setTitleTextAttributes([.foregroundColor: UIColor.black], for: .selected)
        modeControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .normal)
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)

        styleField(namaField, placeholder: "Nama lengkap", keyboard: .default, secure: false, returnKey: .next, contentType: .name)
        styleField(emailField, placeholder: "Email", keyboard: .emailAddress, secure: false, returnKey: .next, contentType: .emailAddress)
        styleField(passwordField, placeholder: "Password", keyboard: .default, secure: true, returnKey: .done, contentType: .password)
        namaField.isHidden = true

        submitButton.setTitle("Login", for: .normal)
        submitButton.setTitleColor(.black, for: .normal)
        submitButton.titleLabel?.font = .boldSystemFont(ofSize: 16)
        submitButton.backgroundColor = UIColor(red: 0.0, green: 0.902, blue: 0.463, alpha: 1.0)
        submitButton.layer.cornerRadius = 10
        submitButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        submitButton.addTarget(self, action: #selector(submitTapped), for: .touchUpInside)

        spinner.color = .white
        spinner.hidesWhenStopped = true

        errorLabel.textColor = UIColor(red: 1.0, green: 0.45, blue: 0.45, alpha: 1.0)
        errorLabel.font = .systemFont(ofSize: 13)
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [
            titleLabel, modeControl, namaField, emailField, passwordField, submitButton, spinner, errorLabel
        ])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -44)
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
        tf.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: UIColor(white: 0.55, alpha: 1)]
        )
        tf.textColor = .white
        tf.backgroundColor = UIColor(white: 0.16, alpha: 1)
        tf.layer.cornerRadius = 10
        tf.keyboardType = keyboard
        tf.returnKeyType = returnKey
        tf.textContentType = contentType
        tf.delegate = self
        tf.autocapitalizationType = keyboard == .emailAddress ? .none : .words
        tf.autocorrectionType = .no
        tf.isSecureTextEntry = secure
        tf.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 44))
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
        submitButton.setTitle(isRegister ? "Register" : "Login", for: .normal)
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
                self.view.window?.rootViewController = ViewController()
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
