import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/date_formatters.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_action_button.dart';
import '../../../../core/widgets/app_titled_card.dart';
import '../../../../core/widgets/lucide_icon.dart';
import '../../../../core/widgets/tinted_icon_circle.dart';
import '../../../pacientes/domain/paciente.dart';

TextStyle _small(Color color) =>
    AppTypography.inter(size: 14, lineHeight: 20, color: color);

/// Avatar do header (`Avatar w-24 h-24 border-4 border-white`): círculo de
/// 96px, borda branca de 4px, fundo branco e as iniciais em `primary`
/// (24px, `text-2xl`).
///
/// No protótipo o bloco do avatar tem `mb-3` e `-mb-16`: ocupa só 44px no
/// header e o restante (52px) avança sobre o `pb-12`, passando 4px da borda
/// inferior do header.
class PerfilAvatar extends StatelessWidget {
  const PerfilAvatar({super.key, required this.initials});

  final String initials;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return SizedBox(
      height: 96 + 12 - 64,
      child: OverflowBox(
        alignment: Alignment.topCenter,
        maxHeight: 96,
        child: Container(
          width: 96,
          height: 96,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 4),
          ),
          child: Text(
            initials,
            style: AppTypography.inter(
              size: 24,
              lineHeight: 32,
              color: colors.primary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Card do nome (`p-6 text-center`): nome (24px/600), 4px abaixo (`mb-1`) a
/// idade (16px, `muted-foreground`) e, 16px abaixo (`mb-4`), o calendário de
/// 16px a 8px da data de nascimento (14px, `muted-foreground`). Idade e data
/// só aparecem se a data estiver informada.
class PerfilInfoCard extends StatelessWidget {
  const PerfilInfoCard({
    super.key,
    required this.paciente,
    required this.today,
  });

  final Paciente paciente;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    final birthDate = paciente.birthDate;
    final age = paciente.ageOn(today);

    return AppCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            paciente.name,
            textAlign: TextAlign.center,
            style: AppTypography.inter(
              size: 24,
              lineHeight: 32,
              weight: FontWeight.w600,
              color: colors.cardForeground,
            ),
          ),
          if (age != null) ...[
            const SizedBox(height: 4),
            Text(
              '$age anos',
              textAlign: TextAlign.center,
              style: AppTypography.inter(
                size: 16,
                lineHeight: 24,
                color: colors.mutedForeground,
              ),
            ),
          ],
          if (birthDate != null) ...[
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                LucideIcon('calendar', size: 16, color: colors.mutedForeground),
                const SizedBox(width: 8),
                Text(
                  formatDdMmYyyy(birthDate),
                  style: _small(colors.mutedForeground),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Card "Endereço" (`p-4`): alfinete `primary` de 20px num círculo de 40px
/// a 10%, a 12px (`gap-3`) do título (16px/500) e, 4px abaixo (`mb-1`), do
/// endereço (14px, `muted-foreground`).
class PerfilEnderecoCard extends StatelessWidget {
  const PerfilEnderecoCard({super.key, required this.address});

  final String address;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TintedIconCircle(
            icon: 'map-pin',
            color: colors.primary,
            size: 40,
            iconSize: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Endereço',
                  style: AppTypography.inter(
                    size: 16,
                    lineHeight: 24,
                    weight: FontWeight.w500,
                    color: colors.cardForeground,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  address.trim().isEmpty ? 'Não informado' : address,
                  style: _small(colors.mutedForeground),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Card "Condições de Saúde" (título `text-lg` com alerta `destructive`):
/// cada condição com um ponto de 8px `destructive` a 8px do texto (16px),
/// a 8px uma da outra (`space-y-2`).
class PerfilCondicoesCard extends StatelessWidget {
  const PerfilCondicoesCard({super.key, required this.conditions});

  final List<String> conditions;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return AppTitledCard(
      icon: 'circle-alert',
      iconColor: colors.destructive,
      title: 'Condições de Saúde',
      titleSize: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (conditions.isEmpty)
            Text(
              'Nenhuma condição informada.',
              style: _small(colors.mutedForeground),
            ),
          for (var i = 0; i < conditions.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: colors.destructive,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    conditions[i],
                    style: AppTypography.inter(
                      size: 16,
                      lineHeight: 24,
                      color: colors.cardForeground,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Card "Contatos de Emergência" (título `text-lg` com telefone
/// `success`): cada contato com fundo `secondary`, cantos `rounded-lg` e
/// padding de 12px — nome (16px/500) e telefone (14px, `muted-foreground`)
/// à esquerda e, à direita, o botão de ligar (círculo `success` de 40px com
/// telefone branco de 20px). Contatos a 12px um do outro (`space-y-3`).
///
/// Os contatos vêm da API: enquanto carregam ([loading]) ou com falha
/// ([errorMessage], com "Tentar novamente" em [onRetry]), uma linha no
/// lugar da lista. Para quem gerencia a pessoa, cada contato ganha editar
/// e excluir (os botões de ícone dos cards de Consultas) e o card termina
/// com "Adicionar contato" (outline, como "Adicionar pessoa cuidada").
class PerfilContatosCard extends StatelessWidget {
  const PerfilContatosCard({
    super.key,
    required this.contacts,
    required this.onCall,
    this.loading = false,
    this.errorMessage,
    this.onRetry,
    this.onAdd,
    this.onEdit,
    this.onDelete,
  });

  final List<ContatoEmergencia> contacts;
  final ValueChanged<ContatoEmergencia> onCall;
  final bool loading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final VoidCallback? onAdd;
  final ValueChanged<ContatoEmergencia>? onEdit;
  final ValueChanged<ContatoEmergencia>? onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return AppTitledCard(
      icon: 'phone',
      iconColor: colors.success,
      title: 'Contatos de Emergência',
      titleSize: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading)
            Text(
              'Carregando contatos...',
              key: const ValueKey('contatos-carregando'),
              style: _small(colors.mutedForeground),
            )
          else if (errorMessage case final message?) ...[
            Text(message, style: _small(colors.mutedForeground)),
            if (onRetry case final retry?) ...[
              const SizedBox(height: 12),
              AppButton(
                key: const ValueKey('contatos-tentar-novamente'),
                label: 'Tentar novamente',
                icon: 'refresh-cw',
                height: 36,
                variant: AppButtonVariant.outline,
                onPressed: retry,
              ),
            ],
          ] else if (contacts.isEmpty)
            Text(
              'Nenhum contato cadastrado.',
              style: _small(colors.mutedForeground),
            ),
          for (var i = 0; i < contacts.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.secondary,
                borderRadius: BorderRadius.circular(AppRadius.item),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          contacts[i].displayName,
                          style: AppTypography.inter(
                            size: 16,
                            lineHeight: 24,
                            weight: FontWeight.w500,
                            color: colors.cardForeground,
                          ),
                        ),
                        Text(
                          contacts[i].formattedPhone,
                          style: _small(colors.mutedForeground),
                        ),
                      ],
                    ),
                  ),
                  if (onEdit case final edit?)
                    AppIconActionButton(
                      key: ValueKey('editar-contato-${contacts[i].id}'),
                      icon: 'pen',
                      color: colors.mutedForeground,
                      semanticLabel: 'Editar ${contacts[i].name}',
                      onTap: () => edit(contacts[i]),
                    ),
                  if (onDelete case final delete?)
                    AppIconActionButton(
                      key: ValueKey('excluir-contato-${contacts[i].id}'),
                      icon: 'trash-2',
                      color: colors.destructive,
                      semanticLabel: 'Excluir ${contacts[i].name}',
                      onTap: () => delete(contacts[i]),
                    ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label: 'Ligar para ${contacts[i].displayName}',
                    excludeSemantics: true,
                    child: GestureDetector(
                      key: ValueKey('ligar-$i'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onCall(contacts[i]),
                      child: Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.success,
                          shape: BoxShape.circle,
                        ),
                        child: const LucideIcon(
                          'phone',
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (onAdd case final add?) ...[
            const SizedBox(height: 12),
            AppButton(
              label: 'Adicionar contato',
              icon: 'plus',
              height: 36,
              variant: AppButtonVariant.outline,
              onPressed: add,
            ),
          ],
        ],
      ),
    );
  }
}

/// Card "Observações Médicas" (título `text-lg`): texto de 14px em
/// `muted-foreground` com `leading-relaxed` (1.625).
class PerfilObservacoesCard extends StatelessWidget {
  const PerfilObservacoesCard({super.key, required this.observations});

  final String observations;

  @override
  Widget build(BuildContext context) {
    final colors = context.careSyncColors;
    return AppTitledCard(
      title: 'Observações Médicas',
      titleSize: 18,
      child: Text(
        observations.trim().isEmpty ? 'Nenhuma observação.' : observations,
        style: AppTypography.inter(
          size: 14,
          lineHeight: 14 * 1.625,
          color: colors.mutedForeground,
        ),
      ),
    );
  }
}
