import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../models/field_payment.dart';
import '../../../shared/widgets/ops_widgets.dart';
import '../../../shared/widgets/status_badge.dart';
import 'field_payments_providers.dart';

/// Collection requests list (D26): the collector's submitted collections
/// with their Accounts status. Page 1, 20 rows (the spec's own per_page) —
/// pull to refresh for the latest statuses.
///
/// Each row shows the status as a badge (icon + word), the receipt number
/// ONLY when Accounts has generated one (after approval), and the rejection
/// reason ONLY when the request was rejected. A pending request has no
/// receipt number — that is the honest state, not a missing field.
class CollectionRequestsScreen extends ConsumerWidget {
  const CollectionRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(collectionRequestsProvider(1));
    return Scaffold(
      appBar: AppBar(title: const Text('Collection Requests')),
      body: page.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _ErrorView(
          message: e is ApiException
              ? e.message
              : 'Could not load collection requests.',
          onRetry: () => ref.invalidate(collectionRequestsProvider(1)),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(collectionRequestsProvider(1));
            await ref.read(collectionRequestsProvider(1).future);
          },
          child: data.requests.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Text(
                        'No collection requests yet.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                )
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  children: [
                    for (final request in data.requests)
                      _CollectionRequestRow(request: request),
                    const SizedBox(height: 8),
                    Text(
                      'Showing the latest ${data.requests.length} requests.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _CollectionRequestRow extends StatelessWidget {
  const _CollectionRequestRow({required this.request});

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
          if (request.rejectionReason != null &&
              request.rejectionReason!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Rejected: ${request.rejectionReason}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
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
