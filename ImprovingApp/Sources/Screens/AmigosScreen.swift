import AuthenticationServices
import SwiftUI
import UIKit

// MARK: - Amigos Tab 2.0 (Smoked Crystal Liquid Glass — Pulse, Moments, Podium, Cooperative Goals & Duels)

struct AmigosScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore

    var body: some View {
        let _ = colorScheme
        let friends = store.friendsService
        ZStack {
            AiRedesignPalette.canvas.ignoresSafeArea()
            if friends.showLinkPasswordResetFlow {
                AmigosLinkPasswordResetView(store: store, friends: friends)
            } else if friends.requiresMfaVerification {
                AmigosMfaChallengeView(store: store, friends: friends)
            } else if friends.isSignedIn {
                AmigosAuthenticatedHubView(store: store, friends: friends)
            } else {
                AmigosAuthOnboardingView(store: store, friends: friends)
            }
        }
    }
}

// MARK: - Deep-Link Password Reset View (improving://auth-callback#type=recovery)

private struct AmigosLinkPasswordResetView: View {
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""

    private var passwordsMatch: Bool { !newPassword.isEmpty && newPassword == confirmPassword }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Nueva contraseña")
                    .font(ImprovingFont.displayLarge(28))
                    .foregroundColor(BevelColors.textPrimary)
                    .padding(.top, 12)

                if let err = friends.errorMessage {
                    AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                }
                if let msg = friends.statusBanner {
                    AmigosBannerView(text: msg, isError: false) { friends.statusBanner = nil }
                }

                BevelCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 13) {
                        HStack(spacing: 10) {
                            Image(systemName: "key.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(BevelColors.emeraldEnd)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(BevelColors.greenSoftBg))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Enlace verificado")
                                    .font(ImprovingFont.cardTitle(16))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Elige una nueva contraseña segura para tu cuenta.")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        SecureField("Nueva contraseña (mín. 8 caracteres)", text: $newPassword)
                            .textContentType(.newPassword)
                            .font(ImprovingFont.body(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                        if !newPassword.isEmpty {
                            PasswordStrengthMeterView(evaluation: ImprovingFriendsService.evaluatePasswordStrength(newPassword))
                        }

                        SecureField("Repite la nueva contraseña", text: $confirmPassword)
                            .textContentType(.newPassword)
                            .font(ImprovingFont.body(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                        if !confirmPassword.isEmpty && !passwordsMatch {
                            Text("Las contraseñas no coinciden.")
                                .font(ImprovingFont.microLabel(11))
                                .foregroundColor(BevelColors.coralHigh)
                        }

                        Button {
                            AppHaptics.mediumImpact()
                            Task {
                                let ok = await friends.finishLinkPasswordReset(newPassword: newPassword, store: store)
                                if ok {
                                    AppHaptics.success()
                                    newPassword = ""
                                    confirmPassword = ""
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if friends.isAuthBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                Text("Guardar contraseña y entrar")
                                    .font(ImprovingFont.cardTitle(15))
                                    .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(BevelColors.emeraldEnd))
                        }
                        .disabled(friends.isAuthBusy || !passwordsMatch)
                        .buttonStyle(.plain)

                        Button("Cancelar") {
                            friends.cancelLinkPasswordReset()
                        }
                        .font(ImprovingFont.caption(13))
                        .foregroundColor(BevelColors.textSecondary)
                        .frame(maxWidth: .infinity)
                    }
                    .padding(16)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
    }
}

// MARK: - 2FA (AAL2) Sign-In Verification Gate

private struct AmigosMfaChallengeView: View {
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var totpCode: String = ""

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Verificación 2FA")
                    .font(ImprovingFont.displayLarge(28))
                    .foregroundColor(BevelColors.textPrimary)
                    .padding(.top, 12)

                if let err = friends.errorMessage {
                    AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                }

                BevelCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            Image(systemName: "lock.shield.fill")
                                .font(.system(size: 26, weight: .bold))
                                .foregroundColor(BevelColors.emeraldEnd)
                                .frame(width: 48, height: 48)
                                .background(Circle().fill(BevelColors.greenSoftBg))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Introduce tu código de 6 dígitos")
                                    .font(ImprovingFont.cardTitle(16))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text(friends.session?.email ?? "Cuenta protegida con doble factor")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        Text("Abre tu app Contraseñas de Apple, Google Authenticator o 1Password y escribe el código temporal de Improving para desbloquear tu sesión (AAL2).")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(BevelColors.textSecondary)

                        TextField("000000", text: $totpCode)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .multilineTextAlignment(.center)
                            .font(ImprovingFont.metricHero(28))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 14).fill(BevelColors.cardSubtle))

                        Button {
                            AppHaptics.mediumImpact()
                            Task {
                                let ok = await friends.verifyMfaSignIn(code: totpCode, store: store)
                                if ok {
                                    AppHaptics.success()
                                    totpCode = ""
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if friends.isAuthBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                Text("Verificar y entrar")
                                    .font(ImprovingFont.cardTitle(15))
                                    .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(BevelColors.emeraldEnd))
                        }
                        .disabled(friends.isAuthBusy || totpCode.filter(\.isNumber).count < 6)
                        .buttonStyle(.plain)

                        Button {
                            Task { await friends.signOut() }
                        } label: {
                            Text("Cancelar y cerrar sesión")
                                .font(ImprovingFont.caption(13))
                                .foregroundColor(BevelColors.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 4)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(18)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
    }
}

// MARK: - Unauthenticated Onboarding & Email Verification

private struct AmigosAuthOnboardingView: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var isSignUpMode: Bool = true
    @State private var displayName: String = ""
    @State private var email: String = ""
    @State private var password: String = ""
    @State private var otpCode: String = ""
    @State private var didSeedName: Bool = false
    @State private var pendingAppleNonce: String = ""
    @State private var showPasswordRecoverySheet: Bool = false
    @State private var acceptedCommunityTerms: Bool = false
    @State private var showLegalTermsSheet: Bool = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center) {
                    Text("Amigos")
                        .font(ImprovingFont.displayLarge(28))
                        .foregroundColor(BevelColors.textPrimary)
                    Spacer()
                    HStack(spacing: 5) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Privacidad RLS")
                            .font(ImprovingFont.microLabel(10.5))
                    }
                    .foregroundColor(BevelColors.emeraldEnd)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(BevelColors.greenSoftBg))
                }
                .padding(.top, 8)

                // Cross-wearable Smoked Crystal Liquid Glass Hero Card + Visual Feature Preview
                AiSurfaceCard(cornerRadius: 24, ambientTint: DetailSemanticColors.recoveryGreen) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            AiGlassIconBadge(systemName: "person.2.fill", tint: DetailSemanticColors.recoveryGreen, size: 46, iconSize: 20)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Entrena unido, lleven el reloj que lleven")
                                    .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text(AppDistributionChannel.supportsProprietaryWearableProtocols
                                     ? "Pulso diario, momentos, podios en equipo y retos 1v1 entre WHOOP, Apple Watch y Helio Strap."
                                     : "Pulso diario, momentos, podios en equipo y retos 1v1 con tus amigos desde Apple Watch, iPhone o sensores Bluetooth.")
                                    .font(ImprovingFont.body(12.5))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        // Compact visual preview pills of Amigos 2.0 capabilities
                        HStack(spacing: 8) {
                            AiGlassInsetTile(cornerRadius: 12) {
                                HStack(spacing: 6) {
                                    Image(systemName: "circle.dashed.inset.filled")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(DetailSemanticColors.recoveryGreen)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Pulso 14d")
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        Text("Anillos + Tendencia")
                                            .font(.system(size: 9.5, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textMuted)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 8)
                            }
                            AiGlassInsetTile(cornerRadius: 12) {
                                HStack(spacing: 6) {
                                    Image(systemName: "trophy.fill")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(DetailSemanticColors.strainWarm)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Podio y Retos")
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        Text("1v1 y Equipo")
                                            .font(.system(size: 9.5, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textMuted)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 8)
                            }
                        }

                        HStack(spacing: 6) {
                            if AppDistributionChannel.supportsProprietaryWearableProtocols {
                                wearableChip("WHOOP 4.0 / 5.0", color: DetailSemanticColors.recoveryGreen)
                                wearableChip("Apple Watch", color: AiRedesignPalette.primaryAccent)
                                wearableChip("Helio Strap", color: DetailSemanticColors.strainWarm)
                            } else {
                                wearableChip("Apple Watch", color: AiRedesignPalette.primaryAccent)
                                wearableChip("Apple Salud", color: DetailSemanticColors.recoveryGreen)
                                wearableChip("Sensores FC BLE", color: DetailSemanticColors.strainWarm)
                            }
                        }

                        VStack(alignment: .leading, spacing: 7) {
                            privacyBullet("Solo por invitación", detail: "Añade amigos con tu código privado IMPR-XXXXX, sin búsquedas públicas.")
                            privacyBullet("Tú decides qué se ve", detail: "Activa o apaga cada métrica (sueño, recuperación, pasos, VFC) cuando quieras.")
                            privacyBullet("Modo Sigilo en 1 toque", detail: "Oculta todos tus datos en servidor al instante sin salir de tus grupos.")
                        }
                    }
                    .padding(16)
                }

                if let err = friends.errorMessage {
                    AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                }
                if let msg = friends.statusBanner {
                    AmigosBannerView(text: msg, isError: false) { friends.statusBanner = nil }
                }

                if let pendingEmail = friends.pendingConfirmationEmail {
                    confirmationCard(pendingEmail: pendingEmail)
                } else {
                    credentialsCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .onAppear {
            if !didSeedName {
                didSeedName = true
                let existing = store.userProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !existing.isEmpty { displayName = existing }
            }
        }
    }

    private func wearableChip(_ text: String, color: Color) -> some View {
        Text(text)
            .font(ImprovingFont.microLabel(10))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.14)))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private func privacyBullet(_ title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 13))
                .foregroundColor(BevelColors.emeraldEnd)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(ImprovingFont.caption(12.5))
                    .fontWeight(.semibold)
                    .foregroundColor(BevelColors.textPrimary)
                Text(detail)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(BevelColors.textSecondary)
            }
        }
    }

    private var credentialsCard: some View {
        BevelCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    modeSegmentButton(title: "Crear cuenta", selected: isSignUpMode) {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            isSignUpMode = true
                            friends.errorMessage = nil
                        }
                    }
                    modeSegmentButton(title: "Iniciar sesión", selected: !isSignUpMode) {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            isSignUpMode = false
                            friends.errorMessage = nil
                        }
                    }
                }
                .padding(4)
                .background(Capsule().fill(BevelColors.cardSubtle))

                if isSignUpMode {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("NOMBRE VISIBLE")
                            .font(ImprovingFont.microLabel(10))
                            .foregroundColor(BevelColors.textMuted)
                        TextField("Tu nombre o apodo", text: $displayName)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .font(ImprovingFont.body(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("CORREO ELECTRÓNICO")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    TextField("nombre@correo.com", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(ImprovingFont.body(14.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("CONTRASEÑA")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    SecureField(isSignUpMode ? "Mínimo 8 caracteres (letras + número)" : "Tu contraseña", text: $password)
                        .textContentType(isSignUpMode ? .newPassword : .password)
                        .font(ImprovingFont.body(14.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                }

                if isSignUpMode && !password.isEmpty {
                    PasswordStrengthMeterView(evaluation: ImprovingFriendsService.evaluatePasswordStrength(password))
                }

                if !isSignUpMode {
                    HStack {
                        Spacer()
                        Button("¿Olvidaste tu contraseña?") {
                            AppHaptics.selection()
                            showPasswordRecoverySheet = true
                        }
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.skyBlue)
                    }
                }

                if isSignUpMode {
                    HStack(alignment: .top, spacing: 10) {
                        Button {
                            AppHaptics.selection()
                            acceptedCommunityTerms.toggle()
                        } label: {
                            Image(systemName: acceptedCommunityTerms ? "checkmark.square.fill" : "square")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundColor(acceptedCommunityTerms ? BevelColors.emeraldEnd : BevelColors.textMuted)
                                .padding(.top, 1)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Acepto las Normas de comunidad (tolerancia cero ante abusos o contenido ofensivo) y la Política de privacidad de Improving.")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Leer Términos, Normas y Privacidad") {
                                AppHaptics.selection()
                                showLegalTermsSheet = true
                            }
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.skyBlue)
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Button {
                    AppHaptics.mediumImpact()
                    if isSignUpMode && !acceptedCommunityTerms {
                        friends.errorMessage = "Debes aceptar las Normas de comunidad y la Política de privacidad para crear tu cuenta."
                        return
                    }
                    Task {
                        if isSignUpMode {
                            await friends.signUp(email: email, password: password, displayName: displayName, store: store)
                        } else {
                            let fallback = displayName.isEmpty ? store.userProfile.fullName : displayName
                            await friends.signIn(email: email, password: password, fallbackDisplayName: fallback, store: store)
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if friends.isAuthBusy {
                            ProgressView().tint(.white).scaleEffect(0.85)
                        }
                        Text(isSignUpMode ? "Crear mi perfil de Amigos" : "Entrar a Amigos")
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        Capsule().fill(
                            LinearGradient(
                                colors: [BevelColors.emeraldEnd, BevelColors.bioTeal],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                    )
                    .opacity(isSignUpMode && !acceptedCommunityTerms ? 0.55 : 1.0)
                }
                .disabled(friends.isAuthBusy)
                .buttonStyle(.plain)

                HStack(spacing: 10) {
                    Rectangle().fill(BevelColors.divider).frame(height: 1)
                    Text("o continúa con")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.textMuted)
                    Rectangle().fill(BevelColors.divider).frame(height: 1)
                }
                .padding(.vertical, 2)

                SignInWithAppleButton(.continue) { request in
                    let rawNonce = ImprovingFriendsService.generateRandomNonce()
                    pendingAppleNonce = rawNonce
                    request.requestedScopes = [.fullName, .email]
                    request.nonce = ImprovingFriendsService.sha256Hex(rawNonce)
                } onCompletion: { result in
                    handleAppleSignInResult(result)
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .id(colorScheme)
                .frame(height: 46)
                .clipShape(Capsule())
                .disabled(friends.isAuthBusy)
            }
            .padding(16)
        }
        .sheet(isPresented: $showPasswordRecoverySheet) {
            PasswordRecoverySheet(store: store, friends: friends, initialEmail: email)
        }
        .sheet(isPresented: $showLegalTermsSheet) {
            LegalAndMedicalInfoSheet(initialSection: .communityGuidelines)
        }
    }

    private func handleAppleSignInResult(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                friends.errorMessage = "No se pudo obtener el token de identidad de Apple."
                return
            }
            let nonce = pendingAppleNonce
            pendingAppleNonce = ""
            let appleFullName: String? = {
                guard let comps = credential.fullName else { return nil }
                let joined = [comps.givenName, comps.familyName]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                return joined.isEmpty ? nil : joined
            }()
            Task {
                await friends.signInWithApple(
                    idToken: idToken,
                    rawNonce: nonce,
                    appleFullName: appleFullName,
                    store: store
                )
            }
        case .failure(let error):
            if let asErr = error as? ASAuthorizationError, asErr.code == .canceled {
                return
            }
            friends.errorMessage = "Error con Iniciar sesión con Apple: \(error.localizedDescription)"
        }
    }

    private func confirmationCard(pendingEmail: String) -> some View {
        BevelCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    Image(systemName: "envelope.badge.shield.half.filled")
                        .font(.system(size: 24))
                        .foregroundColor(BevelColors.skyBlue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Confirma tu correo")
                            .font(ImprovingFont.cardTitle(16))
                            .foregroundColor(BevelColors.textPrimary)
                        Text(pendingEmail)
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }

                Text("Abre el enlace de confirmación que hemos enviado a tu bandeja (revisa spam) o pega el código de 6 dígitos si aparece en el correo.")
                    .font(ImprovingFont.body(12.5))
                    .foregroundColor(BevelColors.textSecondary)

                HStack(spacing: 8) {
                    TextField("Código 6 dígitos (opcional)", text: $otpCode)
                        .keyboardType(.numberPad)
                        .font(ImprovingFont.body(14))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))

                    Button {
                        AppHaptics.mediumImpact()
                        Task {
                            await friends.verifyEmailOtp(
                                email: pendingEmail,
                                code: otpCode,
                                fallbackDisplayName: friends.pendingDisplayName ?? displayName,
                                store: store
                            )
                        }
                    } label: {
                        Text("Verificar")
                            .font(ImprovingFont.caption(13))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(BevelColors.skyBlue))
                    }
                    .disabled(friends.isAuthBusy || otpCode.trimmingCharacters(in: .whitespaces).count < 6)
                    .buttonStyle(.plain)
                }

                if !password.isEmpty {
                    Button {
                        AppHaptics.mediumImpact()
                        Task {
                            await friends.signIn(
                                email: pendingEmail,
                                password: password,
                                fallbackDisplayName: friends.pendingDisplayName ?? displayName,
                                store: store
                            )
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if friends.isAuthBusy { ProgressView().tint(.white).scaleEffect(0.8) }
                            Text("Ya pulsé el enlace · Entrar ahora")
                                .font(ImprovingFont.cardTitle(14.5))
                                .foregroundColor(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(BevelColors.emeraldEnd))
                    }
                    .disabled(friends.isAuthBusy)
                    .buttonStyle(.plain)
                }

                HStack {
                    Button("Reenviar correo") {
                        Task { await friends.resendConfirmationEmail(email: pendingEmail) }
                    }
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(BevelColors.skyBlue)

                    Spacer()

                    Button("Cambiar correo") {
                        friends.clearPendingConfirmation()
                        isSignUpMode = false
                    }
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(BevelColors.textSecondary)
                }
            }
            .padding(16)
        }
    }

    private func modeSegmentButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(ImprovingFont.caption(13))
                .fontWeight(selected ? .bold : .medium)
                .foregroundColor(selected ? .white : BevelColors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Capsule().fill(selected ? BevelColors.floatingDarkButton : .clear))
        }
        .buttonStyle(.plain)
    }
}
