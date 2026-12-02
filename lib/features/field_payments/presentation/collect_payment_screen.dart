import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/field_ops_design_tokens.dart';
import '../../../models/field_payment.dart';
import '../../../shared/formatting/format_minor_price.dart';
import '../../../shared/widgets/ops_widgets.dart';
import '../../../shared/widgets/section_card.dart';
import 'customer_search_screen.dart';
import 'field_payments_providers.dart';

/// Collect payment form (D26): invoice picker, amount in PKR, method
/// dropdown, optional notes. One screen = one job (Rule 3): collect one
/// payment against one invoice. One primary button (Rule 12): "Submit
/// payment", pinned at the bottom.
///
/// Validation runs client-side BEFORE any network call
/// ([CollectValidation]): amount must be greater than zero and must not
/// exceed the selected invoice's balance. On success the screen swaps to
/// the honest pending state — "Pending Accounts approval", never "paid":
/// the receipt number is only generated at Accounts approval.
class CollectPaymentScreen extends ConsumerStatefulWidget {
  const CollectPaymentScreen({super.key, required this.args});

  final CollectPaymentArgs args;

  @override
  ConsumerState<CollectPaymentScreen> createState() => _CollectPaymentScreenState();
}

class _CollectPaymentScreenState extends ConsumerState<CollectPaymentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _notesController = TextEditingController();

  late PayableInvoice _selectedInvoice;
  String _selectedMethod = CollectPaymentMethod.cash;

  @override
  void initState() {
    super.initState();
    final payable = widget.args.invoices
        .where((invoice) => invoice.isPayable)
        .toList(growable: false);
    _selectedInvoice = widget.args.selectedInvoice ?? payable.first;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  double? get _amountPkr {
    final raw = _amountController.text.replaceAll(',', '').trim();
    if (raw.isEmpty) return null;
    return double.tryParse(raw);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    await ref.read(collectControllerProvider.notifier).submit(
          customer: widget.args.customer,
          invoice: _selectedInvoice,
          amountPkr: _amountPkr,
          method: _selectedMethod,
          notes: _notesController.text,
        );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(collectControllerProvider);
    final theme = Theme.of(context);
    final customer = widget.args.customer;
    final payable = widget.args.invoices
        .where((invoice) => invoice.isPayable)
        .toList(growable: false);

    // Success swaps the whole screen to the pending state — the form is
    // gone, so a second submit from the same screen is impossible.
    if (state.success != null) {
      return _CollectSuccessView(
        success: state.success!,
        onViewRequests: () => context.push(Routes.collectionRequests),
        onCollectAnother: () {
          ref.read(collectControllerProvider.notifier).reset();
          context.pop();
        },
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Collect payment')),
      body: Column(
        children: [
          Expanded(
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  SectionCard(
                    title: customer.name ?? 'Customer',
                    icon: Icons.person_outline,
                    children: [
                      if (customer.customerNumber != null)
                        InfoRow(
                          label: 'Customer #',
                          value: customer.customerNumber,
                        ),
                      if (customer.phone != null)
                        InfoRow(label: 'Phone', value: customer.phone),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Invoice picker: payable invoices only; the tapped
                  // invoice from search is pre-selected.
                  Text(
                    'Invoice',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: FieldOpsDesignTokens.subtitleStrong,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<PayableInvoice>(
                    initialValue: _selectedInvoice,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: theme.colorScheme.surfaceContainerLowest,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    items: [
                      for (final invoice in payable)
                        DropdownMenuItem<PayableInvoice>(
                          value: invoice,
                          child: Text(
                            '${invoice.invoiceNumber ?? 'Invoice'} • '
                            'Balance ${invoice.displayBalance}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (next) {
                      if (next != null) {
                        setState(() => _selectedInvoice = next);
                      }
                    },
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Balance due: ${_selectedInvoice.displayBalance}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  OpsTextField(
                    controller: _amountController,
                    label: 'Amount (Rs)',
                    hint: 'e.g. 1500',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    prefixIcon: Icons.payments_outlined,
                    validator: (value) {
                      final raw = (value ?? '').replaceAll(',', '').trim();
                      final amount = double.tryParse(raw);
                      if (amount == null) return 'Enter an amount.';
                      if (amount <= 0) {
                        return 'Enter an amount greater than zero.';
                      }
                      final balance = _selectedInvoice.balanceMinor;
                      if (balance != null &&
                          (amount * 100).round() > balance) {
                        return 'Amount cannot exceed the invoice balance of '
                            '${formatMinorPrice(balance)}.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Payment method',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: FieldOpsDesignTokens.subtitleStrong,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedMethod,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: theme.colorScheme.surfaceContainerLowest,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    items: [
                      for (final method in CollectPaymentMethod.all)
                        DropdownMenuItem<String>(
                          value: method,
                          child: Text(
                            CollectPaymentMethod.labelFor(method),
                          ),
                        ),
                    ],
                    onChanged: (next) {
                      if (next != null) {
                        setState(() => _selectedMethod = next);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  OpsTextField(
                    controller: _notesController,
                    label: 'Notes (optional)',
                    hint: 'Collected at customer premises',
                    keyboardType: TextInputType.text,
                    textInputAction: TextInputAction.done,
                    prefixIcon: Icons.note_outlined,
                    onFieldSubmitted: (_) => _submit(),
                  ),
                  // Controller-level validation error (e.g. amount over
                  // balance when the field validator was not run): shown
                  // as a banner under the form, never a transient toast.
                  if (state.hasError) ...[
                    const SizedBox(height: 16),
                    Text(
                      state.errorMessage!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                ],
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
                child: FilledButton(
                  onPressed: state.isSubmitting ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF5BC0DE),
                    foregroundColor: const Color(0xFF0B132B),
                  ),
                  child: state.isSubmitting
                      ? const SizedBox(
                          height: 22,
                          width: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.4),
                        )
                      : const Text('Submit payment'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Success view after a collect: the payment is PENDING Accounts approval.
/// The words say so plainly — no "paid", no receipt number (there is none
/// yet: the receipt is generated at approval, not at collection).
class _CollectSuccessView extends StatelessWidget {
  const _CollectSuccessView({
    required this.success,
    required this.onViewRequests,
    required this.onCollectAnother,
  });

  final CollectSuccess success;
  final VoidCallback onViewRequests;
  final VoidCallback onCollectAnother;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Collect payment')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
              children: [
                Center(
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check,
                      size: 40,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Payment submitted',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Pending Accounts approval — the receipt number is '
                  'generated after approval, not at collection.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                SectionCard(
                  title: 'Submitted',
                  icon: Icons.receipt_long_outlined,
                  children: [
                    InfoRow(label: 'Customer', value: success.customerName),
                    InfoRow(label: 'Invoice', value: success.invoiceNumber),
                    InfoRow(
                      label: 'Amount',
                      value: formatMinorPrice(
                        (success.amountPkr * 100).round(),
                      ),
                    ),
                    InfoRow(
                      label: 'Method',
                      value: CollectPaymentMethod.labelFor(success.method),
                    ),
                    InfoRow(label: 'Status', value: 'Pending approval'),
                  ],
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      onPressed: onViewRequests,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF5BC0DE),
                        foregroundColor: const Color(0xFF0B132B),
                      ),
                      child: const Text('View requests'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: onCollectAnother,
                    child: const Text('Collect another payment'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
