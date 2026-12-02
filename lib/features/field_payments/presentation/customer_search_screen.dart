import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../core/router/app_router.dart';
import '../../../models/field_payment.dart';
import '../../../shared/widgets/ops_widgets.dart';
import '../../../shared/widgets/section_card.dart';
import '../../../shared/widgets/status_badge.dart';
import 'field_payments_providers.dart';

/// Arguments for the collect form: the customer + their invoices (from the
/// search result), with the tapped invoice pre-selected when present.
class CollectPaymentArgs {
  const CollectPaymentArgs({
    required this.customer,
    required this.invoices,
    this.selectedInvoice,
  });

  final FieldPaymentCustomer customer;
  final List<PayableInvoice> invoices;
  final PayableInvoice? selectedInvoice;
}

/// Customer search (D26): one search field (customer number, national ID
/// or phone) + one Search button. The result shows the customer card and
/// their payable invoices only (UNPAID / PARTIALLY_PAID / OVERDUE);
/// tapping an invoice opens the collect form with it pre-selected.
///
/// The search fires on button tap only — never on every keystroke — so a
/// half-typed number never spams the endpoint.
class CustomerSearchScreen extends ConsumerStatefulWidget {
  const CustomerSearchScreen({super.key});

  @override
  ConsumerState<CustomerSearchScreen> createState() => _CustomerSearchScreenState();
}

class _CustomerSearchScreenState extends ConsumerState<CustomerSearchScreen> {
  final _queryController = TextEditingController();

  /// The submitted query; null until the first search. The result provider
  /// is keyed by this string, so each search is its own provider instance.
  String? _query;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  void _search() {
    FocusScope.of(context).unfocus();
    final query = _queryController.text.trim();
    if (query.isEmpty) return;
    setState(() => _query = query);
  }

  @override
  Widget build(BuildContext context) {
    final query = _query;
    return Scaffold(
      appBar: AppBar(title: const Text('Find customer')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                OpsTextField(
                  controller: _queryController,
                  label: 'Customer number, national ID or phone',
                  hint: 'e.g. 2026-0012',
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.search,
                  prefixIcon: Icons.search,
                  onFieldSubmitted: (_) => _search(),
                ),
                const SizedBox(height: 16),
                if (query == null)
                  Text(
                    'Search for a customer to see their payable invoices.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  )
                else
                  _SearchResult(
                    query: query,
                    onInvoiceTap: (customer, invoices, invoice) {
                      context.push(
                        Routes.collectPayment,
                        extra: CollectPaymentArgs(
                          customer: customer,
                          invoices: invoices,
                          selectedInvoice: invoice,
                        ),
                      );
                    },
                  ),
              ],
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
                  onPressed: _search,
                  icon: const Icon(Icons.search),
                  label: const Text('Search'),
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

class _SearchResult extends ConsumerWidget {
  const _SearchResult({required this.query, required this.onInvoiceTap});

  final String query;
  final void Function(
    FieldPaymentCustomer customer,
    List<PayableInvoice> invoices,
    PayableInvoice invoice,
  ) onInvoiceTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(fieldPaymentSearchProvider(query));
    return result.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => _ErrorView(
        message: e is ApiException ? e.message : 'Could not search customers.',
        onRetry: () => ref.invalidate(fieldPaymentSearchProvider(query)),
      ),
      data: (data) {
        final customer = data.customer;
        if (customer == null) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No customer was found. Check the number and try again.',
              textAlign: TextAlign.center,
            ),
          );
        }
        final payable = data.payableInvoices;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionCard(
              title: customer.name ?? 'Customer',
              icon: Icons.person_outline,
              trailing: customer.status != null
                  ? StatusBadge(status: customer.status!)
                  : null,
              children: [
                if (customer.customerNumber != null)
                  InfoRow(label: 'Customer #', value: customer.customerNumber),
                if (customer.phone != null)
                  InfoRow(label: 'Phone', value: customer.phone),
                if (customer.address != null)
                  InfoRow(label: 'Address', value: customer.address),
                if (customer.area != null)
                  InfoRow(label: 'Area', value: customer.area),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Payable invoices',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (payable.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'No payable invoices for this customer.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (final invoice in payable)
                _InvoiceRow(
                  invoice: invoice,
                  onTap: () => onInvoiceTap(customer, data.invoices, invoice),
                ),
          ],
        );
      },
    );
  }
}

class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow({required this.invoice, required this.onTap});

  final PayableInvoice invoice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OpsCard(
      onTap: onTap,
      margin: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  invoice.invoiceNumber ?? 'Invoice',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Balance ${invoice.displayBalance}'
                  '${invoice.dueDate != null ? '  •  Due ${invoice.dueDate}' : ''}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (invoice.status != null) StatusBadge(status: invoice.status!),
          const SizedBox(width: 4),
          Icon(
            Icons.chevron_right,
            color: theme.colorScheme.onSurfaceVariant,
          ),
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
