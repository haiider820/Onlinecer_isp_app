import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/field_ops_design_tokens.dart';
import '../../../models/field_payment.dart';
import '../../../shared/widgets/ops_widgets.dart';
import '../../../shared/widgets/section_card.dart';
import '../../../shared/widgets/status_badge.dart';
import 'field_payments_providers.dart';

/// Field Payments home (D26): the collector's custody total + recent
/// collection requests, with entry to search (collect) and to the full
/// requests list.
///
/// Work screen (kit Rule 1): no living element — the custody total is the
/// screen's one hero number. One primary button (Rule 3 + Rule 12):
/// "Collect a payment", pinned at the bottom; "View all" is a quiet text
/// button on the recent-requests header.
class FieldPaymentsHomeScreen extends ConsumerWidget {
  const FieldPaymentsHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(fieldPaymentsHomeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Field Payments')),
      body: Column(
        children: [
          Expanded(
            child: home.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => _ErrorView(
                message: e is ApiException
                    ? e.message
                    : 'Could not load field payments.',
                onRetry: () => ref.invalidate(fieldPaymentsHomeProvider),
              ),
              data: (data) => RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(fieldPaymentsHomeProvider);
                  await ref.read(fieldPaymentsHomeProvider.future);
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  children: [
                    _CustodyCard(home: data),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Recent collections',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              context.push(Routes.collectionRequests),
                          child: const Text('View all'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (data.recentRequests.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'No collections yet.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    else
                      for (final request in data.recentRequests)
                        _CollectionRow(request: request),
                  ],
                ),
              ),
            ),
          ),
          // One primary button (Rule 12): pinned at the bottom, full width.
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: () => context.push(Routes.fieldPaymentsSearch),
                  icon: const Icon(Icons.add),
                  label: const Text('Collect a payment'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF5BC0DE),
                    foregroundColor: const Color(0xFF0B132B),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Custody hero card: the approved custody total is the screen's one hero
/// number (kit Rule 4). The server display string is preferred
/// ("PKR 3,525.00"); otherwise the minor amount formats as "Rs X,XXX".
class _CustodyCard extends StatelessWidget {
  const _CustodyCard({required this.home});

  final FieldPaymentsHome home;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SectionCard(
      title: 'In your custody',
      icon: Icons.account_balance_wallet_outlined,
      children: [
        Text(
          home.displayCustody,
          style: FieldOpsDesignTokens.displayLg.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Approved collections held by you',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// One recent collection row: customer + invoice + amount + method, with a
/// status badge (icon + word, never colour alone). The receipt number
/// shows only when Accounts has generated one (after approval).
class _CollectionRow extends StatelessWidget {
  const _CollectionRow({required this.request});

  final CollectionRequest request;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OpsCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  request.customerName ?? request.customerNumber ?? 'Customer',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (request.status != null)
                StatusBadge(status: request.status!),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (request.invoiceNumber != null) request.invoiceNumber!,
              request.displayAmount,
              if (request.method != null)
                CollectPaymentMethod.labelFor(request.method!),
            ].join('  •  '),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (request.receiptNumber != null &&
              request.receiptNumber!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Receipt ${request.receiptNumber}',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
