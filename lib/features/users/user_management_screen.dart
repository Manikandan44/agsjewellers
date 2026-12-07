import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/app_user.dart';
import '../../core/auth/auth_service.dart';
import '../../core/auth/auth_session.dart';
import '../../core/theme/app_theme.dart';
import '../../core/auth/user_grants.dart';

/// Super Admin only. Open it through a RoleGuard(userManagement).
class UserManagementScreen extends StatefulWidget {
  const UserManagementScreen({super.key});

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  List<AppUser> _users = [];
  // Which users the list shows. Active is the default.
  _UserFilter _filter = _UserFilter.active;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final users = await AuthService.listUsers();
      if (mounted) {
        setState(() {
          _users = users;
          _error = null;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _toggleActive(AppUser user, bool active) async {
    if (!active) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Make inactive?'),
          content: Text(
            '${user.displayName} will not be able to sign in until you make '
            'the account active again. Nothing is deleted.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Make Inactive'),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }

    final error = await AuthService.setUserActive(user, active);
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
    await _load();
  }

  Future<void> _edit(AppUser? user) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _UserDialog(user: user),
    );
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: AppBar(
        title: const Text('User Management', style: TextStyle(fontWeight: FontWeight.w800)), actions: const [DashboardButton()]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(null),
        backgroundColor: AppTheme.primary,
        foregroundColor: AppTheme.gold,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add User'),
      ),
      body: Column(
        children: [
          if (!_loading && _error == null) _filterBar(),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  List<AppUser> get _shownUsers {
    switch (_filter) {
      case _UserFilter.active:
        return _users.where((u) => u.isActive).toList();
      case _UserFilter.inactive:
        return _users.where((u) => !u.isActive).toList();
      case _UserFilter.all:
        return _users;
    }
  }

  Widget _filterBar() {
    final active = _users.where((u) => u.isActive).length;
    final inactive = _users.length - active;

    Widget chip(String label, _UserFilter value) {
      return ChoiceChip(
        label: Text(label),
        selected: _filter == value,
        onSelected: (_) => setState(() => _filter = value),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Wrap(
        spacing: 8,
        children: [
          chip('Active ($active)', _UserFilter.active),
          chip('Inactive ($inactive)', _UserFilter.inactive),
          chip('All (${_users.length})', _UserFilter.all),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)));
    }
    final shown = _shownUsers;
    if (shown.isEmpty) {
      return Center(
        child: Text(
          _filter == _UserFilter.inactive ? 'No inactive users.' : 'No users found.',
          style: const TextStyle(color: AppTheme.secondaryText),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: shown.length,
      itemBuilder: (_, index) {
        final user = shown[index];
        final isSelf = user.id == AuthSession.user?.id;
        return Card(
          child: ListTile(
            onTap: () => _edit(user),
            leading: CircleAvatar(
              backgroundColor: AppTheme.peach,
              child: Text(
                user.displayName.isEmpty ? '?' : user.displayName[0].toUpperCase(),
                style: const TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w800),
              ),
            ),
            title: Text(
              isSelf ? '${user.displayName} (you)' : user.displayName,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text('@${user.username}  •  ${user.role.label}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  user.isActive ? 'Active' : 'Inactive',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: user.isActive ? const Color(0xFF1B7F3B) : const Color(0xFFBA1A1A),
                  ),
                ),
                const SizedBox(width: 4),
                // You cannot switch off your own account.
                Switch(
                  value: user.isActive,
                  onChanged: isSelf ? null : (value) => _toggleActive(user, value),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

enum _UserFilter { active, inactive, all }

class _UserDialog extends StatefulWidget {
  final AppUser? user;

  const _UserDialog({required this.user});

  @override
  State<_UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends State<_UserDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _username;
  final _password = TextEditingController();
  late AppRole _role;
  late bool _active;
  Set<AppPermission> _grants = {};
  bool _saving = false;
  bool _hidePassword = true;
  String? _error;

  bool get _isNew => widget.user == null;
  bool get _isSelf => widget.user?.id == AuthSession.user?.id;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.user?.displayName ?? '');
    _username = TextEditingController(text: widget.user?.username ?? '');
    _role = widget.user?.role ?? AppRole.admin;
    _active = widget.user?.isActive ?? true;
    final id = widget.user?.id;
    if (id != null) {
      UserGrants.load(id).then((g) {
        if (mounted) setState(() => _grants = g);
      });
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    final error = _isNew
        ? await AuthService.createUser(
            displayName: _name.text,
            username: _username.text,
            role: _role,
            password: _password.text,
          )
        : await AuthService.updateUser(
            id: widget.user!.id,
            displayName: _name.text,
            role: _role,
            isActive: _active,
            newPassword: _password.text,
          );

    if (!mounted) return;
    if (error == null && !_isNew) {
      await UserGrants.save(widget.user!.id, _grants);
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(_isNew ? 'Add User' : 'Edit User'),
      content: SizedBox(
        // Wide dialog on big screens; on a phone it uses the full width.
        width: 520,
        child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Name'),
                validator: AuthService.validateName,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _username,
                enabled: _isNew,
                autocorrect: false,
                enableSuggestions: false,
                // Tell the browser this is a new account, so it does not
                // fill in a saved login.
                autofillHints: const [AutofillHints.newUsername],
                decoration: const InputDecoration(labelText: 'Username'),
                validator: _isNew ? AuthService.validateUsername : null,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<AppRole>(
                initialValue: _role,
                decoration: InputDecoration(
                  labelText: 'Role',
                  helperText: _isSelf ? 'You cannot change your own role' : null,
                ),
                items: [
                  for (final role in AppRole.values)
                    DropdownMenuItem(value: role, child: Text(role.label)),
                ],
                onChanged: _isSelf ? null : (value) => setState(() => _role = value ?? _role),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _password,
                obscureText: _hidePassword,
                enableSuggestions: false,
                autocorrect: false,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(
                  labelText: _isNew ? 'Password' : 'New password (leave blank to keep)',
                  suffixIcon: IconButton(
                    tooltip: _hidePassword ? 'Show password' : 'Hide password',
                    onPressed: () => setState(() => _hidePassword = !_hidePassword),
                    icon: Icon(
                      _hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                      color: AppTheme.primary,
                    ),
                  ),
                ),
                validator: (value) {
                  if (!_isNew && (value ?? '').isEmpty) return null;
                  return AuthService.validatePassword(value);
                },
              ),
              if (!_isNew)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active'),
                  subtitle: _isSelf ? const Text('You cannot make yourself inactive') : null,
                  value: _active,
                  onChanged: _isSelf ? null : (value) => setState(() => _active = value),
                ),
              if (!_isNew) ...[
                const Divider(),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Screens kept for future use',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                for (final entry in const {
                  AppPermission.purchaseManagement: 'Purchase Management',
                  AppPermission.purchaseInward: 'Purchase / Inward',
                  AppPermission.manualInward: 'Manual Inward',
                  AppPermission.stockReports: 'Stock Reports',
                }.entries)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(entry.value),
                    subtitle: Text(_grants.contains(entry.key)
                        ? 'Enabled for this user'
                        : 'Disabled - hidden from this user'),
                    value: _grants.contains(entry.key),
                    onChanged: (on) => setState(() {
                      on ? _grants.add(entry.key) : _grants.remove(entry.key);
                    }),
                  ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: const TextStyle(color: Color(0xFFBA1A1A))),
                ),
            ],
          ),
        ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving...' : 'Save'),
        ),
      ],
    );
  }
}
