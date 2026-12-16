import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/presentation/widgets/bento_card.dart';
import '../../core/presentation/widgets/category_badge.dart';
import '../../core/theme/app_icon_registry.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/uuid_generator.dart';
import '../../data/local/database.dart';
import '../../data/repository/ledger_providers.dart';

/// Category Registry Manager (`FR-06`) enforcing strict Expense/Income
/// taxonomy separation, vector icon customization, and safe archival.
class CategoryManagerScreen extends ConsumerStatefulWidget {
  const CategoryManagerScreen({super.key});

  @override
  ConsumerState<CategoryManagerScreen> createState() =>
      _CategoryManagerScreenState();
}

class _CategoryManagerScreenState extends ConsumerState<CategoryManagerScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _showArchived = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String get _activeType => _tabController.index == 0 ? 'expense' : 'income';

  Future<void> _openCategoryForm({
    required String type,
    Category? existing,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CategoryFormSheet(
        type: type,
        existing: existing,
      ),
    );
  }

  Future<void> _handleDelete(Category category) async {
    final dao = ref.read(financeDaoProvider);
    final txCount = await dao.countTransactionsForCategory(category.id);
    if (!mounted) return;

    if (txCount == 0) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Delete "${category.name}"?'),
          content: const Text(
            'This category has no transactions and will be removed.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: context.finColors.semanticExpense,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirm == true) {
        await dao.softDeleteCategory(category.id);
      }
      return;
    }

    // Archival Protocol (SRS FR-06): offer Reassign to Uncategorized vs Archive.
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Category "${category.name}" In Use'),
        content: Text(
          '$txCount transaction(s) reference this category. '
          'Choose how to preserve historical ledger integrity:',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('archive'),
            child: const Text('Soft-Archive'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.finColors.semanticExpense,
            ),
            onPressed: () => Navigator.of(ctx).pop('reassign'),
            child: const Text('Reassign to Uncategorized'),
          ),
        ],
      ),
    );

    if (action == 'archive') {
      await dao.setCategoryArchived(category.id, archived: true);
    } else if (action == 'reassign') {
      await dao.reassignToUncategorizedAndDelete(
        fromCategoryId: category.id,
        type: category.type,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Category Registry'),
        actions: [
          IconButton(
            tooltip: _showArchived ? 'Hide archived' : 'Show archived',
            onPressed: () => setState(() => _showArchived = !_showArchived),
            icon: Icon(
              _showArchived ? LucideIcons.eye : LucideIcons.eyeOff,
              size: 20,
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: colors.brandPrimary,
          labelColor: colors.brandPrimary,
          unselectedLabelColor: colors.textSecondary,
          tabs: const [
            Tab(text: 'Expense Categories'),
            Tab(text: 'Income Categories'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCategoryForm(type: _activeType),
        backgroundColor: colors.brandPrimary,
        foregroundColor: Colors.white,
        icon: const Icon(LucideIcons.plus, size: 18),
        label: const Text('New Category'),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _CategoryTabList(
            type: 'expense',
            showArchived: _showArchived,
            onEdit: (cat) => _openCategoryForm(type: 'expense', existing: cat),
            onDelete: _handleDelete,
          ),
          _CategoryTabList(
            type: 'income',
            showArchived: _showArchived,
            onEdit: (cat) => _openCategoryForm(type: 'income', existing: cat),
            onDelete: _handleDelete,
          ),
        ],
      ),
    );
  }
}

class _CategoryTabList extends ConsumerWidget {
  final String type;
  final bool showArchived;
  final ValueChanged<Category> onEdit;
  final ValueChanged<Category> onDelete;

  const _CategoryTabList({
    required this.type,
    required this.showArchived,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.finColors;
    final categoriesAsync = ref.watch(allCategoriesByTypeProvider(type));

    return categoriesAsync.when(
      data: (list) {
        final visible = showArchived
            ? list
            : list.where((c) => !c.isArchived).toList(growable: false);

        if (visible.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'No $type categories found.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
          itemCount: visible.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final cat = visible[index];
            return BentoCard(
              onTap: () => onEdit(cat),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  CategoryBadge(
                    iconKey: cat.iconKey,
                    baseColor: Color(cat.colorValue),
                    size: 42,
                    iconSize: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cat.name,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (cat.isArchived)
                          Text(
                            'Archived',
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(color: colors.semanticWarning),
                          ),
                      ],
                    ),
                  ),
                  if (cat.isArchived)
                    TextButton(
                      onPressed: () => ref
                          .read(financeDaoProvider)
                          .setCategoryArchived(cat.id, archived: false),
                      child: const Text('Restore'),
                    )
                  else
                    IconButton(
                      tooltip: 'Archive or delete',
                      onPressed: () => onDelete(cat),
                      icon: Icon(
                        LucideIcons.trash2,
                        size: 18,
                        color: colors.textSecondary,
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(child: Text('Error: $err')),
    );
  }
}

class _CategoryFormSheet extends ConsumerStatefulWidget {
  final String type;
  final Category? existing;

  const _CategoryFormSheet({required this.type, this.existing});

  @override
  ConsumerState<_CategoryFormSheet> createState() => _CategoryFormSheetState();
}

class _CategoryFormSheetState extends ConsumerState<_CategoryFormSheet> {
  static const _swatches = [
    0xFFF43F5E,
    0xFFFB923C,
    0xFFF59E0B,
    0xFF10B981,
    0xFF14B8A6,
    0xFF0EA5E9,
    0xFF4F46E5,
    0xFF8B5CF6,
    0xFFEC4899,
    0xFF64748B,
  ];

  late final TextEditingController _nameController;
  late String _iconKey;
  late int _colorValue;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.name ?? '');
    final defaultIcons = widget.type == 'income'
        ? AppIconRegistry.incomeCategoryIconKeys
        : AppIconRegistry.expenseCategoryIconKeys;
    _iconKey = existing?.iconKey ?? defaultIcons.first;
    _colorValue = existing?.colorValue ??
        (widget.type == 'income' ? 0xFF10B981 : 0xFF4F46E5);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a category name.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final dao = ref.read(financeDaoProvider);
      await dao.upsertCategory(
        CategoriesCompanion(
          id: Value(widget.existing?.id ?? UuidGenerator.v4()),
          name: Value(name.length > 32 ? name.substring(0, 32) : name),
          type: Value(widget.type),
          iconKey: Value(_iconKey),
          colorValue: Value(_colorValue),
          isArchived: Value(widget.existing?.isArchived ?? false),
          createdAt: widget.existing != null
              ? Value(widget.existing!.createdAt)
              : Value(DateTime.now().toUtc()),
          isDeleted: const Value(false),
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final iconKeys = widget.type == 'income'
        ? AppIconRegistry.incomeCategoryIconKeys
        : AppIconRegistry.expenseCategoryIconKeys;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CategoryBadge(
                  iconKey: _iconKey,
                  baseColor: Color(_colorValue),
                  size: 46,
                  iconSize: 22,
                ),
                const SizedBox(width: 12),
                Text(
                  widget.existing != null
                      ? 'Edit Category'
                      : 'New ${widget.type == 'income' ? 'Income' : 'Expense'} Category',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ],
            ),
            const SizedBox(height: 16),

            TextField(
              controller: _nameController,
              maxLength: 32,
              decoration: const InputDecoration(
                labelText: 'Category Name',
                hintText: 'e.g. Dining Out, Dividends',
              ),
            ),
            const SizedBox(height: 12),

            Text(
              'Vector Icon',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final key in iconKeys)
                  GestureDetector(
                    onTap: () => setState(() => _iconKey = key),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _iconKey == key
                              ? Color(_colorValue)
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: CategoryBadge(
                        iconKey: key,
                        baseColor: Color(_colorValue),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            Text(
              'Color Swatch',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final hex in _swatches)
                  GestureDetector(
                    onTap: () => setState(() => _colorValue = hex),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Color(hex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _colorValue == hex
                              ? colors.textPrimary
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: _colorValue == hex
                          ? const Icon(
                              LucideIcons.check,
                              size: 16,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),

            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(LucideIcons.check, size: 18),
              label: Text(
                widget.existing != null ? 'Save Changes' : 'Create Category',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
