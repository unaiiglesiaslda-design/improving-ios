import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Modals: Add Friend, Circle, Privacy/Profile, Create Challenge & Friend Detail

struct AddFriendSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var codeInput: String = ""
    @State private var copied: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let myCode = friends.myProfile?.friendCode ?? "IMPR-..."
                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("TU CÓDIGO DE INVITACIÓN")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            HStack {
                                Text(myCode)
                                    .font(ImprovingFont.metricHero(24))
                                    .foregroundColor(BevelColors.emeraldEnd)
                                Spacer()
                                Button {
                                    UIPasteboard.general.string = myCode
                                    AppHaptics.success()
                                    copied = true
                                } label: {
                                    Label(copied ? "Copiado" : "Copiar", systemImage: copied ? "checkmark" : "doc.on.doc")
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Capsule().fill(BevelColors.floatingDarkButton))
                                }
                                .buttonStyle(.plain)
                            }
                            Text("Envía este código a quien quieras añadir. Nadie puede encontrarte sin él.")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        .padding(15)
                    }

                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("INTRODUCIR CÓDIGO DE UN AMIGO")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            TextField("Ej. IMPR-7K4Q9", text: $codeInput)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .font(ImprovingFont.cardTitle(16))
                                .foregroundColor(BevelColors.textPrimary)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                            Button {
                                AppHaptics.mediumImpact()
                                Task {
                                    let ok = await friends.sendFriendRequest(code: codeInput, store: store)
                                    if ok { dismiss() }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if friends.isLoading { ProgressView().tint(.white).scaleEffect(0.85) }
                                    Text("Enviar solicitud de amistad")
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(.white)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Capsule().fill(BevelColors.emeraldEnd))
                            }
                            .disabled(friends.isLoading || codeInput.trimmingCharacters(in: .whitespaces).count < 5)
                            .buttonStyle(.plain)
                        }
                        .padding(15)
                    }

                    if !friends.outgoingFriendRequests.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("SOLICITUDES ENVIADAS")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            ForEach(friends.outgoingFriendRequests) { item in
                                HStack {
                                    Text(item.otherProfile?.displayName ?? "Pendiente")
                                        .font(ImprovingFont.cardTitle(14))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Spacer()
                                    Button("Cancelar") {
                                        Task { await friends.removeFriendship(friendshipId: item.friendship.id, store: store) }
                                    }
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.coralHigh)
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 13).fill(BevelColors.card))
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Añadir amigo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct CreateOrJoinCircleSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let onCreated: (SocialCircle?) -> Void

    @State private var isCreating: Bool = true
    @State private var circleName: String = ""
    @State private var iconEmoji: String = "🔥"
    @State private var focusMetric: SocialRankingMetric = .strain
    @State private var inviteCodeInput: String = ""

    private let circleEmojis = ["🔥", "⚽️", "🏋️", "🏃", "🚴", "🏆", "⚡️", "💪"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    HStack(spacing: 6) {
                        segBtn("Crear grupo", active: isCreating) { isCreating = true }
                        segBtn("Unirme con código", active: !isCreating) { isCreating = false }
                    }
                    .padding(4)
                    .background(Capsule().fill(BevelColors.card))

                    if isCreating {
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 13) {
                                Text("NOMBRE DEL GRUPO")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)
                                TextField("Ej. Fútbol Jueves, Equipo Gym...", text: $circleName)
                                    .font(ImprovingFont.body(15))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                                Text("ICONO")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)
                                HStack(spacing: 8) {
                                    ForEach(circleEmojis, id: \.self) { em in
                                        Button {
                                            iconEmoji = em
                                        } label: {
                                            Text(em)
                                                .font(.system(size: 20))
                                                .frame(width: 36, height: 36)
                                                .background(Circle().fill(iconEmoji == em ? BevelColors.indigoEnd.opacity(0.3) : BevelColors.cardSubtle))
                                                .overlay(Circle().strokeBorder(iconEmoji == em ? BevelColors.indigoEnd : .clear, lineWidth: 1.5))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }

                                Text("MÉTRICA PRINCIPAL")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)
                                HStack(spacing: 6) {
                                    ForEach(SocialRankingMetric.allCases) { m in
                                        Button {
                                            focusMetric = m
                                        } label: {
                                            Text(m.label)
                                                .font(ImprovingFont.microLabel(10.5))
                                                .foregroundColor(focusMetric == m ? .white : BevelColors.textSecondary)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 8)
                                                .background(Capsule().fill(focusMetric == m ? Color(hex: m.accentHex) : BevelColors.cardSubtle))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }

                                Button {
                                    AppHaptics.mediumImpact()
                                    Task {
                                        let created = await friends.createCircle(
                                            name: circleName,
                                            iconEmoji: iconEmoji,
                                            focusMetric: focusMetric,
                                            store: store
                                        )
                                        if created != nil {
                                            onCreated(created)
                                            dismiss()
                                        }
                                    }
                                } label: {
                                    Text("Crear grupo y generar código")
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 13)
                                        .background(Capsule().fill(BevelColors.indigoEnd))
                                }
                                .disabled(friends.isLoading || circleName.trimmingCharacters(in: .whitespaces).isEmpty)
                                .buttonStyle(.plain)
                            }
                            .padding(15)
                        }
                    } else {
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("CÓDIGO DE INVITACIÓN DEL GRUPO")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)
                                TextField("Ej. TEAM-9P2X4", text: $inviteCodeInput)
                                    .textInputAutocapitalization(.characters)
                                    .autocorrectionDisabled()
                                    .font(ImprovingFont.cardTitle(16))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                                Button {
                                    AppHaptics.mediumImpact()
                                    Task {
                                        let ok = await friends.joinCircle(code: inviteCodeInput, store: store)
                                        if ok {
                                            onCreated(nil)
                                            dismiss()
                                        }
                                    }
                                } label: {
                                    Text("Unirme al grupo")
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 13)
                                        .background(Capsule().fill(BevelColors.emeraldEnd))
                                }
                                .disabled(friends.isLoading || inviteCodeInput.trimmingCharacters(in: .whitespaces).count < 5)
                                .buttonStyle(.plain)
                            }
                            .padding(15)
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Grupos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func segBtn(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(ImprovingFont.caption(13))
                .fontWeight(active ? .bold : .medium)
                .foregroundColor(active ? .white : BevelColors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Capsule().fill(active ? BevelColors.floatingDarkButton : .clear))
        }
        .buttonStyle(.plain)
    }
}

struct FriendPrivacyProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var draft: SocialProfile? = nil
    @State private var showDeleteConfirm: Bool = false
    @State private var showTwoFactorSheet: Bool = false
    @State private var showChangePasswordSheet: Bool = false
    @State private var showLegalSheet: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let binding = Binding($draft) {
                    VStack(alignment: .leading, spacing: 15) {
                        // Identity card
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("TU IDENTIDAD SOCIAL")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)

                                HStack(spacing: 12) {
                                    AmigosAvatarCircle(
                                        emoji: binding.wrappedValue.avatarEmoji,
                                        colorHex: binding.wrappedValue.avatarColorHex,
                                        size: 52
                                    )
                                    TextField("Nombre visible", text: binding.displayName)
                                        .font(ImprovingFont.cardTitle(16))
                                        .foregroundColor(BevelColors.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))
                                }

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 7) {
                                        ForEach(ImprovingFriendsService.avatarEmojiOptions, id: \.self) { em in
                                            Button {
                                                binding.wrappedValue.avatarEmoji = em
                                            } label: {
                                                Text(em)
                                                    .font(.system(size: 19))
                                                    .frame(width: 34, height: 34)
                                                    .background(Circle().fill(binding.wrappedValue.avatarEmoji == em ? BevelColors.floatingDarkButton : BevelColors.cardSubtle))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }

                                HStack(spacing: 10) {
                                    ForEach(ImprovingFriendsService.avatarColorOptions, id: \.self) { hex in
                                        let col = ImprovingFriendsService.avatarColor(fromHex: hex)
                                        Button {
                                            binding.wrappedValue.avatarColorHex = hex
                                        } label: {
                                            Circle()
                                                .fill(col)
                                                .frame(width: 26, height: 26)
                                                .overlay(
                                                    Circle().strokeBorder(.white, lineWidth: binding.wrappedValue.avatarColorHex == hex ? 2.5 : 0)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(15)
                        }

                        // Stealth Mode master switch
                        BevelCard(cornerRadius: 18, borderColor: binding.wrappedValue.stealthMode ? BevelColors.indigoEnd : nil) {
                            VStack(alignment: .leading, spacing: 8) {
                                Toggle(isOn: binding.stealthMode) {
                                    HStack(spacing: 9) {
                                        Image(systemName: "eye.slash.fill")
                                            .foregroundColor(BevelColors.periwinkleStart)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Modo Sigilo")
                                                .font(ImprovingFont.cardTitle(15))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text("Oculta todas tus métricas en servidor (RLS) y pausa la subida.")
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                    }
                                }
                                .tint(BevelColors.indigoEnd)
                            }
                            .padding(15)
                        }

                        // Granular privacy toggles
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("QUÉ COMPARTES CON TUS AMIGOS")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)
                                privacyToggle("Recuperación (%)", isOn: binding.shareRecovery)
                                privacyToggle("Sueño (% y duración)", isOn: binding.shareSleep)
                                privacyToggle("Esfuerzo (% y escala 0–21)", isOn: binding.shareStrain)
                                privacyToggle("Batería / Energía (%)", isOn: binding.shareEnergy)
                                privacyToggle("Pasos diarios", isOn: binding.shareSteps)
                                privacyToggle("Entrenamientos del día", isOn: binding.shareWorkouts)
                                privacyToggle("Biometría avanzada (VFC y FCR)", isOn: binding.shareAdvancedVitals)
                            }
                            .opacity(binding.wrappedValue.stealthMode ? 0.45 : 1.0)
                            .disabled(binding.wrappedValue.stealthMode)
                            .padding(15)
                        }

                        // Account Security Card (2FA TOTP, Change Password, Face ID App Lock)
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("SEGURIDAD DE LA CUENTA")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)

                                Button {
                                    AppHaptics.selection()
                                    showTwoFactorSheet = true
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "lock.shield.fill")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(friends.isMfaEnabled ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill((friends.isMfaEnabled ? BevelColors.emeraldEnd : BevelColors.skyBlue).opacity(0.15)))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Autenticación en 2 pasos (2FA)")
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text(friends.isMfaEnabled
                                                 ? "Activa (AAL2) · Protegida en servidor"
                                                 : "Usa Contraseñas de Apple o Authenticator")
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(friends.isMfaEnabled ? BevelColors.emeraldEnd : BevelColors.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                .buttonStyle(.plain)

                                Divider().background(BevelColors.divider)

                                Button {
                                    AppHaptics.selection()
                                    showChangePasswordSheet = true
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "key.fill")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(BevelColors.amberStart)
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill(BevelColors.orangeSoftBg))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Cambiar contraseña")
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text(friends.session?.email ?? "Actualiza tu clave de acceso")
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                .buttonStyle(.plain)

                                Divider().background(BevelColors.divider)

                                Toggle(
                                    isOn: Binding(
                                        get: { store.biometricAppLockEnabled },
                                        set: { desired in
                                            Task {
                                                let ok = await AppBiometricLockManager.shared.verifyOwnerIdentity(
                                                    reason: desired
                                                        ? "Verifica tu identidad para activar el bloqueo biométrico de Improving."
                                                        : "Verifica tu identidad para desactivar el bloqueo biométrico de Improving."
                                                )
                                                if ok {
                                                    await MainActor.run {
                                                        store.setBiometricAppLockEnabled(desired)
                                                    }
                                                }
                                            }
                                        }
                                    )
                                ) {
                                    HStack(spacing: 10) {
                                        Image(systemName: AppBiometricLockManager.shared.biometrySystemImage)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(BevelColors.periwinkleStart)
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill(BevelColors.indigoSoftBg))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Bloquear app con \(AppBiometricLockManager.shared.biometryDisplayName)")
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text("Protege tus datos locales y de Amigos al abrir la app")
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                    }
                                }
                                .tint(BevelColors.emeraldEnd)

                                Divider().background(BevelColors.divider)

                                Button {
                                    AppHaptics.selection()
                                    showLegalSheet = true
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "doc.text.fill")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(BevelColors.skyBlue)
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill(BevelColors.skyBlue.opacity(0.14)))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Normas de comunidad y Privacidad")
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text("Políticas de seguridad, reportes y protección de datos")
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(15)
                        }

                        if !friends.blockedUserIds.isEmpty {
                            BevelCard(cornerRadius: 18) {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("USUARIOS BLOQUEADOS (\(friends.blockedUserIds.count))")
                                        .font(ImprovingFont.microLabel(10))
                                        .foregroundColor(BevelColors.textMuted)
                                    ForEach(Array(friends.blockedUserIds).sorted(), id: \.self) { blockedId in
                                        let label = friends.profilesById[blockedId]?.displayName ?? "Usuario bloqueado"
                                        HStack {
                                            Text(label)
                                                .font(ImprovingFont.body(13.5))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Spacer()
                                            Button("Desbloquear") {
                                                AppHaptics.lightImpact()
                                                Task { _ = await friends.unblockUser(targetUserId: blockedId, store: store) }
                                            }
                                            .font(ImprovingFont.caption(12))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.skyBlue)
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.vertical, 3)
                                    }
                                }
                                .padding(15)
                            }
                        }

                        Button {
                            AppHaptics.success()
                            let savedDraft = binding.wrappedValue
                            Task {
                                await friends.updateMyProfile(savedDraft, store: store)
                                dismiss()
                            }
                        } label: {
                            Text("Guardar cambios y sincronizar")
                                .font(ImprovingFont.cardTitle(15))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Capsule().fill(BevelColors.emeraldEnd))
                        }
                        .disabled(friends.isLoading)
                        .buttonStyle(.plain)

                        HStack(spacing: 10) {
                            Button {
                                Task {
                                    await friends.signOut()
                                    dismiss()
                                }
                            } label: {
                                Text("Cerrar sesión")
                                    .font(ImprovingFont.caption(13))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(BevelColors.card))
                                    .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)

                            Button(role: .destructive) {
                                showDeleteConfirm = true
                            } label: {
                                Text("Eliminar cuenta")
                                    .font(ImprovingFont.caption(13))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.coralHigh)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(BevelColors.coralSoftBg))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Perfil y Seguridad")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .onAppear {
            draft = friends.myProfile
            Task { await friends.fetchMfaFactors() }
        }
        .sheet(isPresented: $showTwoFactorSheet) {
            TwoFactorSetupSheet(store: store, friends: friends)
        }
        .sheet(isPresented: $showChangePasswordSheet) {
            ChangePasswordSheet(friends: friends)
        }
        .sheet(isPresented: $showLegalSheet) {
            LegalAndMedicalInfoSheet(initialSection: .communityGuidelines)
        }
        .alert("¿Eliminar tu cuenta y datos sociales?", isPresented: $showDeleteConfirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Eliminar permanentemente", role: .destructive) {
                Task {
                    await friends.deleteMyAccountCompletely()
                    dismiss()
                }
            }
        } message: {
            Text("Se borrarán de forma permanente tu cuenta de inicio de sesión, perfil social, amistades, grupos y snapshots en la nube. Tus datos locales de salud en este iPhone NO se tocan.")
        }
    }

    private func privacyToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .font(ImprovingFont.body(14))
            .foregroundColor(BevelColors.textPrimary)
            .tint(BevelColors.emeraldEnd)
    }
}

struct CreateChallengeSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let preselectedFriendId: String?

    @State private var chosenFriendId: String = ""
    @State private var chosenMetric: SocialRankingMetric = .strain
    @State private var chosenScoringMode: SocialChallengeScoringMode = .total

    var body: some View {
        let accent = AmigosSemantic.metricColor(for: chosenMetric)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 15) {
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("ELIGE A TU RIVAL")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textMuted)
                            ForEach(friends.acceptedFriends) { f in
                                let sel = (chosenFriendId == f.userId)
                                Button {
                                    AppHaptics.selection()
                                    chosenFriendId = f.userId
                                } label: {
                                    AiGlassInsetTile(cornerRadius: 13, borderAccent: sel ? DetailSemanticColors.recoveryGreen.opacity(0.6) : nil) {
                                        HStack(spacing: 10) {
                                            AmigosAvatarCircle(emoji: f.avatarEmoji, colorHex: f.avatarColorHex, size: 34)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(f.displayName)
                                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                                Text(f.wearableBadge)
                                                    .font(.system(size: 10.5, design: .rounded))
                                                    .foregroundColor(AiRedesignPalette.textMuted)
                                            }
                                            Spacer()
                                            Image(systemName: sel ? "checkmark.circle.fill" : "circle")
                                                .foregroundColor(sel ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textMuted)
                                        }
                                        .padding(10)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(14)
                    }

                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("MÉTRICA DEL RETO (7 DÍAS)")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textMuted)
                            HStack(spacing: 6) {
                                ForEach(SocialRankingMetric.allCases) { m in
                                    let mColor = AmigosSemantic.metricColor(for: m)
                                    Button {
                                        AppHaptics.selection()
                                        chosenMetric = m
                                    } label: {
                                        Text(m.label)
                                            .font(.system(size: 11, weight: chosenMetric == m ? .bold : .medium, design: .rounded))
                                            .foregroundColor(chosenMetric == m ? .white : AiRedesignPalette.textSecondary)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 9)
                                            .background(Capsule().fill(chosenMetric == m ? mColor : AiRedesignPalette.nestedTile))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(14)
                    }

                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("MODO DE PUNTUACIÓN")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textMuted)
                            VStack(spacing: 7) {
                                ForEach(SocialChallengeScoringMode.allCases) { mode in
                                    let sel = (chosenScoringMode == mode)
                                    Button {
                                        AppHaptics.selection()
                                        chosenScoringMode = mode
                                    } label: {
                                        AiGlassInsetTile(cornerRadius: 13, borderAccent: sel ? accent.opacity(0.6) : nil) {
                                            HStack(spacing: 10) {
                                                AiGlassIconBadge(systemName: mode.icon, tint: sel ? accent : AiRedesignPalette.textSecondary, size: 32, iconSize: 13)
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(mode.label)
                                                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                                    Text(mode.subtitle)
                                                        .font(.system(size: 11, design: .rounded))
                                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                                        .fixedSize(horizontal: false, vertical: true)
                                                }
                                                Spacer(minLength: 4)
                                                Image(systemName: sel ? "checkmark.circle.fill" : "circle")
                                                    .foregroundColor(sel ? accent : AiRedesignPalette.textMuted)
                                            }
                                            .padding(10)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(14)
                    }

                    Button {
                        AppHaptics.success()
                        Task {
                            let ok = await friends.createChallenge(
                                opponentId: chosenFriendId,
                                metric: chosenMetric,
                                scoringMode: chosenScoringMode,
                                store: store
                            )
                            if ok { dismiss() }
                        }
                    } label: {
                        Text("Enviar reto de 7 días")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(AiLiquidPrimaryPill(tint: accent))
                    }
                    .disabled(chosenFriendId.isEmpty || friends.isLoading)
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Nuevo reto 1v1")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .onAppear {
            chosenFriendId = preselectedFriendId ?? friends.acceptedFriends.first?.userId ?? ""
        }
        .presentationDetents([.large])
    }
}

struct FriendDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let friend: SocialProfile
    let todayIso: String

    @State private var comparisonMetric: SocialRankingMetric = .recovery
    @State private var showRemoveConfirm: Bool = false
    @State private var showQuickChallenge: Bool = false
    @State private var showReportBlockSheet: Bool = false

    private var recentDays: [SocialDailySnapshot] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let userMap = friends.snapshotsByUser[friend.userId] ?? [:]
        return (0..<7).compactMap { back in
            guard let dt = cal.date(byAdding: .day, value: -back, to: today) else { return nil }
            let iso = store.isoFormatter.string(from: dt)
            return userMap[iso]
        }
    }

    var body: some View {
        let me = friends.currentUserId ?? ""
        let friendToday = friends.snapshot(for: friend.userId, dateIso: todayIso)
        let myToday = friends.snapshot(for: me, dateIso: todayIso)
        let streak = ImprovingFriendsService.computeActiveStreakDays(
            userId: friend.userId,
            todayIso: todayIso,
            snapshotsByUser: friends.snapshotsByUser
        )
        let h2h = ImprovingFriendsService.computeHeadToHead(
            myUserId: me,
            opponentUserId: friend.userId,
            challenges: friends.challenges,
            snapshotsByUser: friends.snapshotsByUser,
            todayIso: todayIso
        )
        let my14 = ImprovingFriendsService.trailingMetricSeries(
            for: me,
            metric: comparisonMetric,
            days: 14,
            todayIso: todayIso,
            snapshotsByUser: friends.snapshotsByUser
        )
        let friend14 = ImprovingFriendsService.trailingMetricSeries(
            for: friend.userId,
            metric: comparisonMetric,
            days: 14,
            todayIso: todayIso,
            snapshotsByUser: friends.snapshotsByUser
        )

        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 15) {
                    // Hero Friend Profile Card
                    AiSurfaceCard(cornerRadius: 22, ambientTint: AmigosSemantic.recoveryColor(for: friendToday?.recoveryPct)) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 13) {
                                AmigosAvatarCircle(emoji: friend.avatarEmoji, colorHex: friend.avatarColorHex, size: 54)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(friend.displayName)
                                        .font(.system(size: 19, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    HStack(spacing: 6) {
                                        Text(friend.wearableBadge)
                                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                        if streak >= 2 && !friend.stealthMode {
                                            Text("🔥 \(streak)d racha")
                                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                                .foregroundColor(AiRedesignPalette.amberPillFg)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(AiRedesignPalette.amberPillBg))
                                        }
                                    }
                                    if h2h.completedCount > 0 {
                                        Text("Duelos H2H: \(h2h.wins)V · \(h2h.draws)E · \(h2h.losses)D")
                                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.primaryAccent)
                                    }
                                }
                                Spacer()
                                Button {
                                    AppHaptics.lightImpact()
                                    showQuickChallenge = true
                                } label: {
                                    Label("Retar", systemImage: "bolt.fill")
                                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 8.5)
                                        .background(AiLiquidPrimaryPill(tint: DetailSemanticColors.strainWarm))
                                }
                                .buttonStyle(.plain)
                            }

                            if !friend.stealthMode, let note = friendToday?.dailyNote, !note.isEmpty {
                                let mood = friendToday?.moodTag.flatMap(SocialMoodTag.init(rawValue:))
                                AiGlassInsetTile(cornerRadius: 12, borderAccent: mood?.tintColor.opacity(0.4)) {
                                    HStack(spacing: 7) {
                                        if let mood { Text(mood.emoji) }
                                        Text("«\(note)»")
                                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                }
                            }
                        }
                        .padding(15)
                    }

                    if friend.stealthMode {
                        AiSurfaceCard(cornerRadius: 18) {
                            HStack(spacing: 8) {
                                Image(systemName: "eye.slash.fill")
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                Text("\(friend.displayName) tiene activado el Modo Sigilo.")
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            .padding(15)
                        }
                    } else {
                        // Head-to-Head Today Comparison
                        if let fSnap = friendToday, let mSnap = myToday {
                            AiSurfaceCard(cornerRadius: 22) {
                                VStack(alignment: .leading, spacing: 11) {
                                    Text("CARA A CARA HOY")
                                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                        .tracking(0.6)
                                        .foregroundColor(AiRedesignPalette.textMuted)

                                    HStack(spacing: 8) {
                                        h2hStatColumn(title: "Esfuerzo", myVal: mSnap.strainPct.map { "\($0)%" } ?? "—", friendVal: fSnap.strainPct.map { "\($0)%" } ?? "—", tint: DetailSemanticColors.strainWarm)
                                        h2hStatColumn(title: "Recup.", myVal: mSnap.recoveryPct.map { "\($0)%" } ?? "—", friendVal: fSnap.recoveryPct.map { "\($0)%" } ?? "—", tint: DetailSemanticColors.recoveryGreen)
                                        h2hStatColumn(title: "Sueño", myVal: mSnap.sleepPct.map { "\($0)%" } ?? "—", friendVal: fSnap.sleepPct.map { "\($0)%" } ?? "—", tint: DetailSemanticColors.sleepBlue)
                                    }
                                }
                                .padding(14)
                            }
                        }

                        // Interactive 14-Day Dual Comparison Chart (Oura Circles style)
                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(alignment: .leading, spacing: 11) {
                                Text("COMPARATIVA 14 DÍAS")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .tracking(0.6)
                                    .foregroundColor(AiRedesignPalette.textMuted)

                                HStack(spacing: 5) {
                                    ForEach(SocialRankingMetric.allCases) { m in
                                        let sel = (comparisonMetric == m)
                                        let col = AmigosSemantic.metricColor(for: m)
                                        Button {
                                            AppHaptics.selection()
                                            withAnimation(.easeOut(duration: 0.18)) { comparisonMetric = m }
                                        } label: {
                                            Text(m.label)
                                                .font(.system(size: 10.5, weight: sel ? .bold : .medium, design: .rounded))
                                                .foregroundColor(sel ? .white : AiRedesignPalette.textSecondary)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 7)
                                                .background(Capsule().fill(sel ? col : AiRedesignPalette.nestedTile))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.8)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }

                                AmigosDualComparisonChart(
                                    mySeries: my14,
                                    friendSeries: friend14,
                                    myLabel: "Tú",
                                    friendLabel: friend.displayName.split(separator: " ").first.map(String.init) ?? friend.displayName,
                                    metric: comparisonMetric
                                )
                            }
                            .padding(14)
                        }

                        Text("ÚLTIMOS 7 DÍAS")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundColor(AiRedesignPalette.textMuted)

                        if recentDays.isEmpty {
                            Text("Sin historial compartido en los últimos 7 días.")
                                .font(ImprovingFont.caption(13))
                                .foregroundColor(AiRedesignPalette.textMuted)
                        } else {
                            ForEach(recentDays) { snap in
                                AiSurfaceCard(cornerRadius: 18) {
                                    VStack(alignment: .leading, spacing: 9) {
                                        HStack {
                                            Text(snap.dateIso == todayIso ? "Hoy (\(snap.dateIso))" : snap.dateIso)
                                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                                .foregroundColor(AiRedesignPalette.textSecondary)
                                            Spacer()
                                            if !snap.workoutsSummary.isEmpty {
                                                Text("\(snap.workoutsSummary.count) entreno\(snap.workoutsSummary.count == 1 ? "" : "s")")
                                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                                    .foregroundColor(DetailSemanticColors.strainWarm)
                                            }
                                        }
                                        AmigosMiniRingsTrio(snapshot: snap, compact: true)
                                    }
                                    .padding(13)
                                }
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            AppHaptics.selection()
                            showReportBlockSheet = true
                        } label: {
                            Label("Reportar / Bloquear", systemImage: "hand.raised.fill")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.strainWarm)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(AiRedesignPalette.amberPillBg))
                        }
                        .buttonStyle(.plain)

                        Button(role: .destructive) {
                            showRemoveConfirm = true
                        } label: {
                            Text("Eliminar amigo")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.hrCoral)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(AiRedesignPalette.coralPillBg))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 6)
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle(friend.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showQuickChallenge) {
            CreateChallengeSheet(store: store, friends: friends, preselectedFriendId: friend.userId)
        }
        .sheet(isPresented: $showReportBlockSheet) {
            ReportOrBlockUserSheet(store: store, friends: friends, targetProfile: friend) {
                dismiss()
            }
        }
        .alert("¿Eliminar amigo?", isPresented: $showRemoveConfirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Eliminar", role: .destructive) {
                if let fid = friends.friendshipId(with: friend.userId) {
                    Task {
                        await friends.removeFriendship(friendshipId: fid, store: store)
                        dismiss()
                    }
                }
            }
        } message: {
            Text("Dejaréis de ver vuestras métricas compartidas hasta que os volváis a invitar.")
        }
    }

    private func h2hStatColumn(title: String, myVal: String, friendVal: String, tint: Color) -> some View {
        AiGlassInsetTile(cornerRadius: 13) {
            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundColor(tint)
                HStack(spacing: 6) {
                    VStack(spacing: 1) {
                        Text("Tú")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text(myVal)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                    Rectangle()
                        .fill(AiRedesignPalette.divider)
                        .frame(width: 1, height: 22)
                    VStack(spacing: 1) {
                        Text("Amigo")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text(friendVal)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 6)
        }
    }
}

// MARK: - Daily Moment Editor Sheet (Phase 2 — Short Status & Mood Tag)

struct DailyMomentEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let dateIso: String

    @State private var noteDraft: String = ""
    @State private var selectedMood: SocialMoodTag? = nil

    private let quickPresets: [String] = [
        "Noche de 10, hoy toca entrenar fuerte",
        "Piernas cargadas pero cumpliendo",
        "Día de descarga, sueño y movilidad",
        "En busca de récord personal hoy"
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 11) {
                            Text("TU ESTADO DE HOY")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textMuted)

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(SocialMoodTag.allCases) { tag in
                                    let active = (selectedMood == tag)
                                    Button {
                                        AppHaptics.selection()
                                        selectedMood = active ? nil : tag
                                    } label: {
                                        AiGlassInsetTile(cornerRadius: 13, borderAccent: active ? tag.tintColor.opacity(0.7) : nil) {
                                            VStack(spacing: 4) {
                                                Text(tag.emoji)
                                                    .font(.system(size: 20))
                                                Text(tag.label)
                                                    .font(.system(size: 11, weight: active ? .bold : .medium, design: .rounded))
                                                    .foregroundColor(active ? tag.tintColor : AiRedesignPalette.textPrimary)
                                                    .lineLimit(1)
                                            }
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 10)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(14)
                    }

                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("NOTA BREVE (VISIBLE PARA TUS AMIGOS)")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .tracking(0.6)
                                    .foregroundColor(AiRedesignPalette.textMuted)
                                Spacer()
                                Text("\(min(noteDraft.count, 90))/90")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(noteDraft.count > 80 ? DetailSemanticColors.strainWarm : AiRedesignPalette.textMuted)
                            }

                            TextField("Ej. Piernas tocadas tras el partido de ayer…", text: $noteDraft)
                                .font(ImprovingFont.body(14.5))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                                .onChange(of: noteDraft) { _, val in
                                    if val.count > 90 { noteDraft = String(val.prefix(90)) }
                                }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(quickPresets, id: \.self) { preset in
                                        Button {
                                            AppHaptics.selection()
                                            noteDraft = preset
                                        } label: {
                                            Text(preset)
                                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                                .foregroundColor(AiRedesignPalette.textSecondary)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(14)
                    }

                    Button {
                        AppHaptics.success()
                        Task {
                            let ok = await friends.saveDailyMoment(
                                dateIso: dateIso,
                                note: noteDraft,
                                moodTag: selectedMood,
                                store: store
                            )
                            if ok { dismiss() }
                        }
                    } label: {
                        Text("Publicar momento")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.activeGreen))
                    }
                    .disabled(friends.isLoading)
                    .buttonStyle(.plain)

                    if !noteDraft.isEmpty || selectedMood != nil {
                        Button(role: .destructive) {
                            Task {
                                let ok = await friends.saveDailyMoment(dateIso: dateIso, note: "", moodTag: nil, store: store)
                                if ok { dismiss() }
                            }
                        } label: {
                            Text("Borrar momento de hoy")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.hrCoral)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Momento del día")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .onAppear {
            if let uid = friends.currentUserId, let snap = friends.snapshot(for: uid, dateIso: dateIso) {
                noteDraft = snap.dailyNote ?? ""
                selectedMood = snap.moodTag.flatMap(SocialMoodTag.init(rawValue:))
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Create Cooperative Circle Goal Sheet (Phase 2)

struct CreateCircleGoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let circle: SocialCircle

    @State private var titleDraft: String = "Semana activa en equipo"
    @State private var chosenMetric: SocialCircleGoalMetric = .activeMinutes
    @State private var targetDraft: String = "600"
    @State private var durationDays: Int = 7

    var body: some View {
        let accent = chosenMetric.accentColor
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    AiSurfaceCard(cornerRadius: 20, ambientTint: accent) {
                        VStack(alignment: .leading, spacing: 11) {
                            Text("PLANTILLAS RÁPIDAS · \(circle.name.uppercased())")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textMuted)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    goalTemplateChip("600 min activos", metric: .activeMinutes, target: 600, days: 7)
                                    goalTemplateChip("15 entrenos juntos", metric: .workouts, target: 15, days: 7)
                                    goalTemplateChip("150k pasos", metric: .steps, target: 150_000, days: 7)
                                    goalTemplateChip("1.200 pts esfuerzo", metric: .strainPoints, target: 1200, days: 7)
                                }
                            }
                        }
                        .padding(14)
                    }

                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("CONFIGURA EL RETO GRUPAL")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textMuted)

                            TextField("Título del reto", text: $titleDraft)
                                .font(ImprovingFont.body(14.5))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))

                            HStack(spacing: 6) {
                                ForEach(SocialCircleGoalMetric.allCases) { m in
                                    let sel = (chosenMetric == m)
                                    Button {
                                        AppHaptics.selection()
                                        chosenMetric = m
                                        targetDraft = "\(Int(m.defaultWeeklyTarget))"
                                    } label: {
                                        Text(m.label)
                                            .font(.system(size: 10.5, weight: sel ? .bold : .medium, design: .rounded))
                                            .foregroundColor(sel ? .white : AiRedesignPalette.textSecondary)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 8)
                                            .background(Capsule().fill(sel ? m.accentColor : AiRedesignPalette.nestedTile))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.78)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Objetivo (\(chosenMetric.unitSuffix))")
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                    TextField("600", text: $targetDraft)
                                        .keyboardType(.numberPad)
                                        .keyboardDoneToolbar()
                                        .font(.system(size: 16, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(RoundedRectangle(cornerRadius: 11).fill(AiRedesignPalette.nestedTile))
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Duración")
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                    HStack(spacing: 5) {
                                        ForEach([7, 14, 30], id: \.self) { d in
                                            let sel = (durationDays == d)
                                            Button {
                                                AppHaptics.selection()
                                                durationDays = d
                                            } label: {
                                                Text("\(d)d")
                                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                                    .foregroundColor(sel ? .white : AiRedesignPalette.textSecondary)
                                                    .padding(.horizontal, 11)
                                                    .padding(.vertical, 10)
                                                    .background(RoundedRectangle(cornerRadius: 10).fill(sel ? accent : AiRedesignPalette.nestedTile))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(14)
                    }

                    Button {
                        AppHaptics.success()
                        let parsedTarget = Double(targetDraft.filter(\.isNumber)) ?? chosenMetric.defaultWeeklyTarget
                        Task {
                            let ok = await friends.createCircleGoal(
                                circleId: circle.id,
                                title: titleDraft,
                                metric: chosenMetric,
                                targetValue: parsedTarget,
                                durationDays: durationDays,
                                store: store
                            )
                            if ok { dismiss() }
                        }
                    } label: {
                        Text("Activar reto cooperativo")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(AiLiquidPrimaryPill(tint: accent))
                    }
                    .disabled(titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || friends.isLoading)
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Reto grupal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func goalTemplateChip(_ title: String, metric: SocialCircleGoalMetric, target: Double, days: Int) -> some View {
        Button {
            AppHaptics.selection()
            titleDraft = title
            chosenMetric = metric
            targetDraft = "\(Int(target))"
            durationDays = days
        } label: {
            HStack(spacing: 5) {
                Image(systemName: metric.icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(metric.accentColor)
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Capsule().fill(AiRedesignPalette.nestedTile))
            .overlay(Capsule().strokeBorder(metric.accentColor.opacity(0.35), lineWidth: 0.7))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Shared Reusable Pieces

struct AmigosAvatarCircle: View {
    let emoji: String
    let colorHex: String
    let size: CGFloat

    var body: some View {
        let col = ImprovingFriendsService.avatarColor(fromHex: colorHex)
        Text(emoji)
            .font(.system(size: size * 0.46))
            .frame(width: size, height: size)
            .background(Circle().fill(col.opacity(0.22)))
            .overlay(Circle().strokeBorder(col.opacity(0.5), lineWidth: 1))
    }
}

struct AmigosBannerView: View {
    let text: String
    let isError: Bool
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 14))
                .foregroundColor(isError ? BevelColors.coralHigh : BevelColors.emeraldEnd)
            Text(text)
                .font(ImprovingFont.caption(12.5))
                .foregroundColor(BevelColors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(BevelColors.textMuted)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isError ? BevelColors.coralSoftBg : BevelColors.greenSoftBg)
        )
    }
}

// MARK: - Password Strength Meter, Password Recovery, Change Password & 2FA TOTP Setup Sheets

struct PasswordStrengthMeterView: View {
    let evaluation: PasswordStrengthEvaluation

    private var barColor: Color {
        switch evaluation.score {
        case 0, 1: return BevelColors.coralHigh
        case 2: return BevelColors.amberStart
        default: return BevelColors.emeraldEnd
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { idx in
                    Capsule()
                        .fill(idx < evaluation.score ? barColor : BevelColors.trackGroove)
                        .frame(height: 4)
                }
                Text(evaluation.label)
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(barColor)
                    .padding(.leading, 4)
            }

            HStack(spacing: 10) {
                checkPill("8+ caracteres", ok: evaluation.hasMinLength)
                checkPill("Letras", ok: evaluation.hasLetter)
                checkPill("Núm./símbolo", ok: evaluation.hasDigitOrSymbol)
            }

            if !evaluation.isValidForSignup {
                Text(evaluation.hintText)
                    .font(ImprovingFont.microLabel(10.5))
                    .foregroundColor(BevelColors.coralHigh)
            }
        }
    }

    private func checkPill(_ label: String, ok: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 10))
            Text(label)
                .font(ImprovingFont.microLabel(10))
        }
        .foregroundColor(ok ? BevelColors.emeraldEnd : BevelColors.textMuted)
    }
}

struct PasswordRecoverySheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let initialEmail: String

    @State private var emailInput: String = ""
    @State private var recoveryCode: String = ""
    @State private var newPassword: String = ""
    @State private var codeSent: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if let err = friends.errorMessage {
                        AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                    }
                    if let msg = friends.statusBanner {
                        AmigosBannerView(text: msg, isError: false) { friends.statusBanner = nil }
                    }

                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(codeSent ? "PASO 2 · NUEVA CONTRASEÑA" : "PASO 1 · RECUPERAR ACCESO")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)

                            TextField("tu@correo.com", text: $emailInput)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(ImprovingFont.body(14.5))
                                .foregroundColor(BevelColors.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                            if !codeSent {
                                Button {
                                    AppHaptics.mediumImpact()
                                    Task {
                                        let ok = await friends.requestPasswordRecovery(email: emailInput)
                                        if ok { codeSent = true }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        if friends.isAuthBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                        Text("Enviar código de recuperación")
                                            .font(ImprovingFont.cardTitle(14.5))
                                            .foregroundColor(.white)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Capsule().fill(BevelColors.skyBlue))
                                }
                                .disabled(friends.isAuthBusy || !emailInput.contains("@"))
                                .buttonStyle(.plain)
                            } else {
                                Text("Abre el correo en tu iPhone y pulsa «Reset password»: Improving se abrirá solo para elegir tu nueva contraseña. Si tu correo trae código de 6 dígitos, también puedes pegarlo aquí:")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)

                                TextField("Código de 6 dígitos (opcional)", text: $recoveryCode)
                                    .keyboardType(.numberPad)
                                    .textContentType(.oneTimeCode)
                                    .font(ImprovingFont.body(14.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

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

                                Button {
                                    AppHaptics.mediumImpact()
                                    Task {
                                        let ok = await friends.completePasswordRecovery(
                                            email: emailInput,
                                            code: recoveryCode,
                                            newPassword: newPassword,
                                            store: store
                                        )
                                        if ok {
                                            AppHaptics.success()
                                            dismiss()
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        if friends.isAuthBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                        Text("Restablecer contraseña y entrar")
                                            .font(ImprovingFont.cardTitle(14.5))
                                            .foregroundColor(.white)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                                }
                                .disabled(friends.isAuthBusy || recoveryCode.filter(\.isNumber).count < 6)
                                .buttonStyle(.plain)

                                Button("Reenviar correo") {
                                    Task { _ = await friends.requestPasswordRecovery(email: emailInput) }
                                }
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.skyBlue)
                            }
                        }
                        .padding(15)
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Recuperar contraseña")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .onAppear {
            if emailInput.isEmpty {
                emailInput = friends.pendingRecoveryEmail ?? initialEmail
            }
            if friends.pendingRecoveryEmail != nil {
                codeSent = true
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ChangePasswordSheet: View {
    @Environment(\.dismiss) private var dismiss
    var friends: ImprovingFriendsService

    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""

    private var passwordsMatch: Bool { !newPassword.isEmpty && newPassword == confirmPassword }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if let err = friends.errorMessage {
                        AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                    }

                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("NUEVA CONTRASEÑA")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)

                            SecureField("Mínimo 8 caracteres (letras + número)", text: $newPassword)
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
                                    let ok = await friends.changePassword(newPassword: newPassword)
                                    if ok {
                                        AppHaptics.success()
                                        dismiss()
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if friends.isMfaBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                    Text("Actualizar contraseña")
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(.white)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Capsule().fill(BevelColors.emeraldEnd))
                            }
                            .disabled(friends.isMfaBusy || !passwordsMatch)
                            .buttonStyle(.plain)
                        }
                        .padding(15)
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Cambiar contraseña")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct TwoFactorSetupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var verifyCode: String = ""
    @State private var copiedSecret: Bool = false
    @State private var factorPendingDisable: SocialMfaFactor? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if let err = friends.errorMessage {
                        AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                    }

                    if friends.isMfaEnabled {
                        BevelCard(cornerRadius: 18, borderColor: BevelColors.emeraldEnd.opacity(0.45)) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 10) {
                                    Image(systemName: "checkmark.shield.fill")
                                        .font(.system(size: 24))
                                        .foregroundColor(BevelColors.emeraldEnd)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Doble factor (2FA) activo")
                                            .font(ImprovingFont.cardTitle(16))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Nivel actual: \(friends.currentAal.uppercased()) · Exigido por servidor RLS")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.emeraldEnd)
                                    }
                                }
                                Text("Nadie podrá leer tus datos ni entrar a tu perfil aunque conociera tu contraseña sin tu código temporal de 6 dígitos.")
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(BevelColors.textSecondary)

                                ForEach(friends.verifiedTotpFactors) { factor in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(factor.friendlyName ?? "App autenticadora (TOTP)")
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text("Verificado · TOTP")
                                                .font(ImprovingFont.microLabel(10.5))
                                                .foregroundColor(BevelColors.textMuted)
                                        }
                                        Spacer()
                                        Button("Desactivar") {
                                            factorPendingDisable = factor
                                        }
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.coralHigh)
                                    }
                                    .padding(12)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                                }
                            }
                            .padding(15)
                        }
                    } else if let enrollment = friends.pendingMfaEnrollment {
                        BevelCard(cornerRadius: 20) {
                            VStack(alignment: .leading, spacing: 13) {
                                Text("CONFIGURA TU APP AUTENTICADORA")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)

                                Text("Pulsa el botón para abrirlo en Contraseñas de Apple, escanea el QR desde otro dispositivo o copia la clave secreta:")
                                    .font(ImprovingFont.body(12.5))
                                    .foregroundColor(BevelColors.textSecondary)

                                if let qrImg = Self.makeQrCodeImage(from: enrollment.uri) {
                                    HStack {
                                        Spacer()
                                        Image(uiImage: qrImg)
                                            .interpolation(.none)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 170, height: 170)
                                            .padding(12)
                                            .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
                                        Spacer()
                                    }
                                }

                                if let otpUrl = URL(string: enrollment.uri) {
                                    Button {
                                        AppHaptics.lightImpact()
                                        openURL(otpUrl)
                                    } label: {
                                        Label("Abrir en Contraseñas / Authenticator", systemImage: "key.viewfinder")
                                            .font(ImprovingFont.caption(13.5))
                                            .fontWeight(.bold)
                                            .foregroundColor(.white)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 12)
                                            .background(Capsule().fill(BevelColors.skyBlue))
                                    }
                                    .buttonStyle(.plain)
                                }

                                HStack(spacing: 8) {
                                    Text(enrollment.secret)
                                        .font(ImprovingFont.caption(12))
                                        .monospaced()
                                        .foregroundColor(BevelColors.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Button {
                                        UIPasteboard.general.setItems(
                                            [[UTType.plainText.identifier: enrollment.secret]],
                                            options: [
                                                .localOnly: true,
                                                .expirationDate: Date().addingTimeInterval(60)
                                            ]
                                        )
                                        AppHaptics.success()
                                        copiedSecret = true
                                    } label: {
                                        Label(copiedSecret ? "Copiada" : "Copiar clave", systemImage: copiedSecret ? "checkmark" : "doc.on.doc")
                                            .font(ImprovingFont.microLabel(11))
                                            .foregroundColor(BevelColors.emeraldEnd)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))

                                Divider().background(BevelColors.divider)

                                Text("INTRODUCE EL CÓDIGO DE 6 DÍGITOS PARA ACTIVAR")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)

                                TextField("000000", text: $verifyCode)
                                    .keyboardType(.numberPad)
                                    .textContentType(.oneTimeCode)
                                    .multilineTextAlignment(.center)
                                    .font(ImprovingFont.metricHero(26))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                                Button {
                                    AppHaptics.mediumImpact()
                                    Task {
                                        let ok = await friends.confirmTotpEnrollment(code: verifyCode, store: store)
                                        if ok {
                                            AppHaptics.success()
                                            verifyCode = ""
                                            dismiss()
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        if friends.isMfaBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                        Text("Confirmar y activar 2FA")
                                            .font(ImprovingFont.cardTitle(15))
                                            .foregroundColor(.white)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                                }
                                .disabled(friends.isMfaBusy || verifyCode.filter(\.isNumber).count < 6)
                                .buttonStyle(.plain)
                            }
                            .padding(15)
                        }
                    } else {
                        BevelCard(cornerRadius: 20) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 11) {
                                    Image(systemName: "lock.shield.fill")
                                        .font(.system(size: 24))
                                        .foregroundColor(BevelColors.skyBlue)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Protege tu cuenta con 2FA")
                                            .font(ImprovingFont.cardTitle(16))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Compatible con Contraseñas de Apple, Google Authenticator y 1Password")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                }
                                Text("Al activarlo, el servidor Postgres bloqueará automáticamente cualquier acceso a tus datos sociales hasta verificar el código de 6 dígitos (nivel AAL2).")
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(BevelColors.textSecondary)

                                Button {
                                    AppHaptics.mediumImpact()
                                    Task { await friends.startTotpEnrollment() }
                                } label: {
                                    HStack(spacing: 6) {
                                        if friends.isMfaBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                        Text("Configurar 2FA ahora")
                                            .font(ImprovingFont.cardTitle(15))
                                            .foregroundColor(.white)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                                }
                                .disabled(friends.isMfaBusy)
                                .buttonStyle(.plain)
                            }
                            .padding(16)
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Autenticación 2FA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") {
                        Task { await friends.cancelTotpEnrollment() }
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            Task { await friends.fetchMfaFactors() }
        }
        .alert("¿Desactivar 2FA?", isPresented: Binding(get: { factorPendingDisable != nil }, set: { if !$0 { factorPendingDisable = nil } })) {
            Button("Cancelar", role: .cancel) { factorPendingDisable = nil }
            Button("Desactivar", role: .destructive) {
                if let f = factorPendingDisable {
                    factorPendingDisable = nil
                    Task { await friends.disableTotpFactor(factorId: f.id) }
                }
            }
        } message: {
            Text("Tu cuenta volverá a iniciar sesión solo con contraseña o Apple ID.")
        }
        .presentationDetents([.medium, .large])
    }

    private static func makeQrCodeImage(from string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImg)
    }
}

// MARK: - Report & Block User Sheet (App Store Review Guideline 1.2 UGC Moderation)

struct ReportOrBlockUserSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let targetProfile: SocialProfile
    let onBlockedOrReported: () -> Void

    @State private var selectedReason: SocialReportReason = .inappropriate
    @State private var detailsText: String = ""
    @State private var alsoBlockUser: Bool = true
    @State private var showBlockOnlyConfirm: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    AiSurfaceCard(cornerRadius: 20, ambientTint: DetailSemanticColors.strainWarm) {
                        HStack(spacing: 12) {
                            AmigosAvatarCircle(emoji: targetProfile.avatarEmoji, colorHex: targetProfile.avatarColorHex, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(targetProfile.displayName)
                                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text("Puedes reportar contenido inapropiado y/o bloquear a este usuario de inmediato.")
                                    .font(.system(size: 12, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(14)
                    }

                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("MOTIVO DEL REPORTE")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textMuted)

                            ForEach(SocialReportReason.allCases) { reason in
                                let sel = (selectedReason == reason)
                                Button {
                                    AppHaptics.selection()
                                    selectedReason = reason
                                } label: {
                                    AiGlassInsetTile(cornerRadius: 13, borderAccent: sel ? DetailSemanticColors.strainWarm.opacity(0.65) : nil) {
                                        HStack(spacing: 10) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(reason.label)
                                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                                Text(reason.subtitle)
                                                    .font(.system(size: 11, design: .rounded))
                                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                            }
                                            Spacer(minLength: 4)
                                            Image(systemName: sel ? "checkmark.circle.fill" : "circle")
                                                .foregroundColor(sel ? DetailSemanticColors.strainWarm : AiRedesignPalette.textMuted)
                                        }
                                        .padding(10)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(14)
                    }

                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("DETALLES ADICIONALES (OPCIONAL)")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textMuted)

                            TextField("Ej. Nota ofensiva en el feed de hoy…", text: $detailsText, axis: .vertical)
                                .lineLimit(2...4)
                                .font(ImprovingFont.body(14))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))

                            Toggle(isOn: $alsoBlockUser) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Bloquear inmediatamente a \(targetProfile.displayName)")
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("Oculta al instante su perfil, momentos, reacciones y duelos en tu feed.")
                                        .font(.system(size: 11, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }
                            }
                            .tint(DetailSemanticColors.hrCoral)
                        }
                        .padding(14)
                    }

                    Button {
                        AppHaptics.mediumImpact()
                        Task {
                            _ = await friends.reportContent(
                                targetUserId: targetProfile.userId,
                                contentType: "profile",
                                contentId: nil,
                                reason: selectedReason,
                                details: detailsText
                            )
                            if alsoBlockUser {
                                _ = await friends.blockUser(targetUserId: targetProfile.userId, store: store)
                            }
                            dismiss()
                            if alsoBlockUser { onBlockedOrReported() }
                        }
                    } label: {
                        HStack(spacing: 7) {
                            if friends.isLoading { ProgressView().tint(.white).scaleEffect(0.85) }
                            Text(alsoBlockUser ? "Enviar reporte y bloquear usuario" : "Enviar reporte")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(AiLiquidPrimaryPill(tint: alsoBlockUser ? DetailSemanticColors.hrCoral : DetailSemanticColors.strainWarm))
                    }
                    .disabled(friends.isLoading)
                    .buttonStyle(.plain)

                    Button(role: .destructive) {
                        showBlockOnlyConfirm = true
                    } label: {
                        Text("Solo bloquear sin enviar reporte")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Reportar o bloquear")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancelar") { dismiss() }
                }
            }
        }
        .alert("¿Bloquear a \(targetProfile.displayName)?", isPresented: $showBlockOnlyConfirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Bloquear ahora", role: .destructive) {
                Task {
                    let ok = await friends.blockUser(targetUserId: targetProfile.userId, store: store)
                    if ok {
                        dismiss()
                        onBlockedOrReported()
                    }
                }
            }
        } message: {
            Text("Dejarás de ver al instante su actividad, momentos, reacciones y duelos. Podrás desbloquearlo cuando quieras desde Perfil y Seguridad.")
        }
        .presentationDetents([.large])
    }
}
