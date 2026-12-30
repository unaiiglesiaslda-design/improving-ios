import SwiftUI

// MARK: - Legal, Privacy, Community Guidelines & Scientific Sources Sheet (App Store 1.2 / 1.4.1 / 5.1.1)

enum LegalSheetInitialSection: String, Identifiable, Sendable {
    case medicalAndSources
    case privacyAndTerms
    case communityGuidelines

    var id: String { rawValue }
}

struct LegalAndMedicalInfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    var initialSection: LegalSheetInitialSection = .medicalAndSources

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if initialSection == .communityGuidelines {
                        communityCard
                        privacyCard
                        medicalDisclaimerCard
                        scientificSourcesCard
                    } else if initialSection == .privacyAndTerms {
                        privacyCard
                        communityCard
                        medicalDisclaimerCard
                        scientificSourcesCard
                    } else {
                        medicalDisclaimerCard
                        scientificSourcesCard
                        privacyCard
                        communityCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Información legal y fuentes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
            }
        }
    }

    private var medicalDisclaimerCard: some View {
        AiSurfaceCard(cornerRadius: 20, ambientTint: DetailSemanticColors.strainWarm) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    AiGlassIconBadge(systemName: "cross.case.fill", tint: DetailSemanticColors.strainWarm, size: 36, iconSize: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AVISO DE BIENESTAR Y SALUD")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text("No es un dispositivo médico")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                }

                Text(AppDistributionChannel.medicalDisclaimerShort)
                    .font(.system(size: 13, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Las puntuaciones de recuperación, esfuerzo, sueño, edad biológica, lectura de analíticas y recomendaciones del Coach IA se calculan a partir de tendencias de bienestar deportivo y no deben emplearse para diagnosticar, tratar, curar ni prevenir enfermedades. Consulta siempre con tu médico ante cualquier síntoma o duda clínica.")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(15)
        }
    }

    private var scientificSourcesCard: some View {
        AiSurfaceCard(cornerRadius: 20, ambientTint: AiRedesignPalette.primaryAccent) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    AiGlassIconBadge(systemName: "books.vertical.fill", tint: AiRedesignPalette.primaryAccent, size: 36, iconSize: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("BASE CIENTÍFICA Y REFERENCIAS")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text("Metodología fisiológica")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                }

                ForEach(Array(AppDistributionChannel.scientificReferences.enumerated()), id: \.offset) { _, ref in
                    AiGlassInsetTile(cornerRadius: 13) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ref.title)
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text(ref.detail)
                                .font(.system(size: 11.5, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                    }
                }
            }
            .padding(15)
        }
    }

    private var privacyCard: some View {
        AiSurfaceCard(cornerRadius: 20, ambientTint: DetailSemanticColors.recoveryGreen) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    AiGlassIconBadge(systemName: "lock.shield.fill", tint: DetailSemanticColors.recoveryGreen, size: 36, iconSize: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("PRIVACIDAD Y DATOS")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text("Privacidad local por diseño")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                }

                bulletRow("Datos de Apple Salud en tu iPhone", "Tu historial biométrico se almacena y procesa localmente en tu dispositivo. Nunca vendemos tus datos ni realizamos seguimiento publicitario.")
                bulletRow(
                    AppDistributionChannel.supportsCloudGemini ? "Coach IA configurable" : "Coach IA 100 % en el dispositivo",
                    AppDistributionChannel.supportsCloudGemini
                        ? "Puedes usar Apple Intelligence 100 % local, desactivar la IA o activar un motor externo de forma voluntaria."
                        : "El análisis de conversaciones, nutrición, fuerza y analíticas se ejecuta localmente en tu iPhone mediante Apple Intelligence y motores fisiológicos deterministas."
                )
                bulletRow("Amigos opcional y controlable", "La pestaña Amigos es 100 % opcional. Solo sincroniza las métricas que tú actives expresamente, con protección RLS por usuario, Modo Sigilo y eliminación permanente de cuenta en 1 toque.")

                if let mailUrl = URL(string: "mailto:\(AppDistributionChannel.supportEmail)") {
                    Link(destination: mailUrl) {
                        HStack(spacing: 6) {
                            Image(systemName: "envelope.fill")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Contacto y privacidad: \(AppDistributionChannel.supportEmail)")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                        .padding(.top, 2)
                    }
                }
            }
            .padding(15)
        }
    }

    private var communityCard: some View {
        AiSurfaceCard(cornerRadius: 20, ambientTint: DetailSemanticColors.sleepBlue) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    AiGlassIconBadge(systemName: "person.2.badge.gearshape.fill", tint: DetailSemanticColors.sleepBlue, size: 36, iconSize: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TÉRMINOS Y NORMAS DE COMUNIDAD")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text("Convivencia en Amigos")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                }

                bulletRow("Tolerancia cero ante abusos", "No se permiten nombres ofensivos, notas abusivas, acoso, spam ni suplantación de identidad en perfiles, grupos o momentos diarios.")
                bulletRow("Bloqueo inmediato y reportes", "Puedes reportar cualquier perfil o contenido y bloquear al usuario al instante desde su ficha. Al bloquearlo, su contenido desaparece inmediatamente de tu feed, grupos y retos.")
                bulletRow("Moderación activa", "Los reportes recibidos se revisan para retirar contenido infractor o suspender cuentas que incumplan estas normas.")
            }
            .padding(15)
        }
    }

    private func bulletRow(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12.5))
                .foregroundColor(DetailSemanticColors.recoveryGreen)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                Text(detail)
                    .font(.system(size: 11.5, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
