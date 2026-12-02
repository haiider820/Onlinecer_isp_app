import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../core/router/app_router.dart';
import '../../../models/field_payment.dart';
import '../../../shared/formatting/format_minor_price.dart';
import '../../../shared/widgets/section_card.dart';
import '../../../shared/widgets/status_badge.dart';
import 'customer_portal_providers.dart';

/// Customer portal (D26): the customer's latest invoice, latest payment +
/// receipt, and recent payments with their allocated invoices.
///
/// Work screen (kit Rule 1): no living element. The receipt number on the
/// latest-payment card is the screen's one hero text. Logout is a single
/// icon action (top-right) with a confirmation dialog — it clears ONLY the
/// customer session; the employee/scanner sessions are untouched.
///
/// A 401 here means the customer token was rejected (the customer ApiClient
/// already cleared it): the screen says so and offers sign-in again,
/// instead of a generic retry that could never succeed.
class CustomerPortalScreen extends ConsumerWidget {
  const CustomerPortalScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final portal = ref.watch(customerPortalProvider);
    final session = ref.watch(customerSessionProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customer Portal'),
        actions: [
          IconButton(
            tooltip: 'Log out',
            onPressed: () => _confirmLogout(context, ref),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: portal.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _ErrorView(
          message: e is ApiException ? e.message : 'Could not load your portal.',
          isUnauthorized: e is ApiException && e.isUnauthorized,
          onRetry: () => ref.invalidate(customerPortalProvider),
          onSignInAgain: () => context.go(Routes.customerLogin),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(customerPortalProvider);
            await ref.read(customerPortalProvider.future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              if (session.valueOrNull?.customerName != null ||
                  session.valueOrNull?.customerNumber != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    [
                      if (session.valueOrNull?.customerName != null)
                        session.valueOrNull!.customerName!,
                      if (session.valueOrNull?.customerNumber != null)
                        session.valueOrNull!.customerNumber!,
                    ].join('  •  '),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              _LatestInvoiceCard(invoice: data.latestInvoice),
              const SizedBox(height: 16),
              _LatestPaymentCard(payment: data.latestPayment),
              const SizedBox(height: 24),
              Text(
                'Recent payments',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (data.recentPayments.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'No payments yet.',
                    textAlign: TextAlign.center,
                  ),
                )
              else
                for (final payment in data.recentPayments)
                  _PaymentRow(payment: payment),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'You will be signed out and return to the customer login screen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await ref.read(customerAuthControllerProvider.notifier).logout();
      if (context.mounted) context.go(Routes.customerLogin);
    }
  }
}

class _LatestInvoiceCard extends StatelessWidget {
  const _LatestInvoiceCard({required this.invoice});

  final PayableInvoice? invoice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final invoice = this.invoice;
    if (invoice == null) {
      return SectionCard(
        title: 'Latest invoice',
        icon: Icons.receipt_long_outlined,
        children: [
          Text(
            'No invoice yet.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }
    return SectionCard(
      title: 'Latest invoice',
      icon: Icons.receipt_long_outlined,
      trailing: invoice.status != null
          ? StatusBadge(status: invoice.status!)
          : null,
      children: [
        if (invoice.invoiceNumber != null)
          InfoRow(label: 'Invoice', value: invoice.invoiceNumber),
        InfoRow(label: 'Balance due', value: invoice.displayBalance),
        if (invoice.dueDate != null)
          InfoRow(label: 'Due date', value: invoice.dueDate),
      ],
    );
  }
}

class _LatestPaymentCard extends StatelessWidget {
  const _LatestPaymentCard({required this.payment});

  final CustomerPayment? payment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final payment = this.payment;
    if (payment == null) {
      return SectionCard(
        title: 'Latest payment',
        icon: Icons.payments_outlined,
        children: [
          Text(
            'No payment yet.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }
    return SectionCard(
      title: 'Latest payment',
      icon: Icons.payments_outlined,
      trailing: payment.status != null
          ? StatusBadge(status: payment.status!)
          : null,
      children: [
        if (payment.receiptNumber != null &&
            payment.receiptNumber!.isNotEmpty)
          Text(
            payment.receiptNumber!,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          )
        else
          Text(
            'Receipt pending approval',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: 8),
        InfoRow(label: 'Amount', value: payment.displayAmount),
        if (payment.reference != null)
          InfoRow(label: 'Reference', value: payment.reference),
        if (payment.method != null)
          InfoRow(
            label: 'Method',
            value: CollectPaymentMethod.labelFor(payment.method!),
          ),
        if (payment.receivedAt != null)
          InfoRow(label: 'Received', value: _shortDate(payment.receivedAt!)),
        for (final allocated in payment.invoices)
          InfoRow(
            label: 'Invoice',
            value: [
              if (allocated.invoiceNumber != null) allocated.invoiceNumber!,
              if (allocated.amountMinor != null)
                '(${formatMinorPrice(allocated.amountMinor!)})',
            ].join(' '),
          ),
      ],
    );
  }
}

class _PaymentRow extends StatelessWidget {
  const _PaymentRow({required this.payment});

  final CustomerPayment payment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    payment.receiptNumber != null &&
                            payment.receiptNumber!.isNotEmpty
                        ? payment.receiptNumber!
                        : 'Receipt pending approval',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (payment.status != null)
                  StatusBadge(status: payment.status!),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [
                payment.displayAmount,
                if (payment.method != null)
                  CollectPaymentMethod.labelFor(payment.method!),
                if (payment.receivedAt != null)
                  _shortDate(payment.receivedAt!),
              ].join('  •  '),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (payment.invoices.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Applied to: ${payment.invoices.map((i) => i.invoiceNumber ?? '—').join(', ')}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Short display date for an ISO timestamp ("16 Sep 2026"); the raw value
/// when it does not parse — never a crash, never an invented date.
String _shortDate(String raw) {
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return raw;
  return DateFormat('d MMM yyyy').format(parsed);
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.isUnauthorized,
    required this.onRetry,
    required this.onSignInAgain,
  });

  final String message;
  final bool isUnauthorized;
  final VoidCallback onRetry;
  final VoidCallback onSignInAgain;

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
            Text(
              isUnauthorized
                  ? 'Your session expired. Sign in again to see your portal.'
                  : message,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            if (isUnauthorized)
              FilledButton(
                onPressed: onSignInAgain,
                child: const Text('Sign in again'),
              )
            else
              OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
