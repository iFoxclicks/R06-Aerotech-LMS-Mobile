import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../services/api_client.dart';
import '../../models/director_model.dart';
import '../../models/college_model.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

class CreateDirectorScreen extends StatefulWidget {
  const CreateDirectorScreen({super.key});

  @override
  State<CreateDirectorScreen> createState() => _CreateDirectorScreenState();
}

class _CreateDirectorScreenState extends State<CreateDirectorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  String? _selectedCollegeId;
  List<College> _colleges = [];
  bool _isLoading = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _loadColleges();
  }

  Future<void> _loadColleges() async {
    try {
      final colleges = await ApiService.getColleges();
      setState(() {
        _colleges = colleges;
        _isLoading = false;
      });
    } catch (e) {
      print('Error loading colleges: $e');
      setState(() => _isLoading = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedCollegeId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a college'), backgroundColor: Colors.red),
      );
      return;
    }

    final auth = context.read<AuthState>();
    final userId = (auth.user?['_id'] ?? auth.user?['id'])?.toString();
    if (userId == null || userId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You must be logged in to perform this action.'), backgroundColor: Colors.red),
      );
      return;
    }

    setState(() => _submitting = true);

    try {
      final directorData = {
        'name': _nameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'collegeIds': [_selectedCollegeId],
        'userId': userId,
      };

      print('Sending director data: $directorData');

      await ApiService.createDirector(directorData);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Director created successfully!'), backgroundColor: Colors.green),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      print('Error creating director: $e');
      String errorMsg = e.toString();
      if (e is ApiException && e.data != null) {
        errorMsg = e.data!['message'] ?? e.message;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $errorMsg'), backgroundColor: Colors.red),
      );
    } finally {
      setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create Director')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: ListView(
                  children: [
                    _buildTextField(_nameCtrl, 'Full Name', Icons.person_outline, true),
                    const SizedBox(height: 14),
                    _buildTextField(
                      _emailCtrl,
                      'Email',
                      Icons.email_outlined,
                      true,
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: 14),
                    _buildTextField(
                      _phoneCtrl,
                      'Phone',
                      Icons.phone_outlined,
                      true,
                      keyboardType: TextInputType.phone,
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      value: _selectedCollegeId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'College',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(kRadiusMd),
                        ),
                        prefixIcon: const Icon(Icons.apartment_rounded),
                      ),
                      items: _colleges.map((c) {
                        return DropdownMenuItem(
                          value: c.id,
                          child: Text(c.name),
                        );
                      }).toList(),
                      onChanged: (value) => setState(() => _selectedCollegeId = value),
                      validator: (value) => value == null ? 'Select a college' : null,
                    ),
                    const SizedBox(height: 24),
                    AppButton(
                      label: _submitting ? 'Creating...' : 'Create Director',
                      fullWidth: true,
                      icon: Icons.add_rounded,
                      onPressed: _submitting ? null : _submit,
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildTextField(
    TextEditingController controller,
    String label,
    IconData icon,
    bool required, {
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      style: AppTheme.body(size: 14, color: AppColors.ink900),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: AppColors.ink500),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadiusMd),
        ),
      ),
      validator: (value) {
        if (required && (value == null || value.trim().isEmpty)) {
          return 'Please enter $label';
        }
        return null;
      },
    );
  }
}